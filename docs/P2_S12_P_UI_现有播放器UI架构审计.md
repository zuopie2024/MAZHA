# P2-S12-P / UI-0：现有播放器 UI 架构只读审计

- 审计对象：M3CatVod（Dart UI + Flutter `video_player` 插件 → AndroidX Media3）
- 基准设备：Samsung SM-W9025（W25 / Galaxy Z Fold6 中国版），Android 15 / API 35，arm64-v8a
- 审计性质：**只读**。本轮未修改任何生产代码、未改主题、未动 P2 底层供数链路、未升级 Media3
- 报告日期：2026-11-04

---

## 0. 执行摘要（先看这一段）

| 结论 | 事实 |
|---|---|
| 播放器只有一个文件 | `lib/ui/player/player_view.dart`，41,180 B / **1,205 行**，承载播放页、控制层、手势、选集面板、进度条、错误层 |
| 播放器没有 Facade | UI 直接持有 `VideoPlayerController`，父组件通过回调把**子组件的 controller 反向上抱**（`_routeController`），UI 与播放引擎零隔离 |
| 播放引擎不在我们手里 | M3 的 `android/app/build.gradle.kts` 里 `media3 / exoplayer / ffmpeg / mpv` **零命中**；Media3 1.9.2 由 `video_player` 插件带入（运行时证据 `ExoPlayerImpl Init [AndroidXMedia3/1.9.2]`） |
| 播放能力只有 7 项是真的 | 播放/暂停、进度、缓冲、倍速、画面比例、锁定、手动选集、手动换线路；字幕/音轨/弹幕/解码模式/快进快退/自动连播/跳过片头**完全不存在** |
| 有 3 处"假功能/死代码" | 设置项 `gestureSeek`、`hardwareDecode` 只存不读；`_ProgressBar` 类无使用点；`_BufferedTrackShape.paint` 只调 `super`（缓冲轨道没有自定义绘制） |
| 有 2 处 P0 缺陷 | ①选集面板 `currentFlag: widget.flag, currentEpisodeUrl: null` → 换线路后选中态错位、当前集永不高亮；②`initialize()` 无超时 → 无限转圈（与 P2 报告的永久缓冲是两件事，但会互相掩盖） |
| Fold6 完全没有适配 | `initState` 强制横屏、`dispose` 还原；播放器内无断点、无 hinge 判定（唯一用到 `MediaQuery.sizeOf` 的地方是 `:613` 做左右半屏手势分区）→ 折叠与展开、横屏与竖屏**布局完全一致** |
| 主题体系可复用 | `material_ui` + `AppShape/AppRadius/AppTextStyle/SurfaceLevel` + 动态取色 + 纯黑 OLED；另有 `SnapSheet / SideSheet / Popup / Dialog / LiquidGlass` 等 20+ 组件可直接支撑 Expressive 面板 |
| 结论 | 现有实现是"能播但不成产品"：结构单文件堆叠、状态重建粗放、能力缺一半、折叠屏零适配。**UI-1 应重画信息架构与视觉，UI-2 起按层替换，而不是在这个 1,205 行文件上继续加按钮** |

---

## 1. 基线与范围

### 1.1 Git

```
git log -1 --oneline  → 6498ede docs(s11): pin report hashes and full diff
git status --porcelain → 仅两份未跟踪文档
  ?? docs/P2_S12_0_Fold6真机基线报告.md
  ?? docs/P2_S12_P_播放器架构与真实播放故障审计.md
```

生产代码 `git diff` 为空。本轮审计结束后工作区仍应保持"零代码改动"。

### 1.2 审计覆盖

| 任务书要求 | 覆盖情况 |
|---|---|
| 1 Git HEAD / 工作区 | ✅ §1.1 |
| 2 当前播放器页面 | ✅ §2.1 |
| 3 播放器控制器 | ✅ §2.2 |
| 4 Media3 1.9.2 实际调用 | ✅ §2.3 |
| 5 Surface 生命周期 | ✅ §2.4 |
| 6 播放状态监听 | ✅ §2.5 |
| 7 进度与缓冲数据来源 | ✅ §2.6 |
| 8 线路与剧集数据来源 | ✅ §2.7 |
| 9 RouteContext 传递 | ✅ §2.8 |
| 10 现有手势系统 | ✅ §2.9 |
| 11 横竖屏与 Fold6 适配 | ✅ §2.10 |
| 12 当前 Material 3 组件与主题 | ✅ §2.11 |

