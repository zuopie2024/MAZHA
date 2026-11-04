# UI-2C-1 生产播放器真实数据与接口接线报告

- 阶段：UI-2C-1（只接线，不做视觉替换）
- 基线：`898a57e`；前序功能基线：`8a20bae`；UI-1 视觉依据：`bf4f5a7`
- 设备：SM-W9025（Galaxy Z Fold6 中国版 / W25），Android 15（SDK 35），arm64-v8a，1856×2160 @420
- 构建变体：`flutter build apk --release --split-per-abi --target-platform android-arm64`
- 提交：**`4f55645`** `feat(ui-2c-1): wire real player data …`（10 文件 +297 −73，另新增 1 文件 3,358 B）；工作区 clean。
- 结论：五项接线全部落地；真机 7 项验收 4 PASS / 3 PARTIAL（原因逐条写明）；过程中发现并修复一个真实缺陷（跨线路保存归属错位）。

---

## 0. 判定表

| 任务 | 结果 | 关键证据 |
| --- | --- | --- |
| 1 影视名与集名分离 | PASS | `PLAYER page create site=Dm84 flag=线路2 vod.len=10 ep.len=2 id.len=16`；顶栏显示「仙逆剧场版 弑仙之战 · 高清」 |
| 2 RouteContext 贯穿到 PlayerStage | PARTIAL | `PLAYER stage create site=Dm84 track=UNKNOWN fp=- flag=线路2 …`；site/flag 真实贯通，track/fingerprint 为空是因为**该站没有已验证路由**，不补假值 |
| 3 历史只读接入（当前集已看） | PASS | `PLAYER watch hit site=Dm84 flag=线路2 -> hitFlag=线路2 sameUrl=true pos=0 dur=0` → `state=unwatched`；线路1 读到自己的 `pos=194278 dur=5594826` |
| 4 画面比例统一状态入口 | PASS | `PLAYER aspect want=ratio4x3 got=ratio4x3`；16:9 / 4:3 都在画面上真实产生信箱边框 |
| 5 数据模型边界 | PASS | UI 只依赖 `PlayerSnapshot`/`PlayerAspectMode`/`EpisodeWatchInfo` 三个轻量类型，未引入 FongMi 类 |

---

## 1. 基线与边界

- 起点提交 `898a57e`（UI-2C-0 审计文档），工作区 clean。
- 本阶段只改：播放器数据接线、历史只读查询、比例状态外置、四处调用点参数。
- 未改：`player_theme.dart`、UI-1 原型目录、Media3/视频源、`QuarkTvAuth`、`CatVodEngine`/`KernelFacade`/站点路由、站点配置与解析。

---

## 2. 改动清单（10 个文件，+297 −73，另新增 1 文件 3,358 B）

| 文件 | 行数变化 | 职责 |
| --- | --- | --- |
| `lib/ui/player/player_watch_status.dart` | 新增 3,358 B | `EpisodeWatchState`/`EpisodeWatchInfo`/`queryEpisodeWatch()`：只读历史，失败收敛为 `unknown` |
| `lib/providers/history_providers.dart` | +42 | `ensureLoaded()` 幂等加载；`findEpisode()` 按历史原口径 key 精确匹配（不新增存储） |
| `lib/ui/player/controller/player_facade.dart` | +30 | `PlayerAspectMode` + `aspectMode` + `setAspectMode()`（只改状态，不重建 Controller） |
| `lib/ui/player/widgets/player_video_surface.dart` | +58 −? | 四种比例模式真实渲染：auto/16:9/4:3/fill(cover 裁切) |
| `lib/ui/player/widgets/player_stage.dart` | +158 −? | 改 `ConsumerState`；接收 `route`；`_queryWatch()` + token；比例走 facade；结构化标题 |
| `lib/ui/player/player_view.dart` | +61 −? | 参数改 `vodName`/`episodeName`/`episodeUrl`；**身份快照**修复跨线路写入 |
| `lib/ui/detail/detail_view.dart` | +5 −? | 传真实 `vod.vodName` 与 `Episode.name` |
| `lib/ui/detail/pan_play.dart` | +7 −? | 云盘入口补真实集名 |
| `lib/ui/history/history_view.dart` | +5 −? | 历史入口按结构化字段回放 |
| `lib/ui/pan/quark_drive_view.dart` | +4 −? | 网盘文件入口：文件名即影视名与集名 |

