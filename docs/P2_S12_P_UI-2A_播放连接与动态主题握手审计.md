# P2-S12-P / UI-2A：播放连接与动态主题握手审计

> 只读审计。本轮未修改任何代码、未新增生产代码、未改变 UI、未改播放底层。
> 基线：`bf4f5a7`（UI-1 定稿），工作区干净（见 §7）。

## 0 结论摘要

| 维度 | 结论 | 一句话依据 |
| --- | --- | --- |
| 真实播放连接 | **基本已连接（7/8 项真实，1 项未连接）** | 播放/暂停/seek/倍速/音量/进度/缓冲数值全部落到 `VideoPlayerController`；但「缓冲中」「播放结束」两个状态没有 UI 驱动源 |
| 业务数据连接 | **已连接（vod/线路/集数/历史）+ 部分连接（RouteContext 只用于日志与历史）** | `detail_view.dart:331-351` 传入真实 `Vod`/`Episode`/`RouteContext`；`RouteContext` 不参与取数 |
| 动态主题连接 | **部分连接：形状/排版/字体已接，颜色未接** | `player_view.dart:879` 只取了一次 `colorScheme`；其余十余处颜色是硬编码白色/黑色 |
| 原型（`lib/dev/player_proto/`） | **全部演示数据，未接真实播放与真实业务** | `protoDemoVod()` 写死片名/12 线路；`ProtoPlayback.tick()` 自己走时间，没有 controller |
| 比例变化 | 五类比例各有来源，其中「Fold 断点」是设计假设、未与官方断点表核对 | 见 §6 |

---

## 1 真实播放连接（逐项回答 8 个问题）

### 1.1 播放 / 暂停 → **已连接**

调用链：

```
IconButton.filledTonal(player_view.dart:854)
  onPressed: _togglePlay(player_view.dart:855)
    _togglePlay(player_view.dart:525-531)
      if (_controller.value.isPlaying) await _controller.pause();   // :528
      else                                await _controller.play();  // :530
```

`_controller` = `VideoPlayerController.networkUrl(...)`（`player_view.dart:344-347`）。

### 1.2 进度拖动 → **已连接**

```
onHorizontalDragUpdate(player_view.dart:569-592)   // 只更新预览 _seekPreview，不 seek
onHorizontalDragEnd(player_view.dart:605)
  _controller.seekTo(target)                       // 真实 seek（手势）
_M3ProgressBar.onSeek(player_view.dart:790-794)
  _controller.seekTo(value)                        // 真实 seek（滑杆）
初始化恢复：player_view.dart:371  _controller.seekTo(Duration(milliseconds: initialPosition))
```

### 1.3 倍速 → **已连接**

```
_setSpeed(player_view.dart:284-289)      -> _controller.setPlaybackSpeed(speed)   :287
长按加速 _startBoost(player_view.dart:291-300) -> setPlaybackSpeed(2)            :296
松开 _stopBoost(player_view.dart:311-316)      -> setPlaybackSpeed(_speedBeforeBoost) :313
底栏循环 _cycleSpeed(player_view.dart:536-542) -> setPlaybackSpeed(_speed)       :541（目前无调用方，见 §5）
```

### 1.4 音量 → **已连接**（仅手势与后台静音，**没有系统音量写入**）

```
右侧竖向滑动 player_view.dart:612-619  -> _controller.setVolume(_volume)   :619
切后台 player_view.dart:455-461        -> pause() + setVolume(0)
回前台   player_view.dart:459          -> setVolume(_volume) + play()
释放     player_view.dart:481-492      -> pause() + setVolume(0)
```

注意：这里的「音量」是**播放器音量**（`VideoPlayerController.setVolume`），不是系统音量；生产代码里没有 `AudioManager` 调用。

### 1.5 进度 / 缓冲 / 时长 → **全部来自真实 `VideoPlayerValue`**

| 数据 | 来源 | 位置 |
| --- | --- | --- |
| 播放位置 | `_controller.value.position` | `player_view.dart:424`、`:569`、`:591` |
| 时长 | `_controller.value.duration` | `:264`、`:427`、`:570` |
| 已缓冲 | `_controller.value.buffered.last.end` | `:264-269` |
| 画面比例 | `_controller.value.aspectRatio` | `:622` |
| 播放中判定 | `_controller.value.isPlaying` | `:527`、`:801`、`:857` |

