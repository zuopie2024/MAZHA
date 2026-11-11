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
| **G9 trailer 不转发** | `ChunkedInputStream`（`:503-531`）**确实读掉了 trailer**（`:549-554` 循环读到空行），只是丢弃、不外传 | 对 HLS 无影响（trailer 不承载媒体语义）；**不影响后续读取**——R1 已用源码+真实 socket 复核，不是解析错位 | §7 / §19 |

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

- 上游：`GET`，`Connection: close`，`Accept-Encoding: identity`（见 §7 规则 3）；
- 下游状态码原样；`Content-Type` 透传（缺失则 `video/mp2t`）；
- **下游帧界（R1 修订）**：因为上游 `chunked` 已被 `ChunkedInputStream` **解块**（源码 `:503-531`，真实 socket 复核见 `b22r1_socket_probe.txt` E4），所以**绝不能把 `Transfer-Encoding: chunked` 透传给下游**。改为二选一：
  - 上游给了 `Content-Length` → 下游用同值定长；
  - 上游是 chunked / 无长度 → 下游 **不写 `Content-Length`、不写 `Transfer-Encoding`，用 `Connection: close` 的 EOF 定界**（HTTP/1.1 合法，Media3 的 `HttpURLConnection` 与 curl 均按 EOF 读完；E4 已实测 1500 B 逐字节一致）；
  - 重新 chunk 编码列为**可选**（仅在将来要支持 keep-alive 时才需要），B2-2a 不做。
- 传输：8–32 KiB 缓冲循环 `read → write`；**不解析 TS 包**（不找 PID、不重排）；
- **响应定界四态（R2-1 修订，必须逐条实现）**：

| 情形 | 代理行为 | 客户端观察 |
|---|---|---|
| 写头之前**不知道**总长度（上游 chunked / 无 `Content-Length`） | **不声明 `Content-Length`**，用 `Connection: close` 的 EOF 定界 | 读到 EOF 视为完整；无法区分"完整"与"上游提前关"——所以必须靠下面的短读检测兜底 |
| **已声明** `Content-Length: N` 后发生短读（写入 `< N` 字节即遇上游 EOF） | **直接关闭连接，不得改口用 EOF 定界**（改定界＝欺骗已收到头的客户端）；日志 `truncated_after=X/N` | 客户端读到 `X < N` 后连接中断 → `HttpURLConnection` 抛 `IOException`/`unexpected end of stream`，Media3 归为 `Source error`（**明确截断**，不是"静默短响应"） |
| 上游实际数据**超过**声明的 `Content-Length` | **只发前 N 字节，随后终止响应并关连接**（多余字节丢弃，绝不续写）；日志 `overflow_dropped=K` | 收到恰好 N 字节（与声明一致），随后连接关闭 |
| 长度一致（写出字节 == 声明长度） | 正常完成，`close()` | 完整响应 + 正常 EOF |

  三条硬约束：①**定界方式在写头时一次性决定，之后不可切换**；②任何 `truncated`/`overflow` 情形都记 `framing=declared|eof` 与 `framing_violation=short|overflow|none` 两个字段，便于真机排障；③`framing_violation != none` 的连接**不得**回收进任何复用池（B2-2a 本来就不复用）。
- 内存：单请求 ≤ 64 KiB（读缓冲 + 写缓冲 + 头表），与分片大小无关；
- 取消：下游写失败 → 立即 `cancel` 上游（§9）；**写阻塞由看门狗 close() 解除**，不靠 `SO_TIMEOUT`（`SO_TIMEOUT` 只作用于 read，E1 实测：`SO_TIMEOUT=1000` 时 write 仍阻塞 3 s 以上且不抛超时）。
- 不缓存、不预取、不并发下载（本阶段明确不做）。

### 6.2 Range 分片（B2-2a 必须支持）

**先给出"播放器到底怎么读"的硬证据（R2）**：Media3 1.9.2 `DefaultHttpDataSource.open()` 的字节码（`b22r1_media3_range_skip.txt`）在 `284-311` 处计算
`skip = (responseCode == 200 && dataSpec.position != 0) ? dataSpec.position : 0`，随后在 `392-401` 调用 `skipFully(skip)`。
即：**播放器请求非零偏移、上游回 200 全量时，Media3 会自己跳过前缀字节**，不需要代理伪造 206。这解释了为什么"200 回退"是安全且符合契约的。

| 场景 | 代理行为（精确） |
|---|---|
| 下游 `Range: bytes=a-b`，上游回 `206` + `Content-Range: bytes a-b/size` | 原样回 `206`，透传 `Content-Range` 与上游 `Content-Length`；body 只发该段；**校验 `b-a+1 == Content-Length`**，不一致 → `502`（不猜） |
| 下游 `Range: bytes=999999999-`，上游回 `416` + `Content-Range: bytes */size` | 原样回 `416` + `Content-Range`，body 不转发（上游 416 的 body 多为错误页） |
| 下游 `Range`，上游回 `416` **但没有 `Content-Range`**（真机 nginx 实测就长这样，见 `b22r1_segment_headers.txt`） | 仍回 `416`，但**不得**声称"到文件尾"；Media3 读到 `Content-Range` 缺失 → `getDocumentSize=-1` → 抛 `InvalidResponseCodeException(416)`，这与上游真实语义一致 |
| 下游 `Range`，上游忽略并回 `200` 全长 | **原样回 `200` 全长 + `Content-Length` 全长，且不写 `Content-Range`**（写了就等于伪造 206 语义）；记 `range_ignored=true`。Media3 会 `skipFully`（已证）；非 Media3 客户端按 RFC 9110 也能接受 200 |
| 下游多段 `bytes=a-b,c-d` | `501`（HLS 不使用多段 Range；`multipart/byteranges` 不在 B2-2a 范围） |
| 上游 `Content-Range` 不合法/不完整（缺 `size`、`a>b`、与非 206 状态并存） | 视为上游违约：**丢弃该头**并回 `502`，绝不把不可信的 `Content-Range` 传给播放器 |
| `Range` + `Content-Encoding: gzip/br` 同时出现 | **不放行"部分解压"**：压缩流的字节偏移与明文偏移不可映射，解压半个 gzip 流既无法得到正确区间、也无法验证完整性。按 §6.2.2 的"重发无 Range 请求"处理 |
| 协议版本：上游是 HTTP/1.0 且无 `Content-Length` | 不允许 206；按 EOF 定界 200 处理 |

