# P2 / S12-P / UI-2C-0：生产播放器正式视觉迁移前置审计

- 基线提交：`9fddfdb`（`docs(ui-2b-2): pin final commit hash in report`），功能提交 `8a20bae`，工作区 clean
- 视觉唯一依据：**UI-1 定稿 `bf4f5a7`**（`lib/dev/player_proto/`，该目录自 `bf4f5a7` 后无任何改动 —— `git log -- lib/dev/player_proto` 仅 `5898ada`、`bf4f5a7` 两条）
- 本阶段性质：**严格只读**。未修改任何生产代码、未改播放内核/解析/网络/Quark/Kernel/站点配置
- 设备参考：SM-W9025（W25 / Fold6 中国版），Android 15 / API 35，arm64-v8a

---

## 0. 结论摘要

1. **PlayerFacade / PlayerSnapshot 可以直接喂 UI-1**：UI-1 时间轴、状态层、倍速、缓冲、seek 所需字段全部已有（`position/bufferedPosition/duration/isPlaying/isBuffering/isEnded/hasError/playbackSpeed`）。**唯一缺口不是播放层，而是页面数据层**。
2. **真正的缺口在「窗口」和「数据」两条线**：
   - 生产播放器 `initState` 里**强制横屏**（`player_stage.dart:218-221`），A 折叠竖屏、C 展开竖屏、D 竖屏展开都不可能出现 —— 这是 UI-2C 的**第一决策点**，必须人工裁定方向策略。
   - 生产**没有** `displayFeatures`/铰链读取（全仓 player 目录零命中），UI-1 的四态判定 `ProtoWindow.of(size, folds:)` 需要新接入。
   - 顶部要求「第 05 集 · RY 线路 · 玩偶 · LEGACY」四段，而生产把剧集名拼进 `title` 字符串（`detail_view.dart:357`）、`RouteContext` 只到页面没到 `PlayerStage`（`player_view.dart:68/76`，stage 无该参数）。
3. **面板可以直接把 UI-1 的壳拿过来**：`showProtoPanel(window:)` 已经是「紧凑底部 / 展开右侧」的通用壳；生产只有 `showModalBottomSheet` 的选集面板（`player_stage.dart:309`）。线路面板与设置面板在播放器内**不存在**，需要新建接线（数据已有：`EpisodeGroup.label`、`PlaybackSettings`）。
4. **主题方向需要一次明确取舍**：UI-1 是固定 graphite 中性色板，生产（UI-2B-2）已改成主题派生。建议「画面层/遮罩保持 UI-1 中性，面板层与强调色走生产 PlayerTokens」——否则浅色主题下会出现深色面板与 M3 浅色外壳冲突。
5. **U3（历史标题重复拼接）不阻塞 UI-2C，但会污染顶部标题**；**U5（`vx:` 线路）不阻塞迁移**，反而证明错误态必须能显示真实原因并给「换线路」出口。两者都不在本阶段修复。
6. 原型 6 文件 / **2,845 行**；生产播放器 16 文件 / **1,856 行**。迁移不是换肤：UI-1 新增了顶栏四段、中央控件、竖屏信息区、D 侧栏、四态与两套底栏，这些在生产里**没有对应实现**。

---

## 1. 审计对象与规模

### 1.1 UI-1 定稿（`bf4f5a7`，只读对照）

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `lib/dev/player_proto/proto_tokens.dart` | 201 | 固定色板、尺寸/动效常量、`ProtoWindowState`/`ProtoWindow`、`ProtoStatus`、`ProtoCapability` |
| `lib/dev/player_proto/proto_model.dart` | 351 | 演示数据 `ProtoVod`/`ProtoLine`/`ProtoEpisode`、演示状态机 `ProtoPlayback`、`ProtoSettingItem` |
| `lib/dev/player_proto/proto_widgets.dart` | 604 | `ProtoTimeline`、`ProtoControlButton`、`ProtoPanelSurface`、`ProtoVideoCanvas`、`ProtoInitializing`、`ProtoBufferingPill`、`ProtoErrorCard`、`ProtoEndedCard` |
| `lib/dev/player_proto/proto_sheets.dart` | 684 | `showProtoPanel`、`ProtoSettingsPanel`、`ProtoLinesPanel`、`ProtoEpisodesPanel`、`ProtoBoundaryPanel` |
| `lib/dev/player_proto/proto_player_page.dart` | 966 | 四态布局、顶栏/中央/底栏/信息区/侧栏/状态层/手势、`_ReviewPanel` |
| `lib/dev/player_proto/proto_entry.dart` | 39 | Debug 入口三重闸门（define + 非 product + `kDebugMode`） |

