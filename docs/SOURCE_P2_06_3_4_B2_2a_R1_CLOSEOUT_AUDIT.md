# SOURCE-P2-06-3-4-B2-2a-R1：流式代理交付收尾审计

只读审计。未修改生产代码、未改测试代码、未重建或安装 APK、未清理证据。

---

## 1. 基线核验

| 项 | 实测 | 结论 |
|---|---|---|
| 分支 | `main` | 与任务书一致 |
| HEAD | `d584486acfba59dd56a4c946cb504abac73448d7` | 与预期 `d584486` 一致 |
| 工作区 | `git status --porcelain` 空 | clean |
| 祖先链 | `02a1390` / `d584486` / `15dff76` / `4150710` / `2782f26` / `572c9a3` / `7dfef45` 均 `merge-base --is-ancestor` 返回 0 | 完整 |
| APK | `17,068,899 B` / `BA397143CDA69156AC5304A173F57E31DCE1AF1D9A9234CB0C144FA1E999DEDA` | 与任务书一致 |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 10:22:20` | 与安装记录一致 |

证据：`docs/evidence/source_p2_06_3_4_b2_2a/b22a_boot.log`（`PROXY ready label=app port=9978 … caps=direct,hls_proxy,segment_proxy`）。

---

## 2. 审计 A：B0 108 项测试的完整性

### 2.1 方法

不以断言总数下结论。做法是：

1. 取 B0 基线文件 blob：`git rev-parse 572c9a3:android/catvod/src/test/java/com/m3catvod/proxy/UpstreamTransportSelfTest.java`。
2. 取当前文件 blob：`git rev-parse HEAD:…`。
3. 比对两者；再按 `##` 分节统计 B0 证据与当前运行的 PASS/FAIL/SKIP 数。

### 2.2 关键事实

```
blob_B0  = 99b5578569a77169b3b5472e0a68dde6e57c2eb9
blob_HEAD= 99b5578569a77169b3b5472e0a68dde6e57c2eb9
git log 572c9a3..HEAD -- <该文件>   → 空
git diff 572c9a3..HEAD -- <该文件>  → 0 字节
```

**测试源码逐字节未变**。因此不存在"删除 / 合并 / 替代"任何用例的可能——差异只能来自运行期分支。

### 2.3 分节对照（B0 证据 vs 本轮）

| 分节 | B0（`source_p2_06_3_4_b0/selftest_upstream.txt`） | 本轮（`b22a_selftest_jvm.txt`） | 标记 |
|---|---|---|---|
| IPv4 literals | 30 | 30 | 保留且通过 |
| IPv6 literals | 19 | 19 | 保留且通过 |
| URLs | 14 | 14 | 保留且通过 |
| DNS | 4 | 4 | 保留且通过 |
| HTTP basics（含 chunked body） | 14 | 14 | 保留且通过 |
| redirects | 8 | 8 | 保留且通过 |
| timeouts | 5 | 5 | 保留且通过 |
| cancel | 3 | 3 | 保留且通过 |
| TLS | 6 | 6 | 保留且通过 |
| public network（真实 DNS/TCP/TLS） | 5 | **2 SKIP** | **跳过（环境）** |
| 合计 | **108** | **103 + 2 skip** | — |

### 2.4 差异定位

`UpstreamTransportSelfTest.java:494-520` 的 `publicNetworkRules()`：

- https 块 4 条断言：`https example.com reachable`、`https used TLS`、`peer is public`、`body non-empty`；
- http 块 1 条断言：`http example.com reachable`。

两个 try 块各自 `catch (Exception e) → skip(...)`（`:510-512`、`:517-519`）。本轮宿主机 DNS 把 `example.com` 解析到 `198.18.0.0/15`，被 `ProxySecurity.resolveChecked` 判定为保留网段并抛 `UpstreamBlockedException`，于是两块都在**发出请求之前**短路：

```
SKIP  public https skipped (offline?): UpstreamBlockedException: blocked address 198.18.0.0/15 (example.com)
SKIP  public http  skipped (offline?): UpstreamBlockedException: blocked address 198.18.0.0/15 (example.com)
```

即：**108 − 5 = 103**；`skipped=2` 统计的是两个 try 块（用例），未执行的断言是 **5** 条。此前的报告写作"103 passed / 2 skipped"而未解释差额来源，属表述不完整（见 §6 遗留项 A1）。

### 2.5 安全与传输场景覆盖确认