---

## 2. 十二项逐条审计

### 2.1 播放器页面结构（`lib/ui/player/player_view.dart`）

| 段落 | 行号 | 职责 |
|---|---|---|
| `PlayerView` | 32–54 | 对外参数：`siteKey / flag / episodeId / title / vod / route` |
| `_PlayerViewState` | 56–176 | 观播放地址、生命周期、进度落库、线路切换；持 `_routeController`（子组件反向上抱的 controller） |
| `_ErrorLayer` | 177–216 | 居中错误文案 + 返回 |
| `_VideoStage` | 217–897 | 真正的播放舞台：controller、手势、控制层（state 从 249 起，锁定开关在 `:730`） |
| `_EpisodeSheet` | 978–1110 | 线路 + 剧集选择（底部弹层） |
| `_M3ProgressBar` | 1113–1171 | `Slider` + `secondaryTrackValue` 表现缓冲 |
| `_BufferedTrackShape` | 1174–1205 | 缓冲轨道绘制（**空实现**） |
| `_ProgressBar` | 907–975 | 旧进度条（**无使用点**） |

特征：单文件 1,205 行，UI / 状态 / 手势 / 弹层 / 绘制混在一起；`_VideoStageState` 一个 State 持 **16 个字段**（`_locked/_boosting/_speedBeforeBoost/_wasPlayingBeforeBackground/_aspectRatio/_aspectIndex/_ready/_showControls/_fullscreen/_speed/_brightness/_volume/_lastSaved/_seekPreview/_hideTimer/_controller`）。这在 UI-2 阶段会被拆成 `PlayerShell / PlayerControls / PlayerGestures / ProgressTimeline / PlayerSheets` 五层，属于必做重构而非可选优化。

### 2.2 播放器控制器

```dart
// player_view.dart:344-347
_controller = VideoPlayerController.networkUrl(
  Uri.parse(widget.url),
  httpHeaders: widget.headers,
);
```

- 创建点：`_VideoStageState.initState`（每个 `_VideoStage` 一份；`key: ValueKey('$_flag|$_episodeId')` 变化即整体重建 → 换线路/换集**重建播放器**，不做原地 Source 切换）。
- 状态持有：Dart 侧 `VideoPlayerController`（插件内部映射到 ExoPlayer 实例），**UI 层直接调** `play/pause/seekTo/setPlaybackSpeed/setVolume`。
- 无抽象：全仓没有 `PlayerFacade`/`PlaybackController` 之类的中间层，任务书第十三节的统一状态（`playbackState / isBuffering / availableSubtitleTracks / playbackError / isLocked …`）**一项都没有集中定义**。
- 释放：`dispose`（486–507）里 `controller.dispose()`，但父组件 `_routeController` 仍持有引用到下一帧 → 存在"父组件在 dispose 之后被回调调用"的窗口期（当前靠 `_ready` 判空规避，属隐式约定）。

### 2.3 Media3 1.9.2 的实际调用边界

- Gradle：`android/app/build.gradle.kts` 无 `androidx.media3`；`gradle/libs.versions.toml:15` 的 `media = "1.8.0"` 是 `androidx.media`（不是 media3）。
- Dart：无 `PlayerView / SurfaceView / PlatformView`，视频经 Flutter **Texture** 渲染（`VideoPlayer(controller)` 是 `Texture` 包装）。
- 运行时：`I/ExoPlayerImpl: Init 7c1ff44 [AndroidXMedia3/1.9.2]`、`MediaCodec … mime="video/raw"` → Media3 由插件内部实例化。
- 含义：**UI 层拿不到 ExoPlayer 对象**，因此 UI-4 的"能力真实存在"只能落在插件已有的能力面上；字幕/音轨/解码档位这类 Media3 原生能力，当前 Dart 侧连暴露口都没有（`video_player` 2.10 未提供轨道选择 API）。这一点必须写进 UI-1 的"不可用功能"清单，不许画成假按钮。

### 2.4 Surface 生命周期

