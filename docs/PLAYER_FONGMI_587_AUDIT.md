# PLAYER-FM-587 P0 只读源码审计

> 阶段：P0（只读审计，零生产代码改动）
> 审计对象：FongMi TV 5.8.7 官方源码 + M3CatVod 现有播放器
> 审计日期：2026-11-09
> 结论口径：本文件只做"能不能迁移、怎么迁移、代价多大"的事实判断，不含实施代码。

---

## 0. 结论摘要

1. **版本核验 PASS**：本地源码 `applicationId "com.fongmi.android.tv"`、`versionCode 587`、`versionName "5.8.7"`，源码提交 `8626650ebcbc0d028e16d859e826fcf439720f3a`。
2. FongMi 的播放能力**不是"一个播放器类"**，而是六层结构：`PlaybackService（MediaSession/MediaLibrarySession）` + `PlayerManager`（控制总成，120+ 公开 API）+ `PlayerEngine` 接口（EXO / MPV 双引擎）+ 定制 Media3（含弹幕、预加载、多播放器缓冲）+ 30+ 个设置面板 + 冻结式 UI（`PlaybackActivity` 走 MediaController 遥控）。
3. **最大的硬依赖**：FongMi 使用的是**定制版 Media3**，代码里出现上游不存在的 API —— `androidx.media3.ui.PlayerSeekView`、`androidx.media3.ui.danmaku.{Danmaku,DanmakuConfig,DanmakuPlayerViewController}`、`DefaultLoadControl.Builder.setBufferDurationsMsForStreaming(...)`、`.setPlayerTargetBufferBytes(PlayerId.PRELOAD, bytes)`、`MatroskaExtractor.FLAG_DEFER_SEEK_FOR_CUES`。而本源码包的依赖目录里**没有任何 media3/exoplayer 声明**（`gradle/libs.versions.toml` 只有 `androidx.media:media 1.8.0`，全仓 `*.gradle`/`*.toml` 无 `media3`/`exoplayer` 命中），`app/libs` 只有 `hook-release.aar`、`tvbus-release.aar`。→ **该定制 Media3 未随源码交付，源码包无法独立复现构建（BLOCKED）**。
4. M3CatVod 现有播放器（29 个 Dart 文件）在 **video_player（内含 media3 1.9.2）** 之上自绘控制层，能力集中在：播放/暂停/拖动/倍速/画面比例/手势/线路与选集/方向锁/续播/错误页/诊断日志。**弹幕、字幕轨、轨道与解码器选择、引擎切换、预加载、片头片尾、时移、投屏、后台 PiP、画面特效一律没有**（全仓关键词命中：`danmaku 0`、`decoder 0`、`preload 0`、`timeshift 0`、`skipSilence 0`）。
5. 迁移判定：**约 35% 的功能可以在现有 Dart 架构内直接重写落地**（比例、倍速、片头片尾、重试策略、播放日志、定时关闭、后台/PiP、续播）；**约 30% 需要先把播放内核从 `video_player` 换成直连 Media3**（轨道选择、字幕轨与外挂字幕、解码器选择、章节/版本、预加载、播放器日志详情）；**约 35% 在现架构下不可实现或代价极高**（弹幕、MPV 引擎、音视频特效、时移、DLNA 投屏、EXO 自定义命令按钮）——这些要么依赖上面那个定制 Media3，要么依赖 libmpv/自研渲染。
6. 战略建议：**先做 P1（Dart 能力层 + 现有能力归一），再决定是否付"换内核"的代价**；在拿到 FongMi 定制 Media3 的 artifact 或确认其 fork 前，弹幕与预加载不立项。

---

## 1. 版本核验与源码树