### 1.2 生产播放器（`lib/ui/player/`，UI-2B-2 后）

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `player_view.dart` | 212 | 页面：provider 取数、`ROUTECTX` 日志、`WatchRecord` 落库、错误页方向恢复 |
| `controller/player_facade.dart` | 118 | `PlayerFacade` 抽象 + `VideoPlayerFacade`（唯一 controller 持有者） |
| `controller/player_snapshot.dart` | 117 | `PlayerSnapshot`（不可变播放快照） |
| `controller/player_state_mapper.dart` | 27 | `PlayerPhase` 六态映射 |
| `player_theme.dart` | 103 | `PlayerTokens`（主题派生，UI-2B-2 重写） |
| `widgets/player_stage.dart` | 504 | 舞台：facade 生命周期、手势、控制层显隐、状态层、选集入口 |
| `widgets/player_top_controls.dart` | 127 | 顶栏：返回 / 标题 / `线路：flag` / 比例 / 锁定 / 选集 |
| `widgets/player_bottom_controls.dart` | 128 | 底栏：进度条 + 播放键 + 时间 + 倍速 + 全屏 |
| `widgets/player_progress_bar.dart` | 99 | Slider 版进度条（`_BufferedTrackShape` 空实现） |
| `widgets/player_gesture_layer.dart` | 45 | 手势翻译层（不含播放逻辑） |
| `widgets/player_video_surface.dart` | 38 | `VideoPlayer` + 亮度遮罩 |
| `widgets/player_loading_view.dart` | 8 | 转圈 |
| `widgets/player_buffering_pill.dart` | 40 | 「缓冲中…」胶囊 |
| `widgets/player_error_view.dart` | 83 | 错误页（整屏 / dense 卡片） |
| `widgets/player_ended_view.dart` | 59 | 结束卡（重播 / 下一集，当前未接线到按钮回调） |
| `panels/player_episodes_sheet.dart` | 148 | 选集底部面板（线路 chips + 剧集网格 + 当前集高亮） |

---

## 2. 组件映射（UI-1 → 生产）

「复用等级」定义：**A 直接复用**（拷过去即可）、**B 需适配**（结构保留，接真实数据/回调）、**C 需新建**（生产无对应物）、**D 废弃**（演示/评审专用）。

### 2.1 窗口与令牌

| UI-1 | 行号 | 生产对应 | 等级 | 说明 |
| --- | --- | --- | --- | --- |
| `ProtoWindowState` / `ProtoWindow` / `railWidthFor` / `hingeGutter` / `usesSideRail` / `sheetFromSide` / `sheetWidth` / `videoLeft/videoRight` | `proto_tokens.dart:64-178` | **无** | **A + C** | 纯函数逻辑可直接搬；但生产需要新接入 `MediaQuery.displayFeaturesOf` 与窗口尺寸来源（见 §4） |
| `PlayerTokens`（固定 graphite 色板 `:10-27`、尺寸 `:30-42`、动效 `:45-58`） | `proto_tokens.dart:1-60` | `player_theme.dart:96-103`（主题派生） | **B** | 尺寸/圆角/动效常量直接复用；颜色字段必须替换为生产 `PlayerTokens`（冲突见 §6） |
| `ProtoStatus{initializing,buffering,playing,paused,ended,failed}` | `proto_tokens.dart:180` | `PlayerPhase`（`player_state_mapper.dart:7`） | **A（合并）** | 值集完全一致，保留 `PlayerPhase` 即可，删除 `ProtoStatus`，避免两套状态名 |
| `ProtoCapability{real,uiOnly,unsupported,planned}` | `proto_tokens.dart:194` | **无** | **C** | 设置/边界面板的诚实标注需要它，且必须映射到生产真实能力（§5.3） |

### 2.2 控件与状态