| 时点 | 代码 | 行为 |
|---|---|---|
| 进入 | `_enterLandscape()`（initState 内） | 强制 `landscapeLeft/Right` + `edgeToEdge` |
| 后台 | `didChangeAppLifecycleState` 447–465 | `pause()` + `setVolume(0)`，记 `_wasPlayingBeforeBackground` |
| 回前台 | 同上 | 恢复音量；若之前在播则 `play()` |
| 失活 | `deactivate` 476–484 | 取消 Timer + `pause()` + `setVolume(0)` |
| 销毁 | `dispose` 486–507 | 取消 3 个 Timer → 还原方向/edgeToEdge → 最后落一次进度 → `removeListener` → `controller.dispose()` |

风险点：`initState` 里就强制横屏，**没有等到 fold 状态已知**；展开态（平板/折叠展开）也被强制横屏，与任务书第十节冲突。

### 2.5 播放状态监听

```dart
// 387: addListener(_onTick)
// 419-429
void _onTick() {
  if (!mounted) return;
  setState(() {});          // ← 每个 tick 无条件重建整个 _VideoStage 子树
  final now = DateTime.now();
  if (now.difference(_lastSaved) > const Duration(seconds: 5)) { …落库… }
}
```

- 插件每帧/每次 `Value` 变化都会通知 → `setState` 频率随播放状态变化，1,205 行子树（含 `Stack`/`LiquidGlass`/`Slider`/`GridView` 祖先）反复重建。
- 诊断日志仍在生产路径：`_logState`（399–404）+ `_startDiag`（2 s × 15 次）。
- 无 `ValueListenableBuilder` / `Selector` / 局部 `AnimatedBuilder` 收敛 → UI-2 必须先把"状态订阅粒度"做掉，否则动效一加就掉帧。

### 2.6 进度与缓冲数据来源

```dart
// 264-275
final duration = _controller.value.duration;
final buffered = _controller.value.buffered;
final _bufferFraction = (last.end.inMilliseconds / duration.inMilliseconds).clamp(0,1);
```

- 已播放：`value.position`；缓冲：`value.buffered.last.end`；总时长：`value.duration`（未知时长时 `Duration.zero` → 当前会显示 `00:00`，属"伪造总时长"风险，任务书第四节明确禁止）。
- 展示：`_M3ProgressBar` 用 `Slider(secondaryTrackValue: _bufferFraction, …)`，`_BufferedTrackShape.paint` 只调 `super.paint` → **缓冲轨道实际是 Slider 默认绘制**，没有独立层次。
- 拖动：`onChanged` 只更新 `_seekPreview`，`onChangeEnd` 才 `seekTo`（符合任务书"拖动结束后再正式 Seek"），但**拖动过程中不显示时间浮层**（只有手势 seek 的 chip 有）。

### 2.7 线路与剧集数据来源

- 数据源：`widget.vod.episodeGroups`（`EpisodeGroup.flag` + `Episode.name/url`），来自 `CatVodRepository.detail()` → `Vod.episodeGroups`；内核/旧链路差异已被 `RouteContext` 抹平，UI 不感知轨道。
- 面板：`_openEpisodes()` 545–564 →

```dart
showModalBottomSheet(
  … _EpisodeSheet(
      vod: widget.vod,
      currentFlag: widget.flag,        // ← 用 widget.flag，不是当前 _flag
      currentEpisodeUrl: null,         // ← 恒为 null
  ));
```

两处 P0：
1. 换线路后 `widget.flag` 仍是进入页面时的首线路 → 面板里"当前线路"高亮错位；
2. `currentEpisodeUrl` 恒 `null` → `episode.url == widget.currentEpisodeUrl` 永不成立 → **当前集永不高亮**（978–1110 的选中判定）。
3. 面板内 `ChoiceChip` 换线路后 `Navigator.pop` → 调 `onSwitchEpisode(group, episode)`，走父级 `_switchTo` 重建 `_VideoStage`（整机重建播放器，非 Source 切换）。

### 2.8 RouteContext 传递

