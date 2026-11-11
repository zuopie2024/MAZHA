# SOURCE-P2-06-3-4-B2-0：Media3 HLS MediaSource 接入只读审计

> 性质：**只读审计**。未修改任何生产代码、未重建 APK、未安装新包、未进入 B2-1。
> 目标：查清 Media3 为什么没有把本地代理 URL 当成 HLS，并给出可长期维护的接入方式。

---

## 1. 基线与证据来源

| 项目 | 实测值 |
| --- | --- |
| HEAD | `971cfaf`（`main`） |
| 工作区 | `git status --porcelain` 为空 |
| B1 代码提交 | `7b38342`（是 HEAD 的祖先） |
| B1 文档提交 | `971cfaf`（= HEAD） |
| B0 代码/文档 | `572c9a3` / `7dfef45`（均为祖先） |
| 已安装 APK | `17,058,995 B` / `25A42C1727CFB335308D310C9B1FE3E110B0F31F1196B48E7849ED5EFBDBDB9F` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-10 19:09:59` |

证据目录 `docs/evidence/source_p2_06_3_4_b2_0/`：

| 文件 | 内容 |
| --- | --- |
| `b20_baseline.txt` | 本轮实测 HEAD / status / APK / 设备字段 |
| `b20_playback_shijie.log` | 本轮只读复现：App 内播放视界，`PROXY hls 200` 后 `Source error` |
| `b20_uri_probe.txt` | **真机** `android.net.Uri` 解析结果（自建 dex，`app_process` 运行，不涉及 App 进程） |
| `b20_proxy_path_suffix.txt` | 9978 对 `/proxy`、`/proxy.m3u8`、`/whatever.m3u8` 的响应矩阵 |
| `b20_media3_infer.txt` | media3 1.9.2 字节码摘录（`javap -c`，取自 Gradle 缓存的 AAR） |
| `b20_plugin_chain.txt` | `video_player` 2.14.1 / `video_player_android` 2.12.2 的实际链路与行号 |
| `b20_app_chain.txt` | 本项目播放调用链与 kernel 侧 URL 生成位置 |

**证据缺陷记录**：B1 交付的 `docs/evidence/source_p2_06_3_4_b1/playback_shijie_b1_full.log` 内容为 3023 行空行（采集脚本 `$_.Line` 用在字符串上导致丢内容），本轮已用 `b20_playback_shijie.log` 重新取证。B1 其它日志（`playback_shijie_b1.log`）内容完整，不受影响。

---

## 2. 当前播放器调用链（实际文件 / 类 / 行号）

```
lib/ui/player/player_view.dart:356                       PlayerStage(url: …, headers: …)
        ↓
lib/ui/player/widgets/player_stage.dart:223              VideoPlayerFacade(url: widget.url, headers: widget.headers)
        ↓
lib/ui/player/controller/player_facade.dart:78           VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: headers)
        ↓  （Dart 侧到此为止，没有 formatHint）
video_player 2.14.1  lib/video_player.dart:604           VideoCreationOptions(dataSource: DataSource(uri, formatHint: formatHint, httpHeaders: …))
        ↓  Pigeon
video_player_android 2.12.2  Messages.kt:520             CreationOptions.formatHint: PlatformVideoFormat?
        ↓
VideoPlayerPlugin.java:127-152                           videoAssetWithOptions(): formatHint == null → StreamingFormat.UNKNOWN
        ↓
HttpVideoAsset.java:40-57                                MediaItem.Builder().setUri(assetUrl)  （mimeType 仅在 streamingFormat != UNKNOWN 时 setMimeType）
        ↓
HttpVideoAsset.java:80                                   new DefaultMediaSourceFactory(context).setDataSourceFactory(DefaultDataSource.Factory(...))
        ↓
VideoPlayer.java:84                                      exoPlayer.setMediaItem(mediaItem)
        ↓