| UI-1 | 行号 | 生产对应 | 等级 | 说明 |
| --- | --- | --- | --- | --- |
| `ProtoTimeline`（三层轨道 + 拖动气泡 + `chapters`） | `proto_widgets.dart:10-200` | `player_progress_bar.dart`（Material `Slider`） | **B** | 绘制逻辑（`_TimelinePainter:132`）可搬；入参从演示改为 `snapshot.position/bufferedPosition/duration`；`chapters` 无数据源 → 恒空（生产无章节信息，不得伪造） |
| `ProtoControlButton` | `proto_widgets.dart:254` | 无统一控件（散落 `IconButton`） | **A/B** | 交互态可复用；颜色改用生产 token |
| `ProtoBufferingPill` | `proto_widgets.dart:421` | `player_buffering_pill.dart` | **A** | 生产已按 phase 接线（`stage:512-518`），只差视觉替换 |
| `ProtoErrorCard`（重试 / 换线路 / 返回） | `proto_widgets.dart:466` | `player_error_view.dart`（整屏 + dense，仅返回） | **B** | 需补 `onRetry`（重新 initialize）与 `onSwitchLine`（用 `vod.episodeGroups` 换组） |
| `ProtoEndedCard`（下一集 / 重播） | `proto_widgets.dart:517` | `player_ended_view.dart` | **B** | 生产已接 `ended` phase（`stage:477`）与 `onReplay`，缺「下一集」回调 |
| `ProtoInitializing`（转圈 + 文案） | `proto_widgets.dart:394` | `player_loading_view.dart`（`CommonCircleLoading`） | **B** | 需补「初始化中」文案与超时提示（生产 init 可能 30s+，UI-1 有对应态） |
| `ProtoVideoCanvas`（演示画布） | `proto_widgets.dart:332` | `player_video_surface.dart` | **D** | 演示用的假画面，必须废弃；生产必须真 `VideoPlayer` |
| `ProtoPanelSurface` | `proto_widgets.dart:225` | 无统一面板壳 | **A** | 直接作为面板容器 |
| `_TimeBubble` / `protoFormat` | `proto_widgets.dart:106/190` | `_formatDuration`（`player_bottom_controls.dart`） | **A（合并）** | 统一成一个格式化函数 |

### 2.3 布局

| UI-1 | 行号 | 生产对应 | 等级 | 说明 |
| --- | --- | --- | --- | --- |
| `_landscape`（视频 + 可选侧栏 Row） | `proto_player_page.dart:123-142` | 无（生产全屏视频 + 覆盖层） | **C** | D 态核心 |
| `_portrait`（视频贴顶 + 信息区 + 底栏） | `:143-167` | 无 | **C** | A/C 态核心 |
| `_topBar`（返回/标题/集数/线路/站点/轨道/比例/锁定/选集） | `:224-289` | `player_top_controls.dart`（返回/标题/`线路：flag`/比例/锁定/选集） | **B** | 缺「集数 · 站点 · 轨道」三段数据 |
| `_centerControls`（后退 10s / 播放暂停 / 前进 10s） | `:290-332` | **无** | **C** | 生产只有底栏播放键；`PlayerFacade.seekTo` 已具备，可直接接 |
| `_landscapeBottomBar`（进度 + 线路/选集/倍速/比例/锁定） | `:333-392` | `player_bottom_controls.dart`（进度 + 播放键 + 时间 + 倍速 + 全屏） | **B/C** | 入口集合不同：UI-1 无「播放键/全屏」，有「线路/选集/锁定」 |
| `_portraitBottomBar`（时间 + 倍速/比例/锁定） | `:393-427` | **无** | **C** | 竖屏专用 |
| `_infoPanel`（片名 / 第 N 集 · 线路 · 共 M 集 / 简介 3 行可展开 / 快捷入口 / 剧集网格） | `:466-565` | **无** | **C** | 数据 `vod.vodName`、`vod.vodContent`、`group.episodes.length` 都有；「已看/未看」需历史（§3.4） |
| `_episodeTile` | `:566-590` | `player_episodes_sheet.dart` 内 tile | **B** | 三态（已看/未看/当前）需历史数据 |
| `_sideRail`（D 态剧集侧栏，列数按宽度） | `:629-692` | **无** | **C** | 列数公式 `max(3, ((railWidth-40)/82).floor())` 可复用 |
| `_stateOverlay` | `:693-738` | `stage:477-524` 的 phase 分支 | **B** | 结构保留，组件替换为 UI-1 版本 |
| `_passiveIndicator` / `_seekHint` | `:591/608` | 无（拖动预览卡在 `stage:441`） | **B** | 交互反馈层 |
| `_ReviewPanel`（设计评审切态/切窗） | `:769-830` | **无** | **D** | 评审工具，正式包不得存在 |
| `_TopIcon` / `_TopChip` / `_BottomEntry` / `_QuickEntry` | `:831-966` | 无 | **A** | 纯展示组件，直接搬 |

### 2.4 面板

