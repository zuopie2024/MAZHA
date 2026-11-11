# source_p2_06_3_4_b2_2 证据清单

B2-2-PLAN 是**只读设计审计**：没有改生产代码、没有重建/安装 APK。本目录只包含"支持结论的只读证据"。

| 文件 | 内容 | 生成方式 |
|---|---|---|
| `b22_baseline.txt` | HEAD/分支/clean/祖先链/APK SHA/设备版本 | `git log`、`git merge-base --is-ancestor`、`Get-FileHash`、`adb shell getprop|dumpsys` |
| `b22_b0_capability.txt` | B0 六件套的 18 段带行号摘录（Options/Response/get/bodyStream/IdleInputStream/BoundedInputStream/ChunkedInputStream/线程池/handle/watcher/write/Result/handle 分发/HlsProxy 超时与 readCapped）+ `totalBudgetMs`、`cancelled` 全仓 grep | 按行号从源码逐字抽取（UTF-8），非手抄 |
| `b22_b1_uri_contract.txt` | B1 URI 契约：`isLocalProxy`、`build()`、`encodeHeaders/decodeHeaders`、`parseQuery`、清单入口校验、`rewriteUri` 带 headers | 同上 |
| `b22_media3_defaulthttpdatasource.txt` | Media3 1.9.2 `DefaultHttpDataSource` 完整字节码（`javap -p -c -constants`，1095 行） | 本机 Gradle 缓存 `media3-datasource-1.9.2.aar` → `classes.jar` → javap |
| `b22_media3_notes.txt` | 从上述字节码提炼的 6 条事实（重定向 20 跳、Range 构建、416 Content-Range、Accept-Encoding identity/gzip、GZIPInputStream、InvalidResponseCodeException 携带状态码/头/1KB 体） | 人读字节码 + 行定位 |
| `b22_gap_matrix.csv` | B0 十问的判定矩阵（PASS/PARTIAL/FAIL + 行号 + 备注） | 审计结论 |
| `b22_resource_matrix.csv` | HLS 资源类型 × 当前状态 × 设计决策 × 批次 × 证据 | 审计结论 |
| `b22_http_contract.csv` | 34 条下游/上游 HTTP 语义规则（R1 改写 2 + 新增 5；R2 改写 1 + 新增 5） | 审计结论 |
| `b22_test_matrix.csv` | 44 例可执行测试（T01–T22 原设计 + T23–T34 R1 + T35–T44 R2），含 `evidence_status` 分级列 | 审计结论 |

关键证据的三条硬事实：

1. `UpstreamTransport.get()` 返回的 `Response.body` 是 `InputStream`（`UpstreamTransport.java:81-119`、`:362-380`）——传输层**是**流式的；
2. `ProxyDispatch.Result.body` 是 `byte[]`，`ProxyServer.write()` 用 `result.body.length` 生成固定 `Content-Length`（`ProxyDispatch.java:99-113`、`ProxyServer.java:270-285`）——响应层**不是**流式的；
3. `ProxyServer` 固定 4 worker（`:41-43`、`:75-83`），watcher 用 5 秒 `SO_TIMEOUT` 判定客户端断开（`:41`、`:193-206`）——并发与取消**都不适合**长时间媒体流。

复现命令：

```powershell
# 1) 基线
git -C M3CatVod log --oneline -1
git -C M3CatVod status --porcelain

# 2) 源码摘录（等价于 b22_b0_capability.txt）
Get-Content M3CatVod/android/catvod/src/main/java/com/m3catvod/proxy/UpstreamTransport.java |
  Select-Object -Skip 361 -First 19

# 3) Media3 字节码（等价于 b22_media3_defaulthttpdatasource.txt）
#    AAR 路径随 Gradle 缓存哈希变化，先定位再解包
$aar = (Get-ChildItem "$env:USERPROFILE\.gradle\caches\modules-2\files-2.1\androidx.media3\media3-datasource\1.9.2" -Recurse -Filter *.aar)[0].FullName
Copy-Item $aar ds.zip; Expand-Archive ds.zip ds -Force
javap -p -c -constants -classpath ds/classes.jar androidx.media3.datasource.DefaultHttpDataSource
```

