# PLAYER-FONGMI-587 功能迁移实施规划

> 阶段：规划（只读核查）。本文件不产生任何生产代码改动。
> 基线：`main @ d0ea0af`；实验分支 `proto/media3-engine @ 6466cf1`（未合并）。
> 依据：`docs/PLAYER_FONGMI_587_AUDIT.md`（P0 审计）、`docs/PLAYER_FONGMI_587_P1_ARCHITECTURE.md`（P1 架构与底座实测）。
> 设备：SM-W9025（`RFCX61NMQQM`），生产包 16,933,991 B / `7A61B312…A80E`。

---

## 0. 结论摘要

1. **现有播放器（video_player 2.14.1 + video_player_android 2.12.2 + Media3 1.9.2）的能力比 P0 审计时估计的强**：音频轨、视频轨的**读取与切换 Dart 侧已完全暴露**（P1 实测），当前「更多」面板里「音轨 / 字幕 / 解码方式：未知——内核未提供接口」中，**只有音轨与视频轨这一条是错的**，需要更正并接入（分类 A）。
2. **真正需要原生扩展（B）的是四类**：字幕轨选择与样式渲染、解码方式选择、预加载、解码器信息；它们共同的根因是 `video_player_android` 把 `ExoPlayer` 完全封在插件内部（`TextureVideoPlayer.java:56-84`），只透出 7 种事件与少量控制方法。
3. **需要独立模块（C）的是三件**：弹幕、外挂字幕解析/渲染、投屏（DLNA/Cast）。三者都不应该塞进播放内核。
4. **明确不做（D/E/F）**：MPV 引擎（本阶段不引入）、碟片菜单与特殊容器菜单（E：受格式与内核限制）、FongMi 定制 Media3 的私有 API（严禁）。
5. **第一个可安全开工的批次是「纯 Flutter 层、零内核改动」的 9 项**（见 §8），做完即可让「基础播放控制 + 控制面板」两组功能真机可用，且不触碰内核、不触碰夸克链路、不触碰折叠屏逻辑。

---

## 1. 现状核查：`main @ d0ea0af` 真实代码能力

### 1.1 播放内核对外 API（`lib/ui/player/controller/player_facade.dart`）

| 方法 | 行号 | 底层 | 说明 |
| --- | --- | --- | --- |
| `initialize()` | `:33` / `:74` | `VideoPlayerController.networkUrl(...).initialize()` | 唯一建实例入口，headers 直传 |
| `play() / pause()` | `:35` `:37` | 直接转发 | — |
| `seekTo(Duration)` | `:39` | 直接转发 | — |
| `setPlaybackSpeed(double)` | `:41` | 直接转发 | — |
| `setVolume(double)` | `:43` | 直接转发 | UI 未接入 |
| `setAspectMode(PlayerAspectMode)` | `:46` | 纯 UI 层（`FittedBox`/`AspectRatio`） | 不碰内核 |
| `dispose()` | `:48` | 直接转发 | — |

`enum PlayerAspectMode { auto, ratio16x9, ratio4x3, fill }`（`:16`），标签 `kAspectLabels = ['自适应','16:9','4:3','充满']`（`player_view.dart:62`）。

### 1.2 播放状态（`lib/ui/player/controller/player_snapshot.dart`）

字段：`isInitialized / isPlaying / isBuffering / position / bufferedPosition / duration / playbackSpeed / volume / errorDescription / aspectRatio / size`。
**缺**：`isCompleted`、轨道列表、解码器、HDR、网络速率 —— 后三项内核也没有。

### 1.3 已实现并真机通过的 UI 能力