| UI-1 | 行号 | 生产对应 | 等级 | 说明 |
| --- | --- | --- | --- | --- |
| `showProtoPanel<T>({context, window, builder})` | `proto_sheets.dart:10-135` | `stage:309` `showModalBottomSheet` | **B** | 壳可直接用；需处理返回键/焦点/滚动与 `window.sheetFromSide` |
| `ProtoSettingsPanel`（一级 + 二级，12 项能力标注） | `:167-392` | **无**（`player_settings_view.dart` 是外层页面） | **C** | 需把 `PlaybackSettings` 接成播放器内面板（§5.3） |
| `ProtoLinesPanel`（当前线路 + 切换 + 8 条） | `:394-524` | **无** | **C** | 数据可用 `vod.episodeGroups`（`EpisodeGroup.label`） |
| `ProtoEpisodesPanel`（线路 chips + 剧集网格 + 当前集） | `:526-639` | `panels/player_episodes_sheet.dart` | **B** | 生产版已有真实高亮（`currentEpisodeUrl`），替换壳与视觉即可 |
| `ProtoBoundaryPanel`（能力边界清单） | `:641-683` | **无** | **D** | 评审用，正式产品不出现 |

---

## 3. 接口盘点：Facade / Snapshot / Phase / Tokens 够不够

### 3.1 `PlayerFacade`（`controller/player_facade.dart:13-33`）

| UI-1 需要 | 现状 | 结论 |
| --- | --- | --- |
| 播放 / 暂停 | `play()` `:22`、`pause()` `:24` | ✅ |
| 播放中切换 | `_togglePlay`（stage:270）读 `snapshot.isPlaying` | ✅ |
| 拖动定位 / 快进快退 ±10s / 重播 | `seekTo(Duration)` `:26` | ✅（±10s 用 `seekTo(pos±10s)` 并 clamp） |
| 倍速 | `setPlaybackSpeed(double)` `:28` | ✅ |
| 音量（手势） | `setVolume(double)` `:30` | ✅ |
| 画面比例（自适应/16:9/4:3/充满） | **facade 无**，在 stage 本地 `_aspectRatio` 状态（stage:180-190） | ⚠️ 建议下沉为 `setAspectMode`，否则 UI-1 顶栏/底栏「比例」入口要跨层调 state |
| 初始化 | `initialize()` `:20` | ✅ |
| 释放 | `dispose()` `:32` | ✅ |

### 3.2 `PlayerSnapshot`（`controller/player_snapshot.dart:26-75`）

| UI-1 需要 | 字段 | 结论 |
| --- | --- | --- |
| 时间轴已播 / 总时长 | `position` `:29`、`duration` `:31` | ✅ |
| 时间轴缓冲段 | `bufferedPosition` `:30`（`buffered.last.end`） | ✅ |
| 播放/暂停图标 | `isPlaying` `:27` | ✅ |
| 缓冲态 | `isBuffering` `:28` + `PlayerPhase.buffering`（mapper:12-26） | ✅ |
| 结束态 | `isEnded` `:75` | ✅ |
| 失败态与真实原因 | `errorDescription` `:34` / `hasError` `:40` | ✅（vx: 原文可见） |
| 倍速真值 | `playbackSpeed` `:32` | ✅ |
| 画面尺寸/比例 | `size` `:38`、`aspectRatio` `:35`、`sizeLabel` `:46` | ✅ |
| 章节标记（UI-1 timeline `chapters`） | **无数据源** | ❌ 不实现，`chapters` 恒空（不得伪造） |

**结论**：播放层接口**不需要改动**即可支撑 UI-1 的「时间轴 / 中央控件 / 四态 / 倍速 / 缓冲」。缺的两个能力（画面比例下沉、章节）一个建议下沉、一个明确不做。

### 3.3 状态枚举

`PlayerPhase{initializing, playing, paused, buffering, ended, failed}`（mapper:7）与 `ProtoStatus`（proto:180）**一一对应**。迁移时保留 `PlayerPhase`，删除 `ProtoStatus`，避免状态机双轨。

### 3.4 数据链路缺口（这是 UI-2C 的主要工作量）