## R1 追加证据（2026-11-11，`SOURCE-P2-06-3-4-B2-2-PLAN-R1`）

| 文件 | 内容 | 生成方式 |
|---|---|---|
| `TransportSemanticsProbe.java` | 语义实验源码：E1 写阻塞与 close 解除、E2 慢读不误杀、E3 Range 三态、E4 chunked 解块后重定界 | 纯 JDK 17 + `ServerSocket`，无第三方依赖 |
| `b22r1_socket_probe.txt` | 上述实验的完整输出（21/21 断言） | `javac -d out TransportSemanticsProbe.java` + `java -cp out TransportSemanticsProbe` |
| `b22r1_chunked_source.txt` | `UpstreamTransport.ChunkedInputStream` 源码摘录（`:503-566`）与判定 | 按行号逐字抽取 |
| `b22r1_media3_range_skip.txt` | Media3 `DefaultHttpDataSource.open()` 六段字节码摘录（状态门槛 / 200+position→skip / skipFully / bytesToRead / 压缩 / 416） | `javap -p -c -constants` |
| `b22r1_thread_budget.md` | 池容量推导与内存核算（manifest 2 + media core4·max8 = 10） | 审计结论 + 算术推导 |
| `b22r1_upstream_headers.txt` | 视界 master/variant 真机响应头（默认 vs `Accept-Encoding: gzip`） | `adb shell curl -s -D -` |
| `b22r1_segment_headers.txt` | 视界分片三态：无 Range / Range 0-1023 / 越界 Range | 同上 |

R1 新增的三条硬事实：

1. `ChunkedInputStream` 返回**解块后的媒体字节**，并且会把 trailer 读到空行后丢弃（`UpstreamTransport.java:549-554`）——因此下游**绝不能透传 `Transfer-Encoding: chunked`**；
2. Java `Socket.setSoTimeout()` **不作用于 write**（E1：1000 ms 设置下仍阻塞 3 s+），但另一线程 `close()` 能在 **1 ms** 内解除（`SocketException: Socket closed`）——写看门狗只能靠 `close()`；
3. Media3 在 `响应 200 且 position != 0` 时自行 `skipFully(position)`（`b22r1_media3_range_skip.txt`）——代理的"200 回退"是安全且必要的，不应伪造 206。

## R2 追加证据（2026-11-11，`SOURCE-P2-06-3-4-B2-2-PLAN-R2`）

| 文件 | 内容 | 生成方式 |
|---|---|---|
| `PoolSaturationProbe.java` | 真实 `ThreadPoolExecutor` 饱和实验：media core4/max8/queue24 与 manifest core2/max2/queue8 的首次拒绝阈值、`pool`/`queue` 快照、释放后清空、`shutdownNow` 终止、`close()` 幂等 | 纯 JDK 17，无第三方依赖 |
| `b22r2_pool_probe.txt` | 上述实验完整输出（**18/18 断言**） | `javac -encoding UTF-8` + `java -cp out` |

R2 新增的两条硬事实：

1. **拒绝阈值由 `ThreadPoolExecutor.execute()` 的真实顺序决定**：`workerCount < core` 建线程 → `queue.offer` → `workerCount < max` 再建线程 → 拒绝。因此**在制容量 = max + queue**（media 32 / manifest 10），实测首次拒绝发生在其后的第 1 个（media 第 33、manifest 第 11）；区间上界 37 只在线程启动慢到"每次提交都要补线程"时出现（实测本机 33）。
2. **`close()` 幂等可测**：CAS 成功后第二次调用返回 `false` 且副作用只执行一次——这是 §9.4 双释放防护的可执行依据。

原 T33 的"第 11 个 503"是把 manifest 阈值套到 media 上的错误，R2 已作废并改写为"第 33 个"，同时补 T44 覆盖 manifest 侧（第 11 个）。