| 能力 | 位置 | 证据 |
| --- | --- | --- |
| 播放/暂停、进度条、±10 s、手势 | `widgets/player_center_controls.dart:30`（`replay_10`）、`widgets/player_gesture_layer.dart` | UI-2C 起多轮真机 |
| 画面比例 4 档 | `panels/player_option_sheets.dart:98-115` | 同上 |
| 播放速度 7 档 `[0.5,0.75,1,1.25,1.5,2,3]` | `panels/player_option_sheets.dart:35`、`:117-132` | 同上 |
| 锁定控制层 | `panels/player_option_sheets.dart:144-154`（`locked`） | 同上 |
| 方向三态 + 合盖横屏 | `controller/player_orientation.dart`、`widgets/player_bottom_controls.dart`（`自动/锁定/横屏/竖屏`） | UI-2C-6-R1 真机 |
| 选集 + 线路切换 | `panels/player_library_panel.dart`、`player_view.dart:176 _switchTo(flag, episode)` | SOURCE-03-B 真机 |
| 下一集（手动） | `widgets/player_stage.dart` `_nextEpisode` / `_playNext()` | 代码在；真机未逐项验收 |
| 重播（结束态） | `widgets/player_ended_view.dart:55` `TextButton('重播')` | 同上 |
| 错误页 + 动作按钮 | `widgets/player_error_view.dart`（`actionLabel/onAction`） | SOURCE-01 夸克授权真机 |
| 历史续播 | `lib/providers/history_providers.dart`、`player_view.dart:201` | SOURCE-03-B-H / C-R1 真机 |
| 能力信息（主机/时长/画面比/已缓冲） | `panels/player_option_sheets.dart:194-217` | — |

### 1.4 明确不存在的能力（全仓命中 0）

`pictureInPicture`、`decoder`、`danmaku`、`preload` —— 全仓 0 命中；`repeat` 在 `lib/ui/player/**` 为 0。

---

## 2. 实验分支 `proto/media3-engine @ 6466cf1` 核查

| 项 | 状态 |
| --- | --- |
| `Media3Probe.run(context, url)` 建/释 ExoPlayer | **已真机验证**（`P1PROBE create ok` → `done`） |
| 真实 URL 播放、seek、轨道读取 | **未验证**（拿不到有效直链，`no-url: engine-only mode`） |
| `setLoadControl` / `setBufferDurationsMs` / `setTrackSelectionParameters` / `Tracks.Group.getTrackGroup()` | **编译不通过**：app 模块对 `@UnstableApi` 不可见（`Unresolved reference`） |
| `media3-exoplayer:1.9.2` 显式依赖 | 已在分支 `android/app/build.gradle.kts` 加入 |

**这条结论决定 Phase 2/3 的前置条件**：任何 B 类功能落地之前，必须先解决 `@UnstableApi` 可见性问题（候选：`android.buildFeatures` + `@OptIn(markerClass = UnstableApi.class)` 注解、或在 `gradle.properties`/`lint` 侧放开；具体方案要在分支里逐个试，不动生产）。**这是 P2 的第一个技术卡点，而不是写 UI。**

---

## 3. 分类口径

- **A 可直接实现**：现有内核 API 足够，只写 Dart 层（UI + 业务接入 + 持久化）。
- **B 需原生 Media3 扩展**：video_player 封装不开放，需要 MethodChannel/EventChannel + 原生 ExoPlayer/MediaCodec。
- **C 需独立模块**：与内核解耦的子系统（弹幕、字幕渲染、投屏）。
- **D 需其他播放引擎**：Media3 无法胜任或成本不合理（MPV 专有能力）。
- **E 受内容或协议限制**：依赖特定容器/服务端/授权（碟片菜单、杜比视界等）。
- **F 暂不实现**：写明原因，需求不删除。

---

## 4. 完整迁移矩阵

### 4.1 基础播放控制

