# SOURCE-P2-06-3-4-B2-2a-S1：跨 Host 重定向敏感请求头隔离修复

本轮只修 R1 审计确认的 **F1**：重定向后不再继承上一跳的身份头。未扩大白名单、未改媒体代理能力、未触碰 fMP4/AES/PART/字幕/缓存/直连优先/站源/Quark/播放器 UI。

---

## 1. 基线

| 项 | 实测 |
|---|---|
| 分支 | `main` |
| HEAD | `87466b4f8bf21a18ebb619ae65a94713c03e03e5`（R1 审计） |
| 上一代码提交 | `02a1390`（B2-2a） |
| 上一文档提交 | `d584486`（B2-2a 文档） |
| 工作区 | clean（开工前） |
| APK（开工前） | `17,068,899 B` / `BA397143CDA69156AC5304A173F57E31DCE1AF1D9A9234CB0C144FA1E999DEDA` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 10:22:20` |

祖先链 `02a1390 → d584486 → 87466b4` 全部 `merge-base --is-ancestor` 返回 0。

---

## 2. F1 的原因与修复前后的数据流

### 2.1 修复前（缺陷）

```
站源 h=  →  HlsProxy.parseHeaders  →  sanitizeHeaders(target, …)   ← 只按"首跳目标"裁剪一次
                                        │
                                        └─► UpstreamTransport.open(target, 裁剪后的表, opts)
                                                  │
                                          hop1: resolveFor → openPinned → writeRequest(表)      ✅ 正确
                                                  │  302 → Location: http://B/x
                                          hop2: resolveFor → openPinned → writeRequest(同一张表)  ❌ 原样继承
```

`sanitizeHeaders` 的判定基准是 `target`（首跳 URL）与 `Referer` 的 Host。一旦 302 换了 Host，**表没有重算**，`Cookie`/`Authorization` 就被带到新 Host。R1 审计已用代码定位，本轮用真实 Socket 复现：修复前 27 项用例中 **8 项失败**（T03a/b、T04a/b、T06a/b、T07a/b，见 §4.2）。

### 2.2 修复后

```
站源 h=  →  parseHeaders  →  sanitizeHeaders(target, …)      ← 只去掉 Range/If-Range/Accept-Encoding
                                     │
                                     └─► open(target, 表, opts, HeaderPolicy)
                                              │
                                     ┌────────┴───────────────────────────────┐
                                     │ 每一跳（含第 1 跳）都执行：              │
                                     │   hopHeaders = policy.apply(uri, 表)    │  ← 用【当前跳 URI】重算
                                     │   writeRequest(socket, uri, hopHeaders) │
                                     └─────────────────────────────────────────┘