**硬约束**：不伪造 `206`；不把 `200` 改写成 `206`；不在 `Content-Encoding` 非 `identity` 时保留 `Content-Range`；`Content-Length`、`Content-Range` 与实际写出的字节数必须三者一致（T14/T16 校验）。

### 6.2.1 200 回退的代价（诚实说明）

Media3 的 `skipFully` 意味着**多下载 `position` 个字节**（一个 1.8 MB 分片里 seek 到 1.5 MB，就要白下载 1.5 MB）。因此：

- 200 回退只作为**兼容兜底**，不是首选路径；首选永远是上游 206。
- 若某站在真机上出现"每次 seek 都重下整段"，说明该站不支持 Range（或代理没把 `Range` 传对），这在报告里记为**质量项**而非正确性问题。
- 不在 B2-2a 做"代理侧切片"（自己把 200 转成 206）：那需要先在代理里切字节并维护 `Content-Range`，等于伪造，且与 `Content-Length` 一致性检查冲突。要做也是 B2-2c 的独立设计。

### 6.2.2 压缩与 Range 冲突的处置（R2-2 修订）

**原则：绝不把"解压后的部分字节"伪装成完整响应，也绝不把"压缩流的字节区间"当作明文的区间。**

| 步骤 | 规则 |
|---|---|
| 1. 请求 | 媒体请求**统一优先** `Accept-Encoding: identity`。这是首选也是常态路径（真机视界实测：宣告 gzip 也不压缩，见 `b22r1_upstream_headers.txt`） |
| 2. 检测冲突 | 响应同时满足「原请求带 `Range`」且「`Content-Encoding` 为 `gzip`/`br`/其它非 `identity`」→ **不进入解压**，转步骤 3 |
| 3. 重新请求 | **丢弃 Range，重发一次完整 GET**（`Accept-Encoding: identity`）。允许重发的前提：GET 幂等、无请求体、URL 与 `h` 上下文完全一致、**只重试一次**、计入同一请求的总耗时预算（header 10 s + 首字节 8 s） |
| 4. 仍压缩 | 重发后若上游**依旧**压缩：`gzip` 允许流式解压（`GZIPInputStream` 包在 `IdleInputStream` 外层，缓冲 8 KiB）；`br` 及其它编码 **不支持**（AOSP/JDK 无内置解码器，自行实现即引入新依赖）→ `502` 并记 `encoding_unsupported=br` |
| 5. 流式解压 | **必须流式**：`GZIPInputStream` 只保留 32 KiB 内部窗口 + 我们的 8 KiB 读写缓冲，60 MB 分片同样成立；**禁止**先读满再解压（那会物化整个分片，直接违反 §9.2 的内存上限） |
| 6. 头处理 | 解压后**移除** `Content-Encoding`、`Content-Length`、`Content-Range`（三者都已失效），改用 `Connection: close` 的 EOF 定界；状态码回 `200`（因为重发的是完整 GET，不是 206） |
| 7. 失败 | 重发失败/超时/再次返回 `Range` 语义不明 → `502` + `encoding_range_conflict`；**不放行猜测式响应** |
| 8. 日志 | 只记 `enc=identity|gzip|br`、`enc_retry=0|1`、`enc_stream=0|1`、`range_dropped=1`，不记 body |

补充约束：
- 步骤 3 的重发**不得**绕过安全校验（仍走 `validateUpstream` + `resolveChecked`，且重新 `peer` 核对）；
- 重发请求**不继承**上一跳的 `Range`/`If-Range`（避免条件请求把 200 变 304）；
- 若首跳是 3xx 且带 `Content-Encoding`，一律先处理重定向再判压缩，不在 3xx 上做任何解压。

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

完整规则表见 `docs/evidence/source_p2_06_3_4_b2_2/b22_http_contract.csv`（34 条：R1 改写 2 + 新增 5，R2 新增 5 + 改写 1）。核心 10 条（R1/R2/R5 修订后）：

