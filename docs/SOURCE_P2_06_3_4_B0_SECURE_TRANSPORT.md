# SOURCE-P2-06-3-4-B0 · Secure Upstream Transport

> 阶段性质：生产代码实施（代理安全基础补强）。本阶段只建立**上游请求安全路径**，不实现 HLS 清单重写、不做分片代理、不碰站源与播放器。

## 1. 基线

| 项 | 值 |
| --- | --- |
| HEAD（开工） | `f7c7d8a`（`docs(source): SOURCE-P2-06-3-4-A-R1 Batch A 收尾核查与 Batch B 准入审计`） |
| 分支 / 工作区 | `main` / `git status --porcelain` 为空 |
| APK（开工） | `17,047,719 B` / `5CF88E1FFD03B4605D5FC0E5C8474B1A30448459556E9C3A045CC8BE62180FA9` |
| 设备安装时间 | `2026-11-10 18:02:31`（Batch A 包，未替换） |
| 配置指纹 | `fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0`（48 站 / 有效 47） |
| 宿主 JDK | `openjdk 17.0.20.1` |
| 宿主网络 | 可访问 `https://example.com`（200） |

开工前 A-R1 的结论已把缺口写清：`ProxySecurity` 的规则**在 `src/main` 内零调用方**，且只做字符串前缀判断；`UpstreamTransport` 这一层此前不存在。B0 补的就是这两件事。