```

四层各自的职责（本轮明确定义并固化为代码边界）：

| 层 | 位置 | 内容 | 是否受重定向影响 |
|---|---|---|---|
| ① 原始请求头 | 站源 `h=` 参数（base64 或明文 `K: V`） | 站点声明的全部头 | 不随跳转变化 |
| ② 每跳计算后的头 | `MediaStreamProxy.stripCredentialsForHop(hopUrl, referer, in)` | 依据**当前跳** Host 与 Referer Host 决定 `Cookie`/`Authorization` 去留 | **每次重定向都重算** |
| ③ 传输层实际写出的头 | `UpstreamTransport.writeRequest` | `Host` 由 URI 生成、`Connection: close`、`Accept: */*`、UA、白名单复核、CR/LF 清洗 | 每跳重新生成 |
| ④ 下游响应头 | `ProxyServer.writeStream` | 定界与 `Content-Range` 等 | 与本次修复无关 |

---

## 3. 修复内容（最小改动）

### 3.1 `UpstreamTransport.java`（+32/−4）

- 新增 `public interface HeaderPolicy { Map<String,String> apply(URI target, Map<String,String> headers); }`。
- 新增重载 `open(String url, Map extra, Options o, HeaderPolicy policy)`；原 `open(url, extra, o)` 委托新方法并传 `null`（旧行为不变，B0 的 20 余处调用零改动）。
- 重定向循环内，**每次** `writeRequest` 之前：

```java
Map<String, String> hopHeaders = extraHeaders;
if (policy != null) {
    hopHeaders = policy.apply(uri, extraHeaders);   // uri = 当前这一跳
    if (hopHeaders == null) hopHeaders = java.util.Collections.emptyMap();
}
writeRequest(socket, uri, port, hopHeaders, o, tls);
```

关键点：`policy` 的输入始终是**原始表** `extraHeaders`，不是上一跳的输出——因此"首跳已裁剪的表"不会被当作后续跳的输入（任务要求 5）。每跳原有的 `resolveFor`（DNS 钉住 + IP 分类）、`startTls`（证书校验）、`Host` 由 URI 生成（`writeRequest` 内）全部保持（要求 6、7）。

### 3.2 `MediaStreamProxy.java`（+59/−11）

- 新增 `stripCredentialsForHop(String hopUrl, String refererUrl, Map in)`：只处理身份头。

```java
String hopHost = hostOf(hopUrl);
String refererHost = hostOf(refererUrl);
boolean sameHost = hopHost != null && hopHost.equals(refererHost);
if (sameHost) return in;                       // 同 Host：原样保留（兼容）
// 跨 Host：只删 cookie / authorization，其它头（含 Range / Accept-Encoding）不动
```

- `open()` 把该策略传给传输层：

```java
final String referer = headerValue(headers, "Referer");
return UpstreamTransport.open(target, send, options, (hop, in) -> stripCredentialsForHop(hop.toString(), referer, in));
```

- `sanitizeHeaders` 职责收窄：只去 `Range`/`If-Range`/`Accept-Encoding`（站点声明值不得覆盖客户端语义），**不再**在这里判定身份头——身份头判定有且只有一处（逐跳策略），避免两套逻辑分叉。
- `handle()` 保留 `siteHeaders` / `headers` 两个变量，语义分别是"站点原始声明"与"第一层清理后"，供策略使用。

未改：白名单（仍是 `ProxySecurity.ALLOWED_HEADERS` 11 项）、`headerAllowed`、`writeRequest` 的过滤与清洗、`ProxyServer`、`ProxyDispatch`、`HlsProxy`、`ProxyUrls`、URI 契约。

---

## 4. 真实 Socket 回归测试

新增 `android/catvod/src/test/java/com/m3catvod/proxy/RedirectHeaderSelfTest.java`（JDK-only，两个真实 `ServerSocket`）。全部用例走完整链路：

```
HttpURLConnection → ProxyServer(应用侧 9978 同款) → MediaStreamProxy → UpstreamTransport → 上游 Socket
```

断言依据是**上游服务端实际收到的请求头行**（含重复行计数与大小写不敏感取值），不调用 `sanitizeHeaders` 断言其返回值。

### 4.1 上游拓扑

- A = `127.0.0.1:P1`，B = `localhost:P2`（同一回环、不同 Host 字符串，因此仍受 `allowLoopbackForTest` 控制）。
- 路由：`/same`→302 同 Host `/final`；`/cross`→302 到 B `/final`；`/multi`→A `/multi` → B `/chain` → A `/final3`（A→B→A）；`/range`→206。

### 4.2 结果：修复前 19/27，修复后 **27/27**

| 用例 | 断言 | 修复前 | 修复后 |
|---|---|---|---|
| T01 / T01a | 直连 200；同 Host 直连 `Cookie` 保留 | PASS | PASS |
| T02 / T02a / T02b | 同 Host 302：`Cookie`、`Authorization` 均保留 | PASS | PASS |
| T03 / T03a / T03b | 跨 Host 302：B **不得**收到 `Cookie`、`Authorization` | **FAIL ×2** | PASS |
| T04 / T04a / T04b / T04c | A→B→A：B 无身份头；回到 A 后按策略**恢复** | **FAIL ×2** | PASS |
| T05a–T05d | B 收到 UA、`X-Requested-With`、`Referer`；客户端私有头不外泄 | PASS | PASS |
| T06a / T06b | `CoOkIe` / `AUTHORIZATION` 大小写混写不得绕过 | **FAIL ×2** | PASS |
| T07a / T07b | 重复 `Cookie`/`Authorization` 行不得绕过 | **FAIL ×2** | PASS |
| T08a / T08b / T08c | 两跳 `Host` 均由目标 URI 生成；伪造 `Host: evil.example.com` 不生效 | PASS | PASS |
| T09 | `Proxy-Authorization` 永不转发 | PASS | PASS |
| T10a / T10b / T10c | 206 透传；上游看到客户端 `Range`；上游看到 `Accept-Encoding: identity` | PASS | PASS |

修复前的 8 条失败记录在 `docs/evidence/source_p2_06_3_4_b2_2a_s1/b22as1_before_fix_cross_host.txt`（该文件由 `git stash` 暂存两处修复、编译旧代码、跑同一份测试所得，跑完已 `git stash pop` 恢复）。

### 4.3 同 Host 兼容性

T02a/T02b 证明同 Host 302 后 `Cookie` 与 `Authorization` **仍然到达**最终地址——说明修复不是"一律禁用身份头"，而是"按当前跳重新判定"。T04c 进一步证明 A→B→A 的第三跳会**恢复**携带（策略按跳计算，不是一次性永久丢弃）。

### 4.4 跨 Host 隔离

T03a/T03b 证明 B 完全收不到 A 的 `Cookie`/`Authorization`；T04a/T04b 证明中间跳同样收不到；T06/T07 证明大小写变形与重复行都不能绕过。

---

## 5. 回归测试

同一份 JDK classpath、同一批源码编译后逐个运行（输出见 `b22as1_selftest_all.txt`）：

| 套件 | 结果 |
|---|---|
| `RedirectHeaderSelfTest`（新增） | **passed=27 failed=0** |
| `UpstreamTransportSelfTest`（B0） | **passed=103 failed=0 skipped=2** |
| `MediaStreamSelfTest`（B2-2a） | **all 87 assertions passed** |
| `ProxyRuntimeSelfTest` | **all 89 assertions passed** |
| `HlsManifestSelfTest` | **passed=99 failed=0** |
| `SpiderTaskSchedulerSelfTest` | **all 30 assertions passed** |
| `SpiderJarSpecSelfTest` | **passed=21 failed=0** |
| `ProbeAnalysisSelfTest` | **all 69 assertions passed** |
| 合计 | **525 passed + 2 skipped**（修复前基线 498 + 新增 27） |

2 个 skip 与 R1 审计完全同因：宿主机 DNS 把 `example.com` 解析到 `198.18.0.0/15`，被 `ProxySecurity.resolveChecked` 在发包前拦下（`blocked address 198.18.0.0/15`）。这不是新回归，且跳过原因正是被测规则生效。

HLS 清单重写（99 项）、TS Range/206/416、gzip 重发、取消、流式定界（87 项）均未变。

---

## 6. 真机验证

### 6.1 构建与安装

| 项 | 值 |
|---|---|
| 构建命令 | `flutter build apk --release --split-per-abi` |
| APK | `app-arm64-v8a-release.apk` |
| 大小 | **17,069,663 B** |
| SHA-256 | **6CA5FEDFCB4870AEEE5C183DCE4AD3BAFEF79465647E38CEFB6B549BFE844BCB** |
| 安装 | `adb install -r` → Success |
| `lastUpdateTime` | `2026-11-11 11:09:27` |

冷启动（`b22as1_boot.log`）：

```
PROXY ready label=app port=9978 preferred=9978 fallback=0 bind=127.0.0.1 caps=direct,hls_proxy,segment_proxy
AGG config ver=fp2:caa8f739…9032d8ac… sites=48 enabled_sites=47 changed=initial
```

### 6.2 视界 HLS（Master → Variant → TS → 起播）

`b22as1_playback_shijie.log`、`ui_playback_shijie.png`：

```
PROXY hls status=200 in=97  out=408    base=super.ffzy-online6.com manifest=1 segment=0
PROXY hls status=200 in=27002 out=187706 base=super.ffzy-online6.com manifest=0 segment=496
PROXY media status=200 len=851452 framing=length ct=video/mp2t enc_retry=false
PLAYER init ok dur=0:33:05.273000 size=1920x1080 aspect=1.7777
PROXY media status=200 len=647284 … （后续分片持续）
```

截图显示画面与字幕（`00:44 / 33:05`），即真实起播而非仅"返回 200"。

### 6.3 拖动

`ui_after_seek.png`：拖动进度条后位置跳转并继续出分片（`PROXY media status=200` 持续出现，无 `Source error`）。

### 6.4 退出释放

连续两次 BACK 退出播放器后：

```
established_9978 = 0
segments: 26 → 26（间隔 25 s 无新增）
```

`b22as1_sockets_after_exit.txt`、`b22as1_ports_after_exit.txt`；端口归属未变：`[::ffff:127.0.0.1]:9978`（应用）、`*:6678`（guard）、`*:10001`（弹幕）。

### 6.5 Dm84 MP4 直链

从"记录"页恢复上次会话并重播（`b22as1_playback_dm84_mp4.log`、`ui_dm84_playback.png`）：

```
PLAYER save pos=4332 dur=1429828
PLAYER save pos=14330 dur=1429828
PLAYER phase buffering -> playing
```

`dur=1,429,828 ms = 23:49.828`，与 Dm84 的 MP4 时长逐毫秒一致；该段时间内日志**没有任何** `PROXY hls` / `PROXY media` 请求——说明 MP4 仍是直链播放，未被本轮的策略或代理路径改写。

### 6.6 8 源聚合搜索

`b22as1_search_regression.txt`：

```
AGG summary sid=2 kw=黑色五叶草 第二季 … src=8 hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 n=4 ms=2563
```

源数、命中数、隔离数与修复前一致。

### 6.7 真机能否验证 F1 本身

**不能**。设备上没有可控的跨 Host 302 测试环境（视界/光影的分片链不产生跨 Host 重定向）。因此 F1 的**主要验证证据是真实 Socket 测试**（§4），真机只证明"修复后正常链路未回归"。这一边界必须在验收时明确，不得写成"F1 已真机验证"。

---

## 7. Referer / Origin 现状与隐私风险（保留，未扩大）

本轮**没有**改动 `Referer`/`Origin` 策略，现状与 R1 审计一致：

| 头 | 同 Host | 跨 Host | 说明 |
|---|---|---|---|
| `Referer` | 透传 | **仍透传** | 绝大多数 CDN 防盗链依赖它；但等于把来源页 URL 告诉第三方 CDN |
| `Origin` | 透传 | **仍透传** | 同上 |

风险说明（记录，不在本轮处理）：

1. 跨 Host 透传 `Referer` 会向第三方暴露"用户在哪个站点的哪个页面"这一信息（本站为聚合播放器，来源页多为站源自己的详情页，敏感度有限，但仍是信息暴露）。
2. 若后续要收紧，正确做法是"跨 Host 时把 `Referer` 降级为 origin-only（`scheme://host/`）"，而不是直接删除——直接删除会导致大量站点 403。这需要单独评估与真机回归，不属于 F1。
3. 无 `Referer` 时 `Cookie` 一律不带的策略保持不变（安全默认）。

---

## 8. 未修但与 F1 相关的观察（只记录）

| ID | 观察 | 影响 | 处理 |
|---|---|---|---|
| O1 | `writeRequest` 总是先写 `Accept: */*` 与传输层 UA，站点声明的同名头会**再写一行**（重复头） | 部分严格的上游可能取第一行（传输层值），站点自定义 UA 可能不生效 | 本轮不改（非 F1）；若要改需评估对既有站源的影响 |
| O2 | `MediaStreamProxy` 的站点头来自 `h=`，与客户端发往代理的头完全隔离（T05d 已断言） | 无 | 保持 |
| O3 | 416 无 `Content-Range` 时按 `Content-Length` 流式回，行为未变 | 无 | 保持 |

---

## 9. 变更清单

| 文件 | 变更 |
|---|---|
| `android/catvod/src/main/java/com/m3catvod/proxy/UpstreamTransport.java` | +32/−4：`HeaderPolicy` 接口、`open(...)` 重载、每跳重算后写出 |
| `android/catvod/src/main/java/com/m3catvod/proxy/MediaStreamProxy.java` | +59/−11：`stripCredentialsForHop`、`headerValue`、`open()` 传策略、`sanitizeHeaders` 职责收窄 |
| `android/catvod/src/test/java/com/m3catvod/proxy/RedirectHeaderSelfTest.java` | 新增（真实 Socket，27 断言） |
| `docs/SOURCE_P2_06_3_4_B2_2a_S1_REDIRECT_HEADER_FIX.md` | 本文件 |
| `docs/evidence/source_p2_06_3_4_b2_2a_s1/` | 11 项证据 |

保护范围（本轮零改动，已核）：`lib/**`、`android/app/**`、`android/kernel/**`、`pubspec.yaml`、站源配置与白名单、Quark、搜索/健康度/调度器、播放器 UI。

---

## 10. 结论

| 检查项 | 结论 |
|---|---|
| F1 修复（逐跳重算身份头） | **PASS**（修复前 8 条失败 → 修复后 27/27） |
| 同 Host 兼容性 | **PASS**（T02a/T02b 保留；T04c 证明可恢复） |
| 跨 Host 隔离 | **PASS**（T03/T04/T06/T07 共 8 条断言） |
| `Host` 由 URI 生成 | **PASS**（T08a/b/c） |
| 白名单未放宽 | **PASS**（`ProxySecurity.ALLOWED_HEADERS` 未改，`writeRequest` 复核未改） |
| B0 / B2-2a 回归 | **PASS**（525 passed + 2 skipped，skip 同因可解释） |
| 真机 HLS / 拖动 / 释放 / MP4 / 搜索 | **PASS** |
| F1 真机验证 | **NOT_APPLICABLE**（设备无跨 Host 重定向环境，以 Socket 测试为准） |
| Referer/Origin 隐私风险 | **RISK RECORDED**（保留现状，未收紧） |

已停止，未进入 B2-2b。
