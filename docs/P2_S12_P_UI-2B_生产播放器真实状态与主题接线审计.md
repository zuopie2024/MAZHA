# P2-S12-P · UI-2B 生产播放器真实状态与主题接线审计（只读）

> 基线：`b3918a5`（UI-2A 结构拆分）。本报告**只读**：不修改任何生产代码、播放内核与播放器外观。
> 设备：SM-W9025（W25 = Galaxy Z Fold6 中国版）· Android 15 / API 35 · arm64-v8a · 2160×1856 横屏。
> 证据口径：代码行号 + 真机截图/日志（`UI2A_*.png`、`logcat`）。凡未实测的一律标 NOT TESTED，不用推断冒充结论。

## 0. 结论摘要

| # | 审计项 | 判定 | 一句话 |
| --- | --- | --- | --- |
| 1 | PlayerFacade 是否真正控制生产 VideoPlayerController | **PASS** | 全仓唯一 controller 构造点在 facade，`VideoPlayer` 唯一使用点拿的是 facade 的实例 |
| 2 | PlayerSnapshot 是否完整映射真实状态 | **PASS（映射）/ PARTIAL（消费）** | 10 个字段全部来自 `VideoPlayerValue`；但 `playbackSpeed/volume/isBuffering/errorDescription` 在 UI 侧尚未被消费 |
| 3 | 当前集 / 线路 / RouteContext / 历史是否用真实数据 | **PARTIAL** | 线路与历史是真的；`currentEpisodeUrl: null` 是**参数没传**而不是拿不到；RouteContext 只进日志与历史，未进播放器 UI |
| 4 | 重复播放键的原因与调用链 | **FAIL（结构冗余）** | 底栏同一 Row 里两个 `IconButton.filledTonal` 绑同一个 `onTogglePlay`，继承自重构前，不是重构引入 |
| 5 | 缓冲 / 错误 / 结束组件能否接真实状态 | **PARTIAL** | 组件都在，但 `PlayerPhase` 全仓**零引用**，`PlayerEndedView` 零引用，错误页只接 provider 错误 |
| 6 | 是否继承 M3 ColorScheme / 能否响应动态取色与深浅色 | **FAIL（深浅色）/ PARTIAL（动态取色）** | 播放器 26 处硬编码白/黑；Scaffold 恒黑；只有 filledTonal 按钮底色随主题变 |
| 7 | UI-1 四态组件可迁移性 | **见 §8 矩阵** | 时间轴/控制按钮/面板框架可直接迁移；画布、四态壳、能力徽标需适配或不迁移 |
| 8 | PlayerProgressBar 缓冲计算与边界 | **FAIL（边界）** | `duration<=0` 时进度条恒满；`buffer<position` 时 secondary 轨道反向绘制；`_BufferedTrackShape` 只调 `super` |

**一句话**：UI-2A 把「状态从哪来」修对了（真实 controller → 单一 facade → 快照），但「状态到画面」这一段还停在旧行为——缓冲/错误/结束三种真实状态没有画面语言，当前集高亮拿不到入参，配色仍是播放器自带的一套白黑。

---

## 1. 审计对象与基线

```
HEAD      b3918a5  refactor(ui-2a): split player_view into facade + widgets
工作区    clean（本次只读，未产生代码 diff）
```

被审文件（UI-2A 产出的 14 个文件 + 依赖）：