---

## 3. 五项接线逐条说明

### 3.1 影视名 / 集名分离

- 之前：`detail_view.dart:357` 把 `'${vod.vodName} · ${episode.name}'` 拼成一个 `title` 传给播放器，切集时 `_title = episode.name` 会把片名丢掉。
- 现在：`PlayerView({vodName, episodeName, episodeId, episodeUrl})` 四个字段分开传；`PlayerStage` 内 `_layoutTitle = vodName.isEmpty ? episodeName : '${vodName} · ${episodeName}'` 只用于显示。
- 真实来源：`vodName` ← `Vod.vodName`；`episodeName` ← `Episode.name`（`_decodeMaybeBase64` 后）；`episodeId`/`episodeUrl` ← `Episode.url`。
- 没有任何字符串拆分/前缀猜测。

### 3.2 RouteContext 贯穿

- `PlayerView` 增 `route` 透传到 `PlayerStage`；stage 首帧日志打印 `site/track/fp/flag`。
- 切线路：`player_view._switchTo` 更新 flag 后重建 stage，`route.copyWith(flag:, episodeUrl:)`，**不重新推断轨道**。
- QUARK 仍是 resolver：`openOwnQuarkFile` 把站点身份放 `siteKey`，`resolver='QUARK'`，不伪装成轨道。
- 真机结果：`site=Dm84 track=UNKNOWN fp=-` —— 该站点在 `VerifiedSites` 表里没有条目，路由层本来就给 UNKNOWN/空指纹；此处按真实数据呈现，不填假值。

### 3.3 历史只读接入

- 新增 `queryEpisodeWatch(history, siteKey, vodId, flag, episodeUrl)`：
  - `episodeUrl` 为空 → `unknown`；
  - `await history.ensureLoaded()` → `findEpisode()`；
  - 未命中 → `unwatched`；
  - 命中：`position<=0` → `unwatched`；`pos>=dur-10s` 或 `pos/dur>=0.95` → `watched`；否则 `inProgress`；
  - 任何异常 → `unknown`（并打 `PLAYER watch query failed`）。
- 写入逻辑一字未改（仍是 `upsert`），查询不写库。
- 生命周期：`_queryWatch()` 带 `_watchToken`，`dispose()` 首行 `_watchToken++`；返回时 `!mounted || token != _watchToken` 即丢弃并打 `PLAYER watch dropped`。

### 3.4 画面比例统一入口

- `PlayerAspectMode { auto, ratio16x9, ratio4x3, fill }` 由 facade 持有（`ValueNotifier`），`PlayerFacade.setAspectMode()` 是唯一入口。
- 顶栏菜单改为 `ValueListenableBuilder<PlayerAspectMode>`，显示的是真实当前模式（不再用本地 `_aspectIndex`）。
- 渲染：`PlayerVideoSurface` 按模式选择 `AspectRatio` 或 `BoxFit.cover` 裁切；`fill` 需要 `videoSize`，取不到时回落 auto（不假装支持）。
- 默认仍是 auto（`PlayerSnapshot.aspectRatio`），未改默认观感。

### 3.5 数据模型边界

- UI 新增类型仅 `PlayerAspectMode`、`EpisodeWatchInfo`/`EpisodeWatchState`、以及既有的 `PlayerSnapshot`。
- 无 FongMi `Activity/Fragment/Spider/DB` 依赖；`Vod`/`Episode` 仍是 `lib/catvod/catvod_models.dart` 里的 UI 侧模型。

---

## 4. 真机验收（7 项）