| 环节 | 代码 | 结论 |
|---|---|---|
| 详情 → 播放页 | `detail_view.dart:353` `PlayerView(vod: vod, route: route)` | ✅ 上下文随页面进入 |
| 播放页持有 | `_context = widget.route?.copyWith(flag: _flag, episodeUrl: _episodeId)`（61–62） | ✅ 换集/换线路时同步 |
| 播放首帧 | `ROUTECTX stage=PLAY site=… track=… fp=… flag=… resolver=… url.len=… parse=…` | ✅ 真机可见 |
| 线路切换 | `_switchTo` 80–91 打 `ROUTECTX stage=LINE_SWITCH` | ✅ |
| 历史落库 | `WatchRecord(… routeTrack, routeFingerprint)` | ✅ 站点/轨道随历史保存 |
| 缺口 | 面板不展示 siteKey/track/fingerprint；`_EpisodeSheet` 不接收 RouteContext | ⚠️ UI-3 需补"当前来源"信息层 |

### 2.9 现有手势系统

```dart
GestureDetector(
  onTap: 显隐控制层,
  onDoubleTap: 播放/暂停,
  onLongPressStart: _startBoost (2×),
  onLongPressEnd: _stopBoost,
  onHorizontalDragUpdate/End: 预览 → seek（400 ms/px）,
  onVerticalDragUpdate/End: 左半屏亮度遮罩 / 右半屏播放器音量,
)
```

问题：
1. **亮度是"黑遮罩模拟"**（`ColoredBox(color: Colors.black.withOpacity(1-_brightness))`），不是系统亮度 → 亮部会被压死，观感廉价，且与"影院级"直接冲突；
2. **音量只改播放器**（`setVolume`），不跟随系统音量，退出后不复原；
3. 长按 2× 无任何视觉反馈（`_boosting` 只用于逻辑判断，未参与渲染）；
4. 无 `PopScope`/`WillPopScope` → **返回键直接退出播放页**，绕过锁定态与控制层；
5. 无 `Focus`/`Shortcuts`/`Actions`/`Semantics`（全文件 grep 零命中）→ 折叠屏外接键盘、遥控、无障碍全不支持。

### 2.10 横竖屏与 Fold6 适配

- `initState` → `_enterLandscape()`；`dispose` → 还原 `portraitUp` + `edgeToEdge`。
- 播放器内唯一的尺寸相关调用是 `:613` `MediaQuery.sizeOf(context).width / 2`（把屏幕切成左右两半分别做亮度/音量手势），**没有断点、没有窗口尺寸类、没有 hinge 判定**。
- 全仓仅有 `lib/ui/side_sheet.dart:371` 使用 `DisplayFeatureSubScreen`（处理折叠屏遮挡），播放器未使用；`MediaQuery.sizeOf` 全仓共 5 处，均与播放器布局无关。
- 后果：折叠竖屏、折叠横屏、展开竖屏、展开横屏 **四种窗口状态下布局完全相同**，任务书第十节的四套规范一条都没落地。

### 2.11 当前 Material 3 组件与主题

| 层 | 文件 | 要点 |
|---|---|---|
| 主题装配 | `lib/theme/app_theme.dart` 2,826 B | `useMaterial3: true` + `pageTransitionsTheme` + `actionIconTheme` + `ElevatedColorScheme`，再 `.withAppShapes.withAppSurfaces.withAppTypography` |
| 取色 | `lib/theme/color_scheme.dart` 1,051 B | `ColorScheme.fromSeed(seed, dynamicSchemeVariant)`；`pureBlack` 时 `surface=#000000 / containerLow=#0A0A0A / container=#101010` |
| 动态色 | `lib/theme/dynamic_accent.dart` 1,562 B | `systemAccentProvider`（`DynamicColorPlugin.getCorePalette().primary.get(40)`，3 次重试 220 ms×n），失败回落默认 |
| 风格枚举 | `lib/theme/theme_style.dart` 2,928 B | `ColorStyle{vivid,tinted,soft,monochrome}`、`LiquidGlassMode{none,standard,ultra}`、`TabAnimation{slide,fade}`、`NavigationBarStyle{floating,docked}`、`kDefaultPrimaryColor=0xFF007AFF` |
| 形状 | `lib/ui/shape.dart` | `AppCorner.full=1000`、`AppRadius.{xs,sm,md,lg,xl,xxl,full}`、`AppShape.all/top` |
| 层级 | `lib/ui/surface.dart` | `SurfaceLevel.{page,card}` |
| 字体 | `lib/ui/typography.dart` | `AppTextStyle.{callout,caption1,caption2,title3,subheadline,footnote}.of(context, emphasized:)` |