| 文件 | 行数 | 角色 |
| --- | --- | --- |
| `lib/ui/player/player_view.dart` | 171 | 页面：provider 查询、路由上下文日志、历史写入、挂 `PlayerStage` |
| `lib/ui/player/widgets/player_stage.dart` | 434 | 播放舞台：持有 facade、控制层状态、手势、生命周期 |
| `lib/ui/player/controller/player_facade.dart` | 125 | 门面：唯一创建/监听/释放 controller |
| `lib/ui/player/controller/player_snapshot.dart` | 116 | 只读快照 + `fromValue` |
| `lib/ui/player/controller/player_state_mapper.dart` | 25 | 阶段映射（未接线） |
| `lib/ui/player/widgets/player_top_controls.dart` | 135 | 顶栏 |
| `lib/ui/player/widgets/player_bottom_controls.dart` | 129 | 底栏（含两个播放键） |
| `lib/ui/player/widgets/player_progress_bar.dart` | 95 | 进度条 + 缓冲轨道 |
| `lib/ui/player/widgets/player_video_surface.dart` | 38 | 画面区 + 亮度遮罩 |
| `lib/ui/player/widgets/player_gesture_layer.dart` | 45 | 手势翻译层 |
| `lib/ui/player/widgets/player_loading_view.dart` | 8 | 加载态 |
| `lib/ui/player/widgets/player_error_view.dart` | 41 | 错误页 |
| `lib/ui/player/widgets/player_ended_view.dart` | 58 | 结束卡（未接线） |
| `lib/ui/player/panels/player_episodes_sheet.dart` | 135 | 选集面板 |

主题与设置依赖：`lib/app.dart:37-91`、`lib/theme/dynamic_accent.dart:14-45`、`lib/theme/color_scheme.dart`、`lib/ui/context.dart:52`、`lib/ui/surface.dart:21-25`、`lib/ui/liquid_glass.dart:58-119`、`lib/providers/playback_providers.dart:5-107`、`lib/catvod/route_context.dart`、`lib/providers/history_providers.dart`。

---

## 2. 项 1｜PlayerFacade 是否真正控制生产 VideoPlayerController —— **PASS**

### 调用链（唯一）

```
PlayerView.build                     player_view.dart:135-145  构造 PlayerStage
  └─ PlayerStage.initState           player_stage.dart:72      _facade = VideoPlayerFacade(url, headers)
       └─ VideoPlayerFacade.initialize
            player_facade.dart:58    VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: headers)
            player_facade.dart:61    c.addListener(_onValue)        ← 全仓唯一 controller 监听点
       └─ PlayerStage.build
            player_stage.dart:374    PlayerVideoSurface(controller: _facade.controller, ...)
              └─ player_video_surface.dart:30    VideoPlayer(controller!)
```

### 证据（grep 全仓）

- `VideoPlayerController.networkUrl`：**只有** `player_facade.dart:58` 一处构造。
- `VideoPlayer(`：**只有** `player_video_surface.dart:30` 一处渲染。
- `snapshot.addListener`：只有 `player_stage.dart:74`；`valueListenable: _facade.snapshot`：只有 `player_stage.dart:422`。
- 命令通路：`play/pause/seekTo/setPlaybackSpeed/setVolume` 在 `player_facade.dart:93-105` 全部直接转发 `_controller`，无二次包装、无本地假状态。

### 真机证据

- `PLAYER init ok dur=1:33:35.744 size=1920x1080 aspect=1.7777777777777777`（facade → 快照 → 日志，`player_stage.dart:89`）。
- 暂停：底栏按钮 → 图标变 ▶、`1:24:09` 冻结；恢复：画面换帧（`UI2A_06_paused.png` / `UI2A_08_resumed.png`）。
- seek：`1:24:09 → 1:29:47` 后画面跳到新镜头（`UI2A_10_seek_preview.png`）。

**结论**：facade 不是影子层，它握着的就是正在渲染的那个 controller。

---

## 3. 项 2｜PlayerSnapshot 的映射完整性 —— **映射 PASS / 消费 PARTIAL**

### 映射（`player_snapshot.dart:101-115`，唯一构造入口）

