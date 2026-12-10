# P5-3-2 — 选集面板 Expressive 深度迁移

> 一句话：选集面板从「自绘 DraggableScrollableSheet + 自己算圆角」迁到 `PlayerPanelScaffold`，
> 并把「正在播放 / 正在加载 / 切换失败」三个真实状态接进视觉与读屏语义。

## A. 基线（开工实测）

| 项 | 值 |
|---|---|
| HEAD | `4cd55ba3a56edc5c318ad762f192e9bdf16ae795`（P5-3-1 推送后的 main） |
| origin/main | `4cd55ba3a56edc5c318ad762f192e9bdf16ae795` |
| ahead / behind | 0 / 0 |
| `git status --short` | 23 行（全部为 P9 未提交改动） |
| 未跟踪 | 13 条（P9 相关） |
| `git diff --stat` | 10 files, +408 / −59（P9） |

P9 27 文件清单（`C:\pt\p4\p9_manifest_before.txt`）复核：**25 条字节一致 / 2 条为同一载体文件
`lib/ui/player/stage_v2/ref_player_stage.dart` 的已登记 P5 改动**，无新增漂移。

## B. 选集面板原实现的问题（P5-3-0 审计落点）

文件：`lib/ui/player/panels/player_episodes_sheet.dart`（211 行，已删除）

| 问题 | 原实现 | 后果 |
|---|---|---|
| 双圆角 | `DraggableScrollableSheet` 里再包 `DecoratedBox(BorderRadius.vertical(top: 24))`，外层 `MazhaSheetSurface` 也有圆角 | 真机上两层圆弧叠在一起，顶部出现「双圈」 |
| 双重拖拽 | 面板自带 `DraggableScrollableSheet`（0.52/0.26/0.92），外层还有 `MazhaSheetRoute` 的手势 | 两种拖拽互相抢，抓手位置随滚动漂移 |
| 无 selected 语义 | 只用底色区分当前集，`Semantics` 上没有 `selected` | 读屏分不出「正在播放」与普通集 |
| 无加载/失败态 | 点下去就关面板，页面没有任何「正在加载第 N 集」的表示 | 慢线路时用户不知道点没点上；失败也不回写 |
| 关闭后才切集 | `Navigator.maybePop()` 先于 `onSelect` 调用 | 面板关闭瞬间状态已不可见，出错无从反馈 |
| 自绘圆角字面量 | `ExpressiveTokens.cornerSm` 与 `cornerXs` 直接写在 `MotionPressable` 上 | 没走 Geometry 的「按压更收紧」公式 |

## C. 修改文件

| 文件 | 变化 | 说明 |
|---|---|---|
| `lib/ui/player/panels/player_episodes_panel.dart` | **新增**（305 行） | 唯一选集面板：`showPlayerEpisodesPanel()` + 公开的 `PlayerEpisodesPanelBody` + `lineLabelOf()` |
| `lib/ui/player/panels/player_episodes_sheet.dart` | **删除** | 旧的自绘面板整体下线，不留第二套 |
| `lib/ui/player/player_view.dart` | +73 / −7 | 三态字段与回写；`_openEpisodeSheet` 改用新面板；`_onPlaybackError` 首行回写失败原因 |
| `lib/ui/player/widgets/player_stage.dart` | +32 / −5 | 透传 `confirmedEpisodeId / pendingEpisodeId / failedEpisodeId / episodeSwitchError`；`_openLibrary` 改用新面板 |
| `test/p5_3_2_episodes_panel_test.dart` | **新增**（625 行，18 用例） | 见 G |
| `test/p5_3_panel_test.dart` | +4 / −1 | 容器调用方白名单加入 `player_episodes_panel.dart`（播放器内部第二个入口，非页面级） |

## D. 实现要点

### D1. 面板只负责画，三态由播放链路注入

```dart
showPlayerEpisodesPanel({
  required BuildContext context,
  required List<EpisodeGroup> groups,
  required String currentFlag,
  required String currentEpisodeId,   // 已确认在播
  String? pendingEpisodeId,           // 正在加载的目标集
  String? failedEpisodeId,            // 上一次切失败的那一集
  String? switchError,                // 失败原因（已脱敏后传入）
  Map<String, EpisodeWatchInfo> watches = const {},
  void Function(String flag, Episode episode)? onSelect,
  String? initialFlag,
})
```

播放层（`player_view.dart`）：

- `_switchTo()` 里 `setState` 追加 `_pendingEpisodeUrl = episode.url;`，同时清空失败态；
- `_bindPlaybackGuard()`（facade 就绪回调）首行调用 `_confirmEpisodePlaying()` → `_confirmedEpisodeUrl = _episodeUrl`；
- `_onPlaybackError()` 首行 `_markEpisodeSwitchFailed(message)` → 记 `_failedEpisodeUrl` 与 `_switchError`；
- 两处「确认/失败」写入**只改字段不发 setState**（`onFacadeReady` 可能发生在构建期），面板每次打开读取最新快照。

