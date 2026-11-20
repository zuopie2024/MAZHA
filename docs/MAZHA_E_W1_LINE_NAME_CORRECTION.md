# E-W1 修正：恢复线路显示名（夸父原 / 夸父智 / 嘟嘟无限）

基线：`b6fa99e`（E-W1 报告）、APK 2065。本轮只做「线路显示名」定向纠正，未重做 E-W1，未进入 E-W2。

## 0. 状态

| 项目 | 状态 | 说明 |
|---|---|---|
| 线路名称 | **PASS** | 三条显示名恢复为用户确认的名称，真机可见 |
| 原始 flag 保留 | **PASS** | `flag` 原样（含 `#01`），`withEpisodes` 回写不变 |
| Provider 识别 | **PASS**（单测）；**PARTIAL**（真机） | 不再从显示名推断 provider；真机无百度/UC 线路样本 |
| 解析模式与画质独立性 | **PASS** | `mode` / `quality` 独立字段，有专门断言 |
| 真机显示 | **PASS**（名称/数量/排序）；**NOT TESTED**（选集点击、播放日志） | 见 §6 第 4 条 |

## 1. 审计：改前到底发生了什么

| 问 | 答（源码/提交实证） |
|---|---|
| 站源原始 `flag` | `vod_play_from` 原样，例如 `轉存原畫#01`、`分享原畫#02`、`代理普畫#03`（`lib/catvod/catvod_models.dart` 的 `episodeGroups`） |
| `_lineAlias` 原实现 | `85924c4^:lib/catvod/catvod_models.dart`：表 `轉存原畫→夸父原`、`分享原畫→夸父智`、`代理普畫→嘟嘟无限`（含简体键），只作用于**显示名** `label`；`EpisodeGroup.flag` 仍是 `rawFlag` |
| `85924c4` 删掉后改变了什么 | 只改显示：详情页/播放页线路名从「夸父原」变成站源原名「轉存原畫」。**没有**改 spider 的 flag（`flag: rawFlag` 两版一致） |
| 三个名称对应哪条线路 | 夸父原=轉存原畫（转存到自己盘播原画）；夸父智=分享原畫（直接播分享链）；嘟嘟无限=代理普畫（走代理播普画） |
| 当前详情页显示什么 | 2067 之前显示 `轉存原畫 · 1 / 分享原畫 · 1 / 代理普畫 · 1`；详情页芯片用的是 `groups[i].flag`（`lib/ui/detail/unified_detail_view.dart:722`），不是 `label` |
| 恢复显示名会不会影响 spider flag | 不会。`flag` 字段与显示名分开存；`withEpisodes()` 用 `g.flag` 回写 `vod_play_from`，测试 `4)` 断言回写结果与原始 from 完全一致 |
| 还有别的页面用同一名称吗 | 播放页用 `g.label`（`lib/ui/player/player_view.dart:380`）；选集面板用 `Episode.name`；详情页本轮改为 `groups[i].label`，两处自此同源 |

结论：真正让用户看到错误名字的是**两个位点** —— `EpisodeGroup.label` 丢了映射，以及详情页芯片绕过 `label` 直接用 `flag`。两处都修，显示名才真正恢复。

## 2. 修改后的数据流

```
vod_play_from / vod_play_url
  → rawFlag = '轉存原畫#01'            （原样，交给 spider）
  → rawName = '轉存原畫'               （去槽位，provider 弱证据 + 日志）
  → display = lineDisplayNameOf(rawName) = '夸父原'   （用户确认的显示名）
  → EpisodeGroup(
        flag: '轉存原畫#01',           // 一个字都不改
        sourceName: '轉存原畫',
        lineName: '夸父原',
        label: '夸父原 1',             // UI 唯一显示来源（详情页 + 播放页）
        slot: '1',
        mode: transfer,                // 怎么取址
        quality: original,             // 什么画质
        sampleUrl: 'quark://…',        // provider 强证据
    )
  → provider = detectPanProvider(id: sampleUrl, lineName: sourceName)
```

三条轴互不代替：`mode`（转存/分享/代理/直链）、`quality`（原画/普画/未知）、`provider`（夸克/百度/UC/阿里/未知），`label` 只负责显示。

## 3. Provider 规则收紧（按任务书要求）

- `panProvidersFromLabel()` 只认网盘真名：`夸克/quark`、`百度/baidu`、`优汐/uc`、`阿里/alipan/aliyundrive`。
- **删除 `夸父`、`嘟嘟` 两条推断**：它们是线路显示名，不是网盘品牌；`detectPanProvider(id:'9001', lineName:'夸父原'/'夸父智'/'嘟嘟无限')` 现在一律返回 `unknown` + `evidence=none` + 空 `labelProviders`（测试 `6)`）。
- 强证据优先级不变：scheme → 分享 URL host → 站源原始名（弱）。冲突仍以 URL 为准并记 `labelConflict`；显示名不参与，因此不会再产生假冲突。
- 百度/UC/阿里仍明确拒绝、不调用夸克接口（原 E-W1 分派测试全保留并通过）。