| 字段 | 取值 | 行 | 判定 |
| --- | --- | --- | --- |
| isInitialized | `v.isInitialized` | 103 | PASS |
| isPlaying | `v.isPlaying` | 104 | PASS |
| isBuffering | `v.isBuffering` | 105 | PASS（数据真，UI 未用） |
| position | `v.position` | 106 | PASS |
| bufferedPosition | `v.buffered.isEmpty ? 0 : v.buffered.last.end` | 107 | PASS |
| duration | `v.duration` | 108 | PASS |
| playbackSpeed | `v.playbackSpeed` | 109 | PASS（UI 未用） |
| volume | `v.volume` | 110 | PASS（UI 未用） |
| errorDescription | `v.errorDescription ?? ''` | 111 | PASS（UI 未用） |
| aspectRatio | `v.aspectRatio > 0 ? … : 16/9` | 112 | PASS（+兜底） |

派生：`hasError`（40）、`progress`（52）、`bufferFraction`（61）、`isEnded`（69，容差 300ms）、`sizeLabel`（43）。

### 消费（UI 实际读了什么）

```
player_stage.dart:424  position: _seekPreview ?? snapshot.position
player_stage.dart:425  duration: snapshot.duration
player_stage.dart:426  buffer:   snapshot.bufferFraction
player_stage.dart:427  isPlaying: snapshot.isPlaying
```

**没有**任何 UI 读取 `isBuffering` / `errorDescription` / `playbackSpeed` / `volume`：

- 倍速显示用的是舞台本地 `_speed`（`player_stage.dart:194`、`:428`），长按 2× 加速期间 `_speed` 不变（`:199-219` 只改 controller），底栏倍速文字与真实速率会短暂不一致；外部改速也不会回显。
- 音量手势写 `_volume` 本地量并下发 controller（`:356-368`），`snapshot.volume` 未被读；退后台 `setVolume(0)` 后也没有画面提示。
- 错误：`errorDescription` 只在诊断日志里出现（`:139`）。

**结论**：快照这一层是可信的；缺的是「快照 → 画面」。

---

## 4. 项 3｜当前集 / 线路 / RouteContext / 播放历史 —— **PARTIAL**

### 4.1 线路（真实）

- 页面 `_flag`（`player_view.dart:99` 的 query 组成）来自播放请求结果，`PlayerStage.flag` 直传（`:140`）→ 顶栏显示 `线路：$flag`（`player_top_controls.dart:73`）。
- 切换线路会换 `ValueKey('$_flag|$_episodeId')`（`player_view.dart:136`）→ 新舞台、新 facade、新 controller，旧实例走 `dispose`（`player_stage.dart:299-315`）。**PASS**。

### 4.2 当前集：`currentEpisodeUrl` 为什么是 null

```
player_view.dart:135-145   PlayerStage( ... )
                           ↑ 只传了 url/headers/title/flag/autoPlay/initialPosition/vod/回调
                           ✗ 没有把 _episodeId 传进去
player_stage.dart:257-261  _EpisodeSheet(vod: vod, currentFlag: widget.flag,
                                        currentEpisodeUrl: null)   ← 字面量 null
player_episodes_sheet.dart:99  final selected = episode.url == widget.currentEpisodeUrl;
```

- 页面**有**真实 `_episodeId`（`:99` 组成 query、`:162` 写进 `WatchRecord.episodeUrl`），只是没往下传。
- 面板以 URL 相等判定选中（`:99`），null 时 `selected` 恒 false → 当前集永远不高亮（真机：选集面板无任何高亮）。
- 结论：**不是数据缺失，是参数断链**。UI-2B 最小修复只需把 `episodeId` 从页面传进舞台再传给面板。

### 4.3 RouteContext（真实但只在边上）

```
player_view.dart:73-74   RouteContext? get _context => widget.route?.copyWith(flag:_flag, episodeUrl:_episodeId)
player_view.dart:91-93   debugPrint('ROUTECTX stage=LINE_SWITCH ${ctx.tag}')
player_view.dart:117-125 debugPrint('ROUTECTX stage=PLAY ${ctx.tag} url.len=… parse=…')
player_view.dart:166-167 routeTrack / routeFingerprint 写入 WatchRecord
```