`_bufferFraction`（`:264-270`）= `buffered.last.end / duration`，clamp 到 0–1。

### 1.6 初始化 / 缓冲 / 失败 / 结束 → **初始化与失败已驱动，缓冲与结束没有驱动**

| 状态 | 是否由真实状态驱动 | 证据 |
| --- | --- | --- |
| 初始化 | ✅ | `initialize()` `:358`；成功 `setState(() => _ready = true)` `:369`；UI `_ready ? AspectRatio(...) : CommonCircleLoading.page()` `:620-625` |
| 失败 | ⚠️ 部分 | `:380-384` 捕获异常后 `_ready = false`，只剩加载圈与一行日志，**没有错误页/重试按钮** |
| 缓冲中 | ❌ | `v.isBuffering` 只出现在 `debugPrint`（`:382`、`:402`），**没有任何 UI 分支读取它** |
| 播放结束 | ❌ | 全文件没有 `isCompleted` / `position >= duration` / `detach` 判定；播完停在最后一帧，控制层按 `_scheduleHide` 自动隐藏 |

### 1.7 Controller 实例与监听

- 唯一实例：`_VideoStageState` 里 `late final VideoPlayerController _controller`（`:328`），只在 `initState`（`:344`）创建一次。
- 换集/换线路：父级用 `ValueKey('$_flag|$_episodeId')` 重建 `_VideoStage`（`player_view.dart:131-139` 一带），旧 State `dispose` → 旧 controller 释放，因此同一时刻只有一个有效实例。
- 监听：`addListener(_onTick)` 只在 `:387` 一次；`dispose` 里 `removeListener(_onTick)` + `dispose()`（`:500-506`），无重复注册。
- 外部引用：`_routeController`（`:57`）由 `onControllerReady` 回传，仅用于切后台 `pause + setVolume(0)`（`:69-70`），不参与播放控制，无二次监听。

### 1.8 是否存在「只改 UI 不改播放器」的假按钮

生产播放器里**没有**假按钮；但有 **2 个无调用方的死控件**与 **1 个语义不实的功能**：

| 位置 | 现象 | 性质 |
| --- | --- | --- |
| `_ProgressBar`（`:907-975`） | 整段 Widget 定义后从未被 build 使用 | 死代码 |
| `_cycleSpeed`（`:536-543`） | 无调用方（倍速走 `_setSpeed`） | 死代码 |
| 「充满」比例档（`:277-283` + `:622`） | `switch` 里 index 3 与 index 0 都返回 `null`，渲染时回退 `controller.aspectRatio` | **选项存在但行为等同「自适应」**，属语义不实 |
| 底栏**两个**播放/暂停按钮（`:798-806` 与 `:854-862`） | 同一个 `Row` 里重复渲染 `_togglePlay`，图标与状态完全一致 | **重复控件**（两个都真实生效，不是假按钮） |

---

## 2 影视业务数据连接

### 2.1 数据从哪来（真实链路）

```
DetailView._DetailBody.openEpisode(group, episode)      detail_view.dart:331
  RouteContext route = _routeFor(context, group, episode)            :333
  Navigator.push(PlayerView(
      siteKey: siteKey, flag: group.flag, episodeId: episode.url,
      title: '${vod.vodName} · ${episode.name}',
      vod: vod, route: route))                                       :341-348
PlayerView -> data 分支
  playerProvider(query)                                              player_view.dart:86 起
    CatVodRepository.player(siteKey, flag, id)                       catvod_repository.dart:758
      quark://      -> _playQuark(id)                                :764 / :791
      quarkown://   -> _playQuarkOwn(fid)                            :767 / :833
      其它          -> _api.player(...)  → 原生 CatVodEngine          :771
  返回 PlayerContent{parse, url, header}  → VideoPlayerController.networkUrl(url, headers)
```

### 2.2 逐项判定