1. **只支持 GET**（HEAD 仅用于自检，不承载媒体）。
2. `Range` / `If-Range` 原样透传；`Range` 语法非法 → `400`，不猜测；多段 → `501`。
3. **统一请求 `Accept-Encoding: identity`**（清单与分片都发）。真机上游实测（`b22r1_upstream_headers.txt`）：视界清单在 identity 与 `gzip` 两种宣告下**都返回未压缩** + `Content-Length`，说明这条策略对本项目主流上游无副作用。若上游**仍**返回 `gzip/br`：清单（≤2 MiB）解压后重写；分片则解压并**删除 `Content-Encoding` 与 `Content-Length`**，退化为 EOF 定界，且**丢弃 `Content-Range`**（压缩后字节区间不可映射）。
4. **上游 `Transfer-Encoding: chunked` 必须被解块后重新定界，绝不透传 `chunked`**：有 `Content-Length` → 定长；无 → `Connection: close` EOF 定界。B0 的 `ChunkedInputStream` 已经是解块实现（`:503-531`），trailer 被读掉丢弃（`:549-554`），不影响后续读取。
5. `206` 只在上游真 `206` 时出现；`416` 原样透传；`200` 不当 206。`Content-Range` 必须与 `Content-Length` 自洽，否则 `502`。
6. 上游 4xx/5xx：状态码透传，响应体截到 16 KiB 并标注 `upstream-error`，**不把错误页当媒体**（`Content-Type` 为 `text/html`/`application/json` 的响应一律按此处理）。
7. hop-by-hop（`Connection`/`Keep-Alive`/`Transfer-Encoding`/`TE`/`Trailer`/`Upgrade`/`Proxy-Connection`）一律不转发；`Set-Cookie`/`WWW-Authenticate` 过滤。
8. **已写出部分内容后出错**：只能关连接（HTTP 无法中途改状态码），并记 `truncated after N bytes`；同时新增"上游短读"检测（补 G8）：`BoundedInputStream` 读满 `remaining` 前遇到 EOF → 抛 `EOFException("truncated body")`，让调用方断连而不是发一个"短但声称完整"的响应。
9. **`Content-Length` 三元一致**：下游写出的 `Content-Length` == 实际 body 字节数 == `Content-Range` 推出的长度（若有）。任一处不符 → 不写 `Content-Length`，改用 EOF 定界并在日志记 `length_mismatch=true`。
10. **写出失败的判定**：`write()` 抛 `IOException`（含 `SocketException: Socket closed`）→ 立即 `cancel` 上游；`write()` 长时间无进展 → 看门狗 `close()` 下游 socket（§9），两条路径都必须在 `finally` 里 `response.close()`。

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
| 播放器同时请求多个分片 | **manifest 池 2 线程 + media 池 core 4 / max 8**，总并行 **10**（清单 2 + 媒体 8）；队列各自 8 / 24；超限回 `503` 并记 `pool_rejected`。媒体饱和不影响清单（分池，见 §9.2） |
| 快速切集 | 新会话建立时先 `cancel()` 旧 token → 旧流 250 ms 内抛 `IOException("cancelled")` 并归还 worker；旧分片任务出队时若 token 已取消则**直接返回**（不建上游连接、不占带宽） |
| 用户退出播放页 / 播放器销毁 | 客户端 socket 关闭 → watcher 读到 `-1` → `cancel()` → 上游 `body.read` 抛 `IOException` → `finally` 关上游 socket → worker 归还 |
| 网络中断 | 上游读抛 `IOException`：未写头 → `502`；已写头 → 断连并记 `truncated` |
| 上游响应缓慢 | `readIdleTimeoutMs = 20 s`（媒体，按"距上次读到数据"计）/ `15 s`（清单）；到点断连，不无限等 |
| 下游读取缓慢 | 阻塞写 → TCP 窗口收缩 → 上游被反压，内存不增长；**写看门狗**按"距上次成功写出字节"计时，**20 s 无进展 → `close()` 下游 socket**（不是 `setSoTimeout`，见 §9.2）；持续但缓慢的读取（E2 实测 36.7 s、3 MB）**不会**被误杀 |
| 上游断开 | 短读检测（G8）→ `EOFException("truncated body")` → 断连并记 `truncated` |
| 多分片同时取消 | 每个请求独立 token；`cancel()` 幂等（`AtomicBoolean`）；取消后 **只关本连接**的 socket，绝不触碰其他连接 |
| App 进入后台 / 代理停止 | `ProxyRuntime.stop()`：置 `stopping` → 关 serverSocket → 对所有活动连接 `cancel()` → `shutdownNow()` 丢弃队列 → `awaitTermination(800 ms)`；残余连接在 `finally` 各自 close |

### 9.2 预算（按本机约束推导，不抄竞品）

- **单请求内存**：读 8 KiB + 写 8 KiB + 头表 ≤ 4 KiB ≈ **20 KiB**，硬上限 64 KiB；与分片大小无关（60 MB 分片也必须是这条线，否则 B2-2a 验收不通过）。
- **线程预算（唯一口径，替换原"2/8/12"三者矛盾）**：见 `b22r1_thread_budget.md` 与真机无关的纯 JVM 实验 `b22r2_pool_probe.txt`
  - manifest 池：core=2 / max=2 / 队列 8 / Abort→503；
  - media 池：core=4 / max=8 / 队列 24 / Abort→503；
  - accept：1 线程，只 accept 与投递，不做读写；
  - **并行上限 = 2 + 8 = 10**（不是 12；原文档的 12 无处推导，已删除）。
- **拒绝阈值必须按 `ThreadPoolExecutor` 真实规则计算（R2-4 修正）**：`execute()` 的顺序是「workerCount < core → 建线程；否则 `queue.offer` 成功 → 入队；否则 workerCount < max → 建线程；否则拒绝」。因此**容量上界 = max + queue**，而"第几个被拒"取决于新线程是否来得及从队列取走任务：

| 池 | max + queue = **在制容量** | 实测首次拒绝（`b22r2_pool_probe.txt`，零完成、连续提交） | 合法区间 |
|---|---|---|---|
| media | 8 + 24 = **32** | 第 **33** 个（`pool=8 queue=24`） | 33–37 |
| manifest | 2 + 8 = **10** | 第 **11** 个（`pool=2 queue=8`） | 11（core=max，无补线程空间） |

  - 区间下界 33 = `max+queue+1`（新线程立刻取走一个排队任务）；上界 37 = `max+queue+(max-core)+1`（新线程在下次提交前未被调度，于是每次提交都要补一个线程）。实测 33 与 20 ms 间隔下同为 33 —— 说明本机线程启动足够快；
  - **修正 T33**：原写"第 11 个 503"是把 manifest 的阈值套到了 media 上，属错误；media 的正确阈值是**第 33 个**，manifest 是**第 11 个**；
  - 运维含义：真正该盯的不是"第几个被拒"，而是**在制数 32（media）/ 10（manifest）**这个上限——因为每个在制任务都占一个上游连接与 ≤64 KiB 缓冲。
- **排队任务的取消与让位（R2-4 补充）**：
  - 入队时保留 `FutureTask` 引用并按 `sessionId` 建索引；切集时对旧 session 的**排队任务**逐个 `workQueue.remove(task)`（`ArrayBlockingQueue.remove(Object)` 是 O(n) 但有界 24，代价可接受），并 `task.cancel(false)`；
  - 已被 worker 取走的任务无法从队列移除，靠 `token.isCancelled()` 在**读第一个字节之前**短路：`if (token.isCancelled()) return;`（不建上游连接、不发请求）；
  - **新播放请求的优先级**：manifest 池天然优先（独立池，最坏等待 0 个长任务）；media 池内不做优先级抢占（`ThreadPoolExecutor` 无此能力），改为"旧任务先被杀 + 队列上限 24"保证新任务最坏等待 ≈ 当前 8 个在跑分片的剩余时间；
  - **stop() 时**：`shutdownNow()` 返回的未执行任务列表逐个 `cancel(true)`，并断言 `getQueue().isEmpty()`（T34/T44）。