## 2. 变更清单

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxySecurity.java` | 重写（+404 / −126） | IP 规范化分类、URL 校验、DNS 一次性解析校验 |
| `android/catvod/src/main/java/com/m3catvod/proxy/UpstreamTransport.java` | 新增（约 570 行） | 钉住 IP 的连接、逐跳重定向、三类超时、取消、TLS 主机名校验 |
| `android/catvod/src/test/java/com/m3catvod/proxy/UpstreamTransportSelfTest.java` | 新增（约 880 行） | 真实 socket 自检，108 条断言 |

**未改动**：`ProxyRuntime`、`ProxyServer`、`ProxyDispatch`、`CatVodEngine`、`spider/Proxy.java`、`android/kernel*`、Flutter 侧任何文件、`pubspec.yaml`、站源配置、白名单/隔离、调度器、健康度、播放器、导航、TMDB。

`git diff --stat` 只有 `ProxySecurity.java` 一个已跟踪文件（404+/126−），另两个是新文件——变更面就是这个范围。

## 3. URL 与 IP 校验

### 3.1 为什么不能只看前缀

`127.0.0.1`、`2130706433`、`0x7f000001`、`0177.0.0.1`、`127.1`、`::ffff:127.0.0.1` 在 socket 层是**同一个目标**；用 `startsWith("127.")` 判，后四种全部漏过。B0 统一走「先解析成字节，再按网段判」。

### 3.2 解析入口

| 方法 | 作用 |
| --- | --- |
| `literalBytes(String host)` | 把主机名按 IP 字面量解析成 4/16 字节；不是字面量返回 `null` |
| `parseIpv4(String)` | inet_aton 语义：1–4 段、十进制/八进制（`0` 前缀）/十六进制（`0x`）、末段可占剩余字节 |
| `parseIpv6(String)` | `::` 压缩、尾部内嵌 IPv4 |
| `classify(byte[])` / `classify(InetAddress)` | 规范化分类，返回拒绝原因或 `null` |
| `validateUpstream(String url)` | scheme 仅 http/https；拒 userinfo、空 host、单标签名、`.local`/`.localhost` |
| `resolveChecked(String url)` | DNS 解析 A/AAAA **一次**，逐个分类，任一禁止即整名拒绝 |

### 3.3 拒绝网段（全部实测）

**IPv4**：`0.0.0.0/8`、`10/8`、`100.64/10`（共享地址，运营商 NAT）、`127/8`、`169.254/16`（含云元数据 `169.254.169.254`）、`172.16/12`、`192.0.0/24`、`192.0.2/24`、`192.88.99/24`、`192.168/16`、`198.18/15`、`198.51.100/24`、`203.0.113/24`、`224/4`（组播）、`240/4`（保留，含 `255.255.255.255`）。

**IPv6**：`::`、`::1`、`::ffff:0:0/96`（IPv4-mapped，内嵌地址再判一次）、`64:ff9b::/96` 与 `64:ff9b:1::/48`（NAT64，内嵌地址再判一次）、`2002::/16`（6to4，内嵌地址再判一次）、`fc00::/7`（ULA）、`fe80::/10`（链路本地）、`ff00::/8`（组播）、`2001:db8::/32`（文档）。

放行示例：`1.1.1.1`、`8.8.8.8`、`93.184.216.34`、`172.15.0.1`、`172.32.0.1`、`100.63.255.255`、`100.128.0.1`、`2606:4700:4700::1111`、`2001:4860:4860::8888`、`2002:0808:0808::1`。

## 4. DNS 与真实连接绑定（本阶段核心）

**不安全的做法**（多数 HTTP 客户端默认行为）：解析 → 检查公网 → 交给客户端自己再解析一次 → 中间被换成内网 IP。B0 的做法：

1. `resolveChecked(url)` 产出 `List<InetAddress>`，只此一次解析；
2. `openPinned(targets, port, o)` 拿这份列表逐个 `socket.connect(new InetSocketAddress(ip, port), connectTimeoutMs)`；
3. 连上后核对 `socket.getInetAddress().equals(target)`，不等即抛 `peer mismatch`；
4. 请求行用原始 host 写 `Host` 头（保留域名），TLS 用原始 host 设 SNI；
5. `SSLContext` 默认信任链 + `setEndpointIdentificationAlgorithm("HTTPS")` + `startHandshake()`——**没有任何关闭校验的分支**。

因此「检查的 IP」与「连接的 IP」是同一个对象，不存在第二次解析窗口。

## 5. 重定向

关闭自动跳转，逐跳处理：

- 只认 `301/302/303/307/308` + `Location`；
- 用 `URI.resolve` 解析相对/绝对目标；
- 回到循环顶部，**重新** `validateUpstream` + `resolveChecked` + 钉住连接；
- `visited` 集合查循环（`redirect loop`）；
- `hops >= maxRedirects`（默认 5）抛 `too many redirects`。

实测：公网/本地 302 跳 `169.254.169.254` 与 `10.1.2.3` 均被 `UpstreamBlockedException` 拦下；`/again` 自指被跳数上限拦下；两服务互指被循环检测拦下。

## 6. 超时与生命周期

| 参数 | 默认 | 语义 |
| --- | --- | --- |
| `connectTimeoutMs` | 8000 | 单次 TCP 建连 |
| `headerTimeoutMs` | 10000 | 从发出请求到读完响应头（累计） |
| `readIdleTimeoutMs` | 15000 | 连续无数据的最大间隔，**不设总时长** |
| `totalBudgetMs` | 0（关闭） | 仅给清单类短请求用；媒体流不许开 |
| `maxRedirects` | 5 | 跳数上限 |

`IdleInputStream` 把 `SO_TIMEOUT` 压到 250 ms 轮询：每轮先看 `cancelled`，再判断「距上次读到数据」是否超 `readIdleTimeoutMs`。这样阻塞读也能在 ~250 ms 内响应取消，同时不引入固定总时长。

响应体三形态：`204/304` 空、`Transfer-Encoding: chunked`（含 trailer 丢弃）、`Content-Length` 有界；都没有则按 idle 读直到 EOF。

取消/断开时 `Response.close()` 关 socket 与流，`get()` 的异常路径 `closeQuietly(socket)`。

## 7. 测试（真实 socket，非 mock）

`UpstreamTransportSelfTest` 自己起 `ServerSocket`（绑 127.0.0.1，端口系统分配），七组用例：

| 组 | 覆盖 |
| --- | --- |
| `addressRules` | 26 个 IPv4 字面量 + 18 个 IPv6 字面量 + 13 条 URL（含 `http://user:pass@127.0.0.1`、`file://`、`javascript:`） |
| `dnsRules` | `127.0.0.1.nip.io` 被拒；混合记录含禁止地址被拒；`localhost` 连到的 peer 就是校验结果 |
| `transportBasics` | 200/`Content-Length`、chunked、204、64 KB 实体、Host 含端口、`Connection: close`、头白名单（`X-Not-Allowed` 被丢弃） |
| `redirectRules` | 302 跟随并计数、跳元数据被拒、跳私网被拒、循环、跳数上限 |
| `timeoutRules` | 私网在建连前被拒（<500 ms）、头部超时 ~600 ms、读空闲超时 |
| `cancelRules` | 读一半置 `cancelled` → 400 ms 内返回；客户端提前关闭后服务端看到 EOF |
| `tlsRules` | keytool 生成 CN=localhost 证书：正确主机名通过、默认 truststore 拒绝自签、`https://127.0.0.1` 主机名不匹配必须失败 |
| `publicNetworkRules` | 真实 DNS/TCP/TLS：`https://example.com` 与 `http://example.com` 可达，peer 为公网地址 |