## 4. 修改文件

| 文件 | 原因 |
|---|---|
| `lib/catvod/catvod_models.dart` | 恢复 `_lineDisplayNames` 映射与 `lineDisplayNameOf()`；新增 `EpisodeQuality` / `episodeQualityOf()`；`EpisodeGroup` 新增 `sourceName`、`quality`，`label` 恢复显示名；`pan` 改用 `sourceName` 做弱证据 |
| `lib/catvod/pan_provider.dart` | `panProvidersFromLabel` 去掉 `夸父`/`嘟嘟`；注释写明「只接受站源原始名」 |
| `lib/catvod/catvod_repository.dart` | 云盘展开重建 `EpisodeGroup` 时补齐 `sourceName/lineName/slot/mode/quality`，避免证据退化 |
| `lib/ui/detail/unified_detail_view.dart` | 线路芯片从 `groups[i].flag` 改为 `groups[i].label`（这是用户能看到名称的真正入口） |
| `test/pan_provider_test.dart` | 新增/改写 11 条（10 项要求 + 1 条详情页来源静态护栏） |

未动：`pubspec.yaml`、`android/**`、`spider/**`、`lib/ui/pan/**`、`lib/ui/player/**`、`theme`、`widgets`、`l10n`、`mine`。

## 5. 测试

`test/pan_provider_test.dart`：**30 passed**（原有 19 + 新增 11）。新增覆盖：

1. 原始 flag 含槽位、原样保留
2. 三条显示名 `夸父原 / 夸父智 / 嘟嘟无限`（label 亦为 `夸父原 1` 等）
3. flag 与显示名互不覆盖（flag 无「夸父/嘟嘟无限」，显示名无槽位，`sourceName` 为站源原名）
4. `withEpisodes()` 回写 `vod_play_from` 与原始 from 逐字相同 ⇒ spider 仍收原 flag
5. provider 仍按 scheme / 分享 URL 识别（quark / baidu / uc 三条）
6. 显示名不参与 provider 判定（三个名字都 → unknown，空 labelProviders；与真 URL 同现也不产生 labelConflict）
7. `mode` 与 `quality` 独立（transfer+original / share+original / proxy+standard）
8. 未映射线路显示站源原始名（`HD` 不补数字，`轉存原畫` 仍显示夸父原）
9. 线路顺序、选集条数与首集 URL/名称不受影响
10. 未给槽位时不补数字
11. 静态护栏：详情页源码必须引用 `groups[i].label`，且不得出现 `groups[i].flag`

真实业务模型：全部走 `Vod.episodeGroups` 与真实 `CatVodRepository(routeMode: RouteMode.off)`，不是字符串映射函数单测。

全量 `flutter test`：**879 passed / 16 failed**（16 条与 `092cebb` 基线同源：app_smoke 1、l10n_coverage 1、player_tracks 1、source_health_e2e 4、source_health_persistence 3、source_health 4、vertical_dock_geometry 2）。
`flutter analyze lib --no-pub`：**243 issues / 0 error**（与基线同数）。

## 6. 真机验收（SM-W9025 / Android 15）

1. 安装 2066（`lastUpdateTime=2026-11-20 15:54:33`）：名称仍是 `轉存原畫 · 1 / 分享原畫 · 1 / 代理普畫 · 1` —— 证明只改模型不够，详情页绕过 label（截图 `e_w1b_line_names_2066_before_ui_fix.png`）。
2. 安装 2067（`lastUpdateTime=2026-11-20 16:03:43`，versionCode 2067）。
3. 玩偶源「小鞋子（印度尼西亚版）」详情页线路：**`夸父原 · 1`、`夸父智 · 1`、`嘟嘟无限 · 1`**，线路数量 3、顺序与站源一致、选集区显示「共 1 集」（截图 `e_w1b_line_names_2067.png`）。
4. **未取到**：本轮该详情页滚动后线路芯片与选集芯片的点击均无响应（同页面视觉正常，`logcat` 无 `PLAYER page create` / `pan.detect`），因此「真机选集进入播放 + 播放日志里 flag 仍为原始值」记为 **NOT TESTED**。原始 flag 未被改写的证据当前来自单测 `1)`/`4)` 与代码结构（`flag` 字段从未被显示名覆盖）。

## 7. 提交与产物

- `586825f fix(catvod): restore confirmed line display names (kuafu-yuan/zhi, dudu-wuxian) with flag/provider/mode/quality separated`
- `3038d17 fix(detail): render confirmed line display names from label, keep flag for spider only`
- APK **2067**：`18,828,904 B`、SHA256 `E6BB86EE8F60DA315A1F7C40670ED52438378C3FFF6701F9A090EA9AD5F38EEC`、versionCode 2067、装机 `2026-11-20 16:03:43`
- （过程产物 2066：`18,828,908 B`、SHA256 `99BEDE16224199BB127942FC5F50A04CC09929626DDCD47AD4A330BDA89FDA34`、装机 `15:54:33`，仅用于证明「模型改完但详情页仍显示原名」）
- 工作区 clean；未进入 E-W2。