- **为什么清单必须独立池**：真机 B2-1 已出现 `busy=3` 导致搜索被判"源站忙"；若分片与清单共池，播放中切集/重载清单会被长流饿死（G2 根因）。分池后清单最坏等待 = 0 个长任务。
- **背压**：只用阻塞 IO + 有界缓冲，不引入中间队列（队列 = 内存黑洞）。
- **超时分层**：connect 8 s / header 10 s / read-idle 20 s（媒体）· 15 s（清单）/ **write-progress 20 s** / 无总预算（`totalBudgetMs` 是死字段，建议删除而不是"启用"，理由见 G7）。
- **写阻塞的解除机制（R3 正解）**：`Socket.setSoTimeout()` **只作用于 read**（E1 实测：`SO_TIMEOUT=1000` 下 write 仍阻塞 3000 ms 且无异常）。因此：
  - 每条连接持一个 `ProgressWatchdog`：`lastWriteProgressMs` 在**每次成功 `write()` 返回后**更新；
  - 看门狗每 500 ms 检查，`now - lastWriteProgressMs > 20 s` → 记 `write_stall` → **`client.close()`**；
  - `close()` 会让阻塞中的 `write()` 抛出 `SocketException: Socket closed`（E1 实测解除延迟 **1 ms**），写线程由此退出；
  - 只关**本连接**的 socket（`client` 是 per-connection 引用），不会影响其他请求；
  - 正常完成 / 主动取消 / 写异常 / 代理停止四条路径都在 `finally` 里 `response.close()` + `client.close()`，`ProxyServer` 维护 `open/close/abort` 计数供 T20/T34 断言相等。
- **取消链路**：`客户端关闭 → watcher(读 -1) → token.cancel() → body.read 抛 IOException → finally close(upstream) → worker 归还`。**watcher 的 `SO_TIMEOUT` 必须设为 0**（G3 正解）：只靠 EOF 判定，不再有 5 s 误杀。
- **防泄漏**：`Response` 单一所有权（谁 `open` 谁 `close`）；`writeStream` 内部 `try/finally` 强制关闭；泄漏判据 = 测试结束后 `open == close + abort` 且 `ss`/`netstat` 无 `TIME_WAIT` 以外的残留。

### 9.3 资源生命周期状态机（R3 交付物）

```
                 ┌──────────────┐  open()  ┌──────────────┐  write head  ┌──────────────┐
                 │  IDLE        │────────▶│ HEADERS_READ │─────────────▶│ STREAMING    │
                 └──────────────┘         └──────────────┘              └──────┬───────┘
                        ▲                        │                            │
                        │                        │ 4xx/5xx 或 非媒体           │ read EOF
                        │                        ▼                            ▼
                        │                 ┌──────────────┐            ┌──────────────┐
                        │                 │ HEADERS_DONE │            │ DRAINED      │
                        │                 └──────────────┘            └──────┬───────┘
                        │                                                    │
   close()/abort()      │        ┌───────────────────────────────────────────┘
        ┌───────────────┴────────▼───────────────┐
        │  CLOSED（唯一终态：close 上游 socket、  │
        │  close 下游 socket、归还 worker、计数） │
        └────────────────────────────────────────┘
               ▲                     ▲                     ▲
               │ cancel()            │ write_stall 20s     │ stop()
        ┌──────┴──────┐        ┌─────┴──────┐       ┌──────┴──────┐
        │ CANCELLED   │        │ WRITE_STALL│       │ STOPPING    │
        └─────────────┘        └────────────┘       └─────────────┘
```

不变式（测试 T34 逐条断言）：

1. 进入 `CLOSED` 的唯一入口是 `close()`/`abort()`，且**上游 socket 必须先于下游 socket 关闭**（避免上游继续推进把数据写进已关的下游）。
2. 任何路径到达 `CLOSED` 后，`open/close/abort` 计数守恒，`worker` 归还一次且仅一次。
3. `WRITE_STALL` 与 `CANCELLED` 都不算成功：上层不得写 `Content-Length` 已承诺的完整响应（只能断连）。

### 9.4 资源所有权矩阵与六种终态（R2-3 交付物）

**创建者 / 最终所有者 / 关闭责任必须逐项唯一**：

| 资源 | 创建者 | 最终所有者 | 关闭责任 | 幂等保证 |
|---|---|---|---|---|
| 下游 `Socket` | `ProxyServer` accept 线程 | 处理该连接的 `handle()` 栈帧（per-request） | 该方法自己的 `finally`：`client.close()` | `AtomicBoolean clientClosed.compareAndSet` + `Socket.isClosed()` 双重保护；重复 `close()` 不抛异常 |
| `CancelToken` | `handle()` | 同上 | 无需关闭，只置位 | `AtomicBoolean.set(true)`，`isCancelled()` 只读 |
| 上游 `Response`（含与其绑定的 socket/流） | `UpstreamTransport.open()` | **流式写入方法**（唯一持有者） | 同方法 `finally`：`response.close()` | `Response.closed.compareAndSet`；`close()` 先关流再关 socket，已关则直接 return |
| 上游 `InputStream` | `Response.bodyStream()` | `Response`（由它关） | `Response.close()` | 同上；`BoundedInputStream`/`ChunkedInputStream`/`GZIPInputStream` 都实现 `close()` |
| `ProgressWatchdog` | 流式写入方法 | 同方法 | `finally`：`watchdog.stop()` + `join(200ms)`；断言 `!isAlive()` | `stop()` 幂等；内部线程为 daemon，异常不外抛 |
| `FutureTask`（media/manifest 任务） | `ProxyServer` 提交前创建 | `ProxyServer`（按 `sessionId` 建索引） | 切集 `remove` + `cancel(false)`；`stop()` 用 `shutdownNow()` 返回列表逐个 `cancel(true)` | `cancel()` 幂等；已运行时 `cancel(true)` 只置中断位，靠 token 生效 |
| 8 KiB 读/写缓冲 | 流式写入方法 | 同方法（栈上/局部） | 无需显式关闭 | 无共享，不会被他人释放 |