可复用组件（体积即成熟度参考）：`snap_sheet.dart` 42,776 B（`SnapSheetRoute` :56、`_SheetSpring` :233）、`side_sheet.dart` 12,457 B（`SideSheet` :23、`ModalSideSheetRoute` :310）、`popup.dart` 87,814 B、`dialog.dart` 24,791 B、`liquid_glass.dart` 49,161 B、`scaffold.dart` 78,191 B、`navigation_dock.dart` 63,039 B。

现存问题：播放器控制层用的是 `Slider` + 手搓 `Container(0x66000000, shape: AppShape.all(20))` / `LiquidGlass` 两套并存，**没有使用 `snap_sheet` / `side_sheet` 的弹簧与层级能力**；主题里的影院基调（纯黑 + 动态色）与任务书要求的 Graphite/Titanium 固定色板**尚未建立播放器专用 token 层**。

---

## 3. 能力矩阵（真 / 假 / 无）

| 能力 | 现状 | 证据 |
|---|---|---|
| 播放 / 暂停 | ✅ 真 | `_togglePlay` 525 |
| 进度 / 缓冲 / 总时长 | ✅ 真（缓冲轨道无独立绘制） | 264–275、1159 |
| 倍速 | ✅ 真（1.0–3.0） | `_setSpeed` 289 |
| 长按 2× 加速 | ⚠️ 逻辑真、无反馈 | 296–316 |
| 画面比例 | ✅ 真（自适应/16:9/4:3/充满） | 257–262 |
| 锁定 | ✅ 真（但返回键可绕过） | `_locked` |
| 选集 | ⚠️ 可切，选中态失效 | 545–564 |
| 换线路 | ⚠️ 可切，面板高亮用错变量 | 同上 |
| 快进 / 快退 ±10s | ❌ 无 | 控制层无此按钮 |
| 字幕 | ❌ 无（插件无 API） | — |
| 音轨 | ❌ 无（插件无 API） | — |
| 弹幕 | ❌ 无 | — |
| 解码模式（硬/软） | ❌ 无（设置项是死的） | `hardwareDecode` 只存不读 |
| 手势开关 | ❌ 假 | `gestureSeek` 只存不读 |
| 亮度 | ⚠️ 黑遮罩模拟 | 572–624 |
| 音量 | ⚠️ 只改播放器 | 同上 |
| 自动连播 | ❌ 无 | — |
| 跳过片头/片尾 | ❌ 无 | — |
| 播放记忆 | ✅ 真（5 s 落库 + 进入 seek） | 419–429、`positionOf` |
| 后台/前台 | ✅ 真 | 447–465 |
| 返回键拦截 | ❌ 无 `PopScope` | grep 零命中 |
| 焦点 / 遥控 / 无障碍 | ❌ 无 | grep 零命中 |
| Fold6 四态适配 | ❌ 无 | §2.10 |

---

## 4. 缺陷清单（按严重度，可直接转 issue）

**P0**
1. `_EpisodeSheet(currentFlag: widget.flag, currentEpisodeUrl: null)`（`:557-558`）→ 换线路后高亮错位 + 当前集永不高亮。
2. `initialize()` 无超时（357）→ 数据源不给数据时无限转圈（P2 已证明夸克直链会 0.067× 实时，两者叠加即"看起来卡死"）。

**P1**
3. `_onTick` 每 tick `setState()`（419–429）→ 全子树重建，动效一加必掉帧。
4. 控制层 3 s **无条件**隐藏（431–444），暂停时也隐藏 → 违反任务书 3.4。
5. 无快进/快退（3.2 明确要求）。
6. 亮度黑遮罩 / 音量只改播放器（572–624）。
7. `gestureSeek`、`hardwareDecode` 假设置（`playback_providers.dart:9-10, 85-88`）。
8. 无 `PopScope` → 返回键绕过锁定与控制层。

**P2**
9. `_ProgressBar`（907–975）死代码。
10. `_BufferedTrackShape.paint`（1174–1205）空实现。
11. 同一行两个播放按钮（798 与 854）。
12. 顶部只显示 `title` 与 `线路：flag`，不显示集数（3.1 要求）。
13. `_cycleSpeed`（536）无调用点。
14. 生产包仍在跑 2 s×15 次诊断日志（`_startDiag`）。
15. 播放器/主题文件中文注释是 UTF-8 被按 GBK 解码的乱码（代码逻辑正常，属可读性债）。