media3 1.9.2  DefaultMediaSourceFactory.createMediaSource(MediaItem)
```

关键事实：

1. **Dart 侧当前没有传 `formatHint`**（`player_facade.dart:78` 只有 `httpHeaders`）。
2. 插件**已经支持** `formatHint`（`networkUrl` 参数 → `DataSource.formatHint` → Pigeon → `PlatformVideoFormat.HLS`），无需 fork。
3. 项目**没有**自定义 `MediaSourceFactory` / `DataSource.Factory` / 原生播放器封装：`android/app` 下 `media3|ExoPlayer|MediaSource` grep 零命中；`pubspec.yaml` 只有 `video_player`，没有 `media_kit` / `chewie` / `better_player`。
4. 顶层代理 URL 的 path 由 kernel 生成：`android/kernel/src/main/java/com/github/catvod/Proxy.java:17 getUrl()` 返回 `http://127.0.0.1:<port>/proxy`，`crawler/Spider.java:73` 用 `Uri.parse(Proxy.getUrl(local)).buildUpon()` 拼查询串；站源/guard 再追加 `?do=m3u8&url=…&headers=…`。**Dart 与代理服务都不参与这条 URL 的路径构造**。

---

## 3. Media3 的 MediaSource 选择机制（1.9.2 实测字节码）

`b20_media3_infer.txt` 摘自 Gradle 缓存 `androidx.media3:media3-exoplayer:1.9.2` / `media3-common:1.9.2` 的 `classes.jar`：

**① `DefaultMediaSourceFactory.createMediaSource(MediaItem)`**

```
100: getfield  MediaItem$LocalConfiguration.uri
107: getfield  MediaItem$LocalConfiguration.mimeType
110: invokestatic  Util.inferContentTypeForUriAndMimeType(Uri, String)
```

**② `Util.inferContentTypeForUriAndMimeType(Uri, String)`**

```
0: aload_1
1: ifnonnull 9          // mimeType == null → inferContentType(uri)
4: aload_0
5: invokestatic inferContentType(Uri)
…
76: ldc "application/x-mpegURL"
85: iconst_1
118: tableswitch { 1: 150, … }
150: iconst_2            // → CONTENT_TYPE_HLS = 2
156: iconst_4            // default → CONTENT_TYPE_OTHER
```

即：**mimeType 命中 `application/x-mpegURL` 才返回 HLS(2)；mimeType 为 null 时完全按 URI 推断。**

**③ `Util.inferContentType(Uri)`**

```
31: Uri.getLastPathSegment()
43: bipush 46            // '.'
45: String.lastIndexOf('.')
53-60: substring(ext) → inferContentTypeForExtension(ext)
65-73: != 4 时直接返回
74: ISM_PATH_PATTERN 匹配（`.ism/Manifest` 等）
```

**④ `inferContentTypeForExtension(String)`**：`m3u8` → HLS(2)、`mpd` → DASH(0)、`ism/isml` → SS(1)，其余 OTHER(4)。

**⑤ 工厂选择**：`DefaultMediaSourceFactory$DelegateFactoryLoader` 里按类型反射构造

```
"androidx.media3.exoplayer.hls.HlsMediaSource$Factory"
"androidx.media3.exoplayer.dash.DashMediaSource$Factory"
"androidx.media3.exoplayer.smoothstreaming.SsMediaSource$Factory"
"androidx.media3.exoplayer.rtsp.RtspMediaSource$Factory"
```

`media3-exoplayer-hls` 已在 `video_player_android/android/build.gradle.kts` 的依赖里（`exoplayerVersion = "1.9.2"`），HLS 工厂可被反射到；否则会抛「module not present」。

---

## 4. 失败证据链

### 4.1 真机 Uri 实测（`b20_uri_probe.txt`）

```
url=http://127.0.0.1:9978/proxy?do=m3u8&url=…
  path=/proxy
  lastPathSegment=proxy  ext=(none)          ← 没有扩展名
url=http://127.0.0.1:9978/proxy.m3u8?do=m3u8&url=…
  path=/proxy.m3u8
  lastPathSegment=proxy.m3u8  ext=m3u8       ← 有扩展名
url=https://…/index.m3u8       lastPathSegment=index.m3u8  ext=m3u8
url=https://…/def.mp4          lastPathSegment=def.mp4     ext=mp4
```

### 4.2 运行时（`b20_playback_shijie.log`，本轮复现）

