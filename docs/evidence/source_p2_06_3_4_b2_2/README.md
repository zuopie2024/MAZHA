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
| `b22_http_contract.csv` | 25 条下游/上游 HTTP 语义规则 | 审计结论 |
| `b22_test_matrix.csv` | 22 例可执行测试（输入/上游行为/状态码/头/体/释放判据） | 审计结论 |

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