- 入参 `route` 由详情页构造（S9 成果），带着真实 `siteKey/track/fingerprint/flag/episodeUrl/resolver`。
- 但播放器 UI **没有**任何地方消费它：顶栏副标题只有 `线路：$flag`（`player_top_controls.dart:73`），没有站点/轨道/指纹。
- 真机：`ROUTECTX stage=PLAY site=玩偶 track=UNKNOWN fp= flag=own resolver=QUARK`（夸克直连时 track 为 UNKNOWN，符合「不猜」的既定口径）。

### 4.4 播放历史（真实）

```
player_view.dart:146-170  onPositionChanged → savePosition + watchHistory.upsert(WatchRecord(...))
player_stage.dart:118-129 每 ≥5000ms 触发一次；:306-307 dispose 时补一次
playback_providers.dart:91-96 positionOf() 尊重 rememberPosition
```

- 真机：二次进入播放页 `pos` 直接落在上次位置（`1:24:00` 起）；离开后详情页可再进入续播。
- 边界：`position - _lastSaved >= 5000`（`:125`）在**向后 seek** 时差值可能为负而长时间不保存；`_lastSaved` 也不随 seek 重置。

---

## 5. 项 4｜重复播放键 —— **FAIL（结构冗余，非行为错误）**

```
player_bottom_controls.dart:48-54   IconButton.filledTonal(onPressed: onTogglePlay, icon: pause/play)
player_bottom_controls.dart:89-95   IconButton.filledTonal(onPressed: onTogglePlay, icon: pause/play)   ← 同一个回调
                ↓
player_stage.dart:435              onTogglePlay: _togglePlay
player_stage.dart:221-229          _togglePlay → snapshot.isPlaying ? facade.pause() : facade.play()
```

- 两个按钮在**同一个 Row** 内（`:46` 起），中间隔时间文本与倍速菜单；真机 `UI2A_05_controls.png` 可见左大右小两枚同图标。
- 成因：重构前是 `player_view.dart:798` 与 `:854` 两处 `IconButton.filledTonal` 各写一遍 `_togglePlay`；UI-2A 按「不改界面」原则原样切出（文件头注释 `:5-6` 已声明）。
- 没有第二个播放语义（不是「播放/重播」分工）：图标、回调、状态源完全一致。

---

## 6. 项 5｜缓冲 / 错误 / 结束三种状态的可接入性 —— **PARTIAL**

| 状态 | 现状 | 组件 | 接线 |
| --- | --- | --- | --- |
| 初始化 | `_ready=false` 时画面区显示 `PlayerLoadingView`（`player_video_surface.dart:27-34`） | 有 | **已接**（唯一接入的状态） |
| 缓冲 | `snapshot.isBuffering` 只进日志（`player_stage.dart:138`） | 无专用组件 | **未接**；与初始化混用同一个无限转圈 |
| 错误 | `errorDescription` 只进日志；`PlayerErrorView` 仅用于 provider 报错/空地址（`player_view.dart:107-110`、`:127-134`） | 有（`player_error_view.dart`） | **未接** controller 运行时错误 |
| 结束 | `snapshot.isEnded`（`player_snapshot.dart:69`）无人读 | 有（`player_ended_view.dart`，文件头 `:5-8` 自述未接线） | **未接**，零引用 |

- `PlayerStateMapper.phaseOf`（`player_state_mapper.dart:12-26`）判定顺序合理（failed → initializing → ended → buffering → ready），但**全仓零引用**（grep：仅定义处 5 处 + 注释 1 处）。
- 结束态一旦接线需要「下一集」语义：`vod.episodeGroups` + 当前 `flag/episode` 可算出 `hasNext`，页面已有 `_switchTo`（`player_view.dart:171`），链路存在。
- 缓冲态接线成本最低：`isBuffering && _ready` 时叠一枚角标，不动现有加载层。

---