| 场景 | 覆盖位置 | 结论 |
|---|---|---|
| SSRF / 私网拦截 | `addressRules`（IPv4 30 + IPv6 19 + URLs 14）、`dnsRules` | 覆盖未变，全部通过；`127.1`/`2130706433`/`0x7f000001`/`0177.0.0.1`/`100.64.0.0/10`/`198.18.0.0/15`/`169.254.169.254`/`::1`/`fe80::`/`fc00::/7`/`64:ff9b::` 等均在断言内 |
| DNS 钉住 | `dnsRules`（4） | 覆盖未变 |
| TLS / 证书 | `tlsRules`（6） | 覆盖未变（自签拒绝、主机名不匹配拒绝、正常链通过） |
| 重定向 | `redirectRules`（8） | 覆盖未变（逐跳校验、防环、跳数上限） |
| 取消 | `cancelRules`（3） | 覆盖未变 |
| 分块传输 | `transportBasics`（`chunked body` 断言，`:184-193`） | 覆盖未变 |
| 超时 | `timeoutRules`（5） | 覆盖未变（连接/头部/空闲） |
| 公网真实链路 | `publicNetworkRules`（5） | **本轮未执行**（环境 DNS），非删除；换到可解析公网的网络即可复跑 |

**审计 A 结论：PASS（覆盖零损失）**，唯一例外是 5 条公网断言因运行环境 DNS 劫持而跳过，且跳过原因正是被测的安全规则在生效。

---

## 3. 审计 B：跨 Host 请求头安全策略

### 3.1 三道关卡（按执行顺序）

| 关卡 | 代码位置 | 行为 |
|---|---|---|
| ① 解码时白名单 | `ProxyUrls.decodeHeaders` `ProxyUrls.java:153-168` → `ProxySecurity.headerAllowed` `ProxySecurity.java:30-38` | 只保留 11 个键：`user-agent, referer, origin, accept, accept-language, accept-encoding, cookie, authorization, range, if-range, x-requested-with`；其余（含 `Host`、`Proxy-Authorization`、`Connection`、`Transfer-Encoding`、`Content-Length`）**直接丢弃** |
| ② 媒体层裁剪 | `MediaStreamProxy.sanitizeHeaders` `MediaStreamProxy.java:323-340`，调用点 `:112` | 恒定丢弃 `range`/`if-range`/`accept-encoding`；`cookie`/`authorization` 仅在"目标 Host == `Referer` 的 Host"时保留 |
| ③ 写出时复核 | `UpstreamTransport.writeRequest` `UpstreamTransport.java:295-322` | 再次 `headerAllowed` 过滤；显式跳过 `host`/`connection`/`content-length`；`Host` 由 URI 生成（`:303`）；`Connection: close`（`:304`）；值经 `sanitizeHeader` 去 CR/LF（`:323-331`） |

### 3.2 策略矩阵

| 头 | 同 Host（目标 Host == Referer Host） | 跨 Host | 重定向后（3xx 跳转） |
|---|---|---|---|
| `User-Agent` | 透传（另有 `Options.userAgent` 默认值） | 透传 | 透传（同一 `extra` 表复用） |
| `Referer` | 透传 | **透传**（CDN 防盗链需要；等于向第三方暴露来源页） | 透传 |
| `Origin` | 透传 | **透传** | 透传 |
| `Accept` / `Accept-Language` | 透传 | 透传 | 透传 |
| `Accept-Encoding` | **强制丢弃**（改由 transport 统一 `identity`） | 丢弃 | 丢弃 |
| `Range` / `If-Range` | **丢弃站点值**（只认客户端请求的 Range） | 丢弃 | 丢弃 |
| `Cookie` | **保留** | **剥离** | **可能被继承（缺陷 F1）** |
| `Authorization` | **保留** | **剥离** | **可能被继承（缺陷 F1）** |
| `X-Requested-With` | 透传 | 透传 | 透传 |
| `Host` | 不可传入（白名单外），由 URI 生成 | 同左 | 每跳按新 URI 重新生成 ✔ |
| `Proxy-Authorization` | 不可传入 | 同左 | 同左 |
| `Connection` / `Transfer-Encoding` / `Content-Length` | 不可传入 | 同左 | 同左 |

### 3.3 边界情形