**六种终态（每一种都必须"资源最终关闭 + 幂等 + 不误关他人 + 无看门狗残留 + 无排队残留 + 无双释放"）**：

| 终态 | 触发者 | 谁执行关闭 | 关闭顺序 | 计数与断言 |
|---|---|---|---|---|
| **正常完成** | 上游 EOF 且写出字节 == 声明长度（或 EOF 定界读完） | 流式方法的 `finally` | 上游 `Response.close()` → 下游 `flush()+close()` → 看门狗 `stop()` | `opened++` / `closed++`；`framing_violation=none`；T35/T38 |
| **用户取消**（切集/退出/连接断开） | 客户端 EOF（watcher 读到 -1）或 `token.cancel()` | 同一 `finally` | 上游先关（让 read 立即抛 `cancelled`）→ 下游关 → 看门狗停 | `aborted++`；未写头则回 499 类内部标记，已写头则直接断连；T31/T34 |
| **下游写异常** | `write()` 抛 `IOException`/`SocketException` | 同一 `finally` | 先 `token.cancel()`（停上游读）→ 关上游 → 关下游 → 停看门狗 | `aborted++`；`write_error=class:msg`（截断到 120 字符）；T29 |
| **写停滞** | 看门狗 20 s 无进展 | **看门狗线程**只做 `client.close()`；其余由写线程的 `finally` 完成 | 关下游（解阻塞）→ 写线程抛 `SocketException` → 关上游 → 停看门狗（自杀） | `write_stall++`；看门狗 `stop()` 后可 `join`；T29/T30 |
| **上游读取异常** | 短读 `EOFException` / read-idle 超时 / 连接重置 | 同一 `finally` | 关上游 → 已写头则断连、未写头则 502 → 停看门狗 | `upstream_error=short|idle|reset`；`truncated_after=N/M`；T21/T35 |
| **代理停止** | `ProxyRuntime.stop()` | accept 线程停止 → `cancel()` 全部 token → `shutdownNow()`；各写线程在 `finally` 完成实际关闭 | 停止受理 → 关 serverSocket → 取消/中断 → 各连接自关 → `awaitTermination(800ms)` | 断言 `getQueue().isEmpty()`、`activeCount()==0`、`open == close + abort`；T34/T44 |

**双释放防护（三条）**：①所有 `close()` 都是 CAS + `isClosed()` 幂等，第二次调用返回 `false` 且不抛；②`Response.close()` 只由"唯一所有者"调用，`writeStream` 之外没有任何路径持有 `Response`；③看门狗与写线程之间只通过 `client.close()` 通信，不互相关闭对方的资源（看门狗不碰上游，写线程不 join 自己）。实测依据：`b22r2_pool_probe.txt` 的 `idempotent close` 段（第二次 `close()` 返回 `false`、副作用只执行一次）。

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

完整 **44 例** 见 `docs/evidence/source_p2_06_3_4_b2_2/b22_test_matrix.csv`（原 22 例 + R1 新增 T23–T34 + R2 新增 T35–T44）。要求：

- **必须真实 Socket**（起本地 `ServerSocket` 当上游 + 起真实 `ProxyServer` 当下游），不接受 mock 证明流式；
- 每例都写清：输入 / 上游行为 / 下游状态码 / 下游 headers / 下游 body / **资源释放判据**；
- **证据分级（R2 新增列 `evidence_status`）**——四档，互斥，禁止把"设计覆盖"算进"已通过"：

| evidence_status | 含义 | 可计入"已通过"？ |
|---|---|---|
| `已执行` | 已有可复核的运行结果（本轮 `TransportSemanticsProbe` / `PoolSaturationProbe` 实际跑过该语义，或 B0/B1 历史真机日志） | 是（且须写清是"语义已执行"还是"代理实现已执行"） |
| `设计覆盖` | 只定义了输入与预期，尚无运行结果 | **否** |
| `待实现` | 依赖 B2-2a 的生产代码（`open()`/`writeStream()`）才能执行 | 否 |
| `真机待验` | 必须通过 MAZHA 实机代理 + 播放器验证（JVM 单测不能替代） | 否 |

- 本轮 `已执行` 的只有**上游/内核语义**，不是代理实现：T23/T24（E4 解块与 trailer）、T25/T26/T27（E3 Range 三态）、T29/T30（E1 写阻塞解除 / E2 慢读不误杀）、T33/T34 的池阈值部分（`b22r2_pool_probe.txt`：media 33、manifest 11）。代理侧的同一批用例仍标 `待实现`；
- **T21（客户端静默 5 s）** 是当前 B0 缺陷的回归用例——实现 B2-2a 前它必须**红**，修完必须**绿**；
- **T02（60 MB 背压）** 是内存预算的验收用例：进程 RSS 增量 < 8 MB；
- **T20（100 次连续请求）** 用 `ss -tnp` + 线程数比对，证明无泄漏；
- **R2 新增 10 例**：T35–T38 定界四态（未知长度 EOF / 短读截断 / 超长丢弃 / 长度一致）、T39–T41 压缩与 Range（identity 被违反 / Range+gzip 206 / 重发失败）、T42–T43 所有权与幂等（六终态逐个 `open==close+abort`、双 `close()` 不抛且副作用一次）、T44 池阈值与停止清理（media 第 33 个 503、manifest 第 11 个 503、`shutdownNow` 后队列空）。

---

## 13. 推荐实施顺序