| 项 | 实测值 | 证据 |
| --- | --- | --- |
| applicationId | `com.fongmi.android.tv` | `app/build.gradle` |
| versionCode / versionName | `587` / `5.8.7` | `app/build.gradle` |
| 源码提交 | `8626650ebcbc0d028e16d859e826fcf439720f3a` | 本地目录名 `TV-8626650ebcbc0d028e16d859e826fcf439720f3a` |
| 源码位置 | `D:\Programs\DeepSeek Harness\ANDMD3\_fongmi_src\TV-8626650e...` | 无 `.git`，来自 `fongmi_8626650e.zip` |
| 模块 | `:app :catvod :chaquo :nodejs :quickjs :thunder` | `settings.gradle` |
| 目录 | `app catvod chaquo hook nodejs other quickjs runtime scripts thunder tvbus website buildSrc` | 根目录 |
| flavor | `main` / `mobile`（手机） / `leanback`（TV） | `app/src` |

**关键否定证据（依赖缺失）**

- `gradle/libs.versions.toml`（122 行）中与媒体相关的条目只有：
  - `media = "1.8.0"` → `media = { group = "androidx.media", name = "media", version.ref = "media" }`
  - `rtmp-client = { group = "com.github.mcxinyu", name = "LibRtmp-Client-for-Android" }`
- 全仓 `*.gradle` / `*.toml` / `*.kts` 搜 `media3`、`exoplayer`：**0 命中**（`media3` 只出现在 XML 布局与 Manifest 里）。
- `app/libs/` 仅 `hook-release.aar`(0.01 MB)、`tvbus-release.aar`(≈0 MB)。

→ 结论：官方 5.8.7 的 exoplayer/ui 依赖来自**未包含在本源码包内的定制制品**。这一点决定了"弹幕/预加载/多播放器"类能力的可迁移性。

---

## 2. FongMi 播放器架构（六层）

```
PlaybackActivity (ui/activity, 1299 行)
   ├─ MediaController (androidx.media3.session) ── 绑定 ──┐
   ├─ DanmakuPlayerViewController / LiveDanmaku            │
   └─ BrowserWebView（Cloudflare/Web 挑战）                │
                                                          ▼
                                              PlaybackService (service/, MediaLibrarySession)
                                                          │ setPlayer(:639)
                                                          ▼
                                                 PlayerManager (player/, 120+ API)
                                                          │
                                        PlayerEngine 接口 (player/engine/)
                                        ├─ ExoPlayerEngine (player/exo/)
                                        └─ MpvPlayerEngine (player/mpv/)
                                                          │
                              定制 Media3（弹幕/预加载/多播放器缓冲） + 设置层(setting/)
```

### 2.1 服务与会话

- `service/PlaybackService.java`：`onCreate():126`、`onGetSession():455` 返回 `MediaLibrarySession`（Manifest 里注册 `androidx.media3.session.MediaLibraryService`），`:639` `setPlayer(player)`。
- `ui/activity/PlaybackActivity.java`：字段 `mControllerFuture`、`mController`、`mService`、`pendingResume`、`lock`、`scrubbing`、`discMenuHeldKeys`；关键方法 `startPlayerInternal(...)`、`onControllerConnected(ListenableFuture<MediaController>)`、`setScrubbing(boolean)`、`onPlaybackReplaced()`、`setDanmakuSource(Uri)`、`showWebChallenge(BrowserWebView)`。
- 意义：FongMi 的播放器**跨进程/跨界面**存在（服务持有播放器，界面只是遥控器），所以它天然支持"退出界面继续播/后台播放/画中画/多界面共享"。

### 2.2 控制总成 PlayerManager（能力面即功能清单）

按用途归类（全部为公开方法，源码 `player/PlayerManager.java`）：

