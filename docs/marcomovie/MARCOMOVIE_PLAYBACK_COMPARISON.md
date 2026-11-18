# 播放系统对标（MarcoMovie vs MAZHA）

## 1. MarcoMovie 真实实现（文件行号来自解包源码）

| 能力 | 实现 | 证据 |
|------|------|------|
| 解析总控 | `PlaybackController.java`（115 KB） | 类注释：`Playback resolution (direct, plugin/JS player, web resolver, magnet stream), player page lifecycle, mini-player transitions, remote seek gesture, control overlay auto-hide, and watch history bookmark persistence`（:25-31） |
| 解析线程 | `Executors.newCachedThreadPool(... "player-resolve" ...)`，守护线程 | `PlaybackController.java:34-40` |
| 控制层/手势 | `PlaybackControls.java`（137 KB）、`TouchPlayerGesture`、`SeekGesture`、`PlayerChrome`、`PlayerBubble` | 文件存在 + `PlaybackController` 注释提及 gesture/overlay |
| 播放器内核 | `MoviePlayer`、`SystemPlayer`、`DecoderRenderersFactory` | 文件存在；`DecoderRenderersFactory` 表明 Media3 `RenderersFactory` 定制 |
| 软解 | `FfmpegAudioDecoder` / `FfmpegAudioRenderer` / `FfmpegLibrary`、`Gav1Decoder`/`Libgav1VideoRenderer`、`VpxDecoder`/`LibvpxVideoRenderer` | 文件存在 + `assets/decoder-licenses/`（ffmpeg、libgav1、libvpx、abseil） |
| 失败回退 | `PlaybackFailure.decoderFallback(int code)` | `PlaybackFailure.java:5`（按错误码决定是否降级软解） |
| Web 嗅探 | `WebResolver.java`：注入 UA/Referer | `:83-84`（`settings.setUserAgentString`）、`:157-159`（未设 Referer 时用 `view.getUrl()`） |
| 本机回环代理 | `LocalProxy.java`（`loopback-only implementation of the observed CSP HTTP response ABI`，:9） | 线程池 `4..32`（:16）、`static final String token = UUID...`（:15）、`parseContentRange`（:226）、`case 206`（:199） |
| 磁力 | `MagnetStream.java` | 文件存在（README 提到 libtorrent/jlibtorrent） |
| 画质/滤镜 | `VideoFilters`、`VideoFilterDialog`、`VideoOutput` | 文件存在 |
| 字幕/弹幕 | `SubtitleOverlayView`、`DanmakuView`、`DanmakuData` | 文件存在 |

> 注意：`LocalProxy` 是**独立 loopback 服务器**，用于给 WebView/脚本侧提供 CSP HTTP ABI 与 Range 分片；它不是通用 CDN 代理。

## 2. MAZHA 现状（真实文件）

| 能力 | MAZHA 实现 | 状态 |
|------|-----------|------|
| 播放器 | `lib/ui/player/**`（Flutter `video_player` + 平台 Media3） | 已具备（无 FFmpeg/AV1/VP9 软解扩展） |
| 播放地址解析 | `lib/catvod/**` 内核 Java（`CatVodEngine`）+ Dart `catvod_repository` | 已具备（依赖订阅 jar 的 playerContent） |
| 302/Referer/UA | 内核 OkHttp 侧，未系统化 | **不完整**（无统一 header 注入层） |
| Range/206 | Dart 侧有 21 处 Range 相关代码（播放器/下载参数），无本地回环代理 | **缺失**（无 LocalProxy 等价物） |
| URL 过期刷新 | 无（`PlaybackController.java:825` 对应能力在 MAZHA 侧无等价实现） | **缺失** |
| 解码回退 | 依赖系统解码器 | **不完整** |
| 字幕/弹幕 | 播放器有字幕轨道切换 | **部分**（无 ASS/TTML 渲染） |

## 3. 差距结论

- **值得引入（P0）**：URL 过期后的重取与恢复、播放失败的可解释分类（`PlaybackFailure` 思路）、播放解析的独立线程池与取消。
- **值得引入（P1）**：本机 Range 代理（解决网盘直链 302/Referer 与播放器 Range 兼容），但需自研实现，不能复制 GPL 代码。
- **不值得引入**：FFmpeg/AV1/VP9 软解全套（MAZHA 走系统解码 + 网盘直链，收益/维护成本不匹配）。
- **需要重构**：播放器地址解析与 header 注入目前分散在 Dart/Java 两侧，缺统一 `PlaybackResolver` 契约。
