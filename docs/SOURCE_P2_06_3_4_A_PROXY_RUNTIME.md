# SOURCE-P2-06-3-4-A：应用侧代理服务基础设施实施

> 范围：只做 Batch A（生命周期 / 端口绑定 / 能力注册 / URL 生成保护 / 明确错误语义）。
> **不实现** HLS 清单解析、TS/AAC/fMP4 流式代理、Range/206 透传、`do=jar`、`do=drive`。

---

## 1. 基线核验

| 项 | 值 |
| --- | --- |
| `HEAD` | `bdfbb38`（`SOURCE-P2-06-3-3` 设计提交） |
| 分支 / 工作区 | `main` / `git status --porcelain` 空 |
| 基线 APK | `17,043,715 B` / `8AEEE68DCE0B2F2F2AF0E1EDAD1BD7309FB49F86935BFA0A3E7316F46E673D48` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-10 14:11:01` |
| 有效配置指纹 | `fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0`（48 站 / 启用 47） |
| 白名单 / 质量隔离 | 8 源 / 新6V + AiDj（未改动） |

基线三端口：6678 = guard NanoHTTPD；10001 = Go 弹幕服务；**9978 无监听**（`Proxy.set(9978)` 只登记端口）。

---

## 2. 本批改动清单

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyRuntime.java` | 新增 269 行 | 生命周期、真实端口、能力注册、`baseUrl()`/`urlFor()` 契约 |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyServer.java` | 新增 328 行 | 回环绑定、HTTP/1.1 解析、头上限、分发、响应 |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyDispatch.java` | 新增 141 行 | `do` → 能力映射、200/400/501 语义、guard 兼容数组 |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxySecurity.java` | 新增 176 行 | 上游 URL 校验入口、头白名单、日志脱敏 |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyUnavailableException.java` | 新增 8 行 | 明确"代理不可用"，替代生成无效 URL |
| `android/catvod/src/main/java/com/github/catvod/spider/Proxy.java` | 改写 13 → 23 行 | 应用侧入口委托给 `ProxyDispatch`，不再 `return null` |
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:11,216-235` | 修改 | 引擎初始化时启动代理（`loadGuardLibs()` 之前），失败不阻塞 |
| `android/catvod/src/test/java/com/m3catvod/proxy/ProxyRuntimeSelfTest.java` | 新增 386 行 | JVM 自检 88 断言 |

未改动：`SpiderTaskScheduler`、预算/并发、白名单、质量隔离、健康度/持久化、Quark/网盘身份、播放器与 Media3、播放器 UI、详情页、导航、TMDB、站源配置、订阅。

---

## 3. 生命周期实现

```
UNINIT ──start()──► BINDING ──bind+accept ok──► READY(port=P)
                       │                          │
                       └──bind fail──► FAILED ◄───┘ stop()
                                         │
                                   start() ─► BINDING …
任意状态 ──stop()──► STOPPED ──start()──► BINDING
```

- `start()` 幂等：`READY` 直接复用（`PROXY reuse`），`BINDING` 返回 false，`FAILED/STOPPED` 允许重试。
- `READY` 判定 = socket 已绑定 **且** `isAccepting()`（accept 线程存活、socket 未关闭）。
- 绑定失败：关闭半开 socket、线程池、`port=-1`、`state=FAILED`、`failureReason` 记录异常；**不抛给引擎**。
- `stop()`：关 `ServerSocket`（打断 `accept`）、`shutdownNow` 线程池、join accept 线程 ≤ 800 ms；`stopCount` 只加一次（重复调用幂等）。
- 9978 被占用 → 自动退回系统分配端口，`usedFallbackPort=true`，日志 `PROXY bind fallback preferred=…`。

---

## 4. 端口与绑定（真机证据）

冷启动日志（`boot_proxy.log`）：

```
PROXY runtime READY port=9978 preferred=9978 fallback=0 caps=[direct, hls_proxy, segment_proxy]
```

`ss -ltnp`（`ports_listen.txt`，pid 27036）：

```
LISTEN 0 50        *:6678                users:(("com.m3catvod",pid=27036,fd=350))
LISTEN 0 16 [::ffff:127.0.0.1]:9978      users:(("com.m3catvod",pid=27036,fd=154))
```

- 9978 **只绑回环**（IPv4-mapped loopback），未绑 `0.0.0.0`。
- 6678 仍由 guard 持有（未改动其服务）。
- 播放器打开后 10001 才监听（`ports_after_player.txt`），`curl /` → `弹幕服务器`，`/proxy?do=ck` → `404`，与 Batch A 无关。

---

## 5. 能力注册与错误语义

注册：`direct`、`hls_proxy`、`segment_proxy`；未注册：`jar_proxy`、`drive_proxy`、`danmu_proxy`。

真机 curl 矩阵（`proxy_curl_matrix.txt`，9978）：

| 请求 | 状态 | body |
| --- | --- | --- |
| `do=ck` | **200** | `ok` |
| `do=m3u8` | **501** | `hls_proxy not implemented in batch A` |
| `do=segment` | **501** | `segment_proxy not implemented in batch A` |
| `do=jar` | **501** | `jar_proxy not supported` |
| `do=drive` | **501** | `drive_proxy not supported` |
| `do=whatever` | **400** | `unknown do: whatever` |
| `/`（无 do） | **400** | `missing do` |

全部响应带 `Content-Type`、`Content-Length`、`Connection: close`；**没有任何一次以断连代替错误响应**。

guard 6678 对照（同轮）：`do=ck` → `200 ok`；`do=m3u8|segment|jar|whatever` → 仍是连接被关（`000`）。
→ 修正 3-2 的行为级推断：**guard 的 6678 只自己处理 `ck`，不把其它 `do` 交给应用侧 `Proxy.proxy`**；本批对 `spider/Proxy.java` 的改写不改变 6678 行为（并存、互不影响）。

---

## 6. URL 生成契约

- `baseUrl()` 仅 `READY && port>0` 返回 `http://127.0.0.1:P`，其余状态返回 `null`。
- `urlFor(capability, target)`：
  - 能力未注册 → `ProxyUnavailableException`；
  - `direct` → **原样返回 target**（MP4 直连路径零改动）；
  - `hls_proxy/segment_proxy` 且未就绪 → `ProxyUnavailableException("proxy not ready (state=…)")`；
  - 就绪 → `http://127.0.0.1:<真实端口>/proxy?do=m3u8|segment&url=<encoded>`。
