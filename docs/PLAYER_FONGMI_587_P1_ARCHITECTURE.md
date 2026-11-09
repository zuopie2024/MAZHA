# PLAYER-FM-587-P1：播放器架构与原生 Media3 可行性验证

> 阶段：P1（架构设计 + 只读审计 + 独立分支验证原型）
> 基线：`main` @ `a822a11`（P0 审计）
> 实验分支：`proto/media3-engine` @ `6466cf1`（**未合并**）
> 生产代码：**零改动**（`main` 工作区 clean）
> 生产 APK：`C7F4F419C705490E5D0369E8BBE6BF5FC9D7235829258FE3822031B6BB559804`（16,933,991 B，回滚后重建校验一致）
> 实验 APK：`2B4673855A2852AF68D72DBE990B39008A91FC71CF5ED9ECD0561E5160A60FEC`（16,938,903 B）

---

## 0. 结论摘要

1. **底座事实**：M3CatVod 用 `video_player 2.14.1`（Dart）+ `video_player_android 2.12.2`（Android）+ **官方 Media3 1.9.2**。播放器实例由插件在 `TextureVideoPlayer.create(...)` 的 lambda 里创建，**应用层拿不到实例、也拿不到 Builder**。
2. **能力边界（推翻 P0 的部分结论）**：`video_player 2.14.1` **已经暴露音轨与视频轨选择**（`getAudioTracks/selectAudioTrack/isAudioTrackSupportAvailable`、`getVideoTracks/selectVideoTrack/isVideoTrackSupportAvailable`），Android 侧对应 `VideoPlayer.java:180/219/270/322`。**没有**字幕轨、解码器、LoadControl、错误码、轨道变更事件。
3. **官方 Media3 1.9.2 本机可用面已核实**：`media3-exoplayer` 的 `classes.jar` 里存在 `DefaultRenderersFactory`、`DefaultLoadControl$Builder`、`source/preload/DefaultPreloadManager$Builder`；**`media3-session` 与 `media3-cast` 不在依赖/缓存里**（后台播放、投屏需新增依赖）；`media3-ui` 只有 1.4.1/1.9.0（**没有 1.9.2**，`PlayerView`/`SubtitleView` 需联网取或降版）。
4. **原型结果**：官方 Media3 引擎在本应用里**可以创建与释放**（真机日志 `create ok` → `done`）；**真实媒体播放链路 BLOCKED** —— 本轮拿不到一条稳定可用的测试直链（详见 §8）。
5. **架构结论**：可以做到"可替换内核"且不破坏现有成果 —— 用 `PlayerEngine` 抽象 + `VideoPlayerEngine`（现状）+ 未来 `NativeMedia3Engine`（直连 ExoPlayer）；但**换内核是 P3 决策点**，它决定字幕/解码器/缓冲/预加载能不能落地。

---

## 1. 现有播放器底座（只读实测）

### 1.1 分层

```
player_view.dart（UI，C/D/竖屏三态）
  └─ player_facade.dart（168 行，唯一门面）
       └─ VideoPlayerController（video_player 2.14.1）
            └─ video_player_android 2.12.2
                 └─ TextureVideoPlayer.create() → ExoPlayer.Builder → Media3 1.9.2
```

### 1.2 八个必答问题