| 批次 | 内容 | 独立验收标准 | 回滚 |
|---|---|---|---|
| **B2-2a 流式内核** | ①`MediaStream`/`MediaSink` + `ProxyServer.writeStream`（先头后体、chunked/长度二选一）；②线程池拆分（manifest 2 / media core 4·max 8）+ 队列 8/24；③**取消改造**（watcher `SO_TIMEOUT=0`、写看门狗、写失败→cancel）；④`UpstreamTransport.open()`（GET + Range + 不透传 gzip）+ 短读检测；⑤错误映射（403/404/416/502/504 分明） | 视界 TS 真机 **起播**（`PROXY segment status=200 bytes=N` 且画面走动）；T01/T02/T05/T06/T07/T14/T15/T16/T17/T20/T21/T22 全绿；内存增量 < 8 MB | 单提交回滚，无数据迁移 |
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
| `android/catvod/src/test/...` | 新增 `MediaStreamSelfTest`（**44** 例：T01–T22 原设计、T23–T34 R1、T35–T44 R2）；B0 的 108 断言需按"`open()` 新增 / `get()` 行为保持"回归 | +1,200/−20 |

**触碰 B0 的实际面**：`totalBudgetMs` 在测试里**零引用**（`grep` 0 命中），删除它只影响 `HlsProxy.java:66`；真正的回归面是 `get()` 的既有行为（108 条断言里的 redirect/timeout/body 部分），所以 `open()` 必须**新增而不是改写** `get()`。

---

## 15. 风险与 UNKNOWN

| 编号 | 类型 | 内容 | 处置 |
|---|---|---|---|
| R1 | 风险 | 新增 `open()` 与流式下发会改变 `ProxyServer.handle` 的主路径，B0 的 108 条断言（`get()` 的 redirect/timeout/body 行为）必须保持全绿 | 先跑基线 108，再动 `handle`；`get()` 只允许加不改；B2-2a 提交附"108 → 新基线"对照 |
| R2 | 风险 | Java `Socket` **没有写超时**（`SO_TIMEOUT` 只作用于 read） | 用"写看门狗线程 + `client.close()`"实现；E1 已证 `close()` 能在 1 ms 内解除阻塞写；T29 验证 |
| R3 | 风险 | ExoPlayer 实际并发可能 > 8 | 按 media max 8 + manifest 2 = **10** 设上限；真机观测 `PROXY segment concurrent=N` 峰值再定（U2） |
| R4 | 风险 | 光影 variant 可能含 AES/MAP，B2-2a（仅 TS）可能仍不能播 | 真机日志确认后再决定是否把 b 提前 |
| R5 | 风险 | 6678 的 guard 也会调用 `ProxyDispatch`，其契约是 `Object[]{status, contentType, InputStream}` | **好消息**：该契约本身支持流；但 guard 是否会把 `do=segment` 转进来，B1 实测为 `000`（不转发），保持不变 |
| R6 | 风险 | 上游 `416` 可能**不带** `Content-Range`（真机 nginx 实测如此） | 按"416 无 Content-Range"显式处理，不推 EOF；T27 覆盖 |
| U1 | UNKNOWN | 视界/光影完整 variant 是否含 `EXT-X-KEY`/`EXT-X-MAP` | B1 只看了 `head -8` 与首分片；需在 B2-2a 取全清单再定 |
| U2 | UNKNOWN | 真机 ExoPlayer 并发连接峰值 | 未测；B2-2a 加计数日志后测 |
| ~~U3~~ | **已解决** | 从另一线程 `socket.close()` 能否唤醒阻塞 `write()` | **R1 实测（`b22r1_socket_probe.txt` E1）：能**，解除延迟 1 ms，抛 `SocketException: Socket closed`；同时证 `SO_TIMEOUT=1000` 对 write 完全无效（3 s 后仍阻塞） |
| U4 | UNKNOWN | CloudStream 的具体实现 | 源码不可达，不写结论 |
| U5 | UNKNOWN | 200 回退时 Media3 的 `skipFully` 实际代价（每分片多下多少字节） | 已证"功能正确"（字节一致），但**性能代价未量化**；B2-2a 真机测 `PROXY segment range_ignored=1` 出现频次与流量 |
| U6 | UNKNOWN | 各站 CDN 对 `Accept-Encoding: identity` 的遵守程度 | 已测视界（nginx：始终不压缩）；其它站未测，B2-2a 起逐站记录 `upstream_encoding=` |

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

- 新增：本文件、`docs/evidence/source_p2_06_3_4_b2_2/`（10 份证据：`b22_baseline.txt`、`b22_b0_capability.txt`、`b22_b1_uri_contract.txt`、`b22_media3_defaulthttpdatasource.txt`、`b22_media3_notes.txt`、4 张矩阵 CSV、`README.md`；R1 追加 7 份：`b22r1_chunked_source.txt`、`b22r1_media3_range_skip.txt`、`b22r1_socket_probe.txt`、`b22r1_upstream_headers.txt`、`b22r1_segment_headers.txt`、`b22r1_thread_budget.md`、`TransportSemanticsProbe.java`）；
- **未修改**：`lib/**`、`android/**`、`pubspec.yaml`、`spider/**`、Quark、聚合搜索、调度器、健康度、白名单、TMDB、详情、导航及其它 UI；
- **未实现**：Segment 内容代理、Range/206、AES Key 代理、fMP4 传输、缓存、预加载、并发下载、播放器重构；
- **未重建/未安装 APK**（SHA 仍为 `1EC14751…3283BA2BC`）。

---

## 19. B2-2a 实现准入条件与未解决问题（R1 新增）

### 19.1 七问逐条（本轮结论）

**1. `open()` 应如何设计，才能共享安全校验又不破坏现有 `get()`？**

- `get(url, headers, options)` **一行不改**（B0 的 108 条断言原样回归），只把内部"解析 → 钉扎连接 → TLS → 重定向循环"抽成 `private Conn openConn(URI, Options)`，`get()` 与 `open()` 都调它；
- `open()` 返回 `Response`（与 `get()` 同类型），差别只有：`open()` 允许 `method=GET|HEAD`、允许把 `Range` 放进首跳头、**不读 body**；
- 重定向循环在 `open()` 里继续执行（逐跳 `resolveChecked` + `peer` 核对），但**首跳带 `Range` 时不跟随 3xx**（避免 Range 语义跨跳丢失）——返回 3xx 给上层，由上层决定是否重发无 Range 请求；
- 校验入口唯一：`ProxySecurity.validateUpstream` + `resolveChecked` 被两条路径共用，`grep` 可证唯一调用点。