结果：

```
assertions: passed=108 failed=0 skipped=0
RESULT: PASS
```

证据：`docs/evidence/source_p2_06_3_4_b0/selftest_upstream.txt`。

**Batch A 回归**（187 条全过）：

| 自检 | 结果 | 证据 |
| --- | --- | --- |
| `ProxyRuntimeSelfTest` | `all 88 assertions passed` | `selftest_proxy_runtime.txt` |
| `SpiderTaskSchedulerSelfTest` | `all 30 assertions passed` | `selftest_scheduler.txt` |
| `ProbeAnalysisSelfTest` | `all 69 assertions passed` | `selftest_probe.txt` |

## 8. 构建与安装

```
flutter build apk --release --split-per-abi
app-arm64-v8a-release.apk  17,047,723 B
SHA256 29373610270F97EA72632ACA0800AA50C378037D9EE6A6A6A6D2BAF9242B6EDB
adb install -r → Success
lastUpdateTime=2026-11-10 18:36:55
```

## 9. 真机回归

**启动与端口**

```
PROXY runtime READY port=9978 preferred=9978 fallback=0 caps=[direct, hls_proxy, segment_proxy]
AGG config ver=fp2:caa8f739…ed412b0 … sites=48 enabled_sites=47 changed=initial

LISTEN 0 50      *:6678                  com.m3catvod pid=11111 fd=313   ← guard
LISTEN 0 16 [::ffff:127.0.0.1]:9978      com.m3catvod pid=11111 fd=154   ← 应用侧（仅回环）
```

**9978 curl 矩阵**（`proxy_curl_matrix.txt`）

| 请求 | 结果 |
| --- | --- |
| `do=ck` | `200` / `ok` |
| `do=m3u8` | `501` / `hls_proxy not implemented in batch A` |
| `do=segment` | `501` / `segment_proxy not implemented in batch A` |
| `do=whatever` | `400` / `unknown do: whatever` |
| 无 `do` | `400` / `missing do` |
| 6678 `do=ck` | `200` / `ok`（guard 未受影响） |

**聚合搜索**：`AGG summary sid=1 kw=黑色五叶草 第二季 … src=8 hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 n=4 ms=3902`。

**Dm84 MP4 对照**：`PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4` → `PLAYER flag=线路1 url.len=142` → `PLAYER init ok dur=0:23:49.828 size=1920x1080`（画面为片尾字幕，真实起播，`ui_dm84_player.png`）。

**视界（Batch B 未实现，预期仍失败）**：`player[视界] -> 926B`，`PLAYER flag=FF有广 url.len=322`，URL 已是 `http://127.0.0.1:9978/proxy?do=m3u8&…`，`PLAYER init failed … Source error`。B0 没有改动这条链路，失败与 A 阶段一致。