| # | 功能 | 分类 | FongMi 5.8.7 位置 | M3CatVod 位置 / 需新增 | 原生 | UI 入口 | 验收方法 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 播放 / 暂停 | A | `player/PlayerManager.java`（`play/pause/toggle`） | `player_facade.dart:35/37` + `player_center_controls.dart` | 否 | 中央按钮 / 双击 | 点按后 `isPlaying` 翻转，画面随动 | 已实现·真机通过 |
| 2 | 下一集 | A | `PlaybackService` + `VodPlaybackController` | `player_stage.dart` `_playNext()` | 否 | 底部「下一集」/结束页 | 切到真实下一集，标题与进度更新 | 已实现·待逐项真机 |
| 3 | 上一集 | A | 同上 | **需新增** `_playPrev()`（按 `_groups` 索引 −1） | 否 | 底部「上一集」 | 同上，首集时按钮禁用 | 未开始 |
| 4 | 进度拖动 | A | `ProgressLayout` + `seekTo` | `player_gesture_layer.dart` + `seekTo` | 否 | 进度条拖拽 | 松手后 `position` 跳到目标 | 已实现·真机通过 |
| 5 | 快进 / 快退 | A | `PlayerManager.seekTo/setSpeed` | `player_center_controls.dart`（±10 s） | 否 | 中央左右按钮 / 双击 | `position ±10 s` | 已实现·真机通过 |
| 6 | 播放速度 | A | `PlayerManager.setSpeed`、`SpeedSettingPanel` | `player_option_sheets.dart:35/117` + `setPlaybackSpeed` | 否 | 更多 → 播放速度 | 选 1.5x 后 `playbackSpeed==1.5`，声画同步 | 已实现·真机通过 |
| 7 | 重新播放 | A | `PlayerManager.replay(long)` | `player_ended_view.dart:55`、`onReplay` | 否 | 结束页「重播」 | 从 0 起播 | 已实现·待真机 |
| 8 | 刷新播放源 | A | `PlaybackIntent.Refresh` / `ErrorAction.REFRESH` | `player_view.dart:140 ref.invalidate(playerProvider(query))` + 站源重新解析 | 否 | 错误页「重试」/ 更多 → 刷新 | 重新取播放地址并起播，日志出现新的 `media.resolve` | 部分（仅夸克授权路径在用） |
| 9 | 循环播放 | A | `PlayerManager.setRepeatOne` | **需新增**：单集循环 = `completed` → `seekTo(0)+play`；列表循环留上层 | 否 | 更多 → 循环（关/单片/列表） | 播完自动回 0 或下一集，设置持久化 | 未开始（`repeat` 全仓 0） |
| 10 | 进度与时长显示 | A | `ProgressLayout` | `player_bottom_controls.dart` | 否 | 底部左右 | 与 `position/duration` 一致 | 已实现·真机通过 |

### 4.2 播放器控制面板

| # | 功能 | 分类 | FongMi 位置 | M3CatVod 位置 / 需新增 | 原生 | UI 入口 | 验收 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 11 | 播放器锁定 | A | `PlaybackActivity.lock` | `player_option_sheets.dart:144`、`locked` | 否 | 更多 → 锁定 / 底部「锁定」 | 锁定后控制层不响应点击，仅解锁可点 | 已实现·待真机 |
| 12 | 横竖屏与方向 | A | `PlaybackOrientation` | `controller/player_orientation.dart`、底部三态 | 否 | 右下角三态循环 | 三态切换正确，合盖锁横屏 | 已实现·真机通过（UI-2C-6-R1） |
| 13 | 控制栏显示/隐藏 | A | `PlaybackActivity.setScrubbing` 等 | 舞台点击切换 | 否 | 单击画面 | 淡入淡出且不误触 | 已实现·真机通过 |
| 14 | 播放引擎选择（EXO/MPV） | **D / F** | `PlayerEngineDialog`、`PlayerEngine.Type{EXO,MPV}` | 需 `PlayerEngine` 抽象（P1 已设计） | 是（新引擎） | 暂无入口 | — | **F：本阶段只保留 `PlayerEngine` 抽象位，不接 MPV**（原因：MPV 需整套 libmpv 依赖与音频输出链路，与「优先官方 Media3」的产品决策冲突） |
| 15 | 解码方式选择（硬解/软解/自动） | **B** | `ExoPlayerSession` + `DefaultRenderersFactory.setMediaCodecSelector`、`DecoderSettingPanel` | 需 `NativeMedia3Engine` + MethodChannel `setDecoderMode(int)` | 是 | 更多 → 解码方式 | 切换后 `CodecInfo` 变化（日志/媒体信息可见），画面继续 | 未开始（受 §2 `@UnstableApi` 阻塞） |
| 16 | 画面比例/原始比例 | A | `PlayerManager` + `AspectRatioFrameLayout` | `player_facade.dart:16`、`player_option_sheets.dart:98` | 否 | 更多 → 画面比例 | 4 档切换即时生效 | 已实现·真机通过 |
| 17 | 播放线路切换 | A | `TrackDialog` / `VodPlaybackController` | `player_view.dart:176 _switchTo` + `player_library_panel.dart` | 否 | 选集 → 线路 | 切线路后信息区与选集数更新 | 已实现·真机通过（UI-2C-6） |
| 18 | 选集与选线面板 | A | `PlaybackContentPanel` | `player_library_panel.dart` | 否 | 底部「选集」 | 面板可滚动、点击即切 | 已实现·真机通过 |