- 生命周期：`release`、`reset`、`clear`、`prepareForReplacement`、`start(PlaySpec,timeout[,startPositionMs])`、`parse(key,Result,useParse,meta[,startPos][,endingMs])`、`browse`、`prepareBrowse`、`cancelBrowse`。
- 播放控制：`play`、`pause`、`stop`、`seekTo`、`replay(long)`、`setRepeatOne`、`isRepeatOne`、`seekToNext`、`getPosition`、`getDuration`、`getPositionTime(delta)`、`getDurationTime`。
- 状态查询：`isPlaying`、`getPlaybackState`、`isReleased`、`isEmpty`、`hasPlaySpec`、`isLive`、`isVod`、`canSeek`、`isPortrait`、`isLandscape`、`getVideoWidth/Height`、`getSizeText`、`getMetadata`、`getMediaTitle`、`getHeaders`。
- 轨道：`getCurrentTracks`、`haveTrack(int)`、`setTrack(Track)`、`resetTrack`、`getAudioChannelCount`。
- 解码：`getDecoderMode(@C.TrackType)`、`getSupportedDecoderModes(...)`、`setDecoderMode(...)`。
- 引擎：`getEngine`、`setEngine(int)`。
- 画面与音量：`setVideoSetting`、`refreshVideoSetting`、`previewVideoSetting`、`canSetVideoSetting`、`getVideoSettingError`、`supportsVideoSharpness`、`setAudioSetting`、`refreshAudioSetting`、`previewAudioSetting`、`canSetAudioSetting`、`getAudioSettingBands`、`getAudioSettingError`。
- 速度：`getSpeed`、`setSpeed`、`toggleSpeed`、`startSpeedPress`、`endSpeedPress`。
- 字幕：`setSub(Sub)`、`applySubtitleStyle`、`getSubtitleSelectionState`、`getSubtitleContent(TrackSelectionOverride)`、`setSubtitleContentEnabled`、`canRetrySubtitleContent`、`retrySubtitleContent`、`supportsSubtitleTranscript`、`setSecondarySubtitleSelection`、`restoreSecondarySubtitleSelection`、`getSubtitleOffsets`、`setSubtitleOffsets`、`supportsSubtitleOffsets`、`getTextOffsetMs/setTextOffsetMs`、`getAudioOffsetMs/setAudioOffsetMs`。
- 章节/版本/片头尾：`getCurrentMediaChapters`、`haveChapter`、`selectChapter`、`getCurrentMediaEditions`、`haveEdition`、`selectEdition`、`canSetOpening`、`canSetEnding`、`setEnding`、`isEndingManaged`。
- 预加载：`preload(PlaySpec,startPos,tag)`、`seekToPreloaded(tag)`、`clearPreload`、`canPreloadNext`。
- 弹幕：`getDanmakus`、`getDanmakuConfig`、`setDanmakuConfig`、`setDanmakuEnabled`、`setDanmaku(Danmaku)`、`toggleDanmaku`、`addDanmaku`、`clearDanmaku`、`getSelectedDanmakuUri`、`sendDanmaku(String)`、`haveDanmaku`。
- 音频策略：`supportsSkipSilence`、`isSkipSilence`、`setSkipSilenceEnabled`。
- 扩展按钮：`runMpvScript`、`getMpvScriptBindings`、`reloadMpvScripts`、`runExoCommand`（见 `ui/custom/PlaybackButtonsView.java`）。
- 诊断：`getPlaybackLog`、`getPlaybackId`、`getPlaybackAttempt`、`getPlaybackSnapshot`（`player/PlaybackSnapshot.java`、`player/exo/ExoPlaybackLog.java`）。
- 碟片/特殊媒体：`isDiscMenuAvailable`、`getDiscMenuController`、`onDiscMenuStateChanged`。

### 2.3 引擎接口 PlayerEngine（170 行，迁移的功能边界）

`player/engine/PlayerEngine.java` 定义的能力即"换引擎后仍须成立"的最小面：