| # | 问题 | 实测答案 |
| --- | --- | --- |
| 1 | 播放器实例在哪创建 | `video_player_android-2.12.2/.../texture/TextureVideoPlayer.java:56-84`，在 `create(...)` 的 `ExoPlayerProvider` lambda 里 `new ExoPlayer.Builder(context)`；`platformview/PlatformViewVideoPlayer.java:60-80` 同构 |
| 2 | 哪些 Media3 API 已经可访问 | Dart：`initialize/play/pause/seekTo/setPlaybackSpeed/setVolume/setLooping`、`position/duration/buffered/isPlaying/videoSize/errorDescription`、**音轨/视频轨选择**；Java 层被 `VideoPlayer` 封装，Dart 不可直达 ExoPlayer |
| 3 | 哪些能力被封装隐藏 | LoadControl（仅当 `backBufferDurationMs>0` 才设回缓冲）、RenderersFactory/MediaCodecSelector、TrackSelector 参数、字幕轨、MediaSession、错误码（只有字符串）、`TransferListener`/超时/连接池（`HttpVideoAsset.java:63` 现场 `new DefaultHttpDataSource.Factory()`） |
| 4 | 能否用现有扩展点实现 | **不能**。`VideoPlayerOptions` 只有 `mixWithOthers`（+ backBuffer）；`VideoPlayer.java:47` 的 `ExoPlayerProvider` 是 Java 测试接缝，Dart 不可注入 |
| 5 | 是否需要独立原生 Engine | **需要**（若要字幕/解码器/缓冲/预加载/PiP-Service）：必须由应用自己 `new ExoPlayer.Builder(...)` |
| 6 | 原生 Engine 如何向 Flutter 暴露状态 | `EventChannel`（状态流）+ `MethodChannel`（命令）；或 `BasicMessageChannel` 传结构化快照。事件应以"快照 diff"形式推，避免每帧回调 |
| 7 | 如何避免两个实例同时持有同一资源 | 单一 `PlayerFacade` 所有权 + 引擎切换时 `release()` 旧引擎后再 `create()`；同一 `PlayerQuery` 做互斥键（`playerProvider` 已按 query 缓存，可复用该键做"正在切换"锁） |
| 8 | 如何保持 Header/Range/夸克直链行为 | 新引擎沿用同一 `PlayerContent{url, header}` 入参；`DefaultHttpDataSource.Factory().setDefaultRequestProperties(headers)`；**不设** `setAllowCrossProtocolRedirects` 以外的任何改写；Range 由 Media3 默认行为产生，不干预（P3.7 已证 CDN 支持 206） |

补充（销毁/退出/后台/窗口）：现路径 `player_view` 在 `dispose` 时 `pause → setVolume(0) → dispose`，摘监听在前；折叠屏走 `player_window`/`player_orientation` 的窗口驱动，无强制横屏。新引擎必须复刻这条顺序，并把 `release()` 放在 `WidgetsBindingObserver.didChangeAppLifecycleState` 的 `paused` 之外（后台播放另行决策）。

---

## 2. 官方 Media3 1.9.2 能力矩阵

判定口径：**已有**=当前依赖即可用；**桥接**=可做但要自建原生通道；**自研**=官方无直接 API，需自己实现；**新依赖**=需新增官方制品；**不可**=现架构下做不到；**未验证**=本轮无真机证据。

| 功能 | 官方 API / 位置 | 判定 | 证据 |
| --- | --- | --- | --- |
| 播放/暂停/seek | `Player.play/pause/seekTo` | 已有 | Media3 1.9.2 `ExoPlayer` 在包内 |
| 倍速 | `PlaybackParameters` / `Player.setPlaybackSpeed` | 已有 | `video_player` 已透出 `setPlaybackSpeed` |
| 画面比例 | `AspectRatioFrameLayout.RESIZE_MODE_*`（media3-ui）或自绘 `FittedBox/Transform` | 已有（现为自绘） | `player_facade.dart` 的 `PlayerAspectMode` 已真实生效 |
| 音轨选择 | `TrackSelectionParameters.setOverrideForType` / `DefaultTrackSelector` | **已有（Dart 可达）** | `video_player.dart:1014/1033/1060`；`VideoPlayer.java:180/219` |
| 视频轨选择 | 同上（`TRACK_TYPE_VIDEO`） | **已有（Dart 可达）** | `video_player.dart:1082/1104/1128`；`VideoPlayer.java:270/322` |
| 字幕（内嵌轨） | `MediaItem.SubtitleConfiguration` + `DefaultMediaSourceFactory.setSubtitleParserFactory` | 桥接/新依赖 | `media3-extractor` 已在缓存（1.9.2），但 `video_player` 不暴露 |
| 字幕（外挂 SRT/ASS） | `SubtitleConfiguration`（file Uri）+ `media3-extractor` 解析 | 桥接 | ASS 需 `media3-extractor` 的 SSA 解析器；样式受限 |
| 字幕样式 | `SubtitleView.setStyle(CaptionStyleCompat)`（media3-ui） | 桥接 + `media3-ui` | 本机 `media3-ui` 无 1.9.2 |
| 解码器 | `DefaultRenderersFactory.setMediaCodecSelector` / `setEnableDecoderFallback` | 桥接 | 类存在（`DefaultRenderersFactory.class`）；`video_player` 不暴露 |
| 缓冲策略 | `DefaultLoadControl.Builder.setBufferDurationsMs(min,max,playback,afterRebuffer)` | 桥接 | `DefaultLoadControl$Builder.class` 存在；插件只在 backBuffer 时用 |
| 错误恢复 | `Player.Listener.onPlayerError` + 重建 `MediaSource` | 桥接 | 现只有 `errorDescription` 字符串 |
| 预加载 | `DefaultPreloadManager.Builder`（`source/preload/`，官方实验 API） | 桥接 | 类存在（本机 1.9.2） |
| 后台播放 | `MediaSessionService`（`media3-session`） | **新依赖（缺失）** | 缓存无 `media3-session` |
| PiP | `Activity.enterPictureInPictureMode` + `PictureInPictureParams` | 自研（Android 原生） | 平台 API，非 Media3 |
| 投屏 | `MediaRouter` / `media3-cast` | **新依赖（缺失）** | 缓存无 `media3-cast` |
| 弹幕 | 官方无 | **自研**（Flutter/原生 Canvas 渲染 + 时间轴） | 不依赖 FongMi 私有组件 |
| 片头片尾 | 无官方 API，基于 `position` 自跳过 | 自研（纯逻辑） | 现引擎即可实现 |