| UI-1 界面元素 | 需要的数据 | 现状 | 缺口 |
| --- | --- | --- | --- |
| 顶栏「第 05 集」 | `episode.name` | 被拼进 `title`：`'${vod.vodName} · ${_decodeMaybeBase64(episode.name)}'`（`detail_view.dart:357`） | **需要独立 `episodeName`**（或在 stage 里用 `episodeId` 反查当前 group） |
| 顶栏「玩偶 · LEGACY」 | `siteKey` + `RouteContext.track` | `siteKey` 有（stage 无该参数，页面有）；`route` 只到 `player_view.dart:68`，stage 无 | **`RouteContext` 需要进 stage** |
| 顶栏 / 底栏「RY 线路」 | 当前 `flag` | `stage.flag` ✅ | 无缺口 |
| 线路面板 | 线路列表 + 名称 | `vod.episodeGroups`（`catvod_models.dart:75`）、`EpisodeGroup.label`（`:161`） | 无缺口（**没有**画质/线路健康度数据 → 不得显示虚构标签） |
| 剧集面板 / 信息区 | 当前线路剧集列表 | `group.episodes` ✅ | 无缺口 |
| 剧集「已看/未看/当前」 | 每集观看进度 | 历史 `WatchRecord{flag, episodeUrl, positionMs, durationMs}`（`history_providers.dart:23-41`），key=`site|vodId|flag|episodeUrl` | **播放器当前不读 history**，需新增只读依赖（跨 provider，注意重建范围） |
| 信息区「共 12 集」 | `episodes.length` | ✅ | 无缺口 |
| 信息区简介 | `vod.vodContent` | ✅（`catvod_models.dart` Vod 字段） | 无缺口 |
| 结束卡「下一集」 | 下一集索引 | `group.episodes` 可算 | 需在 stage 内计算并回调 `onSwitchEpisode` |
| 设置面板 | `autoPlay / rememberPosition / gestureSeek / hardwareDecode` | `PlaybackSettings`（`playback_providers.dart:13-16`） | 无缺口（但 `gestureSeek`、`hardwareDecode` 目前**无消费方**，见 §5.3） |

---

## 4. 四态所需的「真实窗口」信息

### 4.1 生产现状

| 能力 | 现状 | 位置 |
| --- | --- | --- |
| 方向 | **进播放器即强制横屏** | `player_stage.dart:218-221`（initState）、`:288-291`（全屏） |
| 退出恢复 | 已修：空列表交还系统（尊重旋转锁） | `stage:369`、`player_view.dart:96` |
| 窗口尺寸 | 只在手势左右分区用过 `MediaQuery.sizeOf` | `stage:419` |
| 折叠/铰链 | **零命中**（`displayFeatures` / `DisplayFeature` 全目录无） | — |
| Manifest | 无 `screenOrientation` 锁定，`configChanges` 已含 `orientation|screenSize|smallestScreenSize` | `AndroidManifest.xml:30` |

### 4.2 UI-1 的判定输入

```dart
// proto_player_page.dart:108-114
body: LayoutBuilder(builder: (context, constraints) {
  final folds = <Rect>[
    for (final DisplayFeature f in MediaQuery.displayFeaturesOf(context)) f.bounds,
  ];
  final window = ProtoWindow.of(constraints.biggest, folds: folds);
```

`ProtoWindow.of`（`proto_tokens.dart:112-153`）：`ratio >= 2.0` → 折叠横屏；否则按竖/横 + 宽 <600 分折叠/展开；铰链只认**竖向**分隔（`f.width < size.width*0.4 && f.height > size.height*0.6`），左/右半区放不下侧栏则不常驻。

### 4.3 缺口与决策点

- **缺口 1（阻塞）**：生产禁止竖屏，A/C 与 D-竖屏无法出现。要落 UI-1 四态，必须把「播放器方向策略」从「锁横屏」改为「窗口驱动」，并明确：竖屏时是否仍可播放、是否允许旋转、外接/桌面模式如何。
- **缺口 2**：`displayFeatures` 在 `wm size` 伪造窗口下为空（UI-1 阶段已记录），真机折叠态需要人工验证一次。
- **缺口 3**：`ProtoWindow.of` 的 `ratio >= 2.0` 假设与 UI-1 实测窗口（`1856×2160`、`2400×900`、`2800×3200`、`2800×1600`、`3400×1900`）绑定，真机原生 1856×2160（比例 1.16）会落到「展开竖屏」，与 UI-1 的 C 态一致，但需在真机确认。

---

## 5. 面板迁移

### 5.1 选集面板（替换现有）

- 生产：`stage:299-322` → `showModalBottomSheet` → `_EpisodeSheet(vod, currentFlag, currentEpisodeUrl)`（`panels/player_episodes_sheet.dart`），已具备真实线路 chips 与当前集高亮（UI-2B-1）。
- UI-1：`ProtoEpisodesPanel`（`proto_sheets.dart:526-639`）+ `showProtoPanel`（`:10`）。
- 迁移方式：**保留数据与选中逻辑，替换壳与视觉**。需要新签名的入口：