### 4.3 音视频与字幕

| # | 功能 | 分类 | FongMi 位置 | M3CatVod 位置 / 需新增 | 原生 | UI 入口 | 验收 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 19 | 音轨读取 | **A** | `PlayerManager.getCurrentTracks` / `TrackDialog` | **需接入** `VideoPlayerController.getAudioTracks()`（`video_player` 2.14.1 `:1014`） | 否 | 更多 → 音轨 | 真机 mkv/mp4 列出 ≥1 轨，语言标签正确 | 未开始（当前面板写「内核未提供」，**该结论需更正**） |
| 20 | 音轨切换 | **A** | 同上 | `selectAudioTrack(String)`（`:1033`） | 否 | 同上 | 切换后 `AudioTrack` 事件变化、声音切轨 | 未开始 |
| 21 | 视频轨读取/切换 | **A** | `TrackDialog` | `getVideoTracks()`/`selectVideoTrack(VideoTrack?)`（`:1082`/`:1104`） | 否 | 更多 → 视频轨 | 多清晰度样本可切，画面变化 | 未开始 |
| 22 | 内嵌字幕读取与切换 | **B** | `SubtitleController`、`TrackDialog` 字幕组 | 需原生：Media3 `TrackSelector` 字幕组 + EventChannel 上报 | 是 | 更多 → 字幕 | 带内嵌字幕样本可列出并切换 | 未开始 |
| 23 | 外挂字幕加载 | **C**（依赖 B 的渲染/或纯 Dart 渲染） | `SubtitleController` + `LocalSubtitleScanner` | 新增 `lib/player/subtitle/subtitle_manager.dart` | 否（若自绘）/ 是（若交给 ExoPlayer） | 更多 → 字幕 → 本地文件 | 选本地 SRT 后 1 s 内出字幕 | 未开始 |
| 24 | 字幕样式（大小/位置/颜色） | **C** | `SubtitleView` + `SubtitleStyle` | 自绘 Flutter 字幕层（`subtitle_overlay.dart`）+ `PlayerSettings` | 否 | 更多 → 字幕样式 | 三档字号/两档位置/颜色即时生效并持久化 | 未开始 |
| 25 | 弹幕（显示/隐藏/同步/设置） | **C** | `ui/danmaku/*`、`player/danmaku/*`、`DanmakuEngine` | 新增 `lib/player/danmaku/`（轨道分配、滚动渲染、`DanmakuSettings`） | 否（Flutter 自绘） | 更多 → 弹幕 | 有弹幕源时滚动不重叠，关闭即隐藏，透明度/字号可调 | 未开始（全仓 `danmaku` 0 命中） |

### 4.4 智能播放