```java
Type{EXO, MPV}
boolean needsRebuild();
DiscMenuController getDiscMenuController();
int getAudioChannelCount();
List<DecoderMode> getSupportedDecoderModes(@C.TrackType int);
DecoderMode getDecoderMode(int); void setDecoderMode(int, DecoderMode);
void prepareForNewMedia(); PlayerEffect getEffect();
void setMediaItem(PlaySpec, long); void start(PlaySpec, long);
void setEnding(long); boolean isEndingManaged(); long getOriginalDurationMs();
void preload(PlaySpec, long, Runnable); MediaItem consumePreload(MediaItem); void clearPreload();
void seekToNext(); void bindPlayerView(PlayerView); void applySubtitleStyle();
SubtitleSelectionState getSubtitleSelectionState();
SubtitleContent getSubtitleContent(TrackSelectionOverride);
void setSubtitleContentEnabled(boolean);
boolean canRetrySubtitleContent(Format); void retrySubtitleContent(Format);
boolean supportsSubtitleTranscript();
SubtitleOffsets getSubtitleOffsets(); void setSubtitleOffsets(SubtitleOffsets);
boolean supportsSubtitleOffsets();
void setSecondarySubtitleSelection(TrackSelectionOverride);
void restoreSecondarySubtitleSelection();
void addSubtitle(Sub);
String getErrorMessage(PlaybackException);
ErrorAction handleError(PlaybackException);   // enum { RECOVERED, REFRESH, FATAL }
```

**`ErrorAction.REFRESH` 是最值得迁移的一条产品行为**：播放失败时不是直接报错，而是回到"重新解析直链"再重试一次；`FATAL` 才落地错误页。

### 2.4 定制 Media3 的证据（硬约束）

`player/exo/ExoUtil.java`：

```java
static LoadControl buildLoadControl(int maxPreloadBufferBytes) {
    int buffer = PlayerSetting.getBuffer();
    return new DefaultLoadControl.Builder()
        .setBufferDurationsMsForStreaming(DEFAULT_MIN_BUFFER_MS * buffer, DEFAULT_MAX_BUFFER_MS * buffer, DEFAULT_BUFFER_FOR_PLAYBACK_MS, DEFAULT_BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS)
        .setBufferDurationsMsForLocalPlayback(...)
        .setPlayerTargetBufferBytes(PlayerId.PRELOAD.name, maxPreloadBufferBytes)
        .build();
}
```

`player/exo/ExoMediaSourceFactory.java`：

```java
DataSource.Factory dsf = createDataSourceFactory(ExoUtil.extractHeaders(mediaItem), ExoUtil.extractAuth(mediaItem));
MediaSource.Factory factory = new DefaultMediaSourceFactory(dsf, extractorsFactory).setSubtitleParserFactory(subtitleParserFactory);
return new ContentTypeResolvingMediaSource.Factory(factory, dsf);
// createDefaultExtractorsFactory(): setTsExtractorTimestampSearchBytes(...*10)、setMatroskaExtractorFlagsForHttpSources(FLAG_DEFER_SEEK_FOR_CUES)
```

其中 `setBufferDurationsMsForStreaming`、`setPlayerTargetBufferBytes`、`ContentTypeResolvingMediaSource`、`SubtitleTranscriptParserFactory`、`FLAG_DEFER_SEEK_FOR_CUES`、`androidx.media3.ui.danmaku.*`、`androidx.media3.ui.PlayerSeekView` 均非上游公开 API。

> 对 M3CatVod 的直接价值：`PlayerSetting.getBuffer()` 把 `DefaultLoadControl` 的 2500/5000 ms **按倍数放大**，正是 SOURCE-03-C 里"夸克低吞吐导致反复 rebuffer"的产品级缓解手段（不改码率、不改网络）。M3CatVod 目前用 `video_player`，**没有暴露 LoadControl**（P3.6-1 已证注入点不存在）。

### 2.5 设置层（功能开关的真实清单）

`setting/` 共 10 个类：`AudioSetting`、`DanmakuSetting`、`DecodeSetting`、`LiveSetting`、`PlayerSetting`、`PreloadSetting`、`Setting`、`SpeedSetting`、`SubtitleSetting`、`VideoSetting`。