- 全流程不出现 `:-1`；不硬编码 9978（端口取自实际绑定结果）；本批**未启用**旧 URL 归一化，`CarVodRepository`/`playerProvider` 一行未改。

JVM 断言：`proxied has no -1`、`proxied uses real port`、`direct passthrough`（含 `?token=` 保持原样）。

---

## 7. 安全边界

- 监听：仅 `127.0.0.1`（断言 + 设备 `ss` 双证）。
- 请求解析：只接受 `GET/HEAD`（其它 405）；header 总量 > 4096 B → **431**（真机验证 431）。
- 未知 `do` 400；未实现 501；**不存在"空响应/断连"分支**。
- 头白名单：`user-agent/referer/origin/accept*/cookie/authorization/range/if-range/x-requested-with`；`x-forwarded-for` 等一律拒绝（断言）。
- 日志脱敏：`PROXY request do=… url_len=… status=… ms=…`，不打印完整 query / Cookie / Token（断言 `log hides token`）。
- 未来上游访问统一入口 `ProxySecurity.validateUpstream()`：仅 http/https、拒回环/私网/链路本地/`169.254.169.254`、拒绝 `file://`；另有 `validateResolved()` 供解析后二次校验（Batch B/C 使用）。
- 本批**没有任何上游请求能力**，因此不存在可利用的通用 URL 代理面。

---

## 8. 启动接线与幂等

`CatVodEngine.init()`（`:216-235`）：

```java
ProxyRuntime runtime = ProxyRuntime.get();
boolean ready = runtime.start();
if (ready) { Proxy.set(runtime.port()); Log.i(TAG, "PROXY runtime READY port=…"); }
else       { Log.w(TAG, "PROXY runtime FAILED reason=…"); }
loadGuardLibs();   // 仍在代理启动之后
```

- `setConfig()` 多次执行不会重复建服务：服务只在 `init()` 启动，`search/详情/切换配置` 均不触碰；`start()` 自身也幂等（`startCount` 断言 == 1）。
- 服务未 READY → `urlFor` 抛异常，Spider 拿不到 `:-1`；且引擎继续 `loadGuardLibs()`，直连与搜索不受影响。
- `Proxy.set()` 使用**实际端口**（本次 9978，与历史常量一致，避免行为漂移）。

---

## 9. 测试结果

### 9.1 JVM 自检（`ProxyRuntimeSelfTest`）

```
all 88 assertions passed
```

| # | 覆盖项 | 结果 |
| --- | --- | --- |
| 1 | 正常启动并监听首选端口、`baseUrl` 正确 | PASS |
| 2 | 首选端口被占用 → 动态端口 + `fallback=1` | PASS |
| 3 | 绑定失败（`192.0.2.1`）→ `FAILED`、`baseUrl=null`、`urlFor` 抛异常 | PASS |
| 4 | 重复启动幂等（`startCount==1`、端口不变） | PASS |
| 5 | 停止后无 URL、端口释放、`stop` 幂等 | PASS |
| 6 | 重启后端口/状态正确（`startCount==2`） | PASS |
| 7 | 未知 do 400、缺 do 400 | PASS |
| 8 | m3u8 / segment 明确 501（含文案） | PASS |
| 9 | jar/drive/danmu 未注册（`capabilities` 不含、`urlFor` 抛、HTTP 501） | PASS |
| 10 | 只绑回环（`bindAddress`、`isLoopbackAddress`、无 `0.0.0.0`） | PASS |
| 11 | 超大请求头 → 431 | PASS |
| 12 | MP4 直连原样透传、代理 URL 用真实端口且无 `:-1` | PASS |
| 13 | 外部端口（模拟 guard）在代理启停前后均可用、`baseUrl` 不含 6678 | PASS |