```dart
Future<void> openEpisodes(PlayerEpisodesRequest req);
// req: groups, currentFlag, currentEpisodeUrl, window, onPick(flag, episode)
```

### 5.2 线路面板（新建）

生产**没有**播放器内线路面板（换线路只能回详情页或选集面板顶部 chips）。UI-1 要求独立线路面板（`proto_sheets.dart:394-524`）。

接口建议（只定义，不在本阶段实现）：

```dart
class LineItem { final String flag; final String label; final int episodeCount; final bool current; }
Future<void> openLines(List<LineItem> lines, {required ProtoWindow window, required ValueChanged<String> onPick});
```

数据全部来自 `vod.episodeGroups`，**UI-1 里的「網盤轉存 / 自有直鏈 / 多线来源」是演示文案，生产必须换成真实 `label` + 集数**，没有健康度就不显示健康度。

### 5.3 设置面板（新建 + 能力标注）

UI-1 设置面板 12 项（`proto_model.dart:254-357`），逐项对生产真实能力：

| UI-1 项 | 生产真实状态 | UI-1 标注应取 |
| --- | --- | --- |
| 播放速度 | 真（`facade.setPlaybackSpeed`，UI-2B-1 已验证 `want=1.5 got=1.5`） | real |
| 画面比例 | 真（stage 本地 `_aspectRatio` + `AspectRatio`） | real |
| 播放记忆 | 真（`rememberPosition` 被 provider 消费） | real |
| 播放控制锁定 | 真（`_locked`） | real |
| 手势控制 | 设置项存在但**无消费方**（UI-0 审计已证） | uiOnly |
| 硬件解码 | 设置项存在但**无消费方**（插件层无解码档位 API） | uiOnly（或 hidden） |
| 自动连播 | 未实现（结束卡无「下一集」回调） | planned（禁用态） |
| 跳过片头/片尾 | 未实现 | planned（禁用态） |
| 字幕 / 音轨 / 弹幕 | 底层不支持 | unsupported（禁用 + 说明） |
| 返回键拦截 | 未实现（无 PopScope） | planned |

### 5.4 位置与弹层机制

UI-1 用 `showGeneralDialog`（`proto_sheets.dart:10-66`）实现「紧凑底部 / 展开右侧」；生产用 `showModalBottomSheet`。替换时需保证：返回键关闭面板而不是退出播放页、面板打开时控制层不被自动隐藏计时器打断（生产 `_scheduleHide` 3s，`stage:202-211`）。

---

## 6. 主题：UI-1 Cinema 与生产 PlayerTokens 的一致性

| 维度 | UI-1（`proto_tokens.dart:10-27`） | 生产（`player_theme.dart:96-103`） | 判断 |
| --- | --- | --- | --- |
| 画布 | `graphite #111315` | `canvas #000000` | UI-1 略灰，需统一（建议取 `#000000`，OLED 友好） |
| 顶部遮罩 | `scrimTop 0xD9000000` | 深色 `0xCC000000` / 浅色 `0xD9000000` | 可直接采用生产值 |
| 面板 | `titaniumDark #191C1F` / `titaniumFloat #25292D`（不透明） | 深色 `0x66000000` / 浅色 `surface α.94` | **冲突点**：UI-1 不透明面板在浅色主题下与 M3 外壳不协调；建议「画面层中性、面板层随主题」 |
| 强调色 | 无（按钮用白/银） | `scheme.primary` | 建议保留 UI-1 的克制：仅播放键/已播轨道/当前集用 accent |
| 能力色 | `capReal/capUiOnly/capUnsupported/capPlanned` | 无 | 只用于设置/边界面板，不进主界面 |

**结论**：UI-1 的**结构、间距、圆角、动效**全部保留；**颜色语义**改为生产 `PlayerTokens` 三层（画面层中性 / 面板层随明暗 / 交互层 accent）。这条不改 UI-1 视觉方向，只解决浅色主题的冲突。

---

## 7. 原型代码归类

### 7.1 直接复用（A）

`ProtoWindow`/`ProtoWindowState`/`railWidthFor`（`proto_tokens.dart:64-178`）、尺寸与动效常量（`:30-58`）、`ProtoPanelSurface`（`proto_widgets.dart:225`）、`ProtoControlButton`（`:254`）、`_TimelinePainter`（`:132-200`）、`_TopIcon`/`_TopChip`/`_BottomEntry`/`_QuickEntry`（`proto_player_page.dart:831-966`）、`_EpisodeSheet` 的数据/选中逻辑（生产已具备）。

