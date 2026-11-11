# SOURCE-P2-06-3-4-B2-1：HLS 类型识别与 Media3 接入验证

> 基线：`d7ad7e2`（B2-0 审计提交）。本阶段只做「HLS 判定 + `formatHint` 传递」，
> 未实现 `do=segment`，未改代理服务，未改播放器架构。

---

## 1. 基线与变更范围

| 项 | 值 |
| --- | --- |
| 开工 HEAD | `d7ad7e2`（`main`，clean） |
| B0/B1 提交 | `572c9a3` / `7dfef45` / `7b38342` / `971cfaf` 均在历史中 |
| 开工 APK | `17,058,995 B` / `25A42C17…BDB9F`（设备 `lastUpdateTime=2026-11-10 19:09:59`） |
| 设备 | SM-W9025 / Android 15 |

**改动文件（2 个，均在生产代码允许范围内）**

| 文件 | 改动 |
| --- | --- |
| `lib/ui/player/controller/player_facade.dart` | 新增 `isHlsSourceUrl(String)` 判定；新增 `@visibleForTesting static VideoPlayerController buildNetworkController(String, Map)`；`initialize()` 改用它，并在 `SOURCE_03_B header.datasource` 日志尾部追加 `hint=hls|-` |
| `test/player_hls_hint_test.dart`（新增） | 11 个测试，覆盖判定与 `formatHint` 传递 |

未改动：`android/**`、`pubspec.yaml`、`spider/**`、`ProxyServer`、`HlsProxy`、`HlsManifest`、`ProxyUrls`、`UpstreamTransport`、Quark、搜索、调度器、健康度、白名单、TMDB、详情、导航、其它 UI。

---

## 2. 判定规则

```dart
bool isHlsSourceUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  return _hasManifestDo(uri) || _pathLooksLikeHls(uri.path);
}
```

- **`do=m3u8`**：按 `&` 切分原始 query，键必须精确等于 `do`，值（只解一次百分号）忽略大小写等于 `m3u8`；
  **首个 `do` 生效**，与 `ProxyServer.parseQuery` 的 `if (!params.containsKey(key)) params.put(...)` 完全一致，避免「提示说 HLS、服务端按 segment 路由」的分歧。
- **路径后缀**：`uri.path` 转小写后 `endsWith('.m3u8')`，因此 `.M3U8` 也命中，`a.m3u8x` / `a.m3u8/extra` 不命中。
- **不误判**：`?q=m3u8`、`?xdo=m3u8`、`?m3u8=1`、`?url=https%3A%2F%2F…%2Findex.m3u8`（无 `do`）全部判为非 HLS。
- **不改 URL**：判定只读；controller 用原始字符串 `Uri.parse(url)`，`dataSource` 与传入值逐字节相同，查询参数（含 `url` / `headers`）不解码、不重排。

## 3. 类型传递

```dart
VideoPlayerController.networkUrl(
  Uri.parse(url),
  httpHeaders: headers,
  formatHint: isHlsSourceUrl(url) ? VideoFormat.hls : null,
);
```

- 只走 `video_player` 公开 API：`formatHint`（`VideoPlayerController.networkUrl` 命名参数）→ 插件 `StreamingFormat.HTTP_LIVE` → `MediaItem.setMimeType(MimeTypes.APPLICATION_M3U8)` → Media3 `HlsMediaSource`。
- 非 HLS 传 `null`，与改动前**完全相同**（原构造器默认即 `null`），MP4/MKV/DASH 行为不变。
- 未 fork 插件、未自建 `HlsMediaSource.Factory`、未改原生、未引入依赖、未改代理 URL 格式、未用 Content-Type 猜测。

---

## 4. 自动化测试（11 例全过）

命令：`flutter test test/player_hls_hint_test.dart` → `+11: All tests passed!`