| # | 功能 | 分类 | FongMi 位置 | M3CatVod 位置 / 需新增 | 原生 | UI 入口 | 验收 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 26 | 片头跳过 | A | `PlayerManager.canSetOpening/isEndingManaged`、`setting/PlayerSetting` | 新增 `PlayerSettings.opening(seconds)` + 起播/跨集 `seekTo` | 否 | 更多 → 跳过片头（秒数） | 设 90 s 后起播直接落在 90 s | 未开始（`skipIntro` 仅 dev 原型） |
| 27 | 片尾跳过 | A | 同上 | 同上（`ending`） | 否 | 更多 → 跳过片尾 | 到片尾前 N 秒自动结束/下一集 | 未开始 |
| 28 | 跳过片段配置 | A | `PlayerSetting` | `PlayerSettings`（全局默认 + 单片覆盖） | 否 | 更多 → 跳过设置 | 退出重进保持 | 未开始 |
| 29 | 下一集自动播放 | A | `VodPlaybackController` 自动续播 | 需在 `player_snapshot` 增 `isCompleted`（`VideoEventType.completed` 已存在）+ `PlaybackCoordinator` | 否 | 更多 → 自动下一集 | 播完自动切下一集并写历史 | 未开始 |
| 30 | 播放预加载 | **B** | `DefaultPreloadManager`、`PlayerManager.preload` | 需 `NativeMedia3Engine`（`source/preload/DefaultPreloadManager$Builder` 在 1.9.2 类库中存在） | 是 | 无需入口（策略项） | 切下一集时首帧 < 1 s | 未开始·**风险高**（见 §6：夸克带宽已被证封顶 300–500 KB/s，预加载会抢占正在播放的流） |
| 31 | 播放失败重试 | A | `ErrorAction{RECOVERED, REFRESH, FATAL}` | `player_view.dart` 错误页 + 重试一次 | 否 | 错误页「重试」 | 失败后点重试重新取地址；连续失败给出可读文案 | 部分（重试按钮在错误页已存在；**错误文案仍是 Media3 裸文案**，见 §7 缺陷 D-1） |
| 32 | 线路失效后恢复/重新解析 | A（站源）/ A（夸克直链） | `PlayerEngine.handleError` → `REFRESH` | 站源：`playerProvider` 重新 resolve；夸克：`QuarkTvAuth.playUrl` 重取 | 否 | 自动 + 错误页 | 直链过期后自动重取并续在原位置 | 未开始（当前只有手动重试） |
| 33 | 画中画 PiP | **B** | `PlaybackActivity` PiP 支持 | 需原生 `PictureInPictureParams` + Flutter 纹理保持 | 是 | 更多 → 画中画 | 退到后台出现 PiP 小窗，返回原位续播 | 未开始 |
| 34 | 后台播放 | **B** | `PlaybackService`（MediaLibrarySession） | 需 `media3-session`（**本机缓存不存在**，必须联网取依赖）+ 前台 Service | 是 | 无需入口 | 息屏/切后台音频不断 | 未开始·依赖风险 |
| 35 | DLNA / 投屏 | **C** | `ui/dialog/` 投屏相关 | 独立模块：`media3-cast`（缓存不存在）或 DLNA 发现库 | 是 | 更多 → 投屏 | 同网段设备可见并能播 | 未开始·**建议独立立项** |

### 4.5 高级播放能力

| # | 功能 | 分类 | FongMi 位置 | M3CatVod 位置 / 需新增 | 原生 | UI 入口 | 验收 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 36 | 媒体信息展示 | A | `PlaybackLog`、`PlayerManager.getPlaybackLog` | `player_snapshot` 扩字段 + 更多面板「媒体信息」页 | 否 | 更多 → 媒体信息 | 显示容器/分辨率/码率/轨道数 | 部分（现有 4 项只读信息） |
| 37 | 解码器信息 | **B** | `ExoPlayerSession` + `CodecInfo` | 需原生上报 `MediaCodec` 名称/是否硬解 | 是 | 更多 → 解码器 | 与 `dumpsys media.codec` 对得上 | 未开始 |
| 38 | 缓冲状态与网络状态 | A（缓冲）/ B（请求级网络） | `PlaybackLog` | A：`bufferedPosition` 已有；B：请求级速率需原生 `TransferListener`（P3.6-A 已做过一次性探针） | 部分 | 更多 → 状态 | 缓冲百分比与实测一致 | 部分 |
| 39 | 播放错误分类与可读提示 | A | `ExoErrorMessageProvider` | `lib/ui/player/widgets/player_error_view.dart` + 错误码映射表 | 否 | 错误页 | 每类错误有中文解释与可执行动作 | **缺陷待修**（D-1） |
| 40 | 遥控器操作 | A（部分） | `PlaybackDialogFocus`、`ui/custom/PlaybackButtonsView` | Flutter `Shortcuts/Actions` + `Focus` | 否 | 全局按键 | 模拟 DPAD 能走完播放/暂停/seek/选集 | 未开始（需 TV 形态验证） |
| 41 | 碟片菜单 / 章节 / 版本 | **E** | `ChapterDialog`、`EditionDialog`、DiscMenu | 需容器章节解析（Matroska chapters）+ 定制内核 | 是 | — | — | 未开始·**E：受媒体格式与服务端限制**；碟片菜单进一步属 **F**（需定制 Media3，严禁引入） |
| 42 | 杜比视界 / HDR 直通 | **E** | `PlayerEffect` | 设备与内容双重限制 | 是 | — | — | 未开始·E（本机无 HDR 内容与能力接口） |