`PlayerSetting` 公开项（节选，实测）：

- 引擎 `ENGINE_EXO=0 / ENGINE_MPV=1`、`getEngineCount()`、`isExo/isMpv`、`putEngine`
- 渲染 `RENDER_SURFACE=0 / RENDER_TEXTURE=1`、`getRender/putRender`
- 画面 `getScale/putScale/MAX_SCALE=2`、`getScaleMode(index)`、`getSize/putSize`
- 后台 `getBackground/putBackground`、`isBackgroundOff/On/PiP`
- **缓冲 `getBuffer/putBuffer`**
- 调试 `isDebug/putDebug`
- MPV `isLibass`、`isMpvGpuNext`、`isMpvVulkan`
- 跳静音 `SpeedSetting.isSkipSilence`
- 解码 `DecodeSetting.isPreferAAC`、`DecodeSetting.isTunnelingEnabled`

---

## 3. 关键调用链（起播）

```
用户点集 → PlaybackIntent → PlaybackActivity.startPlayerInternal(key, result, useParse, timeout, startPos, meta)
  → PlaybackService（若未连接则 bind + MediaController 连接）
  → PlayerManager.parse(...) 或 .start(PlaySpec, timeout, startPositionMs)
  → PlayerEngineFactory 按 PlayerSetting.getEngine() 建 ExoPlayerEngine / MpvPlayerEngine
  → ExoPlayerEngine.setMediaItem → ExoMediaSourceFactory.create(...)
        ├─ ExoUtil.extractHeaders(MediaItem) → DataSource 头（UA/Referer）
        ├─ ExoUtil.extractAuth(MediaItem)    → 网盘鉴权上下文
        └─ ContentTypeResolvingMediaSource   → 类型探测（m3u8/mp4/ts）
  → PlayerManager.onPlaybackStateChanged / onTracksChanged / onVideoSizeChanged
  → PlaybackActivity（MediaController 回调）刷新 UI、写 PlaybackResume/PlaybackLog
```

错误链：`PlayerManager.onPlayerError(PlaybackException)` → `engine.handleError(e)` → `RECOVERED`（内部恢复，继续播）/ `REFRESH`（重新解析直链后重试）/ `FATAL`（提示 + `getErrorMessage`）。

---

## 4. 功能清单（按迁移价值排序）

> 状态列："M3" = M3CatVod 现状。证据列给出 FongMi 源码位置。