- **大小写**：`headerAllowed` 与 `sanitizeHeaders` 均 `toLowerCase(Locale.ROOT)` 后比较（`ProxySecurity.java:36`、`MediaStreamProxy.java:332`），`Cookie`/`cookie`/`COOKIE` 一视同仁，无大小写绕过。
- **重复头**：`decodeHeaders` 用 `out.put(name, value)`（`ProxyUrls.java:166`），同名（含仅大小写不同）后值覆盖前值，不拼接、不产生多份；不会出现"一份被裁剪、另一份漏过"。
- **无 `Referer` 时**：`refererHost == null → sameHost == false`（`MediaStreamProxy.java:327-328`），`Cookie`/`Authorization` 一律丢弃——安全默认，但可能导致某些依赖 Cookie 的站源分片 401/403（行为影响，非安全缺陷）。
- **`Referer` 由站点自填**：`h=` 完全来自站源配置，站点可以把 `Referer` 写成目标 Host 从而让自身 `Cookie` 通过。此处流通的凭据来自站源自身配置，不含 App 持有的用户身份（Quark/网盘 Token 不进入该参数），因此不构成用户凭据外泄。

### 3.4 真实缺陷 F1：重定向不重新执行头部裁剪

`UpstreamTransport.open` 的重定向循环（`UpstreamTransport.java:183-213`）在每一跳都重新 `resolveFor`（DNS + IP 分类，`:188`）、重新 TLS 校验（`:193`）、重置 `Host`（`:303`），**但 `writeRequest` 始终使用同一个 `extra` 映射**（`:194`）。`sanitizeHeaders` 的跨 Host 判定只在 `MediaStreamProxy` 首跳之前执行一次（`MediaStreamProxy.java:112`）。

后果：若首跳目标与 `Referer` 同 Host（Cookie 被判定可带），而该 URL 返回 `302` 指向**另一 Host**，第二跳仍会带上同一个 `Cookie`/`Authorization`。

- 触发条件：站源提供的分片 URL 与 `Referer` 同 Host，且该 Host 返回跨域重定向。
- 影响面：泄漏的是站源自己在 `h=` 中声明的 Cookie，不是 App 用户凭据；但违反了"跨 Host 不携带身份"的设计承诺。
- 定性：**真实安全缺口，需修但本轮不修**（只读任务）。建议修法：把 `sanitizeHeaders` 下沉到 `open()` 每跳执行（按 `current` 的 Host 与 `Referer` 重新判定），或在 `writeRequest` 前按 `uri.getHost()` 过滤 `cookie`/`authorization`。

### 3.5 其它观察（非缺陷，需记录）

- `Referer`/`Origin` 在**跨 Host 时也会透传**（未列入裁剪范围）。这是 HLS 防盗链的常见需求，但确实把来源页 URL 暴露给第三方 CDN。
- `Accept-Encoding` 被无条件丢弃，由 transport 统一 `identity`（与 B2-2 R2 的 R5 设计一致），因此"站点声明 gzip 导致 Range 冲突"在媒体路径上不会出现。

**审计 B 结论：PARTIAL** —— 同 Host/跨 Host 的首跳策略与白名单机制正确、无大小写或重复头绕过；但**重定向跳转后不重新裁剪**（F1），不能整体记为 PASS。

---

## 4. 审计 C：60 MB 内存测试证据质量

### 4.1 原始数据与采样事实

`b22a_rss_samples.txt`：20 行，每行 `TOTAL PSS … TOTAL RSS …`（源自 `adb shell dumpsys meminfo <pid>`，pid 与当次会话的 `com.m3catvod` 一致）；采样循环 `~0.9 s` 一次，20 次 ≈ 18 s，覆盖 20.52 s 传输的大部分窗口。

| 指标 | 值 | 来源 |
|---|---|---|
| 进程 RSS 基线 | 849,912 KB（PSS 690,119） | 传输前一次 `dumpsys meminfo` |
| 采样最小值 | 842,440 KB | 20 次采样 |
| 采样最大值 | 844,204 KB | 20 次采样 |
| 传输后 RSS | 843,228 KB | 传输后一次 |
| 代理写出字节 | 62,914,560 | 日志 `PROXY stream done … written=62914560 declared=62914560 violation=none` |
| 上游读取字节 | = 写出字节（同一函数内边读边写，无中间缓冲落盘） | `ProxyServer.writeStream` |
| 同时存在的媒体流 | 1（该请求）+ 播放器仍在播的 HLS 会话 | 同一时段日志 |

### 4.2 五项区分