**2. 流式响应的资源所有权是否唯一且可证明？**

- 是。所有权链：`ProxyServer.handle` 创建 `client` socket → `open()` 创建 `Response`（含上游 socket + body 流）→ `writeStream()` 只借用，不持有 → **唯一释放点 `writeStream` 的 `finally`**；
- 可证明手段：`Response` 内置 `closed` 原子标志，重复 `close()` 幂等；`ProxyServer` 维护 `open/close/abort` 计数，测试 T34 断言 `open == close + abort`；
- 反向约束：`Result`（byte[] 路径）不允许承载 `Response`，避免"两个释放点"。

**3. Range 的 200 回退是否符合 Media3 实际行为？**

- **符合，且已用字节码证明**：`b22r1_media3_range_skip.txt` 显示 `DefaultHttpDataSource.open()` 在 `responseCode==200 && position!=0` 时把 `skip` 设为 `position`，随后 `skipFully(skip)`。
- 因此代理"原样回 200 全长、不写 `Content-Range`"是安全回退；**代理侧自行切片/伪造 206 反而是错的**。
- 代价：多下载 `position` 字节（U5，未量化）；不影响正确性。

**4. 下游写入阻塞是否有真实可行的解除机制？**

- 有，且已实测（`b22r1_socket_probe.txt`E1）：`SO_TIMEOUT` 对 write **无效**（1000 ms 设置下仍阻塞 3 s+）；**从另一线程 `client.close()` 能在 1 ms 内让阻塞的 `write()` 抛 `SocketException: Socket closed`**。
- 机制：progress 计数器 + 500 ms 轮询看门狗 + `close()`；E2 证明"慢但持续"（36.7 s / 3 MB）不会被误杀（因为每 180 ms 就有进展）。

**5. 线程池容量和调度策略是否自洽？**

- 是。原文档"清单 2 / 媒体 8 / 总 12"三者矛盾，R1 统一为 **manifest 2 + media core4·max8 = 并行上限 10**（队列 8/24，`AbortPolicy→503`），R2 进一步按真实 `ThreadPoolExecutor` 规则核实拒绝阈值（容量 = max+queue = 32/10，首次拒绝在第 33/第 11 个）；推导见 `b22r1_thread_budget.md` 与 `b22r2_pool_probe.txt`。
- 清单池独立 ⇒ 媒体饱和不能让清单饥饿（G2 根因消除）；切集靠 `cancel()` 而非扩大队列。

**6. 22 项原测试与新增测试是否覆盖关键失败路径？**

- 覆盖 44 例（T01–T44）；R1 的 12 例（T23–T34）专打五个修订点：chunked 重定界（T23/T24）、200 回退与 206/416 一致性（T25–T27）、压缩冲突（T28）、写阻塞解除与慢读不误杀（T29/T30）、切集释放与清单优先级（T31/T32）、饱和拒绝（T33）、停止清理（T34）。
- 缺口（诚实标注）：**没有真机级测试**（本轮不建 APK）；`416` 的多厂商差异只有 nginx 一例证据；`EXT-X-MAP` 的 Range 初始化段留到 B2-2b。

**7. 是否存在尚未解决、足以阻止编码的 UNKNOWN？**

- **没有阻断项。** U1（variant 是否含 AES/MAP）、U2（真机并发峰值）、U5（200 回退代价）、U6（各站 identity 遵守度）都是**实现后测量项**，不影响 B2-2a 的编码与验收口径；
- 唯一"必须先修再做"的仍是 G3（5 s watcher 误杀）——它已包含在 B2-2a 范围内，不是外部依赖。

### 19.2 R6：直连与代理的职责边界（不在本轮实现）

- **为什么当前阶段全代理更容易保证安全与取消语义**：①每个分片都过同一套 `validateUpstream/resolveChecked`，能在转发前拦掉私网/回环/重定向越界；②取消只有一个入口（代理 socket），播放器切集/退出必然触发断开；③错误只有一类来源（代理日志），排障不需要区分"播放器直连失败"与"代理失败"。
- **未来直连会改变什么**：跨 Host 分片会绕过代理的私网拦截（URL 来自上游清单，风险模型不同但不可忽略）；鉴权头继承必须逐 Host 决定（同域才带 `cookie/authorization`）；重定向由 Media3 处理（20 跳、无逐跳校验）。
- **重新评估的前置条件**（三条同时满足才值得做）：①10 条并发下代理成为可测瓶颈（`PROXY segment ms` 分位 vs 直连）；②所有目标站的分片 Host 与清单 Host 稳定同域；③跨 Host 站点的清单里 `#EXT-X-KEY`/`#EXT-X-MAP` 不涉及需要代理的鉴权头。
- **本轮不动 B1 URI 结构**：直连只是"清单重写时可以写原始 URL"，不需要新增 query 参数；将来实现也不需要改 `do/url/h` 契约。

### 19.3 本轮修订对照（R1–R6）

| 项 | 原设计 | 修订后 | 证据 |
|---|---|---|---|
| R1 帧界 | "上游 chunked 保持 chunked" | 上游已解块 → 下游定长或 EOF 定界，**绝不透传 TE** | `b22r1_chunked_source.txt`、`b22r1_socket_probe.txt` E4 |
| R2 Range | 只写"200 回退原样" | 补 416 无 `Content-Range`、`Content-Range` 自洽校验、压缩冲突、200 回退的 Media3 依据 | `b22r1_media3_range_skip.txt`、`b22r1_segment_headers.txt`、E3 |
| R3 写阻塞 | "写看门狗 20 s 关 socket" | 明确 `SO_TIMEOUT` 无效、`close()` 有效（1 ms）、状态机与四条释放路径 | E1/E2、§9.3 |
| R4 线程 | 2/8/12 自相矛盾 | manifest 2 + media 4·8 = **10**，队列 8/24，独立池 | `b22r1_thread_budget.md` |
| R5 编码 | "强制 identity，gzip 则解压" | 统一 identity + 真机上游实测 + 压缩时的三处降级规则 | `b22r1_upstream_headers.txt`、§7 规则 3 |
| R6 直连 | 仅列为 H 决策 | 明确"本轮不做"、三条重估前置条件、契约不变 | §19.2 |