| # | 用例 | 期望 | 结果 |
| --- | --- | --- | --- |
| 1 | `do=m3u8`（含编码 `url`/`headers` 参数） | HLS | PASS |
| 2 | `do=segment&url=…index.m3u8` | 非 HLS | PASS |
| 3 | `def.mp4` / `def.MP4?sign=` / `def.mp4/index.html` | 非 HLS | PASS |
| 4 | `def.mkv` | 非 HLS | PASS |
| 5 | `INDEX.M3U8` / `a.M3u8?t=1` / `do=M3U8` | HLS | PASS |
| 6 | `?q=m3u8`、`?xdo=m3u8`、`?do=m3u8x`、`?m3u8=1`、`?url=…m3u8` | 非 HLS | PASS |
| 7 | HLS URL 经 controller 后 `dataSource` 逐字节相同、`queryParameters['url'|'headers'|'do']` 完整 | 不丢参数 | PASS |
| 8 | `httpHeaders` 传入后 `identical(map)` 且键值可读 | 不丢 headers | PASS |
| 9 | `?a=1&do=m3u8&b=2` → HLS；重复 `do` 按首个生效 | 无关参数不影响 | PASS |
| 10 | 空串、空白、`not a url`、`http://`、`://bad`、`%E0%A4%A`、`http://[::1`、`?do=%E0%A4%A`、`?do` | 全部非 HLS 且不抛异常 | PASS |
| 11 | `buildNetworkController`：HLS → `VideoFormat.hls`；MP4/segment → `null`，headers 保留 | — | PASS |

`flutter analyze lib/ui/player/controller/player_facade.dart test/player_hls_hint_test.dart` → **No issues found!**

全量 `flutter test`：**241 passed / 1 failed**，唯一失败为 `test/app_smoke_test.dart`（`WebViewPlatform.instance` 未注入，**改动前同样失败**，已在 `git stash` 后复验）。

---

## 5. 构建与安装

| 项 | 值 |
| --- | --- |
| 构建命令 | `flutter build apk --release --split-per-abi` |
| APK | `17,060,839 B` / `1EC14751E9E6F97A9821DB97CBB55D7A70B0AFD31D929A9E40E405F3283BA2BC` |
| 安装 | `adb install -r` → `Success` |
| 设备 | `lastUpdateTime=2026-11-11 08:37:40` |

构建期间的环境修正（不改仓库）：`android/local.properties` 的 `sdk.dir` 与 `flutter config --android-sdk` 指向本机真实 SDK `D:\dev\android-sdk`（原指向不存在的 `D:\DP\ZBox\toolchain\android-sdk`）；`android/local.properties` 属 `.gitignore`，不进提交。

---

## 6. 真机验收

### A. 视界 HLS（`b21_playback_shijie_proxylog.txt`）

```
PROXY hls status=200 in=97   out=408    base=super.ffzy-online6.com manifest=1 segment=0
PROXY hls status=200 in=27002 out=187706 base=super.ffzy-online6.com manifest=0 segment=496
PROXY request do=segment url_len=116 status=501
```

- Master 请求 200（97 B → 重写 408 B，1 个 variant）；
- **Variant 请求出现**（27,002 B → 重写 187,706 B，496 个分片）；
- 分片请求进入代理路由并返回 **501**（本阶段预期限制）；
- 播放器错误从 `NoDeclaredBrand / None of the available extractors` 变为 `Caused by: kb0: Response code: 501`。

### B. 光影 HLS（`b21_playback_guangying.txt`、`b21_guangying_cross_host.txt`）

```
PROXY hls status=200 in=102    out=217    base=v14.wsyzym3u8.com manifest=1
PROXY hls status=200 in=165684 out=231545 base=v14.wsyzym3u8.com manifest=0 segment=983
PROXY request do=segment url_len=171 status=501
Caused by: kb0: Response code: 501
```

跨 host 校验（variant 内首个分片）：

```
http://127.0.0.1:9978/proxy?do=segment&url=https%3A%2F%2Fv14.wsyzyts.vip%2F…%2FWxH5HKghQy.ts%3Fsign%3D1794365139-…
```

