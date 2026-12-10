# P5-3-4 清晰度与 HDR 底层能力专项审计（只读）

> 基线 `e00ef9335b4c660d9bcfd985c61c4f16a143e046`（P5-3-3 之后）。
> 本阶段**只读**：不修改生产代码、不清理工作区、不改动 P9 未提交内容。
> 结论口径只用 `PASS / PARTIAL / NOT TESTED`，未经真实素材验证的能力一律 `NOT TESTED`。

---

## 0. 结论速览

| 能力 | 结论 | 一句话理由 |
|---|---|---|
| 视频轨发现（多视频轨） | **PARTIAL** | 底层 `getVideoTracks()` 可用且已封装（`readPlayerTracks`），生产**无入口**、无回读 |
| 多码率发现（HLS 变体） | **PARTIAL** | Media3 HLS + `AdaptiveTrackSelection` 在位，manifest 实测 3–24 个变体；UI 层未暴露数量/分辨率 |
| 手动清晰度切换 | **PARTIAL** | `selectVideoTrack(id)` 链路真实存在（旧面板用过），生产无入口；切换后无回读 |
| 自动 ABR | **PASS（机制层）/ NOT TESTED（真机）** | `DefaultTrackSelector` 默认即 ABR；Java 端 `enableAutoVideoQuality()` 存在，Dart 未暴露 |
| DASH Representation 切换 | **NOT TESTED（疑似可用）** | 插件 `implementation` 传递依赖了 `media3-exoplayer-dash:1.9.2`，`DefaultMediaSourceFactory` 可按扩展名选 DashMediaSource；App 从未验证 `.mpd` |
| HDR 元数据识别 | **NOT TESTED（结构上被丢弃）** | Media3 `Format.colorInfo` 存在，但 `video_player_android` 只映射 label/bitrate/width/height/frameRate/codecs，**colorInfo 不上行** |
| HDR 渲染链路 | **NOT TESTED** | `TextureView` 默认路径（`SurfaceProducer`/GL 合成）+ 无 native HDR 配置能力；未实测 |
| HDR 设备输出 | **PARTIAL** | 设备 `HdrCapabilities=[HDR10, HDR10+, HLG]`、400 nit；但当前 SurfaceFlinger `numHdrLayers(0)`、colorMode SRGB |

---

## 1. 开工基线（实测）

| 项 | 值 |
|---|---|
| `git rev-parse HEAD` | `e00ef9335b4c660d9bcfd985c61c4f16a143e046` |
| `git rev-parse origin/main` | 同上 |
| `git ls-remote origin refs/heads/main` | 同上 |
| `git rev-list --left-right --count origin/main...HEAD` | `0 0` |
| `git status --short` | **23 行**（全部为 P9 未提交修改，保持原样） |
| P9 复核（`C:\pt\p4_3\verify_p9.ps1`） | `files=27 same=25 diff=2`（两个载体：`lib/ui/player/widgets/player_stage.dart`、`lib/ui/player/stage_v2/ref_player_stage.dart`，差异来自已提交的 P5 代码，不是 P9 丢失） |
| 分支 | `main` |

---

## 2. 播放链路与引擎版本

```
站源解析(CatVod) → Episode.url
      → PlayerFacade.initialize(url)
      → video_player (Dart) → VideoPlayerController.networkUrl
      → video_player_android (Platform) → ExoPlayer(Media3) → MediaCodec → SurfaceProducer(Texture)
```

| 组件 | 版本 | 证据 |
|---|---|---|
| `video_player` | **2.14.1** | `pubspec.lock` |
| `video_player_android` | **2.12.2** | `pubspec.lock` |
| `video_player_platform_interface` | **6.9.0** | `pubspec.lock` |
| `androidx.media3:*`（App 显式） | **1.9.2** | `android/app/build.gradle.kts`：`media3-exoplayer` / `media3-exoplayer-hls` / `media3-datasource` / `media3-common`（注释：P9.1-C 拖动预览第二播放器与主播放器同版本） |
| `androidx.media3:*`（插件传递） | **1.9.2** | `video_player_android-2.12.2/android/build.gradle.kts:56-61` → `media3-exoplayer` / `-hls` / **`-dash`** / `-rtsp` / `-smoothstreaming` |
| mpv / media_kit / vlc | **不存在** | `pubspec.lock` 无对应条目 |