| # | 功能 | FongMi 实现（文件:方法） | M3 现状 | 迁移判定 |
| --- | --- | --- | --- | --- |
| 1 | 画面比例/缩放 | `PlayerSetting.getScale/getScaleMode`、`PlaybackActivity` 调 `PlayerView` resize | 有（`aspectMode` 59 处） | 直接复用（行为） |
| 2 | 倍速 + 长按瞬时加速 | `PlayerManager.setSpeed/toggleSpeed/startSpeedPress/endSpeedPress`、`SpeedSetting` | 有（1.0x 菜单） | 直接复用（补长按） |
| 3 | 跳过静音 | `SpeedSetting.isSkipSilence` + `ExoUtil.buildPlayer().setSkipSilenceEnabled` | 无 | 需内核（Media3 API） |
| 4 | 片头片尾 | `canSetOpening/canSetEnding/setEnding/isEndingManaged`、`ChapterDialog` | 无 | 可重写（Dart 定时器+seek） |
| 5 | 章节/版本选择 | `MediaChapter`/`MediaEdition` + `ChapterDialog`/`EditionDialog` | 无 | 需内核（章节由 Media3 提供） |
| 6 | 播放失败自动重试（REFRESH） | `PlayerEngine.ErrorAction` + `onPlayerError` | 有错误页，无自动重解析 | 可重写（Dart 层） |
| 7 | 播放日志/诊断面板 | `PlaybackLog`、`PlaybackSnapshot`、`getPlaybackLog`、`PlaybackDialog`、`isDebug` | 有文件日志（`source_03_b.log`），无 UI | 可重写（Dart UI） |
| 8 | 定时关闭 | `mobile/ui/dialog/ControlDialog.java`（`onTimer`） | 无 | 可重写 |
| 9 | 后台播放 / 画中画 | `PlayerSetting.getBackground`（off/on/PiP）+ Service | 无 | 可重写（需 service 化或 Flutter 插件） |
| 10 | 耳机拔出暂停 / 音频焦点 | `ExoUtil.buildPlayer`：`setHandleAudioBecomingNoisy(true)`、`setAudioAttributes(DEFAULT, true)` | 无 | 可重写（Android 侧） |
| 11 | 缓冲倍数调节 | `PlayerSetting.getBuffer` → `ExoUtil.buildLoadControl` | 无（`video_player` 不暴露） | 需内核（直连 Media3） |
| 12 | 预加载下一集 / 多播放器缓冲 | `PlayerManager.preload/seekToPreloaded`、`DefaultPreloadManager`、`PlayerId.PRELOAD`、`setPlayerTargetBufferBytes` | 无 | 需内核（定制 Media3） |
| 13 | 轨道选择（音/字幕） | `getCurrentTracks/haveTrack/setTrack`、`TrackDialog`、`TrackUtil`、`LangUtil` | 无 | 需内核（直连 Media3） |
| 14 | 字幕样式/字体/偏移 | `applySubtitleStyle`、`SubtitleSetting`、`AndroidFontConfig`、`ExternalFont`、`get/setSubtitleOffsets`、`SubtitleOffsetPanel` | 无 | 需内核 |
| 15 | 外挂/本地字幕扫描 | `LocalSubtitleScanner`、`SubtitleFileContent`、`setSub(Sub)` | 无 | 需内核 + 文件选择 |
| 16 | 字幕搜索 | `SubtitleSearchDialog`（按名称/语言检索） | 无 | 需重写（接口+UI） |
| 17 | 双字幕 | `setSecondarySubtitleSelection/restore` | 无 | 需内核 |
| 18 | 字幕转写（transcript） | `supportsSubtitleTranscript`、`SubtitleTranscriptParserFactory` | 无 | 需内核（定制） |
| 19 | 解码器选择（硬/软/解码器白名单） | `getSupportedDecoderModes/setDecoderMode`、`DecoderManager`、`DecodeTrackSelector`、`DecoderSettingDialog/Panel` | 无 | 需内核（直连 Media3） |
| 20 | 引擎切换 EXO/MPV | `PlayerEngineFactory`、`MpvPlayerEngine`、`PlayerEngineDialog` | 无 | 不可实现（需 libmpv） |
| 21 | 音频/视频特效（预设、预览） | `PlayerEffectManager`、`Exo/Mpv*EffectController`、`AudioSettingPanel`、`VideoSettingPanel` | 无 | 不可实现（需定制特效链） |
| 22 | 弹幕（渲染/样式/发送/搜索/屏蔽词） | `androidx.media3.ui.danmaku.*`、`DanmakuPlayerViewController`、`DanmakuSetting`、`DanmakuDialog/Panel/Setting/Search` | 无 | 不可实现（依赖定制 Media3）+ 可另立项自研 |
| 23 | 直播弹幕 | `LiveDanmaku`、`LivePlaybackController` | 无 | 不可实现（同上） |
| 24 | 直播时移 | `TimeshiftPlayback` | 无 | 不可实现 |
| 25 | 投屏 DLNA | `playback/ExternalPlayback`、`dlna/`、`activity_cast.xml` | 无 | 需重写（独立模块，可后置） |
| 26 | 用户自定义按钮（脚本） | `MpvScripts` + `ExoCommand` + `PlaybackButtonsView` + `PlaybackButtonsDialog` | 无 | 不可实现（依赖引擎命令） |
| 27 | Cloudflare/Web 挑战 | `BrowserWebView` + `showWebChallenge` | 无（已用 WebView 嗅探） | 可重写 |
| 28 | 碟片菜单（DVD/BD） | `DiscMenuController`、`onDiscMenuOpened` | 无 | 不可实现 |
| 29 | 播放器内页面（选集/线路） | `PlaybackContentDialog/Panel`、`PlaybackContentAdapter` | 有（`player_library_panel`） | 已超越（合并单入口） |
| 30 | 手势（音量/亮度/进度/长按倍速） | `CustomMovement`、`ProgressLayout` | 有（`player_gesture_layer`） | 直接复用 |