---

## 5. 阶段实施计划

### Phase 1｜基础功能落地（纯 Dart，零内核改动）

**目标**：基础播放控制 10 项 + 控制面板 18 项里的 A 类全部真机可用。

| 工作 | 文件 | 依赖 | 风险 |
| --- | --- | --- | --- |
| P1-01 `PlaybackCoordinator`（选集/切线/自动下一集/重试的唯一入口） | 新增 `lib/player/playback_coordinator.dart` | 无 | 中：要把现有 `player_stage.dart` 里的 `_playNext`/`_switchTo` 收敛进去，容易碰坏 UI-2C 已验收交互 → **先加旁路，不改现有调用** |
| P1-02 `PlayerSettings`（全局/单片/会话三层 + 持久化） | 新增 `lib/player/player_settings.dart`；读 `shared_preferences` | `shared_preferences` 已有 | 低 |
| P1-03 上一集 / 循环 / 自动下一集 | `player_stage.dart`、`player_snapshot.dart`（加 `isCompleted`） | 无 | 中：`completed` 事件映射要真机验证 |
| P1-04 音轨 / 视频轨接入 + 更正面板文案 | `player_option_sheets.dart`、新增 `lib/player/track_selector.dart` | `video_player` 2.14.1 已支持 | 中：`selectAudioTrack` 需真机验证（尤其是 mkv 多音轨） |
| P1-05 错误文案中文化（修 D-1） | `player_error_view.dart`、新增 `lib/player/playback_error_mapper.dart` | 无 | 低 |
| P1-06 跳过片头/片尾 + 配置 | `player_settings.dart`、`player_view.dart`（起播/跨集 seek） | 无 | 低 |
| P1-07 刷新/重试统一 | `player_view.dart`、`playback_coordinator.dart` | 无 | 中：与 `playerProvider` 的 `invalidate` 语义要一致 |
| P1-08 设置项真机验收脚本 | `test/player_settings_test.dart` 等 | `flutter test` | 低 |

**验收**：§7 八条 + 真机证据（截图 + `source_03_b.log` 片段）。
**不触碰**：`player_facade.dart` 的内核调用、`video_player` 依赖、夸克链路、折叠屏方向逻辑。

### Phase 2｜高级媒体能力（需要先解 §2 卡点）

前置：在 `proto/media3-engine` 分支解决 `@UnstableApi` 可见性，并用真实直链跑通「创建 → 播放 → seek → 轨道 → 释放」。

| 工作 | 分类 | 关键点 |
| --- | --- | --- |
| P2-01 内嵌字幕轨道（读/切） | B | `TrackSelector` 字幕组 + EventChannel 上报；**不引入定制 Media3** |
| P2-02 外挂字幕（SRT/ASS 基础） | C | 自绘 Flutter 字幕层，避免依赖 `media3-ui` 1.9.2（缓存缺失） |
| P2-03 字幕样式 | C | 字号/位置/颜色/描边，存 `PlayerSettings` |
| P2-04 媒体信息 / 解码器信息 | B | `MediaCodec` 只读查询，不做切换（切换在 P3） |
| P2-05 弹幕引擎 | C | 轨道分配 + 滚动层，独立于内核 |

### Phase 3｜智能播放

| 工作 | 分类 | 关键点 |
| --- | --- | --- |
| P3-01 解码方式切换（硬/软/自动） | B | `DefaultRenderersFactory` + `MediaCodecSelector`；切换需重建实例并保位 |
| P3-02 直链过期自动重解析 | A/B | 站源走 `playerProvider`；夸克走 `playUrl`；失败切下一线路（对应 FongMi `ErrorAction.REFRESH`） |
| P3-03 预加载 | B | **必须先做带宽判定**：P3.6-A/P3.7 已证夸克单流 ~50 KB/s、总量封顶 300–500 KB/s，预加载大概率恶化体验 → 默认关闭、按线路白名单开启 |
| P3-04 缓冲策略四档 | A/B | 现有 `video_player` 只暴露 `backBufferDurationMs`；target buffer 需原生 → 先做「回缓冲」一档，其余留 B |