**关键含义**：DASH 模块虽然 App 自己没声明，但**随插件传递依赖进入 classpath**（Gradle 缓存实测存在 `media3-exoplayer-dash-1.9.2.aar`，18 个 media3 模块），`DefaultMediaSourceFactory`（`androidx/media3/exoplayer/source/DefaultMediaSourceFactory.class` 已核对）会按 MIME/扩展名选择 `DashMediaSource`，因此 `.mpd` 在**引擎层大概率可播**——但从未在本 App 验证，记 `NOT TESTED`。

---

## 3. 清晰度 / 多码率

### 3.1 五个必须区分的概念

| # | 概念 | 本项目现状 |
|---|---|---|
| 1 | 多视频轨（容器内多条 video track，如 MKV 双画面） | 依赖容器解析；`getVideoTracks()` 已能返回多条；仓库未见此类片源实测 |
| 2 | 同一视频的多码率变体（HLS variant / DASH representation） | Media3 HLS 已支持；**App 无 UI 暴露** |
| 3 | HLS 自适应码率（ABR） | `DefaultTrackSelector` + `AdaptiveTrackSelection` 默认启用（`AdaptiveTrackSelection.class` 已核对） |
| 4 | DASH 自适应码率 | 模块在 classpath，**未经 App 验证** |
| 5 | 不同 URL 的手动换源 | 已存在（线路/选集换源），与「清晰度」是两件事，不可混称 |

### 3.2 逐问回答

| 问题 | 答案 | 依据 |
|---|---|---|
| ① 能否发现多个视频轨道 | **能** | `VideoPlayer.getVideoTracks()`（`VideoPlayer.java:270`）遍历 `Tracks.getGroups()` 中 `C.TRACK_TYPE_VIDEO` |
| ② 能否区分不同分辨率 | **能（数据有）** | `Format.width/height` → `VideoTrack.width/height`（`:288-297`） |
| ③ 能否获取码率 | **能（数据有）** | `Format.bitrate` → `VideoTrack.bitrate` |
| ④ 能否获取编码格式 | **能（字符串）** | `Format.codecs` → `VideoTrack.codec`（如 `avc1.64002a`、`hvc1.1.6.L150.90`） |
| ⑤ 能否识别帧率 | **能（数据有）** | `Format.frameRate` → `VideoTrack.frameRate` |
| ⑥ 是否支持手动选择视频轨道 | **能** | `VideoPlayer.selectVideoTrack(groupIndex, trackIndex)`（`:322`）→ `TrackSelectionOverride` + `setOverrideForType` |
| ⑦ HLS 多码率切换 | **能（引擎层）** | `media3-exoplayer-hls` 1.9.2 + `HlsMultivariantPlaylist$Variant` / `HlsTrackMetadataEntry$VariantInfo` 已在包内 |
| ⑧ DASH Representation 切换 | **未知（模块在但未验证）** | 见 §2「关键含义」 |
| ⑨ 自动 ABR | **能（默认）** | Java `enableAutoVideoQuality()` → `clearOverridesOfType(C.TRACK_TYPE_VIDEO)`（`:309`）；Dart 侧无同名 API |
| ⑩ 能否回读最终实际播放质量 | **不能（Dart 层）** | 只能读「选中轨」的静态 `Format`；没有渲染分辨率/实际码率回调；`onVideoSizeChanged` 只给旋转后画面尺寸，不含码率与码流分辨率来源 |

### 3.3 真实 manifest 实测（2025-12，curl，均 200）

| 素材 | 变体数 | 分辨率 | 码率 | 编码 |
|---|---|---|---|---|
| Apple `bipbop_16x9_variant.m3u8` | 6（5 视频 + 1 纯音频） | 416×234 → 1920×1080 | 264 kbps → 1924 kbps | `avc1.4d400d` → `avc1.4d401f` |
| Unified Streaming `tears-of-steel-hevc.ism/.m3u8` | 3 | 1680×750 / 2576×1150 / 3360×1500 | 1024 / 1367 / 1814 kbps | `hvc1.1.6.L150.90`，**VIDEO-RANGE=SDR** |
| Mux `x36xhzz.m3u8` | 5 | 320×184 → 1920×1080 | 246 → 6222 kbps | `avc1.42000d` → `avc1.640028` |
| Apple `img_bipbop_adv_example_fmp4/master.m3u8` | 24（3 组音轨 × 8 档） | 480×270 → 1920×1080 | 531 → 8191 kbps | `avc1.640015` → `avc1.64002a`；音轨 `mp4a.40.2 / ac-3 / ec-3` |