---

## 5. 与 M3CatVod 的差异矩阵（结构层）

| 维度 | FongMi 5.8.7 | M3CatVod 现状 | 差距性质 |
| --- | --- | --- | --- |
| 播放内核 | 定制 Media3（EXO）+ libmpv | `video_player` 2.10 → media3 1.9.2（插件内） | **架构级**：无直连、无 API 暴露 |
| 进程模型 | `PlaybackService` + MediaSession | 进程内 `PlayerFacade` | 架构级 |
| 引擎抽象 | `PlayerEngine` 接口 + 工厂 | 无（单一实现） | 需新增抽象 |
| 状态模型 | `PlaybackSnapshot`/`PlaybackLog` + LiveData | `PlayerSnapshot` + Riverpod | 已具备，语义需补 |
| 设置模型 | 10 个 Setting 类 + SharedPreferences | `player_option_sheets` + provider | 需建 `PlayerSettings` |
| 能力协商 | `canSet*`/`supports*` 守卫 | 无 | 需建 `PlayerCapabilities` |
| UI 形态 | 手机/TV 两套 flavor + 30 面板 | 单一 M3 Expressive（C/D/竖屏） | **M3 更优，不回退** |
| 弹幕 | 内核级 | 无 | 需定制内核或自研 |
| 字幕 | 内核级（样式/偏移/双字幕/转写） | 无 | 需内核 |
| 诊断 | 日志对象 + 面板 | 文件日志 + `SOURCE_03_B` 标记 | 已够用，补 UI 即可 |

---

## 6. 迁移分类（P1 之后的实施边界）

### 6.1 可直接复用（行为级重写，不引入依赖）

画面比例、倍速与长按加速、片头片尾跳过、失败自动重试（REFRESH 语义）、播放日志面板、定时关闭、后台/画中画、耳机拔出暂停、Cloudflare 挑战、手势体系。

### 6.2 需重写且需先改内核（`video_player` → 直连 Media3）

音视频轨选择、字幕轨/外挂字幕/字体/偏移、双字幕、解码器选择、章节与版本、缓冲倍数、预加载、播放器内日志详情。

> 前置条件：M3CatVod 需要一个自己的 `PlayerEngine`（ExoPlayer 实例 + `PlayerView`/`SurfaceView`），替代 `video_player` 插件。这会影响 `player_facade.dart`、`player_stage.dart`、`player_video_surface.dart` 与历史/续播写入节奏，必须单独立项、单独回归。

### 6.3 现架构下不可实现（需额外制品或自研）

弹幕（依赖定制 Media3 的 `DanmakuPlayerViewController`）、MPV 引擎（libmpv）、音视频特效（定制 effect 链）、直播时移、DLNA 投屏（可独立模块后置）、碟片菜单、脚本按钮。

---

## 7. 目标架构（五层，与任务书一致）

```
UIController (Flutter Widgets)
   └─ PlayerState（不可变快照 + 选择器）
        └─ PlayerFacade（唯一门面：命令 + 订阅）
             ├─ PlayerCapabilities（能力协商：canSet*/supports*/错误码）
             ├─ PlayerSettings（持久化：比例/倍速/缓冲/字幕/片头尾/日志开关）
             └─ PlayerEngine（Dart 抽象）
                  ├─ VideoPlayerEngine（当前实现，能力子集）
                  └─ ExoEngine（未来直连 Media3，能力全集）
```

