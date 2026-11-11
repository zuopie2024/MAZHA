# SOURCE-P2-06-3-4-B2-2-PLAN：HLS Segment Transport 架构与安全设计审计

> 性质：**只读设计审计**。本阶段不修改生产代码、不重建 APK、不安装、不实现分片传输。
> 结论先行：**B0 的传输层已经是流式的，但 B0 的响应层不是**；"把 501 改成 200" 会立刻撞上四个结构性缺陷（响应体物化、4 线程池、5 秒误取消、无 Range 语义）。真正的 HLS 播放闭环需要一次分层重构，而不是一个状态码。

---

## 1. 基线与审计范围

### 1.1 基线核对（实测，见 `docs/evidence/source_p2_06_3_4_b2_2/b22_baseline.txt`）

| 项 | 值 |
|---|---|
| HEAD | `e9275a6` `docs(source): SOURCE-P2-06-3-4-B2-1 HLS 类型接入报告与真机证据` |
| 分支 | `main` |
| 工作区 | clean（唯一未跟踪项是本阶段新建的证据目录） |
| 祖先链 | `e9275a6` ← `cdb06eb`（B2-1 代码）← `d7ad7e2`（B2-0）← `7b38342`/`971cfaf`（B1）← `572c9a3`/`7dfef45`（B0）全部 `merge-base --is-ancestor = 0` |
| 当前 APK | `17,060,839 B` / `1EC14751E9E6F97A9821DB97CBB55D7A70B0AFD31D929A9E40E405F3283BA2BC` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 08:37:40` |

与任务书给定基线完全一致，无需停止。

### 1.2 审计范围与方法

审计对象（全部只读）：

```
android/catvod/src/main/java/com/m3catvod/proxy/
  UpstreamTransport.java   588 行
  ProxySecurity.java       （校验/分类/头白名单）
  ProxyServer.java         324 行
  ProxyDispatch.java       （do 分发 + Result）
  HlsProxy.java            162 行
  ProxyUrls.java           167 行
  ProxyRuntime.java        （生命周期/baseUrl/urlFor）