主清单 host `v14.wsyzym3u8.com` → 分片 host `v14.wsyzyts.vip`，**跨 host 保留且完整编码**；`?sign=` 查询参数未被二次解码破坏（`%3F` / `%3D` 仍为编码态）。

### C. Dm84 MP4 回归（`b21_playback_dm84_mp4.txt`、`ui_dm84_player.png`）

```
PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4
PLAYER flag=线路1 url.len=142 jx=0 parse=0
AGG playback sid=Dm84 level=playUrlReturned state=candidate
PLAYER init ok dur=0:23:49.828 size=1920x1080 aspect=1.7777…
```

- 206 分段响应、`video/mp4` 类型、真实初始化成功（1920×1080，时长 23:49.828）；
- 全程 **无 `PROXY hls`** 请求 → MP4 未被声明为 HLS，直连链路未退化；
- 截图含画面与弹幕。

### D. 公共回归

- 端口（`b21_ports.txt`）：`*:6678`（guard）、`[::ffff:127.0.0.1]:9978`（应用）、`*:10001`（弹幕，播放时出现）——三者与 B1 一致；
- 聚合搜索（`b21_search_regression.txt`、`ui_results_k2.png`）：`src=8`、`isolated=2`（新6V/AiDj）、`unhealthy=0`、`fail=0`；结果页「3 源有结果 · 3 无结果 · 2 质量隔离」；
- 白名单、Quark 授权、调度器、健康度均未触碰（见 §8 diff）。

---

## 7. 核心验收对照

| # | 验收条件 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | HLS URL 被正确判定 | **PASS** | 11 例单测 + 真机日志 |
| 2 | `formatHint` 确实传入 | **PASS** | 单测断言 `VideoFormat.hls`；行为上 master→variant 链路成立 |
| 3 | Media3 不再按 Progressive 嗅探 Master | **PASS** | 错误由 `NoDeclaredBrand` 变为 `Response code: 501`，无 extractor 嗅探失败 |
| 4 | Variant 请求实际出现 | **PASS** | 视界 `in=27002`、光影 `in=165684` |
| 5 | Segment 进入代理并返回 501 | **PASS** | `do=segment … status=501` 多次 |
| 6 | MP4 直连仍正常 | **PASS** | Dm84 `PLAYER init ok`，无 HLS 请求 |

**结论：PASS**（6/6）。

已知限制（本阶段范围内）：

- B2-1-1 分片仍 501，属 B2-2 范围；播放器 UI 最终展示「播放失败 / Source error」，是分段 501 的直接后果。
- B2-1-2 `SOURCE_03_B` 日志（含 `hint=`）在 release 包未出现在 logcat，`sourceLog` 走 `debugPrint`，Release 下被 `flutter` 层过滤；因此 `hint` 的「传入」由单测断言 + 行为链共同证明，而不是日志。
- B2-1-3 `PROXY hls` 日志落 `System.out`，抓日志需带 `System.out:V`（本阶段已记录，后续 B2-2 沿用）。

---

## 8. 保护范围核对

```
git diff --stat d7ad7e2..HEAD -- android pubspec.yaml spider
（应为空）
```

未改动清单：`android/**`、`pubspec.yaml`、`spider/**`、`ProxyServer`/`HlsProxy`/`HlsManifest`/`ProxyUrls`/`UpstreamTransport`、Quark、搜索与调度、健康度与持久化、白名单、TMDB、详情页、导航栏、其它 UI。

---

## 9. 提交

| 顺序 | 提交 | 内容 |
| --- | --- | --- |
| 1 | 代码提交 | `lib/ui/player/controller/player_facade.dart`、`test/player_hls_hint_test.dart` |
| 2 | 文档提交 | 本文档 + `docs/evidence/source_p2_06_3_4_b2_1/` |

提交后核对：`git status --porcelain` 为空、`git diff d7ad7e2..HEAD -- android pubspec.yaml spider` 为空。

---

## 10. 下一步（不在本阶段执行）

B2-2 才处理 `do=segment`：分片流式透传、Range/206、fMP4 的 `MAP`、AES-128 `KEY`。
本阶段到此停止，等审核。
