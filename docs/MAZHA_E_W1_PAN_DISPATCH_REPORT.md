# MAZHA 阶段 E · E-W1：玩偶网盘线路识别与分派

- 基线提交：`bfb130a`（阶段 E 准入检查 + Riverpod 重试修复之后）
- 本轮提交：`85924c4`（业务代码 + 测试）、本文档（docs）
- APK：**2065**（见 §6）
- 结论：**代码与测试 PASS；真机线路命名 PASS；真机按 provider 分派 PARTIAL（缺百度/UC 线路样本）；真实播放仍 BLOCKED（无网盘账号）**

---

## 0. 这一轮到底改了什么（一句话）

过去 MAZHA 只看 `id` 的前缀：`quark://` 走夸克、`http(s)://` 当直链、其它一律「未接入」。
于是玩偶的三条线路（夸克 / 嘟嘟=百度 / 优汐=UC）里，**除夸克外全部走进了错的分支**；
而线路显示名又被 `_lineAlias` 改写成 `夸父原 / 夸父智 / 嘟嘟无限`，把「代理」伪装成百度。
本轮把**取址方式 / 网盘提供商 / 槽位**拆开识别，并让播放分派按 provider 走。

---

## 1. 真实调用链（改前 → 改后）

### 改前

```
详情页  Vod.episodeGroups
          flag  = '轉存原畫#01'                     ← 传给 spider，正确
          label = '夸父原 1'                        ← _lineAlias 伪造（catvod_models.dart:14-25）
        ↓ 用户点选集
playerProvider(query{siteKey, flag, id})
        ↓
CatVodRepository.player()                       (catvod_repository.dart:901)
        ├─ id 以 quark://   → _playQuark          ✅ 夸克
        ├─ id 以 quarkown://→ _playQuarkOwn       ✅ 夸克自有盘
        ├─ id 以 http(s):// → _directMediaContent ⚠️ 分享链被当直链
        ├─ _looksLikeUnsupportedPan(id)           ⚠️ yx:// dudu:// 等一律「未接入」
        └─ 其它            → 内核 _api.player
```

问题：
1. 百度（嘟嘟）/ UC（优汐）分享链接是 `https://`，先命中直链分支，**永远到不了 provider 判定**；
2. 线路名把「代理普畫」改名成「嘟嘟无限」，用户看到的名字与实际网盘不一致；
3. 详情页用 `flag`、播放页用 `label`，同一条线两个名字；
4. 没有「待恢复请求」数据，授权回来后只能靠 `invalidate` 重放，无法判断是哪条请求。

### 改后

```
Vod.episodeGroups
        flag      = '轉存原畫#01'        ← 一个字不改（spider 依赖）
        lineName  = '轉存原畫'           ← 去掉槽位，provider 识别与日志用
        label     = '轉存原畫 1'         ← 与 lineName 同源，不再伪造
        mode      = transfer|share|proxy|direct|unknown
        sampleUrl = 首集目标（quark://… 或分享链接）
        pan       = PanDetection（见 §2）
        ↓
CatVodRepository.player()
        ├─ detectPanProvider(id, lineName: flag)                 ← 新增，最先判定
        │    ├─ provider=quark    → _playQuark / quarkown 分支（原逻辑）
        │    ├─ provider=baidu/uc/aliyun → 明确拒绝（不借夸克接口）
        │    └─ unknown（且非分享链）→ 原有直链 / 内核路径
        ├─ 分享链 http(s) 不再被当成直链
        └─ 日志：SOURCE_03_C pan.detect … provider=… evidence=… label_conflict=…
```

授权与恢复：

```
playerProvider 解析失败
        ├─ 错误是 QuarkAuthRequired → pendingPlaybackProvider.stash(query, provider)
        └─ 其它错误照旧抛出
播放页「去扫码授权」→ showQuarkTvLogin
        ├─ 成功 → pending.take(query)（只取同一条）→ ref.invalidate(playerProvider(query))
        └─ 取消 → pending.clear()（后台不会自己再发起）
```

---

## 2. provider 判定（权威依据：MarcoMovie `WoggSource`）

`C:\pt\p8\mm\flutter\lib\core\wogg_source.dart`：

- `_shareProvider` @`:711`：`drive.uc.cn`/`fast.uc.cn` → `uc`；`pan.quark.cn` → `quark`；
  `pan.baidu.com` → `baidu`；`alipan.com`/`aliyundrive.com` → `ali`
- `_labelProviders` @`:733`：`优汐`/`uc` → `uc`；`夸克` → `quark`；`百度`/`嘟嘟` → `baidu`；`阿里` → `ali`
- 纠正规则 @`:552-572`：分享 URL 的 provider 已知而线路名不一致时，**以 URL 为准**