### 7.2 需适配（B）

`ProtoTimeline` 外壳（入参换 snapshot）、`ProtoBufferingPill`（换 token）、`ProtoErrorCard`（补 retry/换线路）、`ProtoEndedCard`（补下一集）、`ProtoInitializing`（补文案/超时）、`showProtoPanel`（接 window + 返回键）、顶栏（补集数/站点/轨道四段）、`_stateOverlay`（接 `PlayerPhase`）、`_passiveIndicator`/`_seekHint`（接 stage 手势状态）。

### 7.3 必须废弃（D）

- `ProtoPlayback` 演示状态机（`proto_model.dart:71-232`）与 `protoDemoVod()`（含「巨蟒博尤纳」假标题、8 条假线路）—— **正式播放器必须用真 `PlayerFacade` + 真 `Vod`**
- `ProtoVideoCanvas`（`proto_widgets.dart:332`）假画面
- `ProtoBoundaryPanel`（`proto_sheets.dart:641`）评审用能力清单
- `_ReviewPanel`（`proto_player_page.dart:769`）切态/切窗工具
- `proto_entry.dart` 的 Debug 入口（`kPlayerProto` 三重闸门）——迁移完成后整目录应仅作为设计参考，不得进入正式包
- `ProtoStatus`（与 `PlayerPhase` 重复）

---

## 8. U3 / U5 对 UI-2C 的影响（只评估，不修复）

### 8.1 U3：历史标题重复拼接

- 现象：历史记录标题出现 `仙逆剧场版 弑仙之战 · 仙逆剧场版 弑仙之战 · 高清 · …`，随进入次数增长（UI-2B-2 真机多次进出后可见）。
- 影响 UI-2C 的路径：播放页 `title` 来自 `detail_view.dart:357` 的字符串拼接；若 UI-2C 顶部按 UI-1 拆成「片名 + 第 N 集」，需要**结构化字段**而不是拼接串 —— 这会顺带规避播放页标题污染，但历史列表本身仍需单独修。
- 结论：**不阻塞**；建议在 UI-2C-1 定义 `vodName`/`episodeName` 两个字段，历史修复另立条目。

### 8.2 U5：`vx:` 线路错误

- 现象：部分站点线路返回 `vx:` 协议，ExoPlayer 直接 `Video player had error vx: Source error`（UI-2B-2 复测在 Dm84 同一条目上再次遇到，属源侧数据变化）。
- 影响 UI-2C 的路径：UI-1 的 `ProtoErrorCard` 有「换线路」出口，正好匹配这个真实失败场景；错误文案已能透出真实原因（`errorDescription`）。
- 结论：**不阻塞**，反而说明错误态必须具备「真实原因 + 换线路」；`vx:` 解析本身属 JX/解析能力，不在 UI-2C。

---

## 9. 迁移风险清单

| 编号 | 风险 | 影响 | 建议 |
| --- | --- | --- | --- |
| R1 | **方向策略冲突**：生产锁横屏，UI-1 四态含竖屏 | A/C/D-竖屏不存在，四态落不了 | 需人工裁定：是否解除锁横屏、竖屏是否播放；未裁定前只能实现 B 态 |
| R2 | 面板机制更换（bottomSheet → showGeneralDialog） | 返回键/焦点/滚动/自动隐藏计时器互相干扰 | 面板打开时暂停 `_scheduleHide`，关闭后恢复 |
| R3 | 底栏入口从「播放键+全屏」变成「线路/选集/倍速/比例/锁定」 | 缺一个数据或回调就变成假按钮 | 每个入口必须绑定真实数据与回调，缺数据就不渲染入口 |
| R4 | 每集「已看」需要读 history | 跨 provider 读会在播放中引起额外重建 | 只在打开面板/信息区时读一次，缓存在 stage 局部 |
| R5 | 中央控件新增 ±10s | 边界（0 / duration）与缓冲态处理 | clamp + 缓冲中禁用或降级提示 |
| R6 | 标题需要拆成两段 | 影响 detail / pan_play / 历史 / 通知 | UI-2C-1 统一改签名，一次改干净 |
| R7 | 主题语义冲突（固定中性 vs 主题派生） | 浅色主题下深色面板突兀 | 按 §6 三层策略执行 |
| R8 | 四态验证依赖伪造窗口 | 真机铰链未验证 | 折叠态真机手测 + `wm size` 仅作回归 |
| R9 | 设置面板能力标注 | 标错就是「假功能」 | 逐项对照 §5.3，未知项一律禁用态 |
| R10 | 原型入口残留 | 正式用户可见设计方案 | 迁移完成后删除 `lib/dev/player_proto/` 或彻底断链 |
| R11 | 舞台文件已 504 行 | 直接塞四态会变成第二坨巨石 | 按「layout / controls / panels / states」拆文件后再替换 |

