# SOURCE-P2-06-3-4-B2-2a：HLS TS 流式传输内核实现与真机验收

基线：`15dff76`（B2-2-PLAN-R2）｜交付日：2026-11-11

---

## 1. 基线与准入

| 项 | 实测值 |
|---|---|
| 分支 / HEAD | `main` / `15dff76dfc06a62698aaeabbb2f302ee8145b50a` |
| 工作区（开工时） | `git status --porcelain` 空 |
| 祖先链 | `15dff76` `4150710` `2782f26` `e9275a6` `cdb06eb` `d7ad7e2` `7b38342` `971cfaf` `572c9a3` `7dfef45` 全部 `exit=0` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 08:37:40` |
| 开工 APK | `17,060,839 B / 1EC14751E9E6F97A9821DB97CBB55D7A70B0AFD31D929A9E40E405F3283BA2BC` |

基线一致，按 B2-2 / R1 / R2 的准入结论（"具备编码条件"）进入实现。

## 2. 实现范围

### A. `UpstreamTransport`：新增流式 `open()`

- 抽出 `openConn()` 承担 DNS 解析→IP 钉住→私网拦截→TLS 主机名验证→写请求→读响应头，`get()` 改为委托 `open()` 后读满正文，**行为与签名不变**。
- 新增 `enum Framing { LENGTH, CHUNKED, EOF }`，`Response` 暴露 `framing` / `declaredLength` / `body`（`InputStream`），不再强制预读正文。
- `Response.close()` 用 `AtomicBoolean` 保证幂等；新增 `abort()` 只关 socket（取消用），`compressed()` 判断 `Content-Encoding`。
- `CHUNKED` 由既有 `ChunkedInputStream` 解块并读尽 trailer，下游绝不透传 `Transfer-Encoding`。

### B. 新增 `MediaStreamProxy`：媒体层

TS GET 流式；`Range`/`If-Range`；206 与 `Content-Range` 自洽校验（起点/区间/长度）；416 透出（有 `Content-Range` 则透传，有 `Content-Length` 则流式，否则 ≤8 KiB 缓冲）；上游忽略 Range 回 200 时按 Media3 `skip` 语义放行并记 `range_ignored_by_upstream`；`Content-Length` 与实际字节核验；EOF 定界；短读检测；超长裁剪；`gzip` + Range 冲突时**丢 Range 重发一次**再流式解压（删 `Content-Encoding`/`Content-Length`/`Content-Range`，200 + EOF 定界）；`br` 明确 502；跨 Host 丢 `Cookie`/`Authorization`，同 Host 保留；每个分片独立走 `open()` 安全校验；本地代理 URL 递归请求 400；`text/html`、`application/json` 一律 502，绝不把错误页当 TS 发。

### C. `ProxyServer`：流式下发

- 响应不再物化为 `byte[]`：`writeStream()` 在写头时**一次决定 framing**（`Content-Length >= 0` → 定长；否则 `Connection: close` EOF），32 KiB 缓冲边读边 flush 边 `flush()`。
- 超长只发声明字节；短读记 `framing_violation=short` 并关连接；正常完成记 `framing_violation=none`。
- 下游写失败 → `reply.abortUpstream()` + 取消传播。
- 写看门狗按"距上次成功写出 20000 ms 无进展"判停滞 → `client.close()`（E1 已证 `SO_TIMEOUT` 对 write 无效、`close()` 1 ms 解除）；`SocketTimeoutException` 不再被当作客户端断开。
- 全路径 `try/finally` 释放上下游；`stop()` 先取消全部 token 再 `shutdownNow()` 两池。

### D. `ProxyDispatch` / URI

`/proxy?do=m3u8|segment&url=&h=` 契约不变；`do=segment` 走 `StreamReply`；`kind=media` 为可选参数（默认即 media），旧 URI 全部兼容；`ProxyUrls` 未重写。

### 代码文件

| 文件 | 变更 |
|---|---|
| `android/catvod/src/main/java/com/m3catvod/proxy/UpstreamTransport.java` | `open()`/`Framing`/`Response` 流式化/幂等 close/abort |
| `android/catvod/src/main/java/com/m3catvod/proxy/MediaStreamProxy.java` | 新增（媒体层） |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyDispatch.java` | `StreamReply`/`Reply`/`reply()`，segment 流式 |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyServer.java` | 双池、流式写、看门狗、路由解析、停止清理 |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyRuntime.java` | 连接/流/看门狗计数与 `resourceSummary()` |
| `android/catvod/src/test/java/com/m3catvod/proxy/MediaStreamSelfTest.java` | 新增（20 组真实 socket 用例） |
| `android/catvod/src/test/java/com/m3catvod/proxy/ProxyRuntimeSelfTest.java` | segment 断言改为安全校验路径（403） |
| `android/catvod/src/test/java/com/m3catvod/proxy/HlsManifestSelfTest.java` | segment 不再是 501；`capabilityImplemented(segment)=true` |

## 3. 并发与资源生命周期