MAZHA 落地（`lib/catvod/pan_provider.dart`）：

| 线路 | 强证据（scheme / 分享 host） | 名字辅助 | 结果 |
|---|---|---|---|
| 夸克 | `quark://`、`pan.quark.cn` | 夸克 / quark / 夸父 | `quark`（自有盘 `quark_tv`） |
| 嘟嘟 | `dudu://`、`dd://`、`baidu://`、`pan.baidu.com` | 百度 / baidu / 嘟嘟 | `baidu` |
| 优汐 | `yx://`、`uc://`、`drive.uc.cn`、`fast.uc.cn` | 优汐 / uc | `uc` |
| 阿里 | `aliyun://`、`alipan.com` | 阿里 | `aliyun` |
| 认不出 | — | 名字里同时出现两家 | `unknown`（**不降级成夸克**） |

优先级：`scheme` > `shareUrl` > `label`；强证据与名字冲突时记 `label_conflict=1` 并以强证据为准。

---

## 3. 修改文件清单

| 文件 | 改动 | 原因 |
|---|---|---|
| `lib/catvod/pan_provider.dart`（新增） | `PanProvider` / `PanEvidence` / `PanDetection` / `detectPanProvider` / `PanShareRef` | provider 识别的唯一入口 |
| `lib/catvod/pending_playback.dart`（新增） | `PendingPlaybackContext` / `PendingPlaybackStore` | 待恢复请求（只存标识，不存凭据） |
| `lib/catvod/catvod_models.dart` | 删除 `_lineAlias` 伪造表；新增 `EpisodeLineMode` / `episodeLineModeOf`；`EpisodeGroup` 增 `lineName` / `slot` / `mode` / `sampleUrl` / `pan` | 线路三轴分离，详情页与播放页同名 |
| `lib/catvod/catvod_repository.dart` | `player()` 先 `detectPanProvider`；百度/UC/阿里明确拒绝；导入 `pan_provider.dart` | 修「分享链被当直链」「错交夸克」 |
| `lib/providers/catvod_providers.dart` | 新增 `PendingPlaybackNotifier` / `pendingPlaybackProvider`；`playerProvider` 成功 `settle`、`QuarkAuthRequired` 时 `stash` | 授权前记住请求、成功后清掉 |
| `lib/ui/player/player_view.dart` | `_authorizeQuark` 成功 `take` 同一条请求并打日志、取消 `clear` | 授权闭环里接上待恢复请求（**仅此一处 UI 改动，+11 行**） |
| `test/pan_provider_test.dart`（新增） | 21 条用例 | 见 §4 |

未改：`pubspec.yaml`、`android/**`、`spider/**`、`lib/ui/pan/**`、`lib/theme/**`、`lib/widgets/**`、`lib/l10n/**`、`lib/ui/mine/**`、播放器其它文件。

---

## 4. 测试（21 条，全走真实模型 / 真实业务入口）

`flutter test test/pan_provider_test.dart` → **21 passed**

| # | 用例 | 断言要点 |
|---|---|---|
| 1 | `quark://` 识别 | provider=quark，evidence=scheme |
| 2 | `quarkown://` 识别 | provider=quark_tv |
| 3 | `dudu://` → 百度 | 不是代理、不是夸克 |
| 4 | `yx://` → UC | label=UC网盘 |
| 5 | `pan.baidu.com` 分享链 | evidence=shareUrl |
| 6 | `drive.uc.cn` 分享链 | provider=uc |
| 7 | 名字说夸克、URL 是百度 | provider=baidu 且 `labelConflict=true` |
| 8 | 只有名字（优汐） | evidence=label |
| 9 | 名字同时两家 | unknown（拒绝猜） |
| 10 | 无线索 | unknown / evidence=none |
| 11 | `PanShareRef.parse` | shareId=`1AbCdEf`、passcode=`xy12` |
| 12 | 真实 `Vod` 三线路 | flag 原样、label=`轉存原畫 1`、mode=transfer/share/proxy、pan=quark/baidu/uc |
| 13 | 不再出现伪造别名 | label 里没有「夸父」「嘟嘟无限」 |
| 14 | 百度分享链播放 | 抛 `SourcePlayException`，含「百度网盘」「只接入了夸克」 |
| 15 | UC 分享链播放 | 抛 `SourcePlayException`，含「UC网盘」 |
| 16 | stash → take | 只消费一次 |
| 17 | 换集 | 旧请求取不到，新请求可取 |
| 18 | 取消/过期 | 过期即清，不复活 |
| 19 | settle 只清同一条 | 不同 query 返回 false |
| 20 | `playerProvider` 抛 `QuarkAuthRequired` | pending 有记录，字段白名单无 token/cookie |
| 21 | `playerProvider` 成功 | pending 为空 |