```

方法：
1. 逐行读码 + 记录**精确行号**（证据：`b22_b0_capability.txt`，22.6 KB，含 18 段带行号摘录 + `totalBudgetMs`/`cancelled` 全仓 grep）；
2. Media3 侧对照用**本机 Gradle 缓存的真实制品**反汇编（`media3-datasource-1.9.2.aar` → `javap -p -c -constants`，1095 行字节码，证据：`b22_media3_defaulthttpdatasource.txt` + `b22_media3_notes.txt`）；
3. 真机行为引用 B2-1 已交付证据（`docs/evidence/source_p2_06_3_4_b2_1/`），本阶段**未新增真机实验**（不重建 APK 的硬约束）。

---

## 2. B0 当前真实能力（10 问逐条）

逐条回答任务书 §2 的十个问题。判定口径：**PASS** = 代码事实支持；**PARTIAL** = 有条件成立；**FAIL** = 不成立。

| # | 问题 | 判定 | 代码事实（行号） |
|---|---|---|---|
| 1 | `get()` 是否完整读取并缓冲响应体 | **否（PASS 于流式，FAIL 于"缓冲"）** | `UpstreamTransport.java:81-119`（`Response` 持有 `InputStream body`）、`:128-165`（`get()` 读到响应头即返回）、`:362-380`（`bodyStream()` 按 chunked / Content-Length / EOF 三种帧构造包装流）。**只有 `HlsProxy.readCapped()`（`HlsProxy.java:87-90`）才把清单整段读进内存** |
| 2 | 能否把响应体 `InputStream` 直接交给下游 | **PARTIAL** | 传输层可以；但服务层 `ProxyDispatch.Result` 的 body 是 `byte[]`（`ProxyDispatch.java:99-113`），`ProxyServer.write()` 用 `result.body.length` 生成 `Content-Length` 并一次写完（`ProxyServer.java:270-285`）——**没有任何流式下发通道** |
| 3 | Socket / InputStream / Response 由谁持有、谁关闭 | **PARTIAL** | `Response` 同时持有 `socket` 与 `body`（`:90-102`），`close()` 先关流再关 socket（`:108-118`）；`get()` 异常路径自行 `closeQuietly(socket)`（`:160-163`）；正常路径**完全依赖调用方 `finally`**（当前唯一调用方 `HlsProxy.java:115-117`）。无 `Cleaner`/finalizer 兜底 |
| 4 | 是否支持持续读取、不受 15 秒总预算限制 | **PASS，但预算字段是死的** | `Options.totalBudgetMs` 默认 `0`（`:56`）、在 `copy()` 里复制（`:70`），`HlsProxy` 把它设成 15000（`HlsProxy.java:66`）——**全仓没有任何代码读取它**（`b22_b0_capability.txt` 末尾 grep）。所以实际只有 `headerTimeoutMs` 与 `readIdleTimeoutMs` 生效：清单的"15 秒总预算"是文档承诺，不是运行时事实 |
| 5 | 15 秒 read-idle 是否适合长时间媒体流 | **PARTIAL** | `IdleInputStream`（`:421-460`）把 `SO_TIMEOUT` 压到 250 ms 轮询：每轮先查取消、再判"距上次读到的空闲"是否超 `readIdleTimeoutMs`。语义上适合（连续 15 s 零字节本就该死），代价是**每次 read 都做一次 `setSoTimeout` 系统调用**（8 KB 读 → 每兆 128 次），且取消延迟被限定在 250 ms |
| 6 | 下游停止/切集/断开时能否及时取消上游 | **PARTIAL，且有反向缺陷** | `ProxyServer.handle()` 建 `CancelToken` 并起 `app-proxy-client-watch` 线程读客户端输入（`ProxyServer.java:193-206`），读到 `-1`/异常 → `token.cancel()`。**但客户端 socket 的 `SO_TIMEOUT=5000`（`:41`）**：客户端只要 5 秒不发数据，watcher 就 `SocketTimeoutException` → 被 `catch (Exception ignored)` 吞掉 → `finally` 里照样 `cancel()`。**即：任何超过 5 秒的正常传输都会被自己的 watcher 杀掉** |
| 7 | 取消后 Socket 是否一定释放 | **PARTIAL** | 取消表现为 body read 抛 `IOException("cancelled")`（`:445`），调用方 `finally response.close()` 关流+关 socket。当前路径成立；**但这是"调用方守纪律"型保证**——未来流式写盘路径若漏 `finally`，socket 就跟着 worker 线程一起悬着 |
| 8 | 上游已建立、下游尚未开始读取时是否泄漏 | **PARTIAL** | `write()` 把 `IOException` 整个吞掉（`ProxyServer.java:282-284`），既不取消上游也不记日志；下游不读时 worker 阻塞在 `out.write()`，而 Java socket **没有写超时**，只能等 TCP 窗口耗尽 → 线程 + 上游 socket 长时间占用 |
| 9 | 多个并发分片是否互相阻塞 | **FAIL** | `WORKERS = 4`、`QUEUE_CAPACITY = 16`、`AbortPolicy`（`:41-43`、`:75-83`）。一个长传输独占一个 worker；第 5 个并发进队列，第 21 个直接 `503 server busy`。ExoPlayer 的 HLS 播放器常态开 2–6 条连接 → 4 个 worker 会被分片吃满，**清单请求排在同一队列后面**（队头阻塞） |
| 10 | 能否区分连接/头部/读取空闲/下游写失败 | **PARTIAL** | 连接超时 = `connect()` 的 `SocketTimeoutException`（`:203`）；头部超时 = `"header timeout"`（`:335-337`）；读取空闲 = `"read idle timeout after Nms"`（`:447-449`）；被拦 = `UpstreamBlockedException`。**下游写失败与主动取消都表现为被吞的 `IOException`**，且 `HlsProxy` 把所有 `IOException` 折叠成 `502`（`HlsProxy.java:110-114`），丢掉了状态码与上游头 |

### 2.1 一句话总结

> **B0 是一个"流式传输 + 全量消费"的混合体**：socket 层确实能持续读，但每一层往上都在把流重新物化（清单 → `byte[]` → `Result.body` → 固定 `Content-Length`）。它当前只适用于**完整读取的短请求**，**不能直接承载长时间媒体流**。

---

## 3. B0 与长时间媒体流的差距

| 缺口 | 现象 | 直接后果 | 归属 |
|---|---|---|---|
| **G1 响应层物化** | `Result.body: byte[]` + `Content-Length: body.length` | 60 MB 分片必须先进内存；无法 chunked；无法 206 | §5 媒体流接口 |
| **G2 并发上限** | 4 worker / 16 队列 / Abort | 分片打满后清单 503；多连接播放直接失败 | §9 线程模型 |
| **G3 取消误杀** | watcher 的 5 s `SO_TIMEOUT` → `cancel()` | **任何 >5 s 的传输被自己掐死**（当前清单 1 s 内完成所以未暴露） | §9 取消设计（**B2-2a 阻塞项**） |
| **G4 写侧无保护** | 写失败吞异常、无写超时 | 下游卡住 → 线程/连接滞留；无法感知播放器切集 | §9 |
| **G5 无 Range 语义** | 无 `Range` 解析、无 206/416、无 `Content-Range` | fMP4 的 Range 初始化段、seek 全部不可用 | §6.2 |
| **G6 错误折叠** | `IOException → 502`，丢状态码/头/响应片段 | 播放器只知道"Bad Gateway"，无法区分 403/404/超时 | §7 |
| **G7 死配置** | `totalBudgetMs` 从未被读 | "清单 15 s 总预算"不存在；后续媒体流若依赖它会误判 | §9 超时分层 |
| **G8 短读不报错** | `BoundedInputStream`（`:468-501`）读到 EOF 即返回 `-1`，不校验 `remaining` | 上游提前断开时，下游会收到"比 `Content-Length` 短"的完整响应，**分片被静默截断** | §7 完整性 |
| **G9 trailer 丢弃** | `ChunkedInputStream`（`:503-531`）读完 trailer 直接丢 | 对 HLS 无影响，但若未来要透传 `Content-MD5` 之类会丢信息 | §7 |

> 这九条里，**G1/G2/G3 是"改 501→200 也会立刻失败"的三条**，必须在 B2-2a 一起解决。

---

## 4. 上游连接与响应体生命周期图

### 4.1 当前（B1）真实调用链

```
[ExoPlayer]
   │ GET http://127.0.0.1:9978/proxy?do=segment&url=…
   ▼
[ProxyServer.acceptLoop]  (:133-150)
   │ workers.execute(() -> handle(client))      ← 固定 4 线程，满了 503
   ▼