## 7. 项 6｜主题继承与硬编码颜色 —— **深浅色 FAIL / 动态取色 PARTIAL**

### 7.1 全局主题是怎么来的

```
app.dart:37-40   seed = 用户主色 ?? 系统强调色 ?? 默认蓝
app.dart:42-53   resolveColorScheme(light/dark, seed, style, pureBlack)
app.dart:55-78   MaterialApp(theme: light, darkTheme: dark, themeMode: appearance.themeMode)
dynamic_accent.dart:14  systemAccentProvider（Material You，tone 40）
context.dart:52         context.colorScheme => Theme.of(this).colorScheme
```

### 7.2 播放器实际用了主题的地方（仅 3 处）

```
player_bottom_controls.dart:111  LiquidGlassStyle.regular(Theme.of(context).colorScheme)
player_progress_bar.dart:30,56   scheme = Theme.of(context).colorScheme; activeColor: scheme.onPrimary
player_episodes_sheet.dart:23,37,58,102-103  SurfaceLevel.page/card + onSurfaceVariant + secondaryContainer
```

### 7.3 硬编码颜色（26 处，逐条）

| 文件 | 行 | 颜色 | 用途 |
| --- | --- | --- | --- |
| `player_view.dart` | 102 | `0xFF000000` | 页面背景（恒黑） |
| `player_top_controls.dart` | 43 | `0xCC000000 → 0x00000000` | 顶部渐变幕 |
| `player_top_controls.dart` | 57,70,94,118,126 | `0xFFFFFFFF` | 返回/标题/比例/锁定/选集 |
| `player_top_controls.dart` | 75 | `0xCCFFFFFF` | 线路副标题 |
| `player_bottom_controls.dart` | 52,60,93,101 | `0xFFFFFFFF` | 两枚播放键图标、时间文本、全屏图标 |
| `player_bottom_controls.dart` | 117 | `0x66000000` | 非玻璃底栏底色 |
| `player_progress_bar.dart` | 34-38,57 | `0xFFFFFFFF / 0x3DFFFFFF / 0x8AFFFFFF / 0x33FFFFFF` | 轨道/缓冲/滑块/光圈 |
| `player_stage.dart` | 404,411 | `0xCC000000 / 0xFFFFFFFF` | 拖动预览卡 |
| `player_error_view.dart` | 22,34 | `0xFFFFFFFF` | 错误文案与返回键 |
| `player_ended_view.dart` | 28,38,45 | `0xCC000000 / 0xFFFFFFFF / 0xCCFFFFFF` | 结束卡 |

### 7.4 判定

- **深浅色**：`Scaffold.backgroundColor` 恒黑（`player_view.dart:102`），所有前后景文字/图标恒白 → 切浅色主题播放器不变。**FAIL**。
- **动态取色**：能响应的是 M3 组件自身（`IconButton.filledTonal` 的容器/前景随 scheme，真机截图里按钮是系统强调色黄）；显式 `color: Color(0xFFFFFFFF)` 的 `GlyphIcon` 不跟随 → 画面上「底色变了、图标永远白」。**PARTIAL**。
- 播放器是沉浸场景，恒黑有其合理性；但现在的实现是「硬编码黑」，不是「设计决定的深色 token」，无法在浅色/高对比/纯黑之间做统一取舍。

---

## 8. 项 7｜UI-1 四态组件迁移判定