**准入结论：B2-2a 具备编码条件**（无阻断 UNKNOWN；G3 在批次内解决；前置基线 108 断言可回归）。

---

## 20. R2 最终修订：HTTP 语义与资源所有权（本轮新增）

### 20.1 四项修订一览

| 项 | 原状态（R1 后） | R2 修订 | 证据 |
|---|---|---|---|
| R2-1 定界 | 只说"有 CL 用定长、无则 EOF" | 补**四态表**：未知长度→EOF；已声明后短读→**关连接不改定界**；超出声明→**只发 N 字节后终止**；一致→正常完成；并加 `framing`/`framing_violation` 两个日志字段 | §6.1、`b22r1_socket_probe.txt` E4 |
| R2-2 压缩+Range | "放弃 Range 语义、解压后 200" | 改为**重发一次无 Range 请求 → 流式解压 → 删 CE/CL/CR → EOF 定界**；`br` 不支持直接 502；重发失败 502；只重试一次、不继承 `Range`/`If-Range` | §6.2.2、`b22r1_upstream_headers.txt` |
| R2-3 所有权 | 只有"谁 open 谁 close"一句 | 补**七类资源的所有权矩阵** + **六种终态的关闭顺序与断言** + 双释放三条防护 | §9.4、`b22r2_pool_probe.txt` |
| R2-4 池阈值 | "第 21 个 503"（错，且与 T33 的"第 11 个"互相矛盾） | 按真实 `ThreadPoolExecutor.execute()` 规则给出：**在制容量 = max+queue**（media 32 / manifest 10），**实测首次拒绝 = 第 33 / 第 11 个**，并解释 33–37 的合法区间 | `b22r2_pool_probe.txt`、§9.2 |

### 20.2 B2-2a 准入七问（最终结论）

| # | 问题 | 结论 | 依据 |
|---|---|---|---|
| 1 | **HTTP 响应定界是否自洽？** | **自洽**。定界在写头时一次性决定（`declared` 或 `eof`），之后不再切换；短读只关连接、超长只截断，二者都记 `framing_violation` | §6.1 四态表；T35–T38 |
| 2 | **Range 与压缩响应是否安全？** | **安全**。绝不把"解压后的部分字节"当完整响应；冲突时重发无 Range 的完整请求并流式解压；`br` 直接 502；重发失败 502 | §6.2.2；T39–T41 |
| 3 | **资源所有权是否唯一且可证明？** | **唯一且可证明**。七类资源各有唯一所有者与唯一关闭点；六种终态都在 `finally` 收敛；`close()` CAS 幂等、第二次返回 `false`；`open == close + abort` 可断言 | §9.4；`b22r2_pool_probe.txt`（幂等段）；T42/T43 |
| 4 | **写停滞能否可靠取消？** | **能**。看门狗 20 s 无进展 → `client.close()` → 阻塞写 1 ms 内抛 `SocketException`；慢读不误杀（36.7 s / 3 MB 实测） | E1/E2；T29/T30 |
| 5 | **线程池拒绝阈值是否正确？** | **已修正**。容量 = `max + queue`（media 32 / manifest 10）；实测首次拒绝在 media 第 33 个、manifest 第 11 个；原 T33 的"第 11 个"是拿 manifest 阈值套 media，已作废 | `b22r2_pool_probe.txt`；T33/T44 |
| 6 | **B0 的 108 项断言如何保持兼容？** | **零改动兼容**。`get()` 一行不改（`open()` 复用抽出的 `openConn()`），仅删除死字段 `totalBudgetMs`（测试零引用，`HlsProxy:66` 是唯一设置点）；B2-2a 提交必须附 `108 → 108+新增` 的对照输出 | §14/§15 R1 |
| 7 | **还有哪些必须在实现阶段解决的问题？** | 见 20.3（均不阻断编码，但必须在 B2-2a 内闭环） | — |

**最终结论：B2-2a 具备编码准入条件**（定界自洽、压缩安全、所有权唯一、写停滞可解除、池阈值已按真实语义修正、B0 断言零改动兼容）。

### 20.3 实现阶段必须闭环的 5 项（不是 UNKNOWN，是待做工作）

1. **`ChunkedInputStream` 的短读检测**（G8）：读满 `remaining` 前 EOF → `EOFException("truncated body")`；这是 R2-1"短读关连接"的代码基础。
2. **`write()` 溢出计数**：声明长度后必须停止写入并丢弃多余字节，日志 `overflow_dropped=K`（T37 验收）。
3. **重发请求的预算**：R2-2 的"重发一次"要占用同一请求的 header/首字节预算，必须有 `enc_retry` 计数上限 1，防止上游诱导无限重发。
4. **排队任务的 `remove`**：`ArrayBlockingQueue.remove` 是 O(n)，队列 24 可接受；必须在切集与 `stop()` 两处都执行并断言队列清空（T44）。
5. **`framing_violation` 的可观测性**：真机排障完全依赖它，必须进 `PROXY request` 日志行（不新增日志级别）。

### 20.4 仍未解决但不阻断的 UNKNOWN

| 编号 | 内容 | 需要的证据 |
|---|---|---|
| U1 | 各站 variant 是否含 `EXT-X-KEY`/`EXT-X-MAP` | B2-2a 落地后对 48 站清单做结构化统计 |
| U2 | 真机 ExoPlayer 并发峰值 | B2-2a 真机播放时 `ss -tnp` 采样 |
| U5 | 200 回退的额外流量 | 分片 `position` 分布统计 |
| U6 | 各站对 `Accept-Encoding: identity` 的遵守度 | 48 站头部批量采样 |
| U7 | 各站是否会对**无 Range 重发**返回不同内容（如限流） | 12 站抽样：同 URL 带/不带 Range 各 3 次 |

**R2 结束后仍需在 B2-2a 真机上确认的最小集**：视界 TS 起播、光影 TS 起播、Dm84 MP4 不变、搜索无回归（均为真机验收项，不占矩阵编号）。设计侧不再有阻断项。