[ProxyServer.handle]  (:152-218)
   │ socket.setSoTimeout(5000)                  ← ⑤ 5s 读超时（watcher 会被这个杀掉）
   │ 读请求行 + 头（≤4096 B）                     ← 431
   │ parseQuery(target)                          ← url/h/headers 保留原始值，其余解码
   │ new CancelToken + app-proxy-client-watch    ← ⑥ 取消来源（唯一）
   ▼
[ProxyDispatch.handle]  (:136-160)
   │ do=ck → 200 "ok" / do=m3u8 → HlsProxy / do=segment → 501
   ▼
[HlsProxy.handle]  (B1)
   │ UpstreamTransport.get(target, headers, options)
   │   ├ resolveFor → validateUpstream + resolveChecked      ← DNS 只解析一次
   │   ├ openPinned → connect(已验证 IP) + peer 核对          ← 防 rebinding
   │   ├ startTls → 默认信任链 + HTTPS 端点识别 + SNI
   │   ├ writeRequest → 固定 GET + Connection: close + 头白名单
   │   ├ readHead → 头部上限 4096 → setSoTimeout(readIdle)
   │   └ bodyStream → Bounded / Chunked / Idle 包装
   │ readCapped(≤2 MiB) → 文本 → HlsManifest.rewrite → byte[]
   ▼
[ProxyServer.write]  (:270-285)
   │ Content-Length: body.length（固定） + 一次写完整 body
   │ catch (IOException ignored)                 ← ⑦ 写失败静默
   ▼
[客户端 socket 关闭] ← try-with-resources (:155)
```

### 4.2 资源归属表

| 资源 | 创建者 | 持有者 | 释放者 | 释放时机 | 失败路径 |
|---|---|---|---|---|---|
| 客户端 Socket | `acceptLoop` | `handle()` try-with-resources | JVM try-with-resources | 方法返回 | — |
| watcher 线程 | `handle()` | JVM（daemon） | 自然退出（客户端关闭） | 客户端 EOF/异常 | **5 s 超时也会退出并 cancel**（缺陷） |
| 上游 Socket | `openPinned` | `Response.socket` | `Response.close()` | 调用方 `finally` | `get()` 内异常自行关闭（`:160-163`） |
| 上游 InputStream | `bodyStream` | `Response.body` | `Response.close()` → `body.close()` → `in.close()` | 同上 | 同上 |
| worker 线程 | 线程池 | 线程池 | 任务结束 | **整个传输期间被独占** | 写阻塞时长期占用 |
| 分片字节 | —— | **`byte[]`（若按当前方式实现）** | GC | —— | **必须避免**（§5） |

### 4.3 目标（B2-2a）生命周期

```
client ──► handle() ──► MediaProxy.handle()
                            ├─ UpstreamTransport.open(url, headers, {method, range, kind})
                            │      └─ Response{status, headers, body(InputStream), socket}
                            ├─ filterResponseHeaders()
                            ├─ writeHead(status, headers, chunked?)   ← 先写头
                            ├─ loop: body.read(buf) → out.write(buf)  ← 边读边写（8–32 KiB）
                            │      ├─ 读失败 → 已写头 → 断连（不补结束符）
                            │      └─ 写失败 → cancel token → close upstream
                            └─ finally: response.close(); release worker
```

关键差别：**响应头在读取 body 之前写出**，body 全程只在缓冲区里停留一次；`Content-Length` 只在"上游给出且未做任何转换"时才填，否则用 chunked。

---

## 5. 统一媒体资源模型

### 5.1 为什么不能复用 `Result`

`ProxyDispatch.Result` 的契约是"一个已完成的响应"（状态码 + Content-Type + 完整 `byte[]`），适合 `ck`、清单、错误页；它**没有**"先头发完再流"、"206 部分内容"、"上游断流"这些状态。硬把媒体流塞进 `Result`，只有两种结果：要么先全量缓冲（G1），要么引入"半成品状态"污染所有调用点（guard 的 `Object[]` 契约也在用 `Result`，`ProxyDispatch.toGuardArray()`）。

### 5.2 模型

```java
// 请求侧：所有资源共用一个
final class MediaRequest {
    URI target;                       // 已经过 decodeOnce，未做安全校验
    Kind kind;                        // MEDIA | INIT | KEY | PLAYLIST
    Map<String,String> headers;       // 来自清单上下文 h，已过白名单
    RangeSpec range;                  // null = 全量；否则 bytes=a-b / bytes=a-
    AtomicBoolean cancel;             // 单一取消源（见 §9）
    long deadlineMs;                  // 0 = 不设总预算
}

// 响应侧：流式，一次性所有权
final class MediaResponse implements Closeable {
    int status;                       // 200/206/416/4xx/5xx 原样
    Map<String,String> headers;       // 已过滤（§7）
    InputStream body;                 // 只在当前线程读
    InetAddress peer; boolean tls;    // 审计用
}

// 下发侧：由 ProxyServer 实现，不暴露给业务层
interface MediaSink {
    void head(int status, Map<String,String> headers, boolean chunked) throws IOException;
    void body(byte[] buf, int off, int len) throws IOException;
    void abort(String reason);        // 已写头后的唯一"错误"表达
}
```

### 5.3 API 形状（推荐，不在本阶段实施）

```java
// 保留：短请求（清单/ck）继续走现有的"完整读取"
UpstreamTransport.Response get(String url, Map<String,String> headers, Options o);

// 新增：媒体流（一次 get，多次 read；不缓冲）
UpstreamTransport.Stream open(String url, MediaRequest req) throws IOException, UpstreamBlockedException;