结论：HLS 多码率素材能提供**足够的变体元数据**（RESOLUTION / BANDWIDTH / CODECS / FRAME-RATE），Media3 会把它解析成多条 video track；但**当前 App 没有任何界面或日志能把它们呈现出来**。

### 3.4 现有代码事实

| 位置 | 事实 |
|---|---|
| `lib/ui/player/controller/player_tracks.dart` | `readPlayerTracks(controller, {format})` 已封装 `isVideoTrackSupportAvailable` + `getVideoTracks`；`PlayerTracks.canSwitchVideo => videoSupported && video.length > 1`；`_neutralVideoDetail` 只拼 `bitrate kbps · fps · codec`（无 HDR） |
| 同上 | `selectVideoTrackById(controller, id)` 先 `getVideoTracks()` 找回落 `VideoTrack` 再 `selectVideoTrack(target)`；错误码 `playerTrackNotReady` / `playerTrackExpired` |
| 生产入口 | **无**。`_openTracks({bool audio = true})` 只在旧（不可达）UI 里用 `audio: false` 调用；P5-0 审计已确认活跃链路只有 `_refStage` |
| `ref_player_stage.dart` | 顶部「显示模式」键轮换的是**画面比例**（`PlayerAspectMode`），不是清晰度 |
| `controller/player_hud_actions.dart` | `quality` 项恒 `enabled: false`，理由 `kHudReasonAwaitB3 = '切换能力待 B3'`（HUD 本身在死代码里） |

### 3.5 缺口

1. **G-Q1**：没有「清晰度」面板；`getVideoTracks` 结果在生产不可见。
2. **G-Q2**：Dart 层没有「回到自动（ABR）」的显式 API；只能依赖 `selectVideoTrack(null)`（Dart 签名允许 null，但插件 null 分支未写过测试）或加一条 MethodChannel。
3. **G-Q3**：无法回读「当前实际渲染分辨率/码率」，UI 只能显示「已选轨道」的静态元数据；对 ABR 来说这是**语义不完整**的表达，必须在文案上写明「自动（由播放器决定）」而不是假报一个分辨率。
4. **G-Q4**：`EpisodeQuality`（站源片名里的 `HD/4K/TC中字` 标签）与真实视频轨无关，不能当作清晰度状态。

---

## 4. HDR

### 4.1 五个阶段（必须分开判定）

| 阶段 | 判定 | 证据 |
|---|---|---|
| ① 码流是 HDR | **数据可得** | HLS `#EXT-X-STREAM-INF:...,VIDEO-RANGE=PQ|HLG`；实测的四个公开素材全是 `SDR` 或未标注（见 §6） |
| ② 播放器识别出 HDR | **结构上被丢弃** | Media3 `Format.colorInfo: ColorInfo{colorSpace, colorTransfer, colorRange, hdrStaticInfo}`（`Format.class` / `ColorInfo.class` 常量池已核对）；`video_player_android` **只映射 6 个字段**，`colorInfo` 不上行到 Dart。全插件 grep `hdr|Hdr|ColorInfo|colorSpace|colorTransfer|bitDepth|dolby` = **0 命中** |
| ③ 渲染链路支持 | **NOT TESTED** | 默认 `VideoViewType.textureView`（`VideoPlayerOptions.viewType` 默认值；App `grep viewType` 0 命中）→ `SurfaceProducer`/GL 合成路径；HDR 经 GPU 合成是否保留 PQ/HLG 未验证 |
| ④ 设备支持 HDR | **PASS** | `HdrCapabilities{mSupportedHdrTypes=[2,3,4], maxLuminance=400.0, maxAverageLuminance=200.00024, minLuminance=5.0E-4}`；`supportedColorModes [0,7,9]`；`ro.surface_flinger.has_HDR_display=true` |
| ⑤ 屏幕实际以 HDR 输出 | **NOT TESTED** | 基线 `dumpsys SurfaceFlinger` → `Current color mode: ColorMode::SRGB (7)`、HDR 事件 `numHdrLayers(0), desiredRatio(0.00)`；无 HDR 素材注入，无法对比 |