**结论**：官方 Media3 能覆盖"播放控制 + 轨道 + 解码器 + 缓冲 + 预加载"；缺口集中在"字幕轨 UI、后台/投屏（制品）、弹幕（自研）"。

---

## 3. PlayerFacade 设计（Dart）

```dart
abstract class PlayerFacade {
  PlayerState get state;                      // 不可变快照
  Stream<PlayerState> get states;             // 只推变化
  PlayerCapabilities get capabilities;

  Future<void> initialize(PlayerSource source, {Duration startAt});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> setResizeMode(PlayerResizeMode mode);
  Future<void> setDecoder(DecoderPreference pref);
  Future<void> selectAudioTrack(String? trackId);
  Future<void> selectVideoTrack(String? trackId);
  Future<void> selectSubtitleTrack(String? trackId);
  Future<void> setSubtitleEnabled(bool enabled);
  Future<void> setRepeatMode(PlayerRepeatMode mode);
  Future<void> setBufferPolicy(BufferPolicy policy);
  Future<void> reload();                      // 重新解析直链，不重建引擎
  Future<void> replay({Duration? from});
  Future<void> enterPictureInPicture();
  Future<void> release();
}
```

设计约束：

- `reload()` 与 `replay()` 语义分离：前者"重取地址"（走仓库层重新解析），后者"回到起点"。
- `next/previous` 不在 facade 内实现——它属于"剧集导航"，由上层（`player_view` + 仓库）负责换 `PlayerSource` 并调用 `initialize`，避免门面承担播放列表语义。
- 所有命令返回 `Future<void>`，失败抛 `PlayerException(code, message, recoverable)`，由 UI 决定"重试/换线路"。

---

## 4. PlayerState 数据结构

```dart
enum PlayerPhase { idle, initializing, ready, playing, paused, buffering, completed, error }

class PlayerState {
  final PlayerPhase phase;
  final Duration position, duration, buffered;
  final double speed;
  final PlayerResizeMode resizeMode;
  final DecoderPreference decoder;
  final TrackRef? audioTrack, videoTrack, subtitleTrack;
  final bool subtitleEnabled;
  final PlayerRepeatMode repeatMode;
  final bool locked;              // UI 锁，引擎无关
  final bool isPictureInPicture;
  final PlayerException? error;
  final MediaIdentity identity;   // quark:file:<fid> | siteKey|vodId|flag|ep
}
```

数据来源约束：每个字段必须能指向"谁写的"——`phase/position/duration/buffered` 来自引擎事件；`locked/resizeMode` 来自 UI 层；`identity` 来自仓库层。**UI 不得自行推断**。

---

## 5. PlayerCapabilities

```dart
class PlayerCapabilities {
  final String engineName;          // 'video_player' | 'media3' | 'mpv'
  final bool audioTrackSelection;   // video_player: true（已实测 API 存在）
  final bool videoTrackSelection;   // true
  final bool subtitleTrackSelection;// false（video_player 无 API）
  final bool externalSubtitle;      // false
  final bool decoderSelection;      // false
  final bool bufferPolicy;          // false（video_player 不暴露 LoadControl）
  final bool preload;               // false
  final bool pictureInPicture;      // 平台能力，与引擎无关
  final bool backgroundPlayback;    // false（无 Service）
  final bool drm;                   // false
  final bool danmaku;               // false（自研渲染层尚未立项）
  final bool casting;               // false
}
```