```
player[视界] flag=FF有广 id=https://super.ffzy-online6.com/20261102/44636_3df77411/index.m3u8@ffm3u8@…
PROXY hls status=200 in=97 out=408 base=super.ffzy-online6.com manifest=1 segment=0
PROXY request do=m3u8 url_len=77 status=200 ms=933
PLAYER flag=FF有广 url.len=326 jx= parse=0
PROXY hls status=200 in=97 out=408 …            ← 第二次仍是 master
ExoPlayerImplInternal: yx: Source error
  Caused by: kn1: None of the available extractors (…) could read the stream. {contentIsMalformed=false, dataType=1}
PLAYER init failed: PlatformException(VideoError, Video player had error yx: Source error, null, null)
```

- 两次请求都是 `in=97`（master 大小），**没有任何 `in≈33k` 的 variant 请求**。
- `None of the available extractors … could read the stream` 是 **ProgressiveMediaSource** 的典型失败：它把 URL 当普通媒体文件，交给 `BundledExtractorsAdapter` 嗅探容器；HLS 文本没有容器签名，因此 `NoDeclaredBrand`。
- 若走 `HlsMediaSource`，会先解析 `#EXTM3U` 再按 variant 拉子清单，不会出现 extractor 嗅探错误。

### 4.3 结论（证据等级）

| 结论 | 等级 | 依据 |
| --- | --- | --- |
| `MediaItem.mimeType` 为 null | **observed（推导自可执行代码 + 日志）** | 插件源码：`StreamingFormat.UNKNOWN` → 不 setMimeType；Dart 未传 formatHint |
| Media3 因此走 URI 推断 | **observed** | 字节码 `createMediaSource` → `inferContentTypeForUriAndMimeType` |
| `/proxy` 无扩展名 → OTHER(4) | **observed** | 真机 Uri 实测 + 字节码扩展名分支 |
| 实际选择的是 ProgressiveMediaSource | **derived（强）** | OTHER(4) → 默认工厂 progressive；日志中的 extractor 嗅探失败只在这一路径出现 |
| 没有请求 variant | **observed** | 日志中无第二类 `in=` 值 |

---

## 5. 候选方案对比

| 维度 | A. 路径加 `.m3u8` | B. `formatHint: VideoFormat.hls` | C. 原生 `HlsMediaSource.Factory` | D. 其它 |
| --- | --- | --- | --- | --- |
| 实现位置 | Dart：把 `…/proxy?` 改成 `…/proxy.m3u8?`（或由代理侧生成） | Dart：`networkUrl(..., formatHint: VideoFormat.hls)` | 原生：自建 `MediaSourceFactory` / 播放器 | 见 §5.5 |
| 是否 fork 插件 | 否 | 否 | **是**（fork `video_player_android` 或自写 MethodChannel 播放器） | — |
| 改公共播放接口 | 否（URL 变了，接口不变） | 否（多一个参数） | **是**（新增原生接口/生命周期） | — |
| 对 MP4/MKV/DASH | 无影响（只对 do=m3u8 加后缀） | 需要判定 HLS，判错会把 MP4 当 HLS → **必须严格判定** | 需要自己按类型分流，回归面最大 | — |
| 对站源直连 | 无影响（直连 URL 不经过代理） | 无影响 | 无影响但改动面大 | — |
| 对本地代理 URL/头 | 路径变化，`do/url/headers` 查询不变；**已验证服务端忽略 path** | URL 完全不变，`headers` 继续走插件 | 需自行重建 `DataSource.Factory`，headers 逻辑要重写 | — |
| 错误恢复/续播/切集 | 不变 | 不变 | 需重新实现 seek/续播/切集事件桥接 | — |
| 升级维护风险 | 低（依赖 Media3 的扩展名规则，属公开行为） | 低（`formatHint` 是插件公开 API，Android-only） | **高**（跟 Media3/插件版本强耦合） | — |
| 真机可验证性 | 高：日志出现 variant 请求 | 高：同左 | 高 | — |

### 5.1 方案 A 的额外实测（`b20_proxy_path_suffix.txt`）

```
/proxy?do=ck              -> 200
/proxy.m3u8?do=ck         -> 200
/whatever.m3u8?do=ck      -> 200      ← ProxyServer 完全不看 path
/proxy.m3u8?do=m3u8&url=… -> 200 application/vnd.apple.mpegurl
```

也就是说：**给路径加 `.m3u8` 不需要改代理服务**。代价是必须在 Dart 层对 URL 做字符串改写（顶层 URL 由 kernel 生成，Dart 只能改写）。

### 5.2 方案 B 的可行性