// ProxyServer 侧：新增流式写
void writeStream(Socket socket, int status, Map<String,String> headers, InputStream body, CancelToken token);
```

**明确不做的事**：不把 `get()` 改成"返回流"然后让清单调用方自己 `readCapped`——那会把"谁负责关闭"的语义从 `Response.close()` 扩散到每个调用点。两个方法、两条唯一所有权路径，比一个"万能但没人说得清"的 API 好维护。

---

## 6. TS / Range / fMP4 / AES 设计

### 6.1 TS 普通分片（B2-2a 必须支持）

- 上游：`GET`，`Connection: close`，`Accept-Encoding: identity`；
- 下游：状态码原样；`Content-Type` 透传（缺失则 `video/mp2t`）；`Content-Length` 有则透传、无则 chunked；
- 传输：8–32 KiB 缓冲循环 `read → write`；**不解析 TS 包**（不找 PID、不重排）；
- 内存：单请求 ≤ 64 KiB（读缓冲 + 写缓冲 + 头表），与分片大小无关；
- 取消：下游写失败 → 立即 `cancel` 上游（§9）；
- 不缓存、不预取、不并发下载（本阶段明确不做）。

### 6.2 Range 分片（B2-2a 必须支持）

| 场景 | 代理行为 |
|---|---|
| 下游 `Range: bytes=0-1023`，上游回 `206` + `Content-Range` | 原样回 `206` + `Content-Range` + `Content-Length: 1024`，body 只发该段 |
| 下游 `Range: bytes=99999999-`，上游回 `416` | 原样回 `416` + 上游 `Content-Range: bytes */size` |
| 下游 `Range`，上游忽略并回 `200` 全长 | **原样回 `200` 全长**，并记 `range_ignored=true`；**不在代理里切片**（伪造 206 会破坏播放器的偏移计算） |
| 下游多段 `bytes=a-b,c-d` | `501`（HLS 不使用多段 Range） |
| `If-Range` | 原样透传；是否 206 由上游决定 |

**硬约束**：不伪造 `206`；不把 `200` 改写成 `206`；不因压缩而让 `Content-Length` 与实际字节不一致（因此强制 `identity`）。

### 6.3 fMP4（B2-2b）

- `EXT-X-MAP:URI="init.mp4"` → `do=segment&kind=init`；`EXT-X-MAP:URI="x.mp4",BYTERANGE="720@0"` → `do=segment&kind=init&range=720@0`；
- 初始化段与媒体段走**同一条**管线，区别只在 `kind`（用于日志与上限，不改变传输逻辑）；
- 不缓存初始化段（播放器自己会持有它）；不合并 init+media；
- 若 `EXT-X-MAP` 指向跨 Host：按 §8 独立校验，`h` 上下文照常携带并记 `host_match=false`。

### 6.4 AES-128 密钥（仅 B2-2b）

- `EXT-X-KEY:METHOD=AES-128,URI="key.bin"` → `do=segment&kind=key`；
- 传输与普通分片同管线，但加的约束：
  - 响应体硬上限 **4 KiB**（超出 → `413` 并断连）；
  - 禁止 `Range`（带 Range 的 key 请求 → `400`）；
  - `Content-Type` 统一 `application/octet-stream`（不看上游说什么）；
  - **日志绝不记录响应体**，只记 `key_len=N`；
  - 不缓存、不落盘。
- `METHOD=SAMPLE-AES` / `SAMPLE-AES-CTR` / DRM：**清单层识别到就不改写该 URI，并记 `unsupported_key_method=…`**；播放器会自行失败，但不会把加密字节当明文下发。

### 6.5 其他资源（明确边界）

| 资源 | 本阶段结论 |
|---|---|
| `EXT-X-PART` / `EXT-X-PRELOAD-HINT` | **当前不支持**（低延迟 HLS 需要 PART-INF 与预加载协同，推迟到 B2-2c） |
| `I-FRAME-STREAM-INF` | 清单可重写；内容层同 variant 管线（B2-2b 顺带覆盖） |
| `RENDITION-REPORT` | **不支持**（仅上报用，缺失不影响播放） |
| 字幕 / 其它媒体轨道（`MEDIA` 的 `URI`） | **当前不支持**（WebVTT/TTML 不是帧长模型，需要文本透传语义，B2-2c） |
| SAMPLE-AES / DRM | **明确不支持**，且必须在清单层识别并保留原 URI |

> 注意：B1 能"重写 URI"≠"能传输该资源"。上表按**传输能力**而非重写能力分类。

---

## 7. HTTP 请求与响应契约

完整规则表见 `docs/evidence/source_p2_06_3_4_b2_2/b22_http_contract.csv`（25 条）。核心 8 条：

1. **只支持 GET**（HEAD 仅用于自检，不承载媒体）。
2. `Range` / `If-Range` 原样透传；解析失败 → `400`，不猜测。
3. 存在 `Range` 时强制 `Accept-Encoding: identity`；上游强制 gzip 则代理解压并去掉 `Content-Encoding`。
4. `Transfer-Encoding: chunked` **必须保持 chunked**，绝不外推 `Content-Length`。
5. `206` / `416` 原样透传（含 `Content-Range`）；`200` 不当 206。
6. 上游 4xx/5xx：状态码透传，响应体截到 16 KiB 并标注 `upstream-error`，**不把错误页当媒体**。
7. hop-by-hop（`Connection`/`Keep-Alive`/`Transfer-Encoding`/`TE`/`Upgrade`）不透传；`Set-Cookie`/`WWW-Authenticate` 一律过滤。
8. **已写出部分内容后出错**：只能关连接（HTTP 无法中途改状态码），并记 `truncated after N bytes`；同时新增"上游短读"检测（补 G8）：`BoundedInputStream` 读满 `remaining` 前遇到 EOF → 抛 `EOFException("truncated body")`，让调用方决定断连而不是发一个"短但声称完整"的响应。

---

## 8. 安全边界

媒体流**不降低** B0 的任何要求，且每一条都逐请求执行：

| 检查 | 实现位置 | 媒体流要求 |
|---|---|---|
| scheme 白名单 | `ProxySecurity.validateUpstream`（`:60-`） | 仅 http/https |
| 字面量 IP 拦截 | `validateUpstream` + `classify` | 私网/回环/链路本地/保留段全拒 |
| DNS 一次性解析 | `resolveChecked`（`:92-`） | 每个分片独立解析，禁止复用上一个分片的解析结果 |
| DNS rebinding | `openPinned` 连接后核对 `peer`（`:198-218`） | 保留；每次跳转重新 `resolveChecked` |
| 逐跳重定向 | `get()` 循环（`:134-164`） | 上限 5 跳，逐跳重新校验 |
| TLS | `startTls`（`:220-234`） | 默认信任链 + `HTTPS` 端点识别 + SNI，不提供"忽略证书"开关 |
| 请求头白名单 | `ProxySecurity.headerAllowed` | 11 个键；媒体额外允许 `range`/`if-range`（已在白名单内） |
| 跨 Host 泄漏 | 新增日志字段 `host_match` | 分片 Host ≠ 清单 Host 时记录，不静默 |
| 本地代理自指 | `ProxyUrls.isLocalProxy` + `HlsProxy:48-51` | **`do=segment` 必须做同样的检查**（B1 里只有清单侧做了） |
| 响应头过滤 | §7 | 不透传 `Set-Cookie`/`WWW-Authenticate`/`Content-Encoding` |
| 恶意响应 | §7 第 6 条 | 错误页不当媒体；超大 key 直接拒绝 |

**特别声明**：HLS 的 Master 可以引用任意 Host 的分片（B2-1 实测光影：清单在 `v14.wsyzym3u8.com`，分片在 `v14.wsyzyts.vip`）。因此**每个分片 URI 都必须独立过一遍上述全部检查**，不能"继承 Master 的可信度"。

---

## 9. 并发、内存、取消与资源释放

### 9.1 八种场景的设计答复

| 场景 | 设计 |
|---|---|
| 播放器同时请求多个分片 | 线程池扩到 **12**（8 传输 + 4 余量），队列 32；仍拒绝 > 12 的并发（回 `503` 但**不排队**，让播放器自己退避） |
| 快速切集 | 旧连接的 `CancelToken` 由"播放器关闭 socket"触发；新会话不受影响；**不共享** token |
| 用户退出播放页 / 播放器销毁 | 客户端 socket 关闭 → watcher 检测 EOF → cancel → 上游关闭 → worker 归还 |
| 网络中断 | 上游读抛 `IOException`：未写头 → `502`；已写头 → 断连 |
| 上游响应缓慢 | `readIdleTimeoutMs=20s`（媒体）/ `15s`（清单）；到点断连，不无限等 |
| 下游读取缓慢 | 阻塞写 → TCP 窗口收缩 → 上游被反压；内存不增长；**新增写看门狗**（20 s 无进展 → 关 socket + cancel） |
| 上游断开 | 短读检测（G8）→ `EOFException` → 断连并记 `truncated` |
| 多分片同时取消 | 每个请求独立 token；`cancel` 是幂等 `AtomicBoolean` |
| App 进入后台 / 代理停止 | `ProxyRuntime.stop()` → `shutdownNow()` + 关闭 serverSocket；在飞请求因 socket 关闭而失败 |

### 9.2 预算（按本机约束推导，不抄竞品）

- **单请求内存**：读 8 KiB + 写 8 KiB + 头表 ≤ 4 KiB ≈ **20 KiB**，硬上限 64 KiB；分片大小无关。
- **并发上限**：12（依据：当前 4 已被真机失败事实证明不足；ExoPlayer 侧的实际连接数是**经验区间 2–6**，本阶段未实测，列为 U2，实现后以 `PROXY segment concurrent=N` 峰值再定稿——**不从竞品抄参数**）。
- **两池分离**：`dispatch-pool`（4 线程，只跑清单/ck）与 `media-pool`（8 线程，只跑分片）。理由：清单是"控制面"，绝不能被分片饿死（G2 的根因）。
- **背压**：只用阻塞 IO + 有界缓冲，不引入队列（队列 = 内存黑洞）。
- **超时分层**：connect 8 s / header 10 s / read-idle 20 s（媒体）· 15 s（清单）/ **write-watchdog 20 s** / 无总预算（`totalBudgetMs` 必须删除或真正生效——建议**删除**，避免"看起来有预算其实没有"）。
- **取消链路**：`客户端关闭 → watcher(EOF) → token.cancel() → body.read 抛 IOException → finally close(upstream socket) → worker 归还`。**watcher 的 `SO_TIMEOUT` 必须设为 0**（G3 的正解），只靠 EOF 判定；否则 5 秒误杀会一直存在。
- **防泄漏**：`Response` 单一所有权（谁 `open` 谁 `close`）；`ProxyServer.writeStream` 内部 `try/finally` 强制 `response.close()`；`stat` 计数（`open/close/abort`）在测试 T20 里比对。

---

## 10. B1 URI 与请求上下文兼容性

### 10.1 现状

```
http://127.0.0.1:9978/proxy?do=m3u8|segment&url=<encode(target)>&h=<encode("K: V\nK2: V2")>
```

- 生成：`ProxyUrls.build()`（`:121-133`，`manifestUrl`/`segmentUrl` 只差 `do` 值）；
- 解析：`ProxyServer.parseQuery()`（`:220-237`）对 `url`/`h`/`headers` **保留原始值**，其余键 `URLDecoder`；
- 解码：`ProxyUrls.decodeOnce()`（`:54-`）只解一次，`+` 不当空格 → `%2F` 不会被二次解码（B2-1 已实测 `sign=` 未被破坏）。

### 10.2 七问逐条

1. **编码歧义？** 无。唯一要注意的是"边解边停"：`do` 已经解码，`url` 保持原文，`decodeOnce` 只解一层。
2. **headers 如何传递？** 清单请求带 `h`；B1 在重写 URI 时把**同一份 `h`** 追加到每个分片 URL（`HlsManifest.rewrite` 的 `headers` 参数）→ 分片能拿到与清单相同的上下文。
3. **跨 Host 是否继承不该继承的 headers？** 会继承，这是 HLS 的常态（同一 CDN 集群多域名）。设计上**保留继承**，但必须记 `host_match=false`；若未来发现某站要求"分片不得带 Referer"，再按 Host 白/黑名单收窄（当前无证据支持）。
4. **是否需要新增资源类型/上下文？** **需要，但只加一个可选参数** `kind=media|init|key`（缺省 = media）。作用：key 的上限/日志抑制、init 的语义标注。**不新增 `do=key`**——那会让 `ProxyDispatch` 的能力表与 guard 的 6678 分发多一条路径，收益为零。
5. **AES Key 与普通 Segment 是否同一路由？** 同一 `do=segment`，靠 `kind` 区分。理由：传输逻辑 100% 相同，差异只在"上限 + 不落日志"。
6. **如何防重复包装？** `ProxyUrls.isLocalProxy()` 已在 `HlsProxy:48-51` 拦清单；**`do=segment` 处理器必须补同一个检查**（当前 segment 还是 501，所以没有这个洞；实现时必须一起加）。
7. **如何防恶意 URI 扩大访问范围？** 每个请求都过 `validateUpstream + resolveChecked`，私网/回环/保留段全拒；`url` 参数不接受 `file:`/`gopher:`；`isLocalProxy` 阻止自指递归。

### 10.3 兼容与迁移成本

| 变更 | 兼容性 | 成本 |
|---|---|---|
| 新增 `kind`（可选） | 旧 URL 无 `kind` → 默认 media，**完全向后兼容** | 低（`ProxyDispatch` + `HlsManifest` 各几行） |
| 不改 `do` 值 | B1 产物、B2-1 判定规则（`do=m3u8`）都不受影响 | 0 |
| `h` 语义不变 | 无需迁移 | 0 |

**结论：B1 契约够用，保留；只做加法（`kind`），不做重写。**

---

## 11. 竞品与开源参考

| 项目 | 版本/来源 | 与本问题相关的实现 | 可借鉴 | 不适用之处 |
|---|---|---|---|---|
| **Media3 / ExoPlayer** | `media3-datasource-1.9.2`（本机 Gradle 缓存 AAR，`javap` 反汇编 1095 行，见 `b22_media3_defaulthttpdatasource.txt`） | `DefaultHttpDataSource`：`HttpURLConnection` + `MAX_REDIRECTS=20` + `setInstanceFollowRedirects(false)` 手动逐跳 + `HttpUtil.buildRangeRequestHeader` + `Accept-Encoding: identity/gzip` + `416` 读 `Content-Range` 计算 skip + `InvalidResponseCodeException` 携带状态码/头/1 KB 响应体 | ①逐跳重校验是业界常规；②Range 必须显式构建、416 要读 `Content-Range`；③**错误必须携带状态码与头**，不能折叠成 502 | 它不做本地代理，没有"下游 socket 写入"这一层；并发/超时参数与本机无关，不照抄 |
| **CloudStream** | 未取到源码（`raw.githubusercontent.com` 在本机解析到非公网地址，抓取被拒） | **UNKNOWN** | —— | 不基于传闻写结论 |
| **Yingxia（映匣）** | Apple 平台 TVBox 客户端（SwiftUI），播放交给系统/第三方播放内核 | 不实现 HLS 分片代理 | 无 | **与本问题不同层**（它没有自建 HTTP 代理） |
| **yuljk/HLS-Proxy** | Node.js HLS 代理 | 概念同构（把 m3u8 里的 URI 换成本地地址再转发） | 分层思路一致 | Node 的流模型（`pipe` + 背压）与 Java 阻塞 IO 不同，不能照搬代码 |

> 结论：可借鉴的是**语义**（逐跳校验、Range 语义、错误携带状态码、流式背压），不是参数（20 跳 vs 5 跳、超时秒数、并发数）。

---

## 12. 测试矩阵

完整 22 例见 `docs/evidence/source_p2_06_3_4_b2_2/b22_test_matrix.csv`。要求：

- **必须真实 Socket**（起本地 `ServerSocket` 当上游 + 起真实 `ProxyServer` 当下游），不接受 mock 证明流式；
- 每例都写清：输入 / 上游行为 / 下游状态码 / 下游 headers / 下游 body / **资源释放判据**；
- 其中 **T21（客户端静默 5 s）** 是当前 B0 缺陷的回归用例——实现 B2-2a 前它必须**红**，修完必须**绿**；
- **T02（60 MB 背压）** 是内存预算的验收用例：进程 RSS 增量 < 8 MB；
- **T20（100 次连续请求）** 用 `ss -tnp` + 线程数比对，证明无泄漏。

---

## 13. 推荐实施顺序

| 批次 | 内容 | 独立验收标准 | 回滚 |
|---|---|---|---|
| **B2-2a 流式内核** | ①`MediaStream`/`MediaSink` + `ProxyServer.writeStream`（先头后体、chunked/长度二选一）；②线程池拆分（dispatch 4 / media 8）+ 队列 32；③**取消改造**（watcher `SO_TIMEOUT=0`、写看门狗、写失败→cancel）；④`UpstreamTransport.open()`（GET + Range + 不透传 gzip）+ 短读检测；⑤错误映射（403/404/416/502/504 分明） | 视界 TS 真机 **起播**（`PROXY segment status=200 bytes=N` 且画面走动）；T01/T02/T05/T06/T07/T14/T15/T16/T17/T20/T21/T22 全绿；内存增量 < 8 MB | 单提交回滚，无数据迁移 |
| **B2-2b fMP4 + AES** | ①`kind=init` 与 `EXT-X-MAP` 的 BYTERANGE；②`kind=key` + 4 KiB 上限 + 日志抑制；③`SAMPLE-AES` 识别与不改写 | 光影（若含 MAP）起播；T03/T04/T08 全绿；key 内容不出现在任何日志（grep 验证） | 同上 |
| **B2-2c 边缘资源** | `EXT-X-PART`/`PRELOAD-HINT`、字幕轨、`I-FRAME` 内容层、指标（`bytes/ms/abort`） | 低延迟流可选验证；不影响主链路 | 同上 |

**顺序理由**：a 解决"能不能播"，b 解决"某些站能不能播"，c 才是"播得更好"。任何一批都不许把 501 直接改 200 了事。

---

## 14. 变更范围预估

| 文件 | 变更 | 规模 |
|---|---|---|
| `proxy/ProxyServer.java` | 新增 `writeStream()`；池拆分；watcher 超时改 0；写看门狗；错误映射表 | +200/−60 |
| `proxy/ProxyDispatch.java` | `Result` 保留；新增 `StreamResult`/回调分支；`do=segment` 路由到 `MediaProxy` | +60/−10 |
| `proxy/UpstreamTransport.java` | 新增 `open()`（method/Range/kind）、删 `totalBudgetMs`、短读检测、响应头过滤入口 | +150/−30 |
| `proxy/MediaProxy.java`（新） | 媒体/init/key 三类资源的分发、上限、日志抑制 | +220 |
| `proxy/ProxyUrls.java` | `build()` 增 `kind` 参数 | +15/−5 |
| `proxy/HlsManifest.java` | 重写时给 KEY/MAP 打 `kind` | +25/−10 |
| `proxy/ProxySecurity.java` | 响应头过滤 helper | +40 |
| `android/catvod/src/test/...` | 新增 `MediaStreamSelfTest`（22 例）；B0 的 108 断言需按"`open()` 新增 / `get()` 行为保持"回归 | +600/−20 |

**触碰 B0 的实际面**：`totalBudgetMs` 在测试里**零引用**（`grep` 0 命中），删除它只影响 `HlsProxy.java:66`；真正的回归面是 `get()` 的既有行为（108 条断言里的 redirect/timeout/body 部分），所以 `open()` 必须**新增而不是改写** `get()`。

---

## 15. 风险与 UNKNOWN

| 编号 | 类型 | 内容 | 处置 |
|---|---|---|---|
| R1 | 风险 | 新增 `open()` 与流式下发会改变 `ProxyServer.handle` 的主路径，B0 的 108 条断言（`get()` 的 redirect/timeout/body 行为）必须保持全绿 | 先跑基线 108，再动 `handle`；`get()` 只允许加不改；B2-2a 提交附"108 → 新基线"对照 |
| R2 | 风险 | Java `Socket` **没有写超时** | 用"写看门狗线程 + `socket.close()`"实现；T02 验证 |
| R3 | 风险 | ExoPlayer 实际并发可能 > 8 | 先按 12 设上限，真机观测 `PROXY segment concurrent=N` 峰值再定 |
| R4 | 风险 | 光影 variant 可能含 AES/MAP，B2-2a（仅 TS）可能仍不能播 | 真机日志确认后再决定是否把 b 提前 |
| R5 | 风险 | 6678 的 guard 也会调用 `ProxyDispatch`，其契约是 `Object[]{status, contentType, InputStream}` | **好消息**：该契约本身支持流；但 guard 是否会把 `do=segment` 转进来，B1 实测为 `000`（不转发），保持不变 |
| U1 | UNKNOWN | 视界/光影完整 variant 是否含 `EXT-X-KEY`/`EXT-X-MAP` | B1 只看了 `head -8` 与首分片；需在 B2-2a 取全清单再定 |
| U2 | UNKNOWN | 真机 ExoPlayer 并发连接峰值 | 未测；B2-2a 加计数日志后测 |
| U3 | UNKNOWN | 从另一线程 `socket.close()` 能否唤醒阻塞中的 `write()` | Java 语义通常是 `SocketException`，但需在 T02 里实测确认（决定看门狗是否有效） |
| U4 | UNKNOWN | CloudStream 的具体实现 | 源码不可达，不写结论 |

---

## 16. 是否具备进入生产实现阶段的条件

**具备，但有前置条件**：

- ✅ 传输层已验证可流式（`Response.body` 是 `InputStream`），不需要新建网络出口；
- ✅ 安全边界（§8）可以 100% 复用，不需要为媒体流降级；
- ✅ B1 的 URI 契约够用，只需加 `kind`；
- ⛔ **必须先修 G3（5 秒 watcher 误取消）**，否则任何 >5 s 的分片都会被自己杀死；
- ⛔ **必须先做 G1（流式响应）与 G2（池拆分）**，否则"改 200"只是把内存打爆 + 503 提前；
- ⛔ **必须先补 G5（Range）**，否则 fMP4/seek 无法验证。

---

## 17. 最终决策（A–H）

**A. 当前 B0 能否直接支持真正的媒体流式代理？**
**不能。** B0 的**传输层**是流式的（`Response.body: InputStream`，`IdleInputStream` 支持无限时长 + 250 ms 取消粒度），但**响应层**把每个响应物化成 `byte[]` + 固定 `Content-Length`（`ProxyDispatch.Result` → `ProxyServer.write`），并且并发只有 4、取消有 5 秒误杀、没有 Range 语义。它今天只适用于"完整读取的短请求"。

**B. 扩展 B0 还是建立独立的流式传输接口？**
**扩展 B0，但分层**：`UpstreamTransport.open()` 与现有 `get()` 并存（同一套 `ProxySecurity`、同一套连接/钉住/TLS/重定向代码），新增 `ProxyServer.writeStream()` 承担"先头后体"。**不新建第二条网络出口**，也不把清单与媒体塞进同一个 API。

**C. TS / Range / fMP4 / AES 是否统一一套资源传输架构？**
**是。** 四者的传输逻辑完全同构（GET → 流式下发），差异只在 `kind`（上限/日志/是否允许 Range）。用统一 `MediaRequest/MediaResponse` + `kind` 表达，比四个处理器更好维护。

**D. B1 URI 契约是否需要调整？**
**不需要重写，只做加法**：`do=m3u8|segment` + `url` + `h` 保留；新增可选 `kind=media|init|key`（缺省 media）。旧 URL 100% 兼容，迁移成本接近零。

**E. 最小可交付的真实 HLS 播放闭环是什么？**
**视界站（TS、无 AES）真机起播**：Master → Variant → `do=segment` 200 流式 → 画面走动 + 声音，且 60 MB 分片内存增量 < 8 MB。光影若含 fMP4/AES，则闭环顺延到 B2-2b。

**F. 哪些必须现在实现，哪些明确推迟？**
**现在（B2-2a）**：TS 流式、Range/206/416、池拆分、取消改造、短读检测、错误映射、写看门狗。
**推迟（B2-2b）**：fMP4 `EXT-X-MAP`、AES-128 key、`I-FRAME` 内容层。
**明确不支持（B2-2c 再议）**：`EXT-X-PART`/`PRELOAD-HINT`、字幕轨、`RENDITION-REPORT`、SAMPLE-AES/DRM。
**永远不做（本阶段）**：缓存、预加载、并发下载。

**G. 生产实现应该分几个可独立验收的批次？**
**三个**：B2-2a（流式内核 + TS，真机起播为唯一验收）、B2-2b（fMP4 + AES）、B2-2c（低延迟与字幕）。每批单提交、可单独回滚、单独真机取证。

**H. 是否存在更简单、更安全、更容易维护的路径？**
**有，而且值得先评估：直连优先 + 代理兜底。**
- 现状：Media3 自己就能带 headers 拉分片（`DefaultHttpDataSource` 的 `setDefaultRequestProperties`，我们已经在 B2-1 里通过 `httpHeaders` 把整份头交给播放器）；
- 若分片 Host 与清单 Host **相同**，直接把重写后的 URI 写成**上游原始 URL**（不包代理），由 Media3 直连；
- 只有**跨 Host**（如光影 `wsyzyts.vip`）或"必须换 UA/Referer"的分片才走本地代理；
- 收益：分片零代理 → 没有内存/并发/取消/ Range 的整套问题；维护面缩小到"跨 Host 分片"这一小撮；
- 代价：①行为不再统一（同一部片两种取流方式，排障要分清）；②直连时无法统一做私网拦截（但那是上游给的 URL，不是用户输入，风险模型不同）；③播放器直连失败时错误来自 ExoPlayer，不如代理日志可控。
- **建议**：B2-2a 仍按"全代理"实现（语义统一、可观测），但把 **H 作为上线后的降级开关**（manifest 里同 Host 分片直连、跨 Host 代理）。若真机发现代理成为瓶颈，再切到 H 而无需重写清单层。

---

## 18. 本阶段交付与约束遵守

- 新增：本文件、`docs/evidence/source_p2_06_3_4_b2_2/`（6 份证据：`b22_baseline.txt`、`b22_b0_capability.txt`、`b22_media3_defaulthttpdatasource.txt`、`b22_media3_notes.txt`、4 张矩阵 CSV）；
- **未修改**：`lib/**`、`android/**`、`pubspec.yaml`、`spider/**`、Quark、聚合搜索、调度器、健康度、白名单、TMDB、详情、导航及其它 UI；
- **未实现**：Segment 内容代理、Range/206、AES Key 代理、fMP4 传输、缓存、预加载、并发下载、播放器重构；
- **未重建/未安装 APK**（SHA 仍为 `1EC14751…3283BA2BC`）。