---

## 5. 与任务书 UI 规范的差距（十条目标逐条）

| 任务书目标 | 现状 | 差距 |
|---|---|---|
| 沉浸式全屏主界面 | 有全屏 + 顶部渐变，但控制层与播放按钮堆叠 | 需重做层级：画面 > 手势 > 控制层 > 面板 |
| 精致控制层 | 单行 `Row` 堆 7 个元素、两个播放键 | 需按"中央主控 + 底部 timeline + 二级面板"重组 |
| 高质量进度与缓冲时间轴 | `Slider` + 空绘制 | 需自绘 timeline（已播放/缓冲/预览三层 + 拖动浮层） |
| Expressive 设置面板 | 无设置面板（只有比例 `MenuAnchor` + 倍速） | 需新建统一 Sheet 体系（复用 `snap_sheet`） |
| 独立线路面板 | 与选集混在 `_EpisodeSheet` | 需拆两套面板，线路卡 + 真实切换状态 |
| 独立剧集面板 | 网格 + 失效高亮 | 需分组/定位/已看状态/失败态 |
| 字幕/音轨/倍速/比例面板 | 仅倍速与比例 | 字幕/音轨底层无 API → UI-1 必须标"不可用" |
| 电影感动效 | 无（仅隐式 `setState` 切换） | 需建 Cinema Motion 规范与统一曲线 |
| Fold6 四态自适应 | 强制横屏，零适配 | 需窗口断点 + hinge 感知 |
| 状态/错误/加载反馈 | 有 loading 与 `_ErrorLayer`，但无缓冲态、无重试 | 需三态 + 可操作错误页 |

---

## 6. 主题与设计 Token 现状

- 现有：动态取色（Material You，tone 40）+ 纯黑 OLED + `AppRadius/AppShape/SurfaceLevel/AppTextStyle`。
- 任务书要求：Graphite `#111315` / Titanium `#191C1F` / 浮层 `#25292D` / 强调 `#D0D3D5` / 主文字 `#F5F5F5` / 次级文字 `#A4A9AD`。
- 建议（UI-1 落地）：新增**播放器专属 token 层** `PlayerTokens`（背景/浮层/分割线/文字/强调/语义色 + 圆角 24–32/16–22 + 动效时长），播放器内**不读**全局 `colorScheme` 的彩色项，只读 token；全局动态色只保留在"少量交互强调"（如选中指示器），避免彩色系统色破坏影院基调。

---

## 7. PlayerFacade 现状评估（对应任务书第十三节）

- **不存在**。UI 层直接 `VideoPlayerController`；状态散落在 `_VideoStageState` 的 16 个字段 + `controller.value`。
- 可复用等价物：无。`playerProvider` 只是"取播放地址"的 `FutureProvider`，不是播放控制。
- 建议（UI-4 实施，UI-1 只画状态机）：
  - `PlayerFacade` 接口：`play/pause/seekTo/setSpeed/setVolume/release` + `ValueListenable<PlayerSnapshot>`；
  - `PlayerSnapshot`：`playbackState/isPlaying/isBuffering/position/buffered/duration/speed/error/aspect/locked/controlsVisible`；
  - 字幕/音轨/解码：**显式 `Unsupported`**（`availableSubtitleTracks => const []` + `unsupportedReason`），绝不空实现伪装；
  - 现有 `video_player` 作为唯一实现，UI-4 不改引擎、不升级 Media3。

---

## 8. Fold6 适配现状（对应任务书第十节）

- 现状：播放器内只有 `MediaQuery.sizeOf(context).width / 2`（`:613`，半屏手势分区），无窗口尺寸类、无断点、无 hinge；`initState` 强横屏。
- UI-1 需给出四套布局规格：折叠竖（单手可达，面板底部展开）、折叠横（全屏沉浸，控制层不压画面）、展开竖（视频 + 信息分区）、展开横（视频主区 + 侧栏放剧集/线路）。
- 技术路径（UI-5 实施）：`MediaQuery.sizeOf` + 断点常量 + `DisplayFeature`（hinge）判定，**禁止按机型判断**。