1. **Android 进程 RSS**：本次采样值，口径为整进程常驻集，含播放器解码器、Flutter 引擎、spider dex 等。
2. **JVM Heap**：仅 `MediaStreamSelfTest` 内部 `Runtime.totalMemory-freeMemory` 的增量（60 MB 用例 **678 KiB**），与设备 RSS 无关。
3. **代理服务端写出字节**：62,914,560，来自 `writeStream` 完成日志。
4. **上游读取字节**：与写出字节相同（`open()` → `body` → 32 KiB 缓冲直接写下游，无二级缓存）。
5. **同时存在的媒体流**：该 60 MB 请求与播放器 HLS 会话并行，因此 RSS 里混有播放器缓冲。

### 4.3 为什么最大值低于基线，能否支撑"增量 ≤8 MB"

原因（按可信度排序）：

1. 基线是在**播放器刚经历 seek、解码器与缓冲仍高位**时取的；随后播放器缓冲回落，其下降幅度（数 MB）盖过了本次传输的增量。
2. 传输由 `curl` 全速拉取（约 3 MB/s），下游几乎不背压，缓冲窗口一直很小。
3. RSS 本身是页粒度统计，包含共享页与回收波动，±数 MB 属噪声。

因此：

- **可以**支撑"本次 60 MB 传输期间，进程 RSS 未出现可观测增长（最大采样低于基线 5.5 MB）"。
- **不能**单独支撑"额外内存增量严格 ≤8 MB"这一强命题——缺少隔离变量（播放器）、缺少慢客户端背压场景、且载荷不是 TS。

### 4.4 另外两点必须记录

- 本轮 60 MB 载荷是 `https://speed.cloudflare.com/__down?bytes=62914560`（`application/octet-stream`），**不是 TS 分片**；代理路径（`do=segment` → `MediaStreamProxy` → `writeStream`）相同，但严格意义上不是"60 MB TS 分片"。
- 未做慢客户端（限速读取）测试，因此"背压下缓冲不膨胀"在本轮**无设备证据**（仅 JVM 侧 T02 有 60 MB 全量 + 堆增量断言）。

**审计 C 结论：PARTIAL** —— 有真实采样、有字节数闭合、有 JVM 旁证；但证明对象（TS、慢客户端、隔离播放器）不完全匹配阈值命题，负增量不得解释为"内存节省"。

---

## 5. 审计 D：T01–T44 与总测试统计复核

### 5.1 统计复算

| 套件 | 记录值 | 复算 | 一致 |
|---|---|---|---|
| `MediaStreamSelfTest` | 87 | `all 87 assertions passed` | ✔ |
| `ProxyRuntimeSelfTest` | 89 | `all 89 assertions passed` | ✔ |
| `HlsManifestSelfTest` | 99 | `assertions: passed=99 failed=0` | ✔ |
| `UpstreamTransportSelfTest` | 103 + 2 skip | `passed=103 failed=0 skipped=2` | ✔ |
| `SpiderTaskSchedulerSelfTest` | 30 | `all 30 assertions passed` | ✔ |
| `SpiderJarSpecSelfTest` | 21 | `TOTAL passed=21 failed=0` | ✔ |
| `ProbeAnalysisSelfTest` | 69 | `all 69 assertions passed` | ✔ |
| 合计 | 498 + 2 skip | 87+89+99+103+30+21+69 = **498** | ✔ |

（`b22a_selftest_jvm.txt` 为七套件原始输出合并文件，可逐条复算。）

### 5.2 T01–T44 分类复核

`b22a_test_matrix_execution.csv` 重新解析：**44 行；已执行 23 / 部分 16 / 未执行 5**，与报告一致。

- 未执行 5 项：`T03`/`T04`（fMP4）、`T08`（AES-128）、`T37`（overflow）、`T41`（重发失败）——均为本轮明确不做或未构造，未冒充通过。
- "部分"16 项多为：仅 JVM 覆盖而缺真机、或只覆盖分支之一（如 416 带/不带 `Content-Range`、identity 不被遵守、六终态逐类）。

### 5.3 证据与 APK / 设备的一致性

| 证据 | 时间 | pid | 与 APK 关系 |
|---|---|---|---|
| `b22a_boot.log` | 10:22:30 | 28932 | 安装（10:22:20）后首次冷启动 ✔ |
| `b22a_playback_shijie_start.log` | 10:24:35 起 | 29698 | 同一 APK 的另一次进程会话 ✔ |
| `b22a_rss_samples.txt` / 采样基线 | 约 10:26 | 29698 | 同上 |
| `resource_release_post_exit.txt` | 10:35:18 | 29698 | 同上 |
| `b22a_playback_dm84_mp4.log` | 10:46:08 起 | **14289** | **另一次进程会话**（未重装 APK） |
| `b22a_search_regression.txt` | 文件内无时间戳 | — | 同一次 14289 会话（按采集顺序） |