---

## 10. 建议实施顺序（每步可独立验证、可回滚）

**UI-2C-1 数据与签名打通（不碰视觉）**
- `PlayerView`/`PlayerStage` 增加 `vodName`、`episodeName`、`route`（`RouteContext`）；
- 统一标题来源，消除 U3 在播放页的影响；
- 顶栏/信息区所需 `group`、`episodes.length`、`vodContent` 计算函数；
- 只读 history 取「已看」状态；
- 验收：现有布局不变、日志与历史记录不回归。

**UI-2C-2 窗口与方向策略（需 R1 结论）**
- 引入 `PlayerWindow`（`ProtoWindow` 搬入生产命名空间）+ `MediaQuery.displayFeaturesOf`；
- 方向策略按裁定结果落地（建议：竖屏可播 + 横屏沉浸，退出恢复系统）；
- 先只做「窗口判定 + 日志 + 布局占位」，不改视觉；
- 验收：四态判定日志与真机窗口一致（含折叠态）。

**UI-2C-3 主体视觉替换（B 态优先）**
- 顶栏四段 → 中央控件 → 底栏（线路/选集/倍速/比例/锁定）→ 状态层（初始化/缓冲/错误/结束）；
- 行为等价替换：所有回调接真 `PlayerFacade`/`PlayerPhase`；
- 验收：B 态逐像素对照 UI-1 截图 + 播放/暂停/seek/倍速/锁定回归。

**UI-2C-4 竖屏信息区与 D 侧栏**
- `_infoPanel` / `_sideRail` / `_portraitBottomBar`；
- 依赖 UI-2C-1 的结构化数据与 history 已看状态；
- 验收：A/C/D 三态截图 + 剧集网格当前集/已看正确。

**UI-2C-5 面板替换**
- 选集面板换壳（保留数据/选中）、新增线路面板、新增设置面板（能力标注按 §5.3）；
- 验收：真实线路切换、真实剧集切换、面板打开时控制层不闪、返回键行为正确。

**UI-2C-6 收口**
- 主题双套（深/浅）对照、性能（重建范围）、生命周期（进出/后台/错误页）、Release 构建与真机安装；
- 移除 `lib/dev/player_proto/` 生产可达路径。

---

## 11. 本阶段核对：禁止项

| 约束 | 状态 |
| --- | --- |
| 只读，不改生产代码 | ✅ 本阶段仅新增本文档 |
| 不改播放内核/解析/网络/Quark/Kernel/站点配置 | ✅ 未触碰 `android/`、`lib/catvod/`、`lib/providers/` |
| 不把 Debug 原型入口开放给正式用户 | ✅ 现状三重闸门，迁移后建议整目录下线 |
| 不用假线路/假剧集/固定标题/模拟缓冲 | ✅ 本文档明确列出所有必须来自真实数据的字段（§3.4） |
| 不重新设计、不缩水 UI-1 | ✅ 映射表要求逐组件保留；冲突只在颜色语义（§6） |

---

## 12. 结论

- UI-2C 的**播放层零改动**即可支撑：`PlayerFacade` + `PlayerSnapshot` + `PlayerPhase` 已覆盖 UI-1 的时间轴、状态、倍速、seek、缓冲、错误。
- 真正的工程量在三处：**方向/窗口策略（R1，需人工裁定）**、**结构化数据（episodeName / RouteContext / history 已看）**、**播放器内三个面板（选集替换 + 线路新建 + 设置新建）**。
- 主题需要一次明确取舍（§6）：保留 UI-1 的结构与克制，颜色语义并入生产 `PlayerTokens`，否则浅色主题必然打架。
- U3/U5 均**不阻塞**：一个顺带被结构化标题规避，一个是错误卡「换线路」的真实来源。

**请审核本审计结论，特别是 R1（播放器方向策略）的裁定 —— 它决定 A/C/D 三态是否成立，未裁定前 UI-2C 只能实现 B 态。**