另有安全断言 17 条（scheme/私网/回环/元数据/头白名单/日志脱敏/头上限）。

### 9.2 既有回归（同一 JVM 编译运行）

| 自检 | 结果 |
| --- | --- |
| `SpiderTaskSchedulerSelfTest` | `all 30 assertions passed` |
| `ProbeAnalysisSelfTest` | `all 69 assertions passed` |
| 合计 | **187 assertions passed** |

---

## 10. 真机验收

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 应用侧代理真实监听 | PASS `9978`，回环地址 | `ports_listen.txt` |
| READY 日志 | PASS `PROXY runtime READY port=9978 preferred=9978 fallback=0` | `boot_proxy.log` |
| `/proxy?do=ck` | PASS `200 ok` | `proxy_curl_matrix.txt` |
| `/proxy?do=m3u8` | PASS `501`（不再断连） | 同上 |
| `/proxy?do=segment` | PASS `501` | 同上 |
| 6678 / 10001 归属 | PASS 6678 guard、10001 Go 弹幕（`弹幕服务器`） | `ports_listen.txt`、`ports_after_player.txt` |
| 视界/光影未被 Batch A 改写口径 | PARTIAL：本轮 视界 URL 解析到 `9978`（3-1 会话为 `-1`），代码未改端口来源，见 §11 偏差说明 | `regression_shijie_unrewritten.log`、`shijie_legacy_url.txt` |
| Dm84 MP4 直连 | PASS `PLAYER init ok dur=0:23:49.828 size=1920x1080`，画面真实播放 | `regression_dm84_playback.log`、`ui_dm84_player.png` |
| 搜索回归 | PASS `src=8 hit=3 empty=3 timeout=0 fail=0 isolated=2 ms=1921` | `regression_search.log` |
| 详情回归 | PASS `AGG detail sid=Dm84 ok=true detail_ok=true` | `regression_dm84_playback.log` |
| 夸克入口 | 未改变授权状态；未声称网盘播放 PASS | — |

APK：**17,047,719 B / `5CF88E1FFD03B4605D5FC0E5C8474B1A30448459556E9C3A045CC8BE62180FA9`**，`adb install -r` Success，`lastUpdateTime=2026-11-10 18:02:31`（上一版 `8AEEE68D…`）。

---

## 11. 状态清单与偏差说明

| 项 | 状态 |
| --- | --- |
| 生命周期（幂等/失败释放/停止释放） | **PASS**（JVM + 设备 READY） |
| 端口绑定与动态回退 | **PASS**（动态回退仅 JVM；设备在 9978 空闲，未实测回退） |
| READY 与 URL 契约 | **PASS** |
| 能力注册与 400/501 语义 | **PASS**（设备 curl 矩阵） |
| 只绑回环 | **PASS**（`ss` + 断言） |
| 头大小限制 | **PASS**（JVM 431；设备未构造超大头） |
| MP4 直连 / 搜索 / 详情回归 | **PASS** |
| 6678 与 10001 并存 | **PASS**（行为未变） |
| HLS 清单/分片代理 | **NOT_IMPLEMENTED**（按任务书，返回 501） |
| 视界/光影起播 | **BLOCKED**（Batch B/C 未做；本轮 501） |
| 启动失败不影响引擎 | **PARTIAL**（仅 JVM；设备无法安全构造 9978 被占用） |

**偏差说明（必读）**：3-1 审计记录 视界 URL 为 `http://127.0.0.1:-1/proxy?do=m3u8`，本轮同设备冷启动解析为 `http://127.0.0.1:9978/proxy?do=m3u8`（`shijie_legacy_url.txt`）。本批对端口来源唯一改动是 `Proxy.set(9978)` → `Proxy.set(runtime.port())`，两者实参同为 9978，且未新增任何 URL 改写。推测差异来自 guard/内核静态副本在不同冷启动下的加载顺序（3-2 已标 PARTIAL），此处标 **PARTIAL/derived**，建议 Batch B 前用固定探针复核一次。

---

## 12. 提交与回滚

- 代码与文档分开提交；本文件与 `docs/evidence/source_p2_06_3_4_a/` 为文档提交。
- 回滚：删除 `com/m3catvod/proxy/`、还原 `spider/Proxy.java` 与 `CatVodEngine.java:216-235` 即可回到 `bdfbb38` 行为（无数据迁移、无配置变更）。
- 风险：`9978` 被其它进程占用时会走动态端口，站点侧仍读 `Proxy.set()` 的真实值（本批已改为传入实际端口），但 guard 若缓存旧值需在 Batch B 观察。

逐项未做（明确）：

- 未实现 HLS/媒体转发、Range/206、`do=jar`、`do=drive`；
- 未改白名单/隔离/调度器/健康度/Quark/播放器/导航/TMDB；
- 未重建以外的安装动作，未触发夸克授权。