规则：能力值只能来自"引擎实现里的常量 + 真机实测"，不能因为"设计里有"就置 true。当前 `video_player` 引擎的 `subtitleTrackSelection/decoderSelection/bufferPolicy/preload` 必须为 **false**。

---

## 6. PlayerSettings（持久化分层）

| 层 | 内容 | 存储 |
| --- | --- | --- |
| 全局默认 | 默认倍速、默认比例、解码偏好、缓冲策略、字幕语言偏好、音轨语言偏好、循环模式、手势开关、后台播放开关 | `SharedPreferences`（沿用 `PlayerSetting`/`SettingsStore` 现有键空间） |
| 单片偏好 | 该影片上次选的线路/音轨/字幕/比例、片头片尾标记 | 复用 `subscription_health` 式键：`player_pref_<siteKey>_<vodId>` |
| 会话临时 | 当前锁定状态、临时倍速、当前 PiP | 内存，退出即弃 |

冲突规则：单片偏好 > 全局默认；会话临时 > 两者但**不写盘**。片头片尾时间以"秒"记录，绑定 `quark:file:<fid>` 或 `siteKey|vodId` 统一身份。

---

## 7. PlayerEngine 可替换架构

```dart
abstract class PlayerEngine {
  PlayerCapabilities get capabilities;
  Future<void> attach(PlayerSource source, {Duration startAt});
  Future<void> play(); Future<void> pause(); Future<void> seek(Duration p);
  Future<void> setSpeed(double s);
  Future<void> setBufferPolicy(BufferPolicy p);
  Future<void> release();
  Stream<EngineEvent> get events;   // phase/position/tracks/error
}
```

三个实现位：

- `VideoPlayerEngine`（现状，能力子集，**默认**）；
- `NativeMedia3Engine`（未来，直连 ExoPlayer + 自建 EventChannel，能力全集）；
- `MpvEngine`（**本阶段不引入**，只留接口位与"不支持"的能力声明）。

切换引擎时必须：`release()` 旧引擎 → 记录 `state.position/identity` → `attach(newSource, startAt: position)` → 由 `PlayerSettings` 恢复音轨/字幕偏好 → 校验历史键未变（夸克用 `quark:file:<fid>`，站源用 `siteKey|vodId|flag|episodeUrl`）。

---

## 8. 原型结果（`proto/media3-engine`）

### 8.1 做了什么

- 新增 `android/app/src/main/kotlin/com/m3catvod/Media3Probe.kt`：`object Media3Probe`，用 `ExoPlayer.Builder(context).build()` 建引擎，`Player.Listener` 记录 `state/isPlaying/tracks/error`，定时序列执行 `prepare+play → snapshot → pause → seekTo(30s) → release → recreate → snapshot → done`，日志写 `getExternalFilesDir(null)/p1_probe.log`。
- `MainActivity.onCreate` 加 4 行：仅当 `intent.getBooleanExtra("m3probe",false)` 为真才执行；**正式启动路径不变**。
- 分支 `android/app/build.gradle.kts` 增 `implementation("androidx.media3:media3-exoplayer:1.9.2")`（**仅实验分支**；main 无此依赖）。

### 8.2 真机结果

```
P1PROBE start url=-
P1PROBE create ok
P1PROBE no-url: engine-only mode
P1PROBE done
```

→ **引擎创建/释放 PASS**（官方 Media3 1.9.2 在本应用进程内可正常构建与销毁）。

### 8.3 BLOCKED：真实媒体播放未验证

尝试与结果：

- 旧直链（P3.7 用过）`auth_key` 已过期；
- 用临时补丁（分支内 `catvod_repository.player()` 写 `p1_url.txt`）想抓一条新直链：多次导航尝试均未真正进入播放（历史为空、站点为玩偶），文件未生成；
- 按任务书 §八「测试源不可用则停止并报告 BLOCKED，不要擅自寻找其他源」，**停止**，不采用第三方测试流。

因此原型只覆盖：**创建 / 释放**。以下 6 项仍为 **NOT_TESTED**：真实播放、暂停、seek 生效、position/duration/buffered 读数、轨道枚举、销毁重建后的位置恢复。