因此：**加载中 ≠ 正在播放 ≠ 失败**，三者互斥且都由真实回调决定；面板不猜、UI 不伪造。
快速连点时 `_pendingEpisodeUrl` 会被后一次覆盖，旧的失败态在发起新请求时立即清除，
不会出现「两个正在播放」。

### D2. 双圆角消除

面板正文只往 `showPlayerPanel(...)` 里塞一个 `Child`，外层表面由 `MazhaSheetSurface` 独占：
- 正文不再出现任何 `DecoratedBox` 外壳、`BorderRadius.vertical(top: …)`、`ClipRRect`；
- 抓手由 `MazhaSheetDragHandle` 提供，只有它能拖动（面板内容区滚动不会再被误判成拖面板）；
- 源码守卫已把这三条写成断言（见 G 的「P9 回归守卫」组）。

### D3. 交互与几何

- 集数瓦片：`MotionPressable(restRadius: ExpressiveTokens.cornerSm, pressedRadius: ExpressivePressGeometry.pressedFrom(cornerSm, level: light))`，
  动画 `AnimatedContainer(duration: ExpressiveTokens.durationFast, curve: AppMotionCurves.press)`；
- 线路 chip 复用 P4-3 `ExpressiveChip(role: choice)` → 触觉语义 `toggle`；集数瓦片 → `press`；
- 当前集与加载中的瓦片**不可点**（`Semantics(enabled: false)`，也不发触觉）；
- 点击普通集：先 `onSelect(flag, episode)`（真实切集），再关闭面板——顺序与旧实现相反，失败才看得见。

## E. 语义（读屏能听出来的东西）

| 状态 | 视觉 | Semantics label | flags |
|---|---|---|---|
| 正在播放 | primary 实底 + ▶ | `第 3 集，正在播放` | `button, selected, enabled=false` |
| 正在加载 | 描边加粗 + 小型指示器 | `第 4 集，正在加载` | `button, enabled=false` |
| 切换失败 | errorContainer 淡底 + error 文字 | `第 5 集，切换失败` | `button, enabled=true` |
| 普通 | surfaceContainerHigh 弱底 | `第 1 集` | `button, enabled=true` |
| 观看进度 | 瓦片下方 12×2 进度条 | 追加 `，已看到 40%` / `，已看完` | 同上 |

失败原因以 `PlayerPanelNote(danger: true)` 显示在面板顶部（「这一集没切过去：<原因>」），
原因来自 `sanitizeErrorText()` 处理过的错误文本，不含 Token / URL 查询串。

## F. 线路（季）切换

面板自带线路 chips（`groups.length > 1` 时才出现）。切线路只改变「看哪条线路」，
网格立即换成**新线路自己的集数**，不沿用旧索引；此时 `currentEpisodeId` 仍指向旧线路的集，
于是新线路里没有任何一集被标成「正在播放」——不猜、不伪造。

## G. 测试（`test/p5_3_2_episodes_panel_test.dart`，18 passed）

| 组 | 用例 |
|---|---|
| 初始状态 | 只渲染当前线路集数 + 当前集标正在播放；selected 只落在当前集且 label 带「正在播放」；观看进度（40% / 已看完）进语义 |
| 三态 | 加载中：指示器存在 + 不可点 + 播报「正在加载」；失败：播报「切换失败」且不被判 selected + 原因上屏 + 播放图标仍只有一枚；当前集点击无效 |
| 点击链路 | 点普通集 → `onSelect('L1','L1-4')` 一次 → 面板关闭；快速连点三集 → 三次回调按序到达、无异常 |
| 线路与长列表 | 切第二条线路 → 集数跟着换、旧集数消失、无凭空高亮、回调带新 flag；60 集滚到最后一集并点中 |
| 空数据与关闭 | 空 groups 不打开面板；**从抓手**拖动过半即关闭 |
| 触觉 | 点线路 chip 发 `toggle`（一次）；点集数发 `press`；在播/加载中瓦片不发触觉 |
| 深浅色与 Reduce | 深色下当前集文字用 `onPrimary`；`disableAnimations` 下打开/关闭正常、无异常 |
| 源码守卫 | 旧面板文件已删除、panels 目录无 `DraggableScrollableSheet` / `expressive_sheets` / `BorderRadius.vertical(top`、`showPlayerEpisodesSheet` 零调用、`PlayerEpisodesPanelBody` 只有一个定义；舞台与页面都调用新面板且透传四态 |

既有测试连带：`test/p5_3_panel_test.dart` 的容器调用方白名单加入 `player_episodes_panel.dart`
（理由：它是播放器自己的第二个面板入口，与舞台同级，不是页面级调用方）。

受影响面（7 个文件合跑）**119 passed**；新增文件单跑 **18 passed**。

## H. 静态分析

| 命令 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | **364 issues / 0 error**（与 P5-3-1 基线一致） |
| `flutter analyze lib test --no-pub` | **513 issues / 0 error**（新增测试文件自身 0 条） |

## I. APK 与 Fold6 真机