- `video_player` 2.14.1 的 `VideoPlayerController.networkUrl` 有 `formatHint` 参数（`lib/video_player.dart:450-452`）。
- `video_player_android` 2.12.2 把它一路传到 `MediaItem.setMimeType(MimeTypes.APPLICATION_M3U8)`（`HttpVideoAsset.java:43-56`）。
- **不需要 fork，不需要新依赖，不改原生。**

### 5.3 方案 C 的问题

要做原生 `HlsMediaSource.Factory`，等于在 App 内重建一套播放器：`ExoPlayer` 生命周期、`SurfaceProducer`、事件回传（时长/缓冲/错误）、`DataSource` 头、与 Flutter 纹理的绑定都要自己维护。当前 `video_player_android` 已经把这些做完，C 只增加维护面，不增加能力。

### 5.4 方案 D（其它）

| 备选 | 结论 |
| --- | --- |
| D1 让代理返回 `Content-Type: application/vnd.apple.mpegurl` 依赖 Media3 嗅探 | **无效**：`DefaultMediaSourceFactory` 只看 mimeType/URI 扩展名，不看 HTTP Content-Type |
| D2 用 `VideoPlayerController.networkUrl` + 自定义 `httpHeaders` 传 `Accept` | 与 MediaSource 选择无关 |
| D3 在代理里把 path 直接改成 `…/xxx.m3u8`（服务端生成 URL） | 与 A 同源，但需要改 `ProxyUrls`/`HlsProxy`（B1 文件），并把 kernel 生成的顶层 URL 也覆盖 → 改动面比 A 大 |
| D4 换成 `media_kit`/`fvp` 等播放器 | 引入新原生依赖与解码差异，回归面最大，且无法解释当前失败 |

### 5.5 各方案对"是否影响现有站源直连"的验证

- 直连 MP4（Dm84）走 `https://…mp4`，扩展名推断为 OTHER → progressive，与 B1 前一致（B1 真机 `PLAYER init ok` 已证明）。
- 方案 B 若判定条件写成「`do=m3u8` 或 `.m3u8` 结尾」，直连 mp4 不会被误判。

---

## 6. 推荐方案与理由

**推荐：方案 B（显式 `formatHint: VideoFormat.hls`）为主，方案 A 作为可选加固，不在同一批次同时上。**

理由：

1. **语义正确**：HLS 是内容类型，不是文件后缀；`formatHint` 是插件为此提供的公开能力，Media3 拿到 `application/x-mpegURL` 后走 `HlsMediaSource`，不依赖任何启发式。
2. **改动面最小且可控**：只动 `player_facade.dart`（或 `player_stage.dart` 传参）+ 一个判定函数；不碰代理、不碰 kernel、不碰站源。
3. **可回滚**：不改 URL，不改服务端，出问题只需删掉 `formatHint` 参数。
4. **可验证**：真机上只要看到 `PROXY hls … in=97` 之后出现对 variant 的请求（`in=三万多`），就说明 `HlsMediaSource` 生效。
5. **A 的定位**：如果将来出现"播放器不认 formatHint 但认后缀"的组件（例如切换到别的播放器），A 是天然兼容层；现阶段不必同时上，避免两套机制并存难以定位问题。

**判定 HLS 的条件（B2-1 用）**：

```dart
final bool isHls = uri.queryParameters['do'] == 'm3u8' || uri.path.toLowerCase().endsWith('.m3u8');
```

只对 `networkUrl` 生效；MP4/MKV/直连 HLS（真 `.m3u8`）都能正确分类。

---

## 7. 兼容性与回归风险

| 风险 | 评估 | 缓解 |
| --- | --- | --- |
| 误判 MP4 为 HLS | 中（若判定过宽） | 判定仅认 `do=m3u8` 或 `.m3u8` 结尾；单测覆盖 mp4/mkv/无扩展名 |
| HLS 分支下 headers 丢失 | 低 | `formatHint` 与 `httpHeaders` 互不影响；插件 `HttpVideoAsset` 同时设置 DataSource 头 |
| 明文 HTTP 到 127.0.0.1 被 Android 拦截 | **已排除** | B1/B2-0 日志里 ExoPlayer 已成功从 9978 取到 200 清单 |
| `formatHint` 在非 Android 平台被忽略 | 低（本项目只发 Android） | 文档标注 Android-only |
| 升级 `video_player` 后 API 变化 | 低 | `formatHint` 自 2.x 起稳定存在；升级时跑一次 HLS 冒烟 |
| HLS 播放时 `duration`/seek 语义变化 | 中 | 直播/点播时长由 HLS 清单决定；B2-1 需回归续播与切集 |
| 分片仍 501（B1 未实现） | **必然** | 属 B2-2 范围；B2-1 只验证"进入了 HLS 路径并请求 variant" |