| 问题 | 结论 | 证据 |
| --- | --- | --- |
| 影片名称来自真实 Vod？ | ✅ 是 | `widget.vod?.vodName`（`player_view.dart:150`）、标题 `detail_view.dart:345` |
| 当前集数来自真实 Episode？ | ✅ 是 | `_episodeId = widget.episodeId`、`_title`（`:76-79` 一带） |
| 线路列表来自真实 `episodeGroups`？ | ✅ 是 | `vod.episodeGroups`（`player_view.dart:557` 起） |
| 当前线路来自真实 `RouteContext`？ | ⚠️ 一半 | `flag` 来自 `widget.flag`（真实）；`RouteContext` 只用于日志与历史（`:91`、`:158-159`），**不参与取数/校验** |
| 切换线路真的走业务链路？ | ✅ 是 | `_switchTo` 改 `_flag/_episodeId/_title` → 触发 `ValueKey` 重建 → `playerProvider` 重新请求 → `repository.player` |
| 切换剧集真的重新取地址？ | ✅ 是 | 同上（`_EpisodeSheet` → `onSwitchEpisode` → `_switchTo`） |
| 历史沿用真实 siteKey / track / fingerprint？ | ⚠️ 部分 | `siteKey: widget.siteKey` 真实；`routeTrack`/`routeFingerprint` 来自 `widget.route`（`:158-159`）——但 `route` 由详情页 `_routeFor` 生成，若详情页拿不到路由表则 `track='UNKNOWN'`、`fp=''`（实测 `ROUTECTX stage=PLAY site=玩偶 track=UNKNOWN fp=`） |
| 选集面板是否高亮当前集？ | ❌ 否 | `_EpisodeSheet(currentEpisodeUrl: null)`（`player_view.dart:557-558`），比较恒为 false |

### 2.3 分档清单

**真实连接**：片名、集数、线路列表、线路切换、剧集切换、播放地址（三通道）、历史 siteKey、进度续播。
**部分连接**：RouteContext（仅日志/历史）、历史 track/fingerprint（可能为空）、选集高亮（恒不命中）。
**仅演示数据**：`lib/dev/player_proto/` 全部内容——`protoDemoVod()`（`proto_model.dart:44-61`）写死「巨蟒博尤纳」、12 条线路、每线 12 集；`ProtoPlayback.tick()`（`proto_model.dart:116-125`）自走时间，不连 controller、不连 `repository.player`。

---

## 3 Material 3 动态取色握手

### 3.1 主题数据流（真实）

```
DynamicColorPlugin.getCorePalette()                 theme/dynamic_accent.dart:28
  -> primary.get(40)（Material You 标准档位）        :30
  -> systemAccentProvider (FutureProvider<Color?>)   :14（失败重试 220ms×n，:21）
app.dart:33  accent = ref.watch(systemAccentProvider).value
app.dart:34-36 seed = appearance.primaryColor ?? accent ?? kDefaultPrimaryColor
app.dart:38-49 resolveColorScheme(light/dark, seed, style, pureBlack)
app.dart:64-74 buildAppTheme(colorScheme, brightness, fontFamily)  -> material_ui ThemeData
app.dart:63  themeMode = appearance.themeMode（system/light/dark）
app.dart:75-86 GripScope -> ThemeCrossFade -> AppFrame -> AppShell
```

`buildAppTheme`（`theme/app_theme.dart:35`）继续走 `withAppShapes / withAppSurfaces / withAppTypography`，即 `AppShape`、`AppRadius`、`SurfaceLevel`、`AppTextStyle` 仍是全局唯一来源。

### 3.2 播放器是否读主题

| 检查项 | 结论 | 证据 |
| --- | --- | --- |
| 通过 `Theme.of(context).colorScheme` 读取 | ⚠️ 只有 1 处 | `player_view.dart:879`（用于锁定按钮，配 `AppRadius.all(20)`） |
| 是否用 `AppShape` / `AppRadius` | ✅ 是 | `:763`、`:881`、`:887`、`:943` |
| 是否用 `AppTextStyle` | ✅ 是 | `:193`、`:679`、`:685`、`:810`、`:826` |
| 是否用 `SurfaceLevel` | ❌ 否 | 播放器全黑背景 `Color(0xFF000000)`（`:98`）、纯白文字、`0xCC000000` 渐变，均为硬编码 |
| 是否写死独立调色板 | ⚠️ 是（生产播放器） | 十余处 `Color(0xFFFFFFFF)` / `Color(0xCC000000)`；**原型另外写死一套 `PlayerTokens`**（`proto_tokens.dart`） |

### 3.3 与 UI-2 设计要求的差距