| 项 | 值 |
|---|---|
| APK | `build/app/outputs/flutter-apk/app-release.apk` |
| versionCode | **2440** |
| 文件大小 | **40,458,768 B** |
| SHA-256 | `3097BC06499FFD04C0B0B34836C8A7FECC3C7C43EFAD7F31942E6C9F81A7D900` |
| 设备 | SM-W9025 / Galaxy Z Fold6 / Android 15 / 内屏 1856×2160（未折叠） |

### 真机发现的问题（本轮修掉的真实缺陷）

APK 2439 装机实测：切到第 3 集后**重新打开面板，第 3 集仍显示为「正在加载」（转圈 + 描边），
第 1 集仍是 selected**。原因：换集时播放器 facade 复用、`onFacadeReady` 不再触发，
「确认在播」只挂在这一个回调上 → `_pendingEpisodeUrl` 永远清不掉。

修法（本轮）：在 `onPositionChanged` 里补一个确认点——
`if (position > 0) _confirmEpisodePlaying();`
播放位置真的往前走了才算在播，这比「facade 建起来」更贴近事实。APK 2440 复测：切到第 3 集
→ 重开面板 → 第 3 集为 selected（见 `p5_3_2_reopen_selected_2440.png`）。

这条也解释了任务书里「切换成功后更新播放标记 / 失败后恢复真实播放状态」为什么不能只靠 UI 记账。

### 证据清单（`docs/evidence/p5/`）

| 文件 | 证明了什么 |
|---|---|
| `p5_3_2_more_panel_2439.png` | 播放器「更多」面板仍是 P5-3-1 的容器（选集入口在「播放」小节里） |
| `p5_3_2_episodes_panel_2439.png` | 选集面板整体：单手抓手、单一圆角、55 集长列表、当前集 primary + ▶、「专线 · 共 55 集」 |
| `p5_3_2_after_switch_2439.png` | 真实切集：点第 3 集后新集开始播放（时长从 −1:36:43 变 −37:10） |
| `p5_3_2_reopen_selected_2439.png` | **修复前**的缺陷证据（第 3 集仍「正在加载」，第 1 集仍 selected） |
| `p5_3_2_reopen_selected_2440.png` | 修复后：第 3 集为 selected，第 1 集只留观看进度条 |
| `p5_3_2_drag_closed_2440.png` | 从抓手拖过半关闭面板，**播放不中断**（同一集的字幕继续走） |

## J. NOT TESTED / PARTIAL

| 项 | 结论 | 原因 |
|---|---|---|
| TalkBack 选中状态播报 | **NOT TESTED** | 本机 uiautomator 读不到 Flutter 语义树（dump 仅 3.6 KB，只有 surface），也没有语音录制通道；`selected` / `正在播放` / `正在加载` 三个语义由 widget 测试断言（`SemanticsFlag.isSelected` + `bySemanticsLabel`） |
| 切集失败路径（真机） | **NOT TESTED** | 需要线路在切集瞬间失败；当前站源三条线路都可用，造失败要改源或断网，会污染用户数据。失败态由 widget 测试覆盖（`failedEpisodeId` + `switchError` + 不被判 selected） |
| 长列表在真机上滑到底 | **PARTIAL** | 55 集面板可见且可滚动（截图里 55 条在滚动区域内），未逐屏滑到最后一集截图 |
| 浅色主题下的面板 | **PARTIAL** | 播放器面板固定深色（`PlayerPanelPalette` 不随系统主题），系统浅色下同一面板仍是深色——这是设计决定，已在 P5-3-1 记录；widget 测试覆盖了 `dark: true/false` 两种 ThemeData |
| 字体放大 | **NOT TESTED** | 未做系统字号 200% 真机回归 |

## K. 结论

| 任务书条目 | 结论 |
|---|---|
| 消除双圆角 | **PASS**（正文不再画外壳，源码守卫 + 真机截图双证） |
| selected 语义 | **PASS**（widget 测试断言 `isSelected` 与 label；真机颜色/图标同步） |
| 「正在播放」状态 | **PASS**（当前集与加载中互斥；修复后真机一致） |
| 真实播放链路 | **PASS**（真机切集成功、播放不中断；快速连点由测试覆盖） |
| 切集失败保留真实错误 | **PARTIAL**（代码路径与测试齐备，真机未造出失败） |
| 动画与无障碍 | **PARTIAL**（Reduce Motion / 深浅色测试覆盖；TalkBack 真机未验） |
| 测试与静态分析 | **PASS**（18 + 119 + 全量 2417 passed / 9 skipped；analyze 364 & 513 均 0 error） |
| 真机证据 | **PASS**（6 张，含修复前后对比） |

## L. 下一阶段建议

- P5-3-3 起继续按 P5-3-0 审计顺序推进（音轨 / 字幕 / 清晰度 / HDR），仍沿用本阶段的
  「播放器面板家族」约定：**面板正文不画外壳、容器只从 `showPlayerPanel` 进、三态由播放链路注入**。
- P5-6 待办（承接 P5-2）：锁定态真机验证。