| 池 | core | max | queue | 在制容量 |
|---|---|---|---|---|
| manifest | 2 | 2 | 8 | 10 |
| media | 4 | 8 | 24 | 32 |

- 两池隔离：`do=segment` 进 media，其余（`ck`、`do=m3u8`）进 manifest。
- 取消：`token.cancel()` → 排队任务 `workQueue.remove` + `cancel(false)`；已出队任务在写第一字节前检查 `isCancelled()`。
- 饱和：`AbortPolicy` → 503（真实阈值见 R2 实验：media 第 33 个、manifest 第 11 个）。
- 停止：`stop()` 取消全部活动 token → `shutdownNow()` → 关 socket；计数在 `resourceSummary()` 中可读。
- 计数实测（设备）：退出播放 90 s 后 `app-proxy-accep=1`、`app-proxy-manif=2`、`app-proxy-media=4`（core 线程常驻），无按请求增长的线程。

## 4. 测试执行结果

### 4.1 回归（第一层）

| 套件 | 结果 |
|---|---|
| `UpstreamTransportSelfTest` | **103 passed / 2 skipped**（B0 共 108 断言的公网用例 2 条因宿主机 DNS 被劫持到 `198.18.0.0/15` 被安全规则正确拦截而 skip） |
| `HlsManifestSelfTest` | **99** |
| `ProxyRuntimeSelfTest` | **89** |
| `MediaStreamSelfTest`（新增） | **87** |
| `SpiderTaskSchedulerSelfTest` | **30** |
| `ProbeAnalysisSelfTest` | **69** |
| `SpiderJarSpecSelfTest` | **21** |
| 合计 | **498 passed + 2 skipped** |

B0 的 IP 分类、DNS 钉住、重定向逐跳、TLS 校验、私网拦截断言全部通过；未放宽任何安全检查。

### 4.2 真实 Socket 用例（第二层，T01–T44）

`b22a_test_matrix_execution.csv`：**已执行 23 / 部分 16 / 未执行 5**（未执行为 fMP4×2、AES、overflow、重发失败，均属本轮明确不做或未构造）。

关键实测：

- T01 小分片：`200` / `video/mp2t` / `CL=4096` / 字节一致 / 无 `Transfer-Encoding` / 流与连接归零。
- T02 60 MB：堆增量 **678 KiB**。
- T03/T05：206 `Content-Range: bytes 100000-100999/851452` 与首末字节一致；416 不被当作 200/EOF。
- T04：上游忽略 Range → 200 全量、无 `Content-Range`。
- T07/T23/T24/T35：chunked 解块后下游**无 TE、无 CL**（EOF 定界），字节一致，trailer 读尽不影响后续。
- T08/T36：短读被识别（下游收到字节数 < 声明 CL）。
- T09/T28/T40：`gzip`+Range → 丢 Range 重发一次 → 流式解压 3000 B 一致，响应无 `Content-Encoding`/`Content-Length`/`Content-Range`，且上游命中 2 次、重发不带 Range。
- T10：`br` → 502。T11：`text/html` → 502 且不泄 HTML。
- T12：递归本地代理 URL → 400。
- T13/T14：跨 Host 丢 `Cookie`、保留 `User-Agent`；同 Host 保留 `Cookie`。
- T15：`169.254.169.254` → 403。
- T17/T29：客户端中途断开 / 写停滞 → 流在 <15 s 内释放。
- T19/T22/T32：媒体池 8 条在制时清单仍 <3000 ms 返回。
- T20/T34：`stop()` 后端口关闭、streams/connections/watchdogs 全部归零。

## 5. 真机 HLS 12 步证据链（视界）

| # | 要求 | 证据 |
|---|---|---|
| 1 | App 请求 Master | `PROXY hls status=200 in=97 out=408 base=super.ffzy-online6.com manifest=1` |
| 2 | Master 成功返回 | 同上（97 B → 重写 408 B，variant=1） |
| 3 | Variant 成功返回 | `PROXY hls status=200 in=27002 out=187706 manifest=0 segment=496` |
| 4 | App 请求 TS 分片 | `PROXY media status=200 len=851452 framing=length ct=video/mp2t` |
| 5 | 9978 建立上游连接 | 同上（`ms=597`，接在 `open()` 之后）+ `PROXY stream done written=851452 declared=851452` |
| 6 | 分片流式传输 | 连续分片 `25568 / 130284 / 247032 …` 全部 `violation=none` |
| 7 | Media3 实际读取媒体数据 | `PLAYER init ok dur=0:33:05.273000 size=1920x1080` |
| 8 | 真实画面与声音 | `ui_shijie_playing.png`（画面 + 字幕 + `00:21 / 33:05`） |
| 9 | 连续播放 ≥5 分钟 | `ui_shijie_5min.png`（`01:48`）、`ui_shijie_8min.png`（`05:04`）；180 s 内新增 46 个分片、`errors=0` |
| 10 | 拖动后继续播放 | 拖至约 70% → `ui_shijie_after_seek.png`（`14:09`），新增 3 个分片请求、无错误 |
| 11 | 切集/换会话旧请求释放 | 退出播放→重新进入为新会话；退出后分片计数冻结（172 → 172，30 s） |
| 12 | 退出后无残留连接与线程 | `ss` 中 9978 `established=0`；代理线程仅 core（accept 1 / manifest 2 / media 4） |