> `HDR_TYPE` 常量：1=DOLBY_VISION、2=HDR10、3=HDR10_PLUS、4=HLG。故 **本机支持 HDR10 / HDR10+ / HLG，不支持 Dolby Vision**。

### 4.2 逐问回答

| 问题 | 答案 |
|---|---|
| ① 视频流元数据是否暴露 HDR 信息 | 码流/清单层暴露（`VIDEO-RANGE`、SEI/HDR10 静态元数据）；**Flutter 层不暴露** |
| ② 播放器能否读色彩标准 | Media3 能（`Format.colorInfo.colorSpace`），但不上行 |
| ③ 能否读 transfer characteristics | Media3 能（`COLOR_TRANSFER_SDR/ST2084/HLG`），不上行 |
| ④ 能否读色域 | Media3 能（`COLOR_SPACE_BT2020` 等），不上行 |
| ⑤ 能否读位深 | Media3 不直接给位深；需从 `MediaFormat`/解码器 profile（如 HEVC Main10）推断，Flutter 层拿不到 |
| ⑥ 能否识别 Dolby Vision Profile | **不能**：本机 `HdrCapabilities` 无 DOLBY_VISION；插件也不上行 colorInfo；DV 在 Android 走 `dvh1/dvhe` + profile 5/8，需原生侧读 `MediaFormat` |
| ⑦ ExoPlayer 与 mpv HDR 差异 | ExoPlayer 走 `MediaCodec` + `Surface`，HDR 需要 SurfaceView/合成链路与 `Display.HdrCapabilities`；mpv 走 GL/Vulkan 自绘，可做 tone mapping 但同样依赖 surface 的 HDR 元数据。本项目**没有 mpv**，差异仅为参考 |
| ⑧ Surface/SurfaceView/TextureView 影响 | `SurfaceView`（platformView）可实现独立 HDR 图层；`TextureView`（默认）经 Flutter 合成器，HDR 元数据通常被丢弃或退化。当前生产是 **texture** 路径 |
| ⑨ 如何获取设备显示能力 | `Display.getHdrCapabilities()` / `Display.Mode.getSupportedHdrTypes()`；实测值见 4.1 ④ |
| ⑩ 是否真正进入 HDR 显示输出 | **未验证**；判据：`dumpsys SurfaceFlinger` 出现 `numHdrLayers>0`、`hdrSdrRatio>1`、`Current color mode` 变为 HDR 相关模式 |

### 4.3 缺口

1. **G-H1**：`video_player` 无 `colorInfo` 上行 → 做「HDR 角标」必须新增原生桥接（MethodChannel 读 `VideoPlayer` 的 `Format.colorInfo`，或自建 ExoPlayer 包装）。
2. **G-H2**：默认 `TextureView` 路径不利于 HDR 呈现；若要真 HDR，需评估 `platformView`（`VideoViewType.platformView`，Dart 已支持但 App 未使用）与 `SurfaceView` 合成。
3. **G-H3**：`androidx.media3` 的 HDR 能力不等于 Flutter 插件能力——本审计确认**插件把 HDR 信息整段丢弃**，任何「HDR 已支持」的宣称都必须以原生桥接实测为前提。

---

## 5. 上游参考

| 项目 | 参考点 | 与本项目关系 |
|---|---|---|
| **FongMi / TVBox 系** | 多线路、多清晰度解析（站源侧 `quality` 标签）、ExoPlayer 自定义选轨 | 本项目站源层与之同源（CatVod），但**片名 quality 标签 ≠ 轨** |
| **Yingxia** | 播放核心抽象、清晰度/线路切换 | 结构参考，未引入代码 |
| **BunPod**（`third_party/bunpod/`） | **仅 UI 交互**（Sheet/弹簧/Shape Morph） | 无播放器能力，不作为清晰度/HDR 参考 |
| **Media3 1.9.2** | `Format.colorInfo`、`DefaultTrackSelector`、`AdaptiveTrackSelection`、`HlsMultivariantPlaylist` | 已核对类存在（见 §2/§3） |
| **mpv** | HDR tone mapping / Vulkan 渲染 | 本项目无 mpv 依赖；如引入属内核级变更 |