### Phase 4｜系统级能力

| 工作 | 分类 | 关键点 |
| --- | --- | --- |
| P4-01 PiP | B | `enterPictureInPictureMode` + 纹理保持 |
| P4-02 后台播放 | B | `media3-session` 需联网取依赖 + 前台 Service；**与 Flutter 纹理生命周期冲突需单独立项** |
| P4-03 投屏 / DLNA | C | 独立模块，先做发现与设备列表 |
| P4-04 遥控器全量操作 | A | `Shortcuts/Actions` + 焦点环 |
| P4-05 章节/碟片菜单评估 | E/F | 只做只读评估，不实现 |

---

## 6. 关键风险

| 风险 | 说明 | 处置 |
| --- | --- | --- |
| R-1 `@UnstableApi` 不可见 | `proto/media3-engine` 分支已实测编译失败 | Phase 2 前置；先在分支解决，不动生产 |
| R-2 `media3-session` / `media3-cast` / `media3-ui 1.9.2` 缓存缺失 | 本机 Gradle 缓存只有部分制品 | 需要联网拉依赖；离线环境视为 BLOCKED |
| R-3 夸克带宽天花板 | P3.6-A 实测媒体流 50.1 KB/s（需求 5%）；P3.7 多路最好 507 KB/s（需求 58.7%） | 预加载默认关闭；功能验收一律用巴士动漫直链样本，不用夸克大码率片 |
| R-4 现有 UI 已验收 | UI-2C-6 / UI-2C-6-R1 的折叠屏与面板交互不得回退 | 新增入口一律加在「更多」面板与底部栏既有空位，不改既有交互 |
| R-5 只用 video_player 一条路 | 字幕/解码/PiP/后台都要原生 | 走 `NativeMedia3Engine` 旁路，**不替换**现有引擎（`PlayerEngine` 接口位已在 P1 设计） |
| R-6 设置持久化污染 | 全局设置写到一半崩溃会留下脏值 | 单键写入 + 默认值兜底 + 单测覆盖 |

---

## 7. 已知缺陷（迁移过程中顺手修）

- **D-1 播放阶段错误文案是 Media3 裸文案**：真机实测显示 `Video player had error wx: Source error`，`SOURCE-03-B-H` 的中文友好提示只在「解析失败」分支生效。修法：`PlaybackException.errorCode` → 中文映射（`ERROR_CODE_IO_BAD_HTTP_STATUS` 等），落在 `player_error_view.dart`，属 A 类。
- **D-2 「更多」面板能力文案错误**：音轨/字幕/解码三行都写「内核未提供接口」，其中**音轨与视频轨实际已可用**，需在 P1-04 一并更正为真实状态。
- **D-3 `setVolume` 有 API 无入口**：`player_facade.dart:43` 已实现，UI 未接。

---

## 8. 第一批可安全实施清单（建议立即批准）

零内核改动、零依赖变更、不碰夸克与折叠屏，全部 A 类：

1. 上一集（`_playPrev`）。
2. 单集循环 + 自动下一集（`isCompleted` 映射）。
3. 音轨读取/切换接入 + 面板文案更正（含 D-2）。
4. 视频轨读取/切换接入。
5. 错误文案中文化（D-1）。
6. 跳过片头/片尾 + 秒数配置。
7. `PlayerSettings` 持久化骨架（全局/单片/会话）。
8. 刷新/重试统一入口（`PlaybackCoordinator` 旁路）。
9. 音量入口（D-3，顺手）。

**共同验收**：§7 八条 + 真机截图与 `source_03_b.log` 片段；不新增任何「只有按钮没有功能」的入口。

---

## 9. 本阶段声明

- 本文件为**规划文档**：未修改任何生产代码、未合并 `proto/media3-engine`、未重建 APK。
- 所有「已实现」标注均基于 `main @ d0ea0af` 的源码位置 + 此前真机证据；凡未做真机验收的写「待真机」，未写的写「未开始」。
- 凡标 B 的项，均以「`@UnstableApi` 可见性解决 + 原生直链真机跑通」为开工前提；未通过前不写 UI。