> 第 11 项说明：应用内"选集"按钮点击未打开面板（命中区不稳定），因此以"退出→新建会话 + 旧流冻结 + 连接归零"作为释放证据，未把"应用内切集"记为通过。

## 6. 内存与性能

| 项 | 值 |
|---|---|
| 取样源 | `https://speed.cloudflare.com/__down?bytes=62914560` 经 9978 代理 |
| 传输结果 | `200 / size_download=62,914,560 / 20.52 s`（≈3 MB/s） |
| 传输前 RSS | `849,912 KB`（PSS `690,119`） |
| 传输中峰值 RSS | `844,204 KB`（20 次采样 min 842,440 / max 844,204） |
| 传输结束 RSS | `843,228 KB` |
| 增量 | **≈ −5.6 MB（未上升）**，满足 <8 MB |
| 服务端日志 | `PROXY stream done … written=62914560 declared=62914560 violation=none` |
| JVM 侧对照 | 60 MB 用例堆增量 **678 KiB** |

## 7. 资源释放

- `sockets_after_exit.txt`：`established_9978_count=0`。
- `sockets_after_dm84.txt`：`established_9978_after_dm84=0`。
- `threads_after_exit.txt` / `thread_names_after_exit.txt`：`app-proxy-accep=1`、`app-proxy-manif=2`、`app-proxy-media=4`。
- `ports_after_exit.txt`：`[::ffff:127.0.0.1]:9978`（应用）、`*:6678`（guard）、`*:10001`（弹幕）——三者归属未变。
- `resource_release_post_exit.txt` / `..._90s.txt`：分片计数 172→172（30 s 无新增）。
- 观察项：ExoPlayer/MediaCodec 线程在退出播放后仍驻留（播放器页面在导航栈中未析构），属播放器生命周期，本轮未改动播放器代码，不记为代理层残留。

## 8. 回归验证

| 项 | 结果 |
|---|---|
| Dm84 MP4 真实起播 | `PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4` → `PLAYER init ok dur=0:23:49.828 size=1920x1080`，全程无 `PROXY hls`/`PROXY media`（直链未被改写） |
| 8 源聚合搜索 | `AGG summary sid=1 kw=黑色五叶草 第二季 … src=8 hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 ms=2678` |
| 健康度/隔离 | 隔离源仍 2（新6V/AiDj），`unhealthy=0`，无新增降级 |
| 调度 | `SpiderTaskSchedulerSelfTest` 30 全过；真机播放期间清单请求未被媒体池阻塞 |

## 9. APK、安装与提交

| 项 | 值 |
|---|---|
| 构建 | `flutter build apk --release --split-per-abi` |
| arm64 APK | `17,068,899 B` / `BA397143CDA69156AC5304A173F57E31DCE1AF1D9A9234CB0C144FA1E999DEDA` |
| 安装 | `adb install -r` → Success |
| 设备 `lastUpdateTime` | `2026-11-11 10:22:20` |
| 启动 | `PROXY ready label=app port=9978 preferred=9978 fallback=0 bind=127.0.0.1 caps=direct,hls_proxy,segment_proxy` |

提交见 `git log`（代码与文档分开提交），工作区状态在交付时校验为 clean。

## 10. 分区结论

| 分区 | 结论 |
|---|---|
| 代码实现 | **PASS**（A/B/C/D 四项全部落地，未新增第二套网络出口） |
| Socket 测试 | **PASS**（23 已执行全过；16 项部分覆盖、5 项未执行，见 CSV） |
| 原有回归 | **PASS**（498 passed + 2 skipped，skip 为宿主机 DNS 环境所致） |
| APK 构建 | **PASS** |
| 真机安装 | **PASS** |
| HLS 真正起播 | **PASS**（master→variant→TS→`PLAYER init ok`→有画面有字幕） |
| 连续播放与拖动 | **PASS**（≥5 分钟连续、拖动后继续） |
| 内存与资源释放 | **PASS**（60 MB 增量 ≤0；退出后连接归零、线程仅 core） |
| 应用内切集 | **PARTIAL**（以退出→新会话替代，未拿到选集面板证据） |

### 本轮明确未做

fMP4 / `EXT-X-MAP`、AES-128 Key、SAMPLE-AES/DRM、`EXT-X-PART` / `PRELOAD-HINT`、字幕、`RENDITION-REPORT`、缓存、预加载、直连优先、播放器 UI 重设计，以及搜索/健康度/Quark/站源配置改动。

### 保留 UNKNOWN

U1 各站 `identity` 遵守度（仅视界样本）；U2 真实并发收益；U5 200 回退的额外流量代价；U6 上游 `br` 出现率；U7 无 Range 重发是否被限流。

已停止，等待审核；未进入 B2-2b。