---

## 6. 真实数据验证与 NOT TESTED

### 6.1 已做（实测）

- 设备 HDR 能力：`adb shell dumpsys display`（HDR10/HDR10+/HLG，400 nit，SDR 当前）。
- SurfaceFlinger 基线：`numHdrLayers(0)`、`ColorMode::SRGB(7)`。
- 解码器清单：`/vendor/etc/media_codecs*.xml` → `c2.qti.hevc.decoder` / `vp9` / `av1` 存在；`c2.qti.hevc.encoder.hdr` 带 `hdr-editing`（编码器特性，不作解码证据）。
- 四份公开 HLS 清单解析（§3.3）。
- 插件/Dart/Media3 源码级字段与类核对（§2、§3.2、§4.1）。

### 6.2 NOT TESTED（必须如实保留）

| 项 | 原因 |
|---|---|
| App 内实际多码率切换 | 生产无清晰度入口；本轮不得改代码 |
| ABR 实际切换行为 | 无回读接口；需日志或原生桥接 |
| `.mpd`（DASH）播放 | 需改代码或外部播放入口，本轮禁止 |
| HDR10/HLG 素材真实播放 | 未找到可稳定访问的公开 HDR HLS（Unified HDR 路径 404、Bitmovin 403），且 App 无外部 URL 入口 |
| Dolby Vision 播放 | 设备 `HdrCapabilities` 不含 DV，且无素材 |
| HDR 最终输出到屏幕 | 无 HDR 素材注入，无法对比 `numHdrLayers` |
| HEVC Main10 / VP9 Profile2 解码 profile | `dumpsys media.codec` 无输出；需 `MediaCodecList` 级查询或真机 HDR 素材 |

---

## 7. 能力矩阵与方案

### 7.1 矩阵

| 能力 | 当前状态 | 底层缺口 | 可复用 API | 修改范围 | 真机验证 |
|---|---|---|---|---|---|
| 视频轨道发现 | PARTIAL（有 API 无 UI） | 无面板、无回读 | `readPlayerTracks()` / `canSwitchVideo` | 新面板 + 入口（1 文件 + 接线） | 可做（喂多码率 HLS 到站源或临时测试源） |
| 多码率发现 | PARTIAL | 同上；无变体数量显示 | `PlayerTracks.video` | 同上 | 可做 |
| 手动清晰度切换 | PARTIAL | 无入口；无「自动」项 | `selectVideoTrackById()` | 同上 + `selectVideoTrack(null)` 分支验证 | 可做 |
| 自动 ABR | 机制 PASS | Dart 无显式 API | `clearOverridesOfType`（Java）/ `selectVideoTrack(null)` | 需验证 null 语义 | 需日志/桥接 |
| HDR 元数据识别 | NOT TESTED | **插件丢弃 colorInfo** | 无（需原生桥接） | MethodChannel + 插件补丁或自建包装 | 需 HDR 素材 |
| HDR 渲染 | NOT TESTED | 默认 TextureView 路径 | `platformView` 选项（未用） | 播放器 surface 策略变更 | 需 HDR 素材 + 屏幕判据 |
| HDR 设备输出 | PARTIAL | 无 HDR 素材/无输出判据 | `Display.HdrCapabilities` | 观测脚本 | 可做（仅能力查询） |

### 7.2 最小改造方案（推荐先做）

1. **清晰度面板（P5-3-4-α）**：复用 `showPlayerPanel`，行来自 `readPlayerTracks().video`；「自动」项在最上（写入 `selectVideoTrackById(null)` 语义，需实测），每行显示 `1080p · 6.2 Mbps · avc1.640028`；失败/过期沿用现有错误码；无 `canSwitchVideo` 时**不显示该入口**（不造假选项）。
2. **状态回读**：切换成功后再次 `getVideoTracks()` 读 `isSelected`，不缓存「我以为成功了」。
3. **HDR 角标**：本轮**不做**。要做得先补原生桥接（见 7.3）。

### 7.3 完整能力方案