| 设计要求 | 当前状态 | 差距 |
| --- | --- | --- |
| 动态色负责强调/选中/反馈 | ❌ | 选中态与强调色在播放器里是硬编码白/蓝 |
| 石墨/钛金负责氛围与中性色 | ⚠️ 原型有，生产无 | 生产播放器仍是纯黑+纯白 |
| 视频画面不受主题污染 | ✅ | 视频区只有亮度遮罩 `:630`，无染色 |
| 深/浅/系统动态色兼容 | ⚠️ 未知 | 播放器硬编码白字，浅色主题下不会崩，但也没有适配 |
| 不覆盖全局主题 | ✅ | 播放器没有 `Theme(...)` 包裹覆盖全局 |

### 3.4 SnapSheet 是否随主题更新

`lib/ui/snap_sheet.dart:823-824`：`SurfaceLevel.page.colorOf(context.colorScheme)` + `Theme.of(context)`，**随主题实时更新**（`ThemeCrossFade` 之下重建）。播放器若改成同样写法即可对齐。

---

## 4 能力矩阵（已连接 / 部分 / 未连接）

| 能力 | 状态 | 依据 |
| --- | --- | --- |
| 播放 / 暂停 | ✅ 已连接 | `:525-531` |
| 拖动 seek | ✅ 已连接 | `:605` |
| 倍速 | ✅ 已连接 | `:287`、`:296`、`:313` |
| 音量（播放器级） | ✅ 已连接 | `:619` |
| 进度/缓冲/时长数值 | ✅ 已连接 | `:264-270`、`:424-427` |
| 初始化状态 | ✅ 已连接 | `:358`、`:369`、`:620` |
| 失败状态 | ⚠️ 部分 | `:380-384`，无 UI |
| 缓冲中状态 | ❌ 未连接 | `isBuffering` 仅日志 |
| 播放结束 | ❌ 未连接 | 无判断、无下一集 |
| 片名/集数/线路/剧集切换 | ✅ 已连接 | `detail_view.dart:331-351`、`player_view.dart:143-165` |
| 播放地址（普通/quark/quarkown） | ✅ 已连接 | `catvod_repository.dart:758-771` |
| RouteContext 参与取数 | ❌ 未连接（仅日志/历史） | `:91`、`:158-159` |
| 选集当前集高亮 | ❌ 未连接 | `:557-558` |
| 主题色（强调/选中） | ❌ 未连接 | 硬编码颜色 |
| 字体/形状/尺寸 | ✅ 已连接 | `AppTextStyle`/`AppShape`/`AppRadius` |
| 原型 → 真实播放 | ❌ 未连接（设计如此） | `proto_*` 无 controller |

---

## 5 假按钮与演示数据清单

| 类别 | 清单 |
| --- | --- |
| 死控件（无调用方） | `_ProgressBar`（`:907-975`）、`_cycleSpeed`（`:536-543`）、`_BufferedTrackShape.paint`（`:1174-1205`，只画底轨不画缓冲段） |
| 语义不实 | 「充满」比例档（`:277-283`、`:622`）→ 与「自适应」等价 |
| 重复控件 | 底栏两个完全相同的播放/暂停按钮（`:798-806`、`:854-862`） |
| 无 UI 的状态 | `isBuffering`、播放结束 |
| 演示数据 | `protoDemoVod()`（`proto_model.dart:44-61`）：片名「巨蟒博尤纳」、8 条线路、12 集；`ProtoPlayback`（`:73-137`）初始 12:40 / 1:48:12、缓冲 1:48，全部写死 |
| 演示状态切换器 | `_ReviewPanel`（`proto_player_page.dart`）可强制 初始化/缓冲中/播放中/已暂停/播放结束/播放失败，仅调试用 |

---

## 6 比例变化原因（逐项）

### 6.1 视频画面比例（16:9 / 4:3 / 自适应 / 充满）

- 计算依据：`_controller.value.aspectRatio`（真实媒体元数据，`:622`）。
- 手动档位：`:272-281` `_setAspect`，1→`16/9`、2→`4/3`、其余→`null`。
- **缺陷**：index 3「充满」也返回 `null`，与「自适应」同义（无 `BoxFit.cover` 逻辑）。

### 6.2 播放窗口布局比例