约束：

- `PlayerFacade` 对外只暴露"意图"（play/pause/seek/selectTrack/setSpeed/setAspect/setBuffer/retry），不暴露引擎类型。
- `PlayerCapabilities` 由引擎声明，UI 只按能力渲染（禁止"假开关"）。
- `PlayerSettings` 与 `PlayerState` 分离：设置可持久化，状态不可持久化。
- 现有 C/D/竖屏三态与折叠屏方向锁**不进入**这一层重构，保持不动（保护清单第 6 项）。

---

## 8. 分阶段建议

| 阶段 | 内容 | 交付门槛 |
| --- | --- | --- |
| P1 | 建 `PlayerCapabilities/PlayerSettings/PlayerState` 三件套，把现有能力（比例/倍速/重试/日志/续播）归一，UI 全部改走能力协商 | 全量回归：巴士闭环 + 玩偶/Quark 续播 + 折叠屏矩阵；无功能回退 |
| P2 | 播放日志面板 + 定时关闭 + 后台/PiP + 耳机拔出 | 真机可验收，不改内核 |
| P3 | **换内核决策点**：评估直连 Media3（ExoPlayer + PlayerView）替代 `video_player` | 需单独立项；先证 `player_view` 全链路可控（缓冲/轨道/字幕） |
| P4 | 字幕（轨/外挂/字体/偏移/双字幕）+ 解码器选择 + 章节版本 | 依赖 P3 |
| P5 | 缓冲倍数 + 预加载（若 P3 完成且定制能力可得） | 依赖 P3/P4 |
| P6 | 弹幕（自研渲染层，脱离定制 Media3） | 独立立项，先做最小渲染原型与性能基线 |

---

## 9. GPL-3.0 合规

- FongMi（`com.fongmi.android.tv`）为 **GPL-3.0** 项目。**不得**把其 Java 源码逐段复制进 M3CatVod 的闭源/专有分发包。
- 本审计只做**行为级观察与重写建议**，未复制任何源文件进 M3CatVod 仓库。
- 若未来决定复用其代码，M3CatVod 必须整体以 GPL-3.0 兼容方式开源分发；如仅借鉴设计（比例、重试语义、面板结构），属独立实现，不受传染。
- 定制 Media3 若来自 FongMi 的 fork，同样受 GPL 约束；商用前需法务确认。

---

## 10. 未决问题（需产品/技术决策）

1. 定制 Media3 的获取途径未知（源码包未含、目录未声明）——**是否向官方索取 artifact 或 fork？**
2. M3CatVod 是否接受"放弃 `video_player`、直连 Media3"的架构变更（影响 29 个播放器文件与全部回归）？
3. 弹幕是"必须"还是"加分项"？若是加分项，建议自研渲染层（Canvas/Flutter），不引入定制 Media3。
4. MPV 引擎是否真的需要（体积 + 许可 + 维护成本）？
5. 后台播放/PiP 是否由产品定义（会影响 Service 化改造）。

---

## 11. 本次审计的取证方式

- 只读：全部结论来自源码静态阅读（`Select-String` / `read`）与既有真机日志，不构建、不安装、不改代码。
- 版本核验：读 `app/build.gradle`。
- 依赖缺失：`gradle/libs.versions.toml` 全量 + 全仓 `*.gradle|*.toml|*.kts` 搜 `media3|exoplayer`（0 命中）。
- 定制 API：`player/exo/ExoUtil.java`、`player/exo/ExoMediaSourceFactory.java` 的实际调用点。
- M3 现状：`lib/ui/player/`（29 文件清单）+ 关键词命中统计（`danmaku 0 / decoder 0 / preload 0 / timeshift 0 / skipSilence 0`）。