- **原生桥接（HDR + 回读）**：新增 MethodChannel `player.diagnostics`，在 `VideoPlayer.java` 侧暴露 `Format.colorInfo`（colorTransfer/colorSpace/colorRange/hdrStaticInfo）与 `getSelectedFormat()`；或在 App 内自建 ExoPlayer 包装（工作量大，需与 P9.1-C 拖动预览共用）。
- **surface 策略**：HDR 场景评估 `VideoViewType.platformView`；需验证 Flutter 合成、刘海/挖孔、折叠屏切换下的表现，且与半折叠镜面（`ref_mirror.dart`）兼容。
- **DASH**：若产品需要，先用现有传递依赖验证 `.mpd` 是否可播，再决定是否显式声明 `media3-exoplayer-dash` 依赖（避免依赖传递版本的隐式行为）。

### 7.4 风险

| 风险 | 说明 | 缓解 |
|---|---|---|
| 兼容性 | 改 surface 类型影响 Flutter 合成、录屏、折叠切换 | 灰度开关 + 逐机型验证 |
| 性能/功耗 | platformView 与 GL 合成差异；HDR 高亮度屏耗电 | 真机功耗采样 |
| 是否需要原生桥接 | HDR 元数据与真实码率回读**必须**原生 | 先做最小 MethodChannel，仅读字段 |
| 是否需要内核升级 | 不需要（Media3 1.9.2 已具备） | — |
| 是否需要新依赖 | 清晰度面板：**不需要**；DASH 显式化：需要 1 条 gradle 声明 | 评审后加 |
| 对播放生命周期影响 | 选轨会触发 `MediaCodec` 重建，可能短暂黑帧；需在 UI 上给 pending | 复用 P5-3-2/3-3 的 `pending/confirmed/failed` 三态 |

---

## 8. 分阶段实施计划（建议）

| 阶段 | 内容 | 依赖 | 验收 |
|---|---|---|---|
| P5-3-4-α | 清晰度面板（真实轨道 + 自动项 + 回读） | 无 | 真机切换前后截图 + 日志 |
| P5-3-4-β | 原生诊断桥接（colorInfo + 实际格式） | α | 真机 HDR 素材上打出 `ST2084/HLG` |
| P5-3-4-γ | HDR 角标 + 文案（识别/渲染/输出三态区分） | β | 三态截图 + SurfaceFlinger 对比 |
| P5-3-4-δ | DASH 可行性验证 | 无 | `.mpd` 可播/不可播结论 |

---

## 9. 证据与命令附录

```powershell
# 设备 HDR 能力
adb shell dumpsys display | Select-String "HdrCapabilities|supportedColorModes|supportedHdrTypes"
# 当前输出色彩模式与 HDR 层
adb shell dumpsys SurfaceFlinger | Select-String "Current color mode|numHdrLayers"
# 解码器
adb shell "cat /vendor/etc/media_codecs_pineapple*.xml" | Select-String "hevc|av01|vp9|Main10"
# 素材变体
curl.exe -sS "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8" | Select-String "STREAM-INF"
```

**源码核对点**

- `video_player_android-2.12.2/.../VideoPlayer.java:270`（`getVideoTracks`）、`:322`（`selectVideoTrack`）、`:309`（`enableAutoVideoQuality`）、`:80`（`DefaultTrackSelector` 检查）。
- `video_player-2.14.1/lib/video_player.dart:1082/1104/1128`（Dart 三个方法）、`:396`（`viewType` 默认 textureView）。
- `media3-common-1.9.2.aar` → `androidx/media3/common/Format.class`（`colorInfo` 字段）、`ColorInfo.class`（`hdrStaticInfo`、`FIELD_COLOR_TRANSFER`）。
- `media3-exoplayer-1.9.2.aar` → `trackselection/AdaptiveTrackSelection.class`、`DefaultTrackSelector$Parameters$Builder.class`、`source/DefaultMediaSourceFactory.class`。
- `media3-exoplayer-hls-1.9.2.aar` → `playlist/HlsMultivariantPlaylist$Variant.class`、`HlsTrackMetadataEntry$VariantInfo.class`。
- `lib/ui/player/controller/player_tracks.dart`（`readPlayerTracks` / `selectVideoTrackById` / `canSwitchVideo`）。

---

## 10. 本阶段声明

- 本文件为**只读审计**产物；未修改任何生产代码、未触碰 P9 工作区（`git status --short` 仍为原 23 行）。
- 所有「能」的结论均来自源码/字段核对或命令实测；所有未验证项明确标 `NOT TESTED`，不以模拟数据代替真实素材。