### 8.4 编译期发现（对能力矩阵有直接影响）

`ExoPlayer.Builder.setLoadControl(...)`、`DefaultLoadControl.Builder.setBufferDurationsMs(...)`、`DefaultTrackSelector.setTrackSelectionParameters(...)`、`Tracks.Group.getTrackGroup()` 在本工程编译期报 `Unresolved reference`（即使 `media3-exoplayer:1.9.2` 已加入依赖）。→ 说明本工程的编译类路径对 **`@UnstableApi` 面**的可见性受限，直连 Media3 前必须先解决该编译面（opt-in / 依赖收敛），这是 P3 的前置风险。

---

## 9. 夸克与站源兼容方案（八问）

| # | 问题 | 方案 |
| --- | --- | --- |
| 1 | 如何接收 URL 与 Headers | `PlayerSource{url, headers}` 由仓库层产出（现状 `PlayerContent.url/header` 不变） |
| 2 | 如何保证 Range 行为不变 | 引擎用 `DefaultHttpDataSource` 默认行为，不设 `setAllowChunklessPreparation`、不改 Range 构造；P3.7 已证 CDN 支持 206 |
| 3 | 直链失效如何处理 | `PlayerException(recoverable:true, code:EXPIRED)` → `reload()` → 仓库层重走 `saveSharePlayByFid`/`playUrl` → 同引擎 `attach` 新地址并 `seek(position)` |
| 4 | 如何保留同一身份 | 身份由仓库层生成：夸克 `quark:file:<fid>`（`pan_identity.dart` 已实现），站源 `siteKey|vodId|flag|episodeUrl` |
| 5 | 进度如何写入历史 | 仍由 `player_stage` 的 tick 写 `WatchHistoryNotifier.upsert`；引擎只提供 `position/duration`，不直接写库 |
| 6 | 换引擎如何恢复位置 | `release` 前抓 `position` → `attach(startAt: position)`；`initialPosition` 仍读规范键 |
| 7 | 刷新资源如何不产生重复历史 | `reload()` 不改变 `identity`，`upsert` 走同键合并；沿用 R1-2 的"保留原来源"规则 |
| 8 | 站源与网盘如何共用入口 | 统一 `PlayerSource`，`player_view` 只认 `PlayerFacade`，不再区分 `quark://`/`quarkown://`/普通 URL |

**禁止改动**：`QuarkTvAuth`、`_playQuark*`、`pan_identity.dart`、`history_providers.dart`（本阶段一行未动）。

---

## 10. 缓冲策略设计

前提：**加缓冲不等于提吞吐**。P3.6-A/P3.7 已证：该夸克直链媒体流仅 ~50 KB/s（需求 864 KB/s），多路叠加也只有 300–500 KB/s。缓冲只能减少"已下载但未播"的抖动，不能把 5% 的供给变成 100%。

| 策略 | minBuffer | maxBuffer | bufferForPlayback | afterRebuffer | 适用 |
| --- | --- | --- | --- | --- | --- |
| 默认 | 2,500 ms | 5,000 ms | 2,500 ms | 5,000 ms | 官方默认，普通站源 |
| 稳定 | 5,000 | 20,000 | 3,000 | 8,000 | 家庭 Wi-Fi、长片 |
| 低速 | 10,000 | 30,000 | 5,000 | 15,000 | 明确低带宽（仍不保证可播） |
| 自定义 | 用户输入 ×倍率（1.0–6.0） | 同左 | 固定 2,500 | 固定 5,000 | 高级用户 |

风险：`maxBuffer` 越大，内存与"起播等待"越高；对 1080p 高码率片，30 s 缓冲 ≈ 30–90 MB。**默认不启用低速策略**，也不在正式播放器里改参数（本阶段仅设计）。

---

## 11. 性能 / 内存 / 生命周期风险

