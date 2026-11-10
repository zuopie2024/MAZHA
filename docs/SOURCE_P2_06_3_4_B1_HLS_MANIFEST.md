# SOURCE-P2-06-3-4-B1：HLS Manifest Proxy 实施报告

> 阶段性质：生产代码实施（HLS 清单代理）。本阶段只做 **清单获取与 URI 重写**，不做分片内容传输。
> 基线：`572c9a3`（B0 代码）+ `7dfef45`（B0 文档）。
> 交付范围：`android/catvod/src/main/java/com/m3catvod/proxy/` 下 4 个文件 + 2 个自检文件；不改播放器、站源、调度、健康度、Quark、UI。

---

## 1. 基线核验

| 项目 | 值 |
| --- | --- |
| HEAD | `7dfef45`（branch `main`） |
| 工作区 | `git status --porcelain` 空 |
| 起始 APK | `17,047,723 B` / `29373610270F97EA72632ACA0800AA50C378037D9EE6A6A6A6D2BAF9242B6EDB` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-10 18:36:55` |
| 配置指纹 | `fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0`（48 站 / 启用 47） |
| JDK | `17.0.20.1` |

开工前逐项复核了 `UpstreamTransport`、`ProxyRuntime`、`ProxyDispatch`、`ProxyServer`、`ProxySecurity` 的真实 API（不是照设计假设），确认 `do=m3u8` 的 501 位置在 `ProxyDispatch.handle` 的能力分支。

---

## 2. 变更文件清单

| 文件 | 变更 | 说明 |
| --- | --- | --- |
| `proxy/ProxyUrls.java` | 新增 | RFC3986 编码/单次解码、`isLocalProxy`、`manifestUrl`/`segmentUrl`、头上下文序列化 |
| `proxy/HlsManifest.java` | 新增 | 逐行重写：master/子清单/密钥/初始化段/分片 |
| `proxy/HlsProxy.java` | 新增 | `do=m3u8` 处理器：取上游 → 校验 → 重写 → 返回 |
| `proxy/ProxyDispatch.java` | 修改（+71/−13） | `CancelToken`、`handle(params, token, runtime)`、`do=m3u8` 接线、`Result.raw`、`log` |
| `proxy/ProxyServer.java` | 修改（+29/−3） | 传入 runtime、客户端断开 → `token.cancel()`、新增 403/413/502 reason |
| `proxy/ProxyRuntime.java` | 修改（+1/−1） | `new ProxyServer(bindHost, log, this)` |
| `proxy/ProxyRuntimeSelfTest.java` | 修改（+15/−13） | B1 后 `m3u8` 已实现：断言由 501 改为 400（缺 url）/403（元数据） |
| `proxy/HlsManifestSelfTest.java` | 新增 | 98 断言，含真实 socket 与端到端 |

未改动：`android/kernel/**`、`android/app/**`、`lib/**`、`pubspec.yaml`、Flutter `test/**`、guard jar、站源配置。

---

## 3. 清单解析与重写设计

### 3.1 URI 识别

| 标签 | 处理 | 目标 `do` |
| --- | --- | --- |
| `#EXT-X-STREAM-INF` 后的第一条非空非注释行 | 整行替换（保留缩进前缀） | `m3u8` |
| `#EXT-X-I-FRAME-STREAM-INF:…URI="…"` | 只改引号内 | `m3u8` |
| `#EXT-X-MEDIA:…URI="…"` | 只改引号内 | `m3u8` |
| `#EXT-X-IMAGE-STREAM-INF:…URI="…"` | 只改引号内 | `m3u8` |
| `#EXT-X-RENDITION-REPORT:URI="…"` | 只改引号内 | `m3u8` |
| `#EXT-X-KEY` / `SESSION-KEY` / `MAP` / `PART` / `PRELOAD-HINT` | 只改引号内 | `segment`（B1 只重写，请求仍 501） |
| 其它标签 | 原样字节 | — |
| 裸 URI 行（非注释、非空） | 替换 | `segment` |

属性行只在 `URI="` 且前一个非空白字符是 `:` 或 `,` 时才替换（`indexOfUriAttribute`），因此 `METHOD`、`IV`、`BYTERANGE`、`LAST-MSN` 等不会被误改。

### 3.2 解析规则

- 绝对 URI 直接用；相对 / 根相对 / `../` 交给 `URI.resolve`，base 取 **上游最终 URL**（跟随重定向后）。
- 查询参数原样保留（`?hash=…`、`?sign=…` 都实测保留）。
- 解码只做一次（`decodeOnce`）：`%2F` 不会被展开成 `/`，`%2520` 也不会被二次解码。
- 已是本地代理地址（`127.0.0.1` / `localhost` + `/proxy`）不重复包装，计入 `already`。
- 非 `http(s)`（`javascript:`、`data:`、`file:`）不改写，计入 `skipped`，原文保留。
- 行终止符逐个保留（CRLF 与 LF 不统一化），标签顺序与注释不动。

### 3.3 本地 URL 契约

```
http://127.0.0.1:<runtime.port()>/proxy?do=m3u8&url=<encode(原始绝对URI)>&h=<encode(头上下文)>
http://127.0.0.1:<runtime.port()>/proxy?do=segment&url=<encode(原始绝对URI)>&h=<…>
```

- 端口来自 `ProxyRuntime.port()`，不硬编码 9978，也不可能是 `-1`（未 READY 时 `build()` 直接抛 `ProxyUnavailableException`）。
- `h` 为 `Key: Value` 多行文本的整体 URL 编码；回读时先 `decodeOnce`，再按行还原，只保留白名单头。

---

## 4. UpstreamTransport 接入

`HlsProxy` 是唯一的上游出口，没有 `HttpURLConnection` / `OkHttp` / `URL.openStream`：

```java
UpstreamTransport.Options options = new UpstreamTransport.Options();
options.connectTimeoutMs = 8000;      // 连接
options.headerTimeoutMs  = 10000;     // 响应头
options.readIdleTimeoutMs = 15000;    // 读空闲
options.totalBudgetMs    = 15000;     // 清单总预算（媒体流才不设总预算）
options.maxRedirects     = 5;
options.cancelled        = token != null ? token.flag : null;
UpstreamTransport.Response response = UpstreamTransport.get(target, headers, options);
```

- 非 2xx **原样透出**状态码（403/404/500 实测 1:1）。
- `text/html`、`application/json` → `502 upstream is not a playlist`；空/非 `#EXTM3U` → 502。
- 读取上限 2 MiB（`HlsManifest.MAX_MANIFEST_BYTES`），超限 → 413，且不把整段读进内存。
- 客户端断开：`ProxyServer` 在请求线程里起 `app-proxy-client-watch` 守护线程读同一 socket，读到 `-1` 即 `token.cancel()`；`UpstreamTransport` 的 `IdleInputStream` 以 250 ms 轮询该标志。
- 响应 `Content-Type: application/vnd.apple.mpegurl`，附 `Content-Length` 与 `Connection: close`。

---

## 5. 自动化测试

| 测试 | 断言 | 结果 |
| --- | --- | --- |
| `HlsManifestSelfTest`（新增） | 98 | PASS |
| `ProxyRuntimeSelfTest`（B1 适配） | 89 | PASS |
| `UpstreamTransportSelfTest`（B0 回归） | 108 | PASS |
| `SpiderTaskSchedulerSelfTest` | 30 | PASS |
| `ProbeAnalysisSelfTest` | 69 | PASS |
| **合计** | **394** | 全通过 |

`HlsManifestSelfTest` 覆盖 20+ 类：单/多画质 master、音频字幕组、I-FRAME、TS 分片、fMP4+`EXT-X-MAP`、AES-128 `EXT-X-KEY`、`SESSION-KEY`、`PART`、`PRELOAD-HINT`、相对/根相对/多级 `../`、查询参数、`%2F` 不二次解码、重定向后 base、已包装不重复、非法与恶意 URI、标签与顺序保持、CRLF 保持、BOM、超大清单 413、取消、上游 403/404/500、非清单 502、`segment` 仍 501、base64 头透传、缺 url 400、元数据地址 403、未 READY 503。

端到端（真实 `MiniServer` + 真实 `ProxyServer`）：

```
GET http://127.0.0.1:<port>/proxy?do=m3u8&url=<encoded 本地 master>
→ 200 application/vnd.apple.mpegurl
→ 两条 variant URI 解出的原始地址与源清单逐字相等
GET .../proxy?do=segment&url=<encoded seg1.ts> → 501
HEAD 同一 m3u8 → 200
```

断言方式不是"包含 127.0.0.1"，而是**把重写后的 `url` 参数解一次，与原始绝对 URI 做字符串相等比较**。

---

## 6. 真机验收

### 6.1 启动与端口

```
11-10 19:10:11.900 I M3CatVod: PROXY runtime READY port=9978 preferred=9978 fallback=0 caps=[direct, hls_proxy, segment_proxy]
```

```
LISTEN 0 128  *:10001                                  (Go 弹幕，播放器打开后出现)
LISTEN 0  50  *:6678                                   (guard NanoHTTPD)
LISTEN 0  16  [::ffff:127.0.0.1]:9978                  (应用 ProxyServer，仅回环)
```

### 6.2 9978 状态矩阵

| 请求 | 状态 | 说明 |
| --- | --- | --- |
| `do=ck` | 200 | 旧自检语义 |
| `do=m3u8`（无 url） | 400 | `missing url` |
| `do=m3u8&url=http://169.254.169.254/latest` | 403 | `blocked upstream: blocked address 169.254.0.0/16` |
| `do=segment&url=…` | 501 | B1 不转发内容 |
| `do=jar` | 501 | 能力未注册 |
| `do=whatever` | 400 | `unknown do` |
| `6678 /proxy?do=m3u8` | 000 | guard 行为未变（连接被关） |

### 6.3 视界（真实上游）

master 经 9978：

```
#EXTM3U
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=800000,RESOLUTION=1920x1080
http://127.0.0.1:9978/proxy?do=m3u8&url=https%3A%2F%2Fvip.ffzy-plays.com%2F20261003%2F59027_0107d843%2F3000k%2Fhls%2Fmixed.m3u8
```

variant 经 9978（`head -8`）：

```
#EXTINF:5.547,
http://127.0.0.1:9978/proxy?do=segment&url=https%3A%2F%2Fvip.ffzy-plays.com%2F20261003%2F59027_0107d843%2F3000k%2Fhls%2F91a4….ts%3Fhash%3Dbf5bc365…
```

分片请求 → `501`。

### 6.4 光影（真实上游）

master：

```
http://127.0.0.1:9978/proxy?do=m3u8&url=https%3A%2F%2Fv14.wsyzym3u8.com%2F202610%2F18%2FTdg7dHu7SM27%2Fvideo%2F2000k_1080%2Fhls%2Findex.m3u8
```

variant（**跨 host**，分片域名是 `v14.wsyzyts.vip`）：

```
#EXTINF:2.000000,
http://127.0.0.1:9978/proxy?do=segment&url=https%3A%2F%2Fv14.wsyzyts.vip%2F202610%2F18%2FTdg7dHu7SM27%2Fvideo%2F2000k_1080%2Fhls%2FWxH5HKghQy.ts%3Fsign%3D1794315633-TYvIcQKwlCRUgIQO-…
```

即：光影与视界经过**同一个应用侧代理入口**，`h` 头上下文随重写链接继续向后传递。

### 6.5 App 内播放路径（重要发现）

```
PROXY hls status=200 in=97 out=404 base=vip.ffzy-plays.com manifest=1 segment=0
PROXY request do=m3u8 url_len=73 status=200 ms=598
PLAYER flag=FF有广 url.len=322
ExoPlayerImplInternal: yx: Source error
  Caused by: None of the available extractors (…) could read the stream. {contentIsMalformed=false, dataType=1}
  sniff failures: [NoDeclaredBrand, NoDeclaredBrand]
```

- 应用侧**成功**返回了重写后的 master（`manifest=1`），日志与 content-type 都正常。
- 但 Media3 从未请求 variant：只出现两次 master 请求（`url_len=73`），没有 `in=33659` 的子清单请求。
- 直接原因：`/proxy` 这个路径**没有 `.m3u8` 后缀**，`DefaultMediaSourceFactory` 按 URI 路径推断容器类型 → 落到 progressive，用 extractor 嗅探 → `NoDeclaredBrand` → `Source error`。
- 该结论由日志直接支持（extractor 嗅探失败 + 零子清单请求），标 **root cause = 播放器媒体源推断**，属 B2/播放器接入范围，本阶段**未修改**播放器代码。

### 6.6 Dm84（MP4 对照）

```
player[Dm84] flag=线路1
PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4
PLAYER flag=线路1 url.len=142
AGG playback sid=Dm84 level=playUrlReturned state=candidate
PLAYER init ok dur=0:23:49.828 size=1920x1080
```

截图 `ui_dm84_player.png` 有真实画面与弹幕；10001 弹幕服务随之出现。

---

## 7. 验收矩阵

| 对象 | 搜索 | 详情/线路 | Master 获取 | Variant 重写 | 子清单重写 | 分片 501 | 起播 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 视界 | PASS | PASS（93964） | PASS | PASS | PASS（curl 实测） | PASS | **PARTIAL**（见 §6.5） |
| 光影 | PASS | PASS（148963） | PASS | PASS | PASS（curl 实测） | PASS | **PARTIAL**（同因） |
| Dm84 | PASS | PASS（6287.html） | NOT_APPLICABLE（直连 mp4） | — | — | — | PASS |
| 8 源聚合 | PASS（3 有结果 / 2 无结果 / 2 质量隔离） | — | — | — | — | — | — |

B1 明确**不要求**视界/光影起播成功（分片未实现）；但"master 拿到了却根本没请求 variant"这一点属于额外发现，已在 §6.5 记明。

---

## 8. 构建与安装

| 项目 | 值 |
| --- | --- |
| 构建命令 | `flutter build apk --release --split-per-abi` |
| APK | `app-arm64-v8a-release.apk` |
| 大小 | `17,058,995 B` |
| SHA256 | `25A42C1727CFB335308D310C9B1FE3E110B0F31F1196B48E7849ED5EFBDBDB9F` |
| 安装 | `adb install -r` → `Success` |
| `lastUpdateTime` | `2026-11-10 19:09:59` |

（中途有两次构建用于修 `headers` 参数与头透传，最终以本表为准；前两次 SHA 不进入交付。）

---

## 9. 已知问题与 PARTIAL

| 编号 | 问题 | 影响 | 证据 |
| --- | --- | --- | --- |
| B1-1 | `/proxy` 无 `.m3u8` 后缀 → Media3 走 progressive，`Source error` | 视界/光影在 App 内仍不能起播 | §6.5 日志 |
| B1-2 | 分片、密钥、初始化段内容未实现（设计内） | 起播链路必然在分片处断 | `do=segment` → 501 |
| B1-3 | 上游请求头只在 `h`/`headers` 两处解析，未做完整 HTTP 头语义（如多值） | 多值头会丢后续值 | `ProxyUrls.decodeHeaders` |
| B1-4 | 清单总预算 15 s 固定 | 超大清单可能提前超时（实测 560 KB 清单通过） | `HlsProxy.TOTAL_BUDGET_MS` |
| B1-5 | 6678 上 `do=m3u8` 仍是关连接（guard 行为未改） | 光影旧路径仍不走 9978 | `proxy_curl_matrix_b1.txt` |

---

## 10. 未触发 / 未验证

| 项 | 状态 | 原因 |
| --- | --- | --- |
| 真实 AES-128 加密流的密钥取回 | NOT_TESTED | B1 不实现密钥内容代理，只重写 |
| fMP4 真实流（`EXT-X-MAP` 可用） | NOT_TESTED | 参与聚合的 8 源当前没有 fMP4 线路 |
| 代理后的分片请求（Range/206） | NOT_IMPLEMENTED | B2 范围 |
| 大清单 > 2 MiB 的真实源 | NOT_TRIGGERED | 实测最大 560 KB |
| 客户端中途取消的真实时序 | PARTIAL | 自检覆盖 cancel 标志；真机未构造"播放中退出"的对照 |
| 夸克授权后播放 | NOT_TESTED | 未重新授权，按任务要求不得触发 |

---

## 11. 保护范围核对

```
git diff 7dfef45..HEAD -- lib android/kernel android/app pubspec.yaml test
（空）
```

生产改动只在 `android/catvod/src/main/java/com/m3catvod/proxy/` 与对应自检文件；`spider/Proxy.java`、`CatVodEngine.java`、`SpiderTaskScheduler`、健康度、白名单、Quark、播放器、导航、TMDB 均未触碰。

---

## 12. 结论与下一步

- B1 目标达成：**清单代理可用**——真实 master/variant 都能取到并正确重写，`segment` 仍 501，能力语义与错误码明确。
- 视界/光影在 App 内仍 `Source error`，根因已从"代理不处理 m3u8"推进到"**播放器按 URI 后缀推断媒体类型，`/proxy` 被当成 progressive**"。
- 建议 B2 顺序：①先解决 URI 推断（生成带 `.m3u8` 后缀的本地路径，或在播放器侧按 content-type/`do=m3u8` 选 `HlsMediaSource`）；②再实现 `do=segment`（Range 透传、206、Content-Length、超时与取消）；③最后做真机起播与中途取消。
- 本阶段停止，不进入 B2。