---

## 8. 最小验证实验设计（B2-1 用，不在本阶段执行）

**实验 E1：formatHint 生效性**

1. 改动：`player_facade.dart` 增加 `VideoFormat? format`，`player_stage.dart:223` 传入由 URL 判定的 `format`。
2. 不改代理、不改 kernel、不重建 HLS 逻辑。
3. 预期日志（真机）：
   - 仍出现 `PROXY hls status=200 in=<master 大小>`；
   - **新增**第二次请求，`in=` 为 variant 清单大小（视界约 33 KB / 光影约 560 KB）；
   - `PLAYER init` 不再报 `NoDeclaredBrand`；由于 `do=segment` 仍 501，错误应变为分片加载失败（`ERROR_CODE_IO_...` / 501 响应），而不是 extractor 嗅探失败。
4. 判定：出现 variant 请求 = E1 成功（HLS 路径生效）；否则回滚 formatHint，改做 E2。

**实验 E2：路径后缀（方案 A）**

1. 改动：只在 Dart 层把 `…/proxy?` 改写为 `…/proxy.m3u8?`（或由 `ProxyUrls` 生成时带上，属 B1 文件，需另行授权）。
2. 预期：与 E1 相同（出现 variant 请求）。
3. 判定：与 E1 对比，确认两条路径都能进入 HLS；据此决定长期采用哪条。

两项实验都必须保持 `do=segment` 仍 501，不得顺手实现分片。

---

## 9. 未知项与证据缺口

| 编号 | 未知 | 现状 | 最小验证 |
| --- | --- | --- | --- |
| U1 | `formatHint` 在**本机 release 包**上是否真的让 ExoPlayer 走 `HlsMediaSource` | **UNKNOWN**（需改代码重建才能观测） | 实验 E1 |
| U2 | 加 `.m3u8` 后缀是否足以改变行为 | **UNKNOWN**（逻辑上成立，未在 App 内实测） | 实验 E2 |
| U3 | Media3 实际选择的 MediaSource 类型能否直接打印 | 无公开日志开关；当前只能由错误签名反推 | B2-1 可在 debug 构建用 `EventLogger`/`MediaSource` 类型日志辅助（仅调试） |
| U4 | 站源是否还有其他形式的 HLS URL（无 `do=m3u8`、非代理） | **UNKNOWN** | 抽样 8 源 playerContent 统计 URL 形态 |
| U5 | HLS 播放下的续播/切集行为 | **UNKNOWN** | B2-1 冒烟（进入播放页 → 退出 → 续播） |

已排除的假设：

- 「Content-Type 会决定 MediaSource」——字节码证明不会。
- 「明文 127.0.0.1 被 Android 拦」——日志证明 ExoPlayer 已成功取到 200。
- 「需要 fork 插件才能表达 HLS」——`formatHint` 已经在现有版本里。

---

## 10. 是否具备进入 B2-1 的条件

**具备（限于方案 B 的最小改动）**，但需遵守：

1. B2-1 只做「HLS 判定 + `formatHint`」，**不实现 `do=segment`**、不做 Range/206、不改代理与 kernel。
2. 必须先写单元/组件测试：判定函数对 `mp4` / `mkv` / 无扩展名 / `do=m3u8` 四类输入的期望值。
3. 真机验收以「是否出现 variant 请求」为唯一 HLS 生效判据，不以「是否起播」为准（分片仍 501）。
4. 若 E1 失败，再评估方案 A；不得同时上两套。

**当前审计结论**：Media3 未进 HLS 路径的原因已经闭环到具体代码行——`player_facade.dart:78` 未传 `formatHint` → 插件 `StreamingFormat.UNKNOWN` → `MediaItem.mimeType` 为空 → `Util.inferContentType` 对 `/proxy` 判定 OTHER → ProgressiveMediaSource。修复路径明确、可回滚、可验证。