| UI-1 组件 | 位置 | 判定 | 说明 |
| --- | --- | --- | --- |
| `ProtoWindow`（断点/铰链/侧栏） | `proto_tokens.dart:83-178` | **可直接迁移** | 输入是 `Size` + `List<Rect>` folds，生产侧接 `MediaQuery.sizeOf` + `displayFeaturesOf` 即可 |
| `ProtoTimeline` | `proto_widgets.dart:10-200` | **可直接迁移（需数据适配）** | 三层轨道 + 拖动气泡 + chapters；生产传 `position/buffered/duration` 与 `onSeek` |
| `ProtoControlButton` | `proto_widgets.dart:254-330` | **可直接迁移** | 纯视觉按钮（primary/secondary/size/enabled），无业务依赖 |
| `ProtoPanelSurface` + `showProtoPanel` | `proto_sheets.dart:67-165` | **可直接迁移（需换宿主）** | 展开窗口右侧栏 / 紧凑窗口 SnapSheet；生产需替换 `showModalBottomSheet`（`player_stage.dart:253`） |
| `ProtoBufferingPill` | `proto_widgets.dart:421-464` | **需适配** | 需要真实 `isBuffering` + 「换线路/重试」回调（当前无） |
| `ProtoErrorCard` | `proto_widgets.dart:466-515` | **需适配** | 需接 `errorDescription` + 重试语义（当前错误页只有返回） |
| `ProtoEndedCard` | `proto_widgets.dart:517-548` | **需适配** | 需 `hasNext` 与 `onNext`（页面已有 `_switchTo`，但未暴露给舞台） |
| `ProtoSettingsPanel` | `proto_sheets.dart:167-392` | **需适配** | 现有真实能力只有 4 项（自动播放/播放记忆/手势/硬件解码，前两项生效、后两项未消费，见 `playback_providers.dart:13-16` 与 UI-0 §3） |
| `ProtoLinesPanel` | `proto_sheets.dart:394-509` | **需适配** | 线路真值来自 `vod.episodeGroups`；面板当前无「线路切换」入口（顶栏只有文字） |
| `ProtoEpisodesPanel` | `proto_sheets.dart:526-639` | **需适配** | 需接收当前集 URL（正是 §4.2 的断链） |
| `ProtoVideoCanvas` | `proto_widgets.dart:332-392` | **不迁移** | 占位画布；生产用真实 `VideoPlayer` |
| `ProtoInitializing` | `proto_widgets.dart:394-419` | **需适配** | 生产初始化已有 `CommonCircleLoading.page()`；融合需保留既有视觉 |
| `ProtoCapBadge` / `ProtoBoundaryPanel` | `proto_widgets.dart:202-252`、`proto_sheets.dart:641` | **不迁移** | 设计评审用的能力标记，不进生产 |

### 迁移的前置缺口（§10 已列修复项）

1. 播放器没有「阶段」概念进 UI（`PlayerPhase` 未接）→ 四态壳（初始化/缓冲/失败/结束）无法切换。
2. 面板宿主是 `showModalBottomSheet`（`player_stage.dart:253-262`），UI-1 的 SnapSheet/侧栏需要换宿主。
3. 当前集、下一集、线路切换没有作为**参数**进入舞台（只有 `flag` 与 `vod`）。
4. 播放器缺少 token 层（scrim/控件/能力色），UI-1 的 `PlayerTokens` 需要落到生产主题。

---

## 9. 项 8｜PlayerProgressBar 的缓冲计算与边界 —— **FAIL（边界）**

### 9.1 计算

```
player_snapshot.dart:61-67   bufferFraction = buffered.last.end / duration（duration<=0 → 0）
player_stage.dart:426        buffer: snapshot.bufferFraction
player_progress_bar.dart:49  secondaryTrackValue: widget.buffer.clamp(0.0, 1.0)
```

真实来源是 `VideoPlayerValue.buffered.last.end`（快照 `:107`），**不是假的进度推算**。

### 9.2 三个边界问题

1. **duration<=0 时进度条恒满**
   ```
   player_progress_bar.dart:25-29
   final total = widget.duration.inMilliseconds <= 0 ? 1 : widget.duration.inMilliseconds;
   final value = _drag ?? (widget.position.inMilliseconds / total).clamp(0.0, 1.0);
   ```
   `total=1` 时任意 `position ≥ 1ms` 都被 clamp 成 1.0 → 时长未知（直播/首帧未解析）时滑块顶在最右。正确做法是 `total<=0 → value=0`。