- 生产播放器：`Scaffold` + `Stack` + `Center(AspectRatio)`（`:619-626`），**没有窗口断点**，宽高比只由视频比例决定。
- 竖屏进入播放器时会 `SystemChrome.setPreferredOrientations([landscapeLeft, landscapeRight])`（`detail_view.dart:335-338`），因此生产播放器基本运行在横屏。

### 6.3 Fold6 四态断点（**设计假设，非实测依据**）

原型 `ProtoWindow.of(Size, {folds})`（`proto_window` 逻辑在 `proto_tokens.dart`）：

```
isLandscape = size.width >= size.height
ratio = max(w,h)/min(w,h)
if (isLandscape && ratio >= 2.0) -> foldedLandscape
if (!isLandscape && w >= 1000)   -> unfoldedPortrait
if (isLandscape && ratio < 2.0)  -> unfoldedLandscape
else                              -> foldedPortrait
```

**依据说明**：`ratio >= 2.0` 与 `w >= 1000` 是为区分「折叠外屏 / 展开内屏」设定的经验阈值，未与三星官方窗口尺寸类（window size class）或 `WindowMetricsCalculator` 对齐。UI-2B 若要定稿，必须改为读取真实 `MediaQuery` / `DisplayFeature` 并记录设备实测值。

### 6.4 侧栏宽度

`railWidthFor(width)`：`<800 → 0`、`800–999 → 360`、`1000–1199 → 380`、`≥1200 → 400`。
铰链避让：仅识别**竖向** `DisplayFeature`（`f.bounds.width < size.width*0.4 && height > size.height*0.6`），左右可用宽度不足时收回侧栏。
实测：1067dp → 380dp；1295dp → 400dp（`UI1_D_*`、`UI1_D2_*`）。

### 6.5 控制层尺寸

`PlayerTokens`：`touchPrimary 56`、`timelineHeight 38`、`gutter 20`、圆角 28/20/999/16；动画 200/280/340ms。全部是设计常量，**不从 `MediaQuery.textScaler` 推导**——UI-2B 需要补大字体适配。

---

## 7 当前工作区代码变更清单

```
HEAD           : bf4f5a7 feat(ui-1): cinema-expressive player prototype final revision
git status     : 本轮审计期间保持干净；本文件是唯一新增（未跟踪）项
git diff --stat: 空
```

本轮（UI-2A 审计）只新增本文档，**未触碰任何 `lib/` 与 `android/` 源码**。

---

## 8 证据索引

| 结论 | 文件:行 |
| --- | --- |
| 唯一 controller 创建 | `lib/ui/player/player_view.dart:328`、`:344-347` |
| 初始化 / 失败 | `:358`、`:369`、`:380-384` |
| 播放暂停 | `:525-531`、`:798-806`、`:854-862` |
| seek（手势 / 滑杆 / 续播） | `:605`、`:790-794`、`:371` |
| 倍速 | `:287`、`:296`、`:313` |
| 音量 | `:619`、`:455-461` |
| 进度/缓冲数值 | `:264-270`、`:424-427` |
| 比例档位 | `:272-281`、`:622` |
| 选集面板 | `:557-558` |
| 历史写入 | `:143-161` |
| 业务取数 | `lib/catvod/catvod_repository.dart:758-771` |
| 详情页交接 | `lib/ui/detail/detail_view.dart:331-351` |
| 主题装配 | `lib/app.dart:33-74` |
| 动态取色 | `lib/theme/dynamic_accent.dart:14`、`:28-34` |
| 播放器主题使用 | `lib/ui/player/player_view.dart:879` |
| SnapSheet 主题 | `lib/ui/snap_sheet.dart:823-824` |
| 原型演示数据 | `lib/dev/player_proto/proto_model.dart:44-61`、`:116-137` |

---

## 9 待决事项（需人工确认后才能进 UI-2B）

1. **缓冲/结束状态**要不要补真实驱动（`isBuffering` + 结束检测 + 下一集），这属于播放行为改动，需要单独授权。
2. **RouteContext 是否应参与取数校验**（当前只写日志与历史），涉及与 `RouteCore` 的握手边界。
3. **「充满」档位**是补 `BoxFit.cover` 还是删除该档。
4. **Fold 断点**是否改用官方窗口尺寸类，需要先定「以真实铰链数据为准」的口径。
5. **播放器配色**要不要切到 `colorScheme`（动态色强调 + 石墨中性），这是 UI-2B 的核心改造点。