**10001（Go 弹幕服务）**：Dm84 本轮未开弹幕会话时该端口不出现；打开视界播放（带弹幕数据）后 `LISTEN *:10001 pid=11111 fd=676`，`curl /` 仍返回 `弹幕服务器`。B0 对该服务零改动。

## 10. 状态清单

| 项 | 状态 | 依据 |
| --- | --- | --- |
| 禁止地址全拒（IPv4/IPv6/映射/非标写法/共享地址/元数据） | **PASS** | 44 条字面量断言 |
| URL 校验（scheme/userinfo/单标签/`.local`） | **PASS** | 13 条 URL 断言 |
| DNS 解析结果 = 实际连接目标 | **PASS** | 钉住 socket + `peer` 核对（本地与公网双向） |
| 重定向逐跳重新校验 | **PASS** | 302→元数据/私网被拒、循环、跳数上限 |
| TLS 证书链与主机名校验 | **PASS** | 三例：通过/自签拒绝/主机名不匹配失败 |
| 三类超时 | **PASS** | 头部 600 ms、读空闲、建连 |
| 取消与资源释放 | **PASS** | 400 ms 内返回 + 服务端 EOF |
| 正常公网 HTTP/HTTPS | **PASS** | `example.com` 双协议实连 |
| Batch A 187 断言回归 | **PASS** | 88 + 30 + 69 |
| Dm84 MP4 真机起播 | **PASS** | `PLAYER init ok dur=0:23:49.828` |
| 9978 仅监听回环 | **PASS** | `[::ffff:127.0.0.1]:9978` |
| 6678 / 10001 不受影响 | **PASS** | guard `ck` 200 `ok`；10001 `弹幕服务器` |
| **上游 Transport 的「应用内运行时」证据** | **NOT_APPLICABLE** | 本阶段没有任何 `do` 处理器调用它（不留通用代理面），运行路径只能由 JVM 自检证明；Batch B 接入 HLS 后才会有设备侧调用 |

## 11. 明确未做 / 未验证

- **未接 HLS**：`do=m3u8`/`do=segment` 仍是 `501`，清单重写与分片转发属 Batch B。
- **未接 `ProxyServer`**：B0 不新增任何 `do` 处理器，因此没有把 `UpstreamTransport` 挂到 HTTP 入口（避免在 B 之前留出可用代理面）。任务书允许的「ProxyServer 必要接入」在本阶段判定为**不需要**。
- **未做 Range/206 透传**：属 Batch B。
- **未验证内网真实 DNS rebinding 攻击**：用 `nip.io` 与混合记录模拟，属等价验证；真实攻击面需在 B 阶段配合实际站源做。
- **未改 guard/native**：`fallback.jar` 里的 `merge.Wl` 与 `spider/Proxy.java` 两份 Proxy 并存的事实保持不变。

## 12. 提交与工作区

| 提交 | 内容 |
| --- | --- |
| 代码 | `android/catvod/.../proxy/ProxySecurity.java`、`.../proxy/UpstreamTransport.java`、`android/catvod/src/test/.../UpstreamTransportSelfTest.java` |
| 文档与证据 | `docs/SOURCE_P2_06_3_4_B0_SECURE_TRANSPORT.md`、`docs/evidence/source_p2_06_3_4_b0/` |

证据目录：`boot_b0.log`、`ports_b0_boot.txt`、`ports_b0_after_player.txt`、`proxy_curl_matrix.txt`、`selftest_upstream.txt`、`selftest_proxy_runtime.txt`、`selftest_scheduler.txt`、`selftest_probe.txt`、`regression_search.log`、`regression_dm84_playback.log`、`regression_shijie_no_rewrite.log`、`ui_source_sheet.png`、`ui_dm84_player.png`、`proxy_request_after_shijie.txt`。

完成后停止，**不进入 Batch B 的 HLS 实现**。