结论：设备证据确实来自同一 APK（SHA 未变、安装时间未变），但分布在**两个不同的进程会话**中；HLS 播放与 Dm84/搜索回归不是同一次运行。

### 5.4 不能写成"真实播放通过"的部分

- HTTP 200、分片请求成功、variant 返回——这些只证明代理链路，不证明播放。本轮"真实播放"的判据是 `PLAYER init ok dur=0:33:05.273 size=1920x1080` + 截图画面/字幕 + 时间轴推进，**这一条成立**。
- 但时间轴推进**落后墙钟**：起播 10:24:39，约 5.5 分钟后截图显示 `01:48`，约 9.5 分钟后显示 `05:04`。期间包含 60 MB 传输占用带宽，因此应表述为"**连续 9 分钟无错误、分片持续请求（180 s 内 +46 段）**"，不能表述为"流畅无卡顿"。
- 拖动：`05:44 → 14:09`，新增 3 个分片请求，无 `Source error` ✔。
- 退出释放：`established_9978=0`、分片计数 172→172（30 s）✔；但 ExoPlayer/MediaCodec 线程仍驻留（播放器页面未析构），不计为代理层残留。

### 5.5 文档缺陷（不影响结论，但影响可复核性）

- **D1 编号同形不同义**：`MediaStreamSelfTest.java` 内部用例标签是 `T01…T20`，含义与 `b22_test_matrix.csv` 的 `T01…T44` **不同**（例如 JVM 的 `T03` 是 Range 206，矩阵的 `T03` 是 fMP4）。CSV 的 `note` 列直接引用了 JVM 标签，读者极易误读为矩阵编号。
- **D2 `evidence` 列填 `PASS`**：应为文件/用例指针，现在无法从 CSV 直接跳到证据。
- **D3 60 MB 载荷非 TS**（见 §4.4）。
- **D4 进程会话混用**（见 §5.3）。
- **D5 回归文件缺时间戳**（`b22a_search_regression.txt` 只有一行 summary）。

---

## 6. 遗留问题清单

| ID | 项 | 级别 | 状态 | 归属 |
|---|---|---|---|---|
| F1 | 重定向跳转后未按新 Host 重新裁剪 `Cookie`/`Authorization` | 安全（中） | 已定位，未修 | 建议 B2-2b 前置修复 |
| C1 | 60 MB 证据为 `octet-stream`、无慢客户端、未隔离播放器 | 证据（中） | PARTIAL | 后续补测 |
| A1 | "103 passed / 2 skipped" 未解释 5 条断言差额 | 表述（低） | 已在本文档澄清 | 文档 |
| D1 | JVM 用例标签与矩阵 ID 同形不同义 | 文档（中） | 未修 | 后续统一编号 |
| D2 | CSV `evidence` 列填 `PASS` 而非证据指针 | 文档（低） | 未修 | 后续 |
| D5 | 搜索回归证据缺时间戳 | 文档（低） | 未修 | 后续 |
| P1 | 应用内"选集"切集未取证（用退出→新会话替代） | 功能验证（中） | PARTIAL | 后续 UI 取证 |
| P2 | 退出播放后 ExoPlayer 线程驻留 | 观察（低） | 未定性 | 播放器生命周期，非本批引入 |

---

## 7. B2-2a 关闭建议

**可以正式关闭 B2-2a 的"功能交付"**，依据：

- 代码实现 A/B/C/D 四项全部落地，未引入第二套网络出口（`open()` 复用 `openConn()`）。
- 原有回归 498 passed + 2 skipped，**B0 108 项断言零删除、零替代**（源码 blob 相同，分节计数一致）。
- 真机 HLS 真实起播成立（`PLAYER init ok` + 画面/字幕 + 时间轴推进 + 拖动后继续 + 退出连接归零）。
- Dm84 MP4 与 8 源搜索回归均有证据。

但**不能以"全部 PASS"关闭**，以下三项按审计口径保持 PARTIAL：内存阈值证据（C1）、应用内切集（P1）、证据可追溯性（D1/D2/D5）；同时挂账 **F1 安全缺口**——它不影响本轮"能否播放"的结论，但在修复前不应把"跨 Host 不携带身份"写成已完全满足。

建议的关闭姿态：B2-2a 功能关闭；F1 作为 B2-2b 的前置修复项；C1/P1 作为证据补强项，不阻塞功能关闭。