2. **buffer < position 时 secondary 反向绘制**
   Slider 的 `secondaryTrackValue` 语义是「thumb 到 secondaryOffset 的已缓冲未播段」。seek 到未缓冲位置时 `bufferFraction < progress`，`secondaryOffset` 落在 thumb 左侧，Material 默认 `RoundedRectSliderTrackShape` 会从 thumb 反向画一段 secondary 色，视觉上像「已缓冲」倒退。需要 `secondaryTrackValue = max(buffer, progress)` 或仅在 `buffer > progress` 时传。

3. **`_BufferedTrackShape` 是空壳**
   ```
   player_progress_bar.dart:64-94
   class _BufferedTrackShape extends RoundedRectSliderTrackShape {
     void paint(...) { super.paint(...); }   // 只调 super，无自定义绘制
   }
   ```
   名字暗示「自定义缓冲轨道」，实际完全依赖默认形状 + `secondaryActiveTrackColor`（`:36`）。这不影响功能，但会误导后续维护（UI-0 已记为死代码候选，UI-2A 按「不改行为」保留）。

### 9.3 其他边界

- `_drag` 在 `onChangeEnd` 后立刻置空（`:52-55`），seek 真正生效前滑块会闪回旧进度（慢源下可见）。
- `_formatDuration` 小时口径为 `H:MM:SS`（`:125-129`），与快照 `duration` 一致，无问题。

---

## 10. UI-2B 最小修改清单（按风险从低到高）

| # | 修改 | 文件:行 | 风险 | 影响面 |
| --- | --- | --- | --- | --- |
| 1 | 舞台增 `episodeId` 入参，`_EpisodeSheet` 传真实当前集 | `player_stage.dart:20-35`、`:257-261`；`player_view.dart:135` | 低 | 选集面板当前集高亮（正是 §4.2） |
| 2 | 进度条 `duration<=0 → value=0`；`secondary` 仅当 `buffer>progress` 时给 | `player_progress_bar.dart:25-29`、`:49` | 低 | 时长未知/回拖时的显示正确性 |
| 3 | 倍速显示改读 `snapshot.playbackSpeed`（保留本地 `_speed` 作为待确认值） | `player_stage.dart:428`、`:192-219` | 低 | 长按加速期间数值自洽 |
| 4 | `_lastSaved` 改「距上次保存的时间戳」节流 | `player_stage.dart:117-129` | 低 | 向后 seek 也能落盘 |
| 5 | `PlayerPhase` 接线：`buffering` 时叠角标（不替换现有加载层） | `player_state_mapper.dart`（已就绪）、`player_stage.dart:416-439` | 中 | 缓冲与初始化分离的第一步 |
| 6 | `errorDescription` 非空 → `PlayerErrorView`（带重试=重建舞台、换线路=打开线路面板） | `player_stage.dart` + `player_error_view.dart` | 中 | 运行时错误不再黑屏无解释 |
| 7 | `ended` → `PlayerEndedView`（`hasNext` 由 `vod.episodeGroups` + 当前 flag/episode 计算） | `player_stage.dart`、需页面传 `onNext` | 中 | 结束态行为变化，须明示授权 |
| 8 | 删除重复播放键（保留左大、右位让给「下一集」或删除） | `player_bottom_controls.dart:89-95` | 中 | **界面变更**，需人工确认取舍 |
| 9 | 颜色 token 化：新增播放器 scrim/控件 token，26 处硬编码替换；`Scaffold` 背景用 token | 全播放器 | 中高 | 外观一致性 + 深浅色策略 |
| 10 | 选集面板增加「当前集」文案与三态（已看/当前/未看） | `player_episodes_sheet.dart:99-127` | 中 | 需 `WatchRecord` 批量查询支持 |