| # | 项目 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 巴士动漫入口传入正确 vod/episode/id | PASS | `PLAYER page create site=Dm84 flag=线路2 vod.len=10 ep.len=2 id.len=16`；顶栏「仙逆剧场版 弑仙之战 · 高清」 |
| 2 | 切集后结构化集名同步 | PASS | 切线路：`ROUTECTX stage=LINE_SWITCH … flag=线路1` → `PLAYER stage create … flag=线路1 ep.len=2`；本剧每线仅 1 集（高清），故集名文本不变，字段已换 |
| 3 | RouteContext 生命周期内一致 | PARTIAL | `site=Dm84` 全程不变；`flag` 随线路真实变化；`track/fp` 因该站无已验证路由而为 UNKNOWN/空（不造假） |
| 4 | 当前集历史状态可读，区分无记录/失败 | PASS | 线路2 `hit … hitFlag=线路2 sameUrl=true pos=0` → `unwatched`；线路1 `hit … pos=194278 dur=5594826` → `inProgress`；失败分支代码收敛 `unknown` |
| 5 | 比例切换真实作用于画面 | PASS | `PLAYER aspect want=ratio4x3 got=ratio4x3`；16:9 与 4:3 截图可见不同信箱边框 |
| 6 | 退出后异步查询不回写 | PARTIAL | 代码有 token + dispose 取消；退出后 12s 内 logcat 无任何 `PLAYER` 输出（无残留保存/回写），但「查询在途时退出」的时间窗未被人为命中，`PLAYER watch dropped` 未在真机复现 |
| 7 | 播放/暂停/seek/倍速/音量/续播无回归 | PARTIAL | 暂停 `playing -> paused`、seek `207266 → 341129`、倍速 `want=1.5 got=1.5 ok=true`、退出回竖屏均 PASS；**音量手势本轮未逐一复测**、跨进程续播本轮未复测 |

---

## 5. 过程中发现并修复的真实缺陷

**跨线路保存归属错位**：`player_view.build` 里的 `onPositionChanged` 闭包读取的是可变字段 `_flag/_episodeId`。切线路时旧 `PlayerStage` 被 dispose，其最后一次保存发生在 `_flag` 已变成新线路之后 → 旧线路的进度被写进新线路的记录。

- 现象：线路1/线路2 的记录位置几乎相同（162403 / 161500）。
- 修复：`build` 里先把身份取成不可变局部变量（`saveFlag/saveEpisodeId/saveEpisodeName/saveVodId/saveVodName/savePositionKey`），闭包只用这些局部值；`PlayerStage` 的 key/参数也改用同一份快照。
- 复验：线路1 命中 `hitFlag=线路1 sameUrl=true pos=194278 dur=5594826`，线路2 命中 `hitFlag=线路2 pos=0 dur=0`，两者不再互相污染。

---

## 6. 构建与安装

- 提交：`4f55645`；完整 Diff：`docs/P2_S12_P_UI-2C-1_代码Diff.patch`（32,321 B，`git diff -w` 生成）

- 产物：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
- 大小：**16,923,599 B**
- SHA-256：**`730DBA8346559970B88B0CC9469540B639F40F60E5C37AD70185E3170EF6118D`**
- 安装：`adb install -r` → Success；启动 `config loaded, sites=48`。
- `flutter analyze lib`：**0 error**（162 条 info/warning，与基线同量级）。

---

## 7. 未覆盖 / 未解决

1. `PLAYER watch dropped` 未在真机命中（查询过快）。
2. 音量手势、跨进程续播本轮未复测。
3. 巴士动漫的线路会间歇返回 `vx:` 协议（内核未支持）→ 表现为播放失败卡片，与本阶段接线无关。
4. 部分站点（播放列表/部分「不卡」源）内容侧本身不可播，不作为回归依据。
5. `track/fingerprint` 为空是路由层真实状态，需要后续把站点纳入已验证路由表才会出现具体值。

---

## 8. 回滚

```
git revert <本阶段提交>
```
或 `git reset --hard 898a57e`（会丢弃本阶段全部接线）。

---

## 9. 本阶段明确没做的事

- 没有做任何视觉替换：`player_top_controls.dart` / `player_bottom_controls.dart` / `player_progress_bar.dart` 的布局与样式未动。
- 没有改 UI-1 原型目录（`lib/dev/player_proto/`）。
- 没有新增线路面板/设置面板。
- 没有改播放引擎、数据源、Quark 认证、站点路由与解析。
- 没有新增第二套历史存储，也没有改历史写入逻辑。