| 风险 | 说明 | 缓解 |
| --- | --- | --- |
| 双实例 | 换引擎时新旧并存 → 双份解码器/网络 | 严格 `release` → `create` 串行；`PlayerQuery` 互斥 |
| 线程 | 原生引擎自带播放/加载线程；Flutter 侧只在主 isolate 收事件 | EventChannel 只推节流快照（≤4 Hz） |
| 内存 | 预加载 + 大 `maxBuffer` 叠加可能 OOM | 预加载仅 1 集；`maxBuffer` 上限 30 s |
| 折叠屏 | 窗口变化不应重建引擎 | 引擎与 `SurfaceProducer` 解耦，`PlayerView` 随窗口重建 |
| 后台 | 无 Service 时退后台会被暂停/回收 | 后台播放需 `media3-session`（新依赖），单独立项 |
| 诊断 | 现有 `source_03_b.log` 已能记录关键节点 | 新引擎沿用 `sourceLog`，不新增日志体系 |

---

## 12. GPL-3.0 合规

- 本轮**未复制** FongMi 任何源码；原型只用官方 Media3 API。
- FongMi 的 `PlayerEngine`/`PlayerManager` 仅作**行为参照**（接口语义、错误恢复分级），实现独立编写。
- 若未来引入 libmpv（MPV 引擎），需另评 libmpv 的 LGPL/GPL 组合与分发义务。
- 定制 Media3（FongMi 私有）**不引入**，本方案全程使用官方制品。

---

## 13. 后续实施顺序

| 阶段 | 内容 | 前置 |
| --- | --- | --- |
| P1.5 | 解决 `@UnstableApi` 编译可见性（opt-in / 依赖收敛），让原型能跑真实 URL | 无 |
| P2 | 落地 `PlayerFacade/PlayerState/PlayerCapabilities/PlayerSettings` 四件套，`VideoPlayerEngine` 适配，UI 改走能力协商 | P1 |
| P3 | **换内核决策点**：`NativeMedia3Engine`（ExoPlayer + PlayerView/SurfaceView + EventChannel） | P1.5 |
| P4 | 字幕（轨/外挂/样式）+ 解码器选择 + 缓冲策略 | P3 |
| P5 | 预加载 + 后台播放（`media3-session`） | P3 |
| P6 | 弹幕（自研渲染层）、投屏（`media3-cast`）、PiP | 独立立项 |

---

## 14. 未完成 / BLOCKED 清单

| 项 | 状态 | 原因 |
| --- | --- | --- |
| 原型真实播放/暂停/seek/读数/轨道/重建 | **BLOCKED** | 拿不到可用测试直链；按任务书不擅自换源 |
| LoadControl 可配置验证 | **BLOCKED（编译面）** | `setLoadControl`/`setBufferDurationsMs` 在 app 模块编译期不可见 |
| 字幕轨 / 解码器 / 预加载真机验证 | NOT_TESTED | 依赖 P3 换内核 |
| 后台播放 / 投屏 | NOT_TESTED | `media3-session`/`media3-cast` 不在依赖 |
| 实验分支合并 | **不合并** | 按任务书保留在 `proto/media3-engine`，供 P1.5 复用 |

### 附：本轮对设备的影响（如实记录）

- 实验 APK 已安装并运行过；随后已回滚重装生产 APK。
- 导航过程中误触导致订阅源从 2 条变为 1 条：被删除的是**测试用坏源** `https://cdn.qiaoji8.com/tvbox.json`（本就解析失败），主源 `http://www.xn--sss604efuw.cc/tv` 保留、48 站正常。此为操作副作用，非代码改动；未做恢复写入以免再次改动用户数据。

---

## 15. 回归验证（生产包，P1 收尾补做）

在回滚后的生产 APK（16,933,991 B / `7A61B312…`）上实测：

| 链路 | 结果 | 证据 |
| --- | --- | --- |
| 巴士动漫播放 | **PASS** | `SOURCE_03_B media3.buffered pos=9828 buf=63253 dur=8596394 buffering=false playing=true`，随后 `pos=14820` 递增 |
| 播放进度落库 | **PASS** | `history.write site=Dm84 vod=6343.html flag=线路1 pos=14820 dur=8596394` |
| 失败播放不污染历史 | **PASS** | 死线路出现 `Video player had error wx: Source error` 错误页，日志 `history.skip reason=pos-zero` 累计 21 条，无 00:00 记录 |
| 夸克入口 | **PASS（状态与基线一致）** | 我的 → 夸克网盘行显示「未登录　重新授权」，页面可正常渲染（TV token 在更早阶段已清空） |
| 折叠屏 / 方向锁 | 未改动代码 | `player_orientation.dart` / `player_window.dart` 本轮零改动 |

结论：P1 **未对生产链路造成回归**。