---

## 9. 改动风险点（UI-2 起必须规避）

1. `_VideoStage` 的 `key: ValueKey('$_flag|$_episodeId')` 是"换集重建播放器"的隐式契约，重构时若改成原地换 Source，需要同时处理 position/历史/RouteContext。
2. `_routeController` 反向上抱是父级暂停的依赖，拆层时要换成 `PlayerFacade`，否则父级会拿到已 dispose 的 controller。
3. `setVolume(0)` 用于后台静音，与"音量手势"共用同一通道，重构时不能把两者混成一个状态。
4. `WatchRecord` 每 5 s 落库，UI 频率一改就会放大写盘次数。
5. 任何 UI 改动都不得触碰：`QuarkTvAuth`、`CatVodEngine`、`KernelBridge`、`RouteCore`、`playback_providers` 的持久化键名（`watch_history` / `playback_settings`）。

---

## 10. UI-1 交付计划（本轮不做，等审核）

必须提交"可评审的视觉稿或项目内可运行原型"，至少包含：

1. 播放主界面：折叠横 / 展开横 / 折叠竖 / 展开竖 四态；
2. 控制层三区（顶部信息 / 中央主控 / 底部 timeline）；
3. `SnapSheet` 体系的设置面板（一级 + 二级：播放/画面/音频/字幕/高级）；
4. 线路面板（卡片 + 选中态 + 切换中/失败态）；
5. 剧集面板（分组 + 当前集 + 已看 + 长剧定位）；
6. 加载态 / 缓冲态 / 错误态（可重试）；
7. Cinema Motion 规范表（时长 + 曲线 + 触发点）；
8. 不可用能力清单（字幕/音轨/弹幕/解码档位/快进快退的取舍说明）。

不在 UI-1 做：任何生产代码改动、任何播放引擎改动、任何 Media3 升级。

---

## 11. 未决问题

1. 字幕/音轨是否需要底层补能力（`video_player` 无 API）？若要真做，属于内核/插件层立项，不在 UI 阶段。
2. 亮度是否改为系统亮度（需要 `WindowManager` 权限路径）还是保留遮罩但改算法（仅提亮暗部）？
3. 展开态是否允许"视频 + 侧栏"并排（会影响现有强制横屏策略与手势区域划分）。
4. 弹幕能力来源（M3 现有 `GripEngine` 是否有可复用数据源）需单独审计。

---

## 12. 证据索引

| 证据 | 位置 |
|---|---|
| 播放器单文件全文 | `lib/ui/player/player_view.dart`（1,205 行） |
| 详情页唯一入口 | `lib/ui/detail/detail_view.dart:353` |
| 播放地址与 headers 组装 | `lib/catvod/catvod_repository.dart:758`（`player()`）、`:791`（`_playQuark`）、`:833`（`_playQuarkOwn`） |
| 播放设置 | `lib/providers/playback_providers.dart:7-10`（`autoPlay/rememberPosition/gestureSeek/hardwareDecode`） |
| 主题装配 | `lib/theme/app_theme.dart`、`color_scheme.dart`、`dynamic_accent.dart`、`theme_style.dart` |
| 可复用组件 | `lib/ui/snap_sheet.dart`、`side_sheet.dart`、`popup.dart`、`dialog.dart`、`liquid_glass.dart`、`shape.dart`、`surface.dart`、`typography.dart` |
| P2 底层结论（黑屏主因） | `docs/P2_S12_P_播放器架构与真实播放故障审计.md` §A–§E |
| 真机日志 | `D:\Programs\DeepSeek Harness\ANDMD3\S12P_play_raw.log` |
| 真机截图 | `S12P_play3.png`（真实 1920×1080 帧）、`S12P_sheet2.png`（老选集面板） |

---

**本轮结论**：UI-0 只读审计完成，未改任何生产代码。现有播放器 UI 属于"功能可用、产品未成型"：结构单文件、状态重建粗放、能力缺一半、折叠屏零适配、存在 2 个 P0 与 6 个 P1 缺陷。可以在此基础上升级，但必须按 UI-1 → UI-6 分层替换，不允许在原文件上继续堆控件。

（等待审核后再进入 UI-1 视觉设计与交互原型。）