第 14/15 条用的是**真实 `CatVodRepository`**（`RouteMode.off` 跳过内核会话），不是字符串函数。

### 全量与静态检查

- `flutter test`（全量）：**870 passed / 16 failed**
  - 16 条与 `092cebb` 基线同源：`app_smoke_test` 1、`l10n_coverage_test` 1、`player_tracks_test` 1、
    `source_health_e2e_test` 4、`source_health_persistence_test` 3、`source_health_test` 4、`vertical_dock_geometry_test` 2
  - 基线 849 passed → 870（+21，即本轮新增）
- `flutter analyze lib --no-pub`：**243 issues / 0 error**（与阶段 D 基线同数）

---

## 5. 每条线路的实现状态

| 线路 | 识别 | 分派 | 授权入口 | 真机 |
|---|---|---|---|---|
| 夸克（轉存原畫 / 分享原畫 / 代理普畫） | PASS | PASS（原 `_playQuark` 链路） | PASS（原生扫码抽屉 + 待恢复请求） | **PARTIAL**：2064 上已见「需要登录夸克网盘 + 去扫码授权」，2065 未再次起播取证（见 §7） |
| 嘟嘟（百度） | PASS（`dudu://` / `pan.baidu.com` / 名字） | PASS（明确拒绝，不借夸克） | NOT TESTED（百度没有扫码抽屉，需另建） | **BLOCKED**：可用标题里没有百度线路样本 |
| 优汐（UC） | PASS（`yx://` / `drive.uc.cn` / 名字） | PASS（明确拒绝） | NOT TESTED | **BLOCKED**：同上 |
| 阿里（阿里云盘） | PASS（host / 名字） | PASS（明确拒绝） | NOT TESTED | BLOCKED |

---

## 6. 构建与装机

| 项 | 值 |
|---|---|
| 命令 | `flutter build apk --release --target-platform android-arm64 --build-number=2065` |
| Gradle 耗时 | 258.4 s |
| 文件大小 | `18,828,432 B` |
| SHA256 | `B2E427D3BA7736A1C25135A033A246A38E9F0EA4B15308A96D74F2DCDD29FA85` |
| versionCode | 2065 |
| 设备 | SM-W9025 / Android 15（`RFCX61NMQQM`） |
| 安装时间 | `2026-11-20 15:23:11` |
| 安装结果 | `Success`，`am start` 正常进入首页 |

---

## 7. 真机证据

| 证据 | 文件 | 说明 |
|---|---|---|
| 2065 首页 | `docs/evidence/source_p7_phase_e/e_w1_home_2065.png` | 安装后冷启动正常 |
| **线路名已修正** | `docs/evidence/source_p7_phase_e/e_w1_line_labels_2065.png` | 「九月五日」详情：`轉存原畫 1` / `分享原畫 1` / `代理普畫 1` —— 不再有「夸父原 / 夸父智 / 嘟嘟无限」 |
| 站点切换器 | `docs/evidence/source_p7_phase_e/e_w1_switcher_2065.png` | 235 站列表；当前源为「叻观」 |

真机上**没有**取到的两点，原因写清楚：

1. **按 provider 分派**：本轮取证的玩偶标题只有夸克线路；从聚合搜索进入的详情页点选集不触发播放
   （活动源是「叻观」，与详情所属站点不一致）。切回玩偶需要在 235 站列表里翻页定位（搜索框只匹配显示名，
   `adb input text` 不能输入中文），本轮未完成 → 记 **PARTIAL**，不写成 PASS。
2. **真实播放**：仍无夸克账号，`QUARK play failed: 需要登录夸克网盘` 的结论延续阶段 E 之前的判定 → **BLOCKED**。

---

## 8. 未做 / 下一轮（E-W2）前置

- 百度 / UC 的**解析器**（列目录、取直链、Cookie/Token 管理）尚未实现，本轮只做到「识别 + 明确拒绝」。
- 百度 / UC 的扫码授权抽屉还没有（现在只有夸克、阿里两个抽屉）。
- `proxy://` 仍无分派（审计 R4 遗留）。
- 待恢复请求目前只服务「已接入的夸克授权」；等百度/UC 有了授权抽屉再扩到那两个 provider。

**本轮到此停止，不进入 E-W2。**