> 说明：1-4 是纯修正（不改外观、不改行为语义）；5-7 需要「授权新增状态画面」；8-10 属于视觉/交互变更，应留给 UI-2B 的显式授权范围。

---

## 11. UI-2C 正式视觉替换的前置条件

1. **状态事件源完备**：facade 需对外暴露可订阅的阶段流（或至少让 `PlayerPhase` 成为唯一判定入口），并显式声明字幕/音轨/弹幕/解码档位的 `Unsupported`，避免 UI-1 的禁用态变成假开关。
2. **播放器 token 层**：把 UI-1 的 `PlayerTokens`（graphite/titanium/silver/scrim/capability）落成生产 token，确定「恒定深色 / 跟随主题 / 高对比」三选一的策略，替换 26 处硬编码。
3. **面板宿主统一**：用 UI-1 的 `showProtoPanel`（SnapSheet / 展开态侧栏）替换 `showModalBottomSheet`，需要先确认 SnapSheet 在横屏/展开态的手势与滚动冲突。
4. **业务数据贯通**：当前集、线路列表、下一集、历史进度都要作为参数进入舞台（现在只有 flag 与 vod），否则剧集面板/结束卡无法保持真实态。
5. **折叠屏接入**：`MediaQuery.displayFeaturesOf` → `ProtoWindow.of(size, folds)`，并在真机上验证铰链避让（UI-1 只在 `wm size` 模拟下验过，物理铰链未实测）。
6. **无障碍与回归基线**：播放器目前零 `Semantics`；视觉替换前需要 golden 截图基线 + 至少控制层/四态的语义标签，否则替换后无法自动化防回归。
7. **动效口径统一**：UI-1 的 200/240/280/340ms 曲线需与现有 `_scheduleHide`（3s 固定）对齐，避免「控制层 3 秒硬消失」与新动效打架。

---

## 12. 证据索引

| 证据 | 内容 |
| --- | --- |
| `UI2A_00_home.png` | 首页（系统强调色黄色生效） |
| `UI2A_02_player.png` | 起播后控制层（底栏两个播放键同图标） |
| `UI2A_05_controls.png` | 控制层全貌（顶栏/进度/倍速/两枚播放键/全屏） |
| `UI2A_06_paused.png` / `UI2A_07_paused_later.png` | 暂停生效 + 3s 后控制层自动隐藏 |
| `UI2A_08_resumed.png` / `UI2A_09_seeked.png` / `UI2A_10_seek_preview.png` | 恢复播放、seek 到 1:29:47、画面换镜头 |
| `UI2A_11_speed_menu.png` | 倍速菜单 0.5–3.0×（1.0× 打勾） |
| `UI2A_13_locked.png` | 锁定态（闭锁图标，其余控件收起） |
| `UI2A_14_after_background.png` | 退后台再回前台，同帧无黑屏 |
| `UI2A_15_back_detail.png` | 返回详情页、方向复位 |
| logcat | `PLAYER init ok dur=1:33:35.744 size=1920x1080…`；`PLAYER state[after-init] … host=dl-c-zb-u.drive.quark.cn qlen=379`；`ROUTECTX stage=PLAY site=玩偶 track=UNKNOWN …` |

---

## 13. 明确没做的事（只读边界）

1. 未修改任何生产代码、播放内核、播放器外观；本次唯一产出是本报告。
2. 未新增 `Semantics`、未改配色、未合并播放键、未接缓冲/错误/结束画面。
3. 未在物理折叠/展开状态（真实铰链 `displayFeatures`）下验证——设备 `wm size` 模拟下 `displayFeatures` 为空。
4. 倍速档位只验证了菜单渲染与 1.0× 选中态，**未逐档实测播放速率**（源侧吞吐 ~0.067×，无法稳定测量）。
5. 未验证浅色主题下的播放器表现（当前实现恒黑，切换后不可能有差异，故未截图）。
6. 未验证字幕/音轨（`video_player` 无接口，UI-1 已定为 Unsupported）。
