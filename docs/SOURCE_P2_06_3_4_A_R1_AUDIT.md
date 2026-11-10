# SOURCE-P2-06-3-4-A-R1：Batch A 收尾核查与 Batch B 准入审计

- 审计对象：`aca9337`（代码）+ `dd74782`（文档与证据）
- 审计方式：只读（`git` / 源码 / 已归档证据 / 反汇编静态分析），未改任何生产代码、未重建或安装 APK
- 结论摘要：Batch A = **PASS**（范围内）；完整变更范围 = **PASS**；视界 URL 归属 = **PARTIAL**；SSRF 契约 = **PARTIAL**；**具备进入 Batch B 的条件，但须先补 3 个安全缺口并接通校验入口**（见 §3.3）

---

## 1. 基线与完整变更范围

### 1.1 基线（`docs/evidence/source_p2_06_3_4_a_r1/baseline.txt`）

| 项 | 值 |
| --- | --- |
| HEAD | `dd747829b8a562f63a0e15c1bd6ebc962128c0ce`（= `dd74782`） |
| 分支 | `main` |
| 工作区 | 审计开始前 clean |
| `aca9337` 父提交 | `bdfbb38` |
| `dd74782` 父提交 | `aca9337` |
| 祖先关系 | `aca9337` / `dd74782` 均在 HEAD 历史中 |
| APK | `17,047,719 B / 5CF88E1FFD03B4605D5FC0E5C8474B1A30448459556E9C3A045CC8BE62180FA9`（装机 18:02:31，本阶段未重建） |
| 设备 | `SM-W9025`，`versionName=0.1.0`，`lastUpdateTime=2026-11-10 18:02:31` |

### 1.2 完整仓库变更（`bdfbb38..HEAD`，`scope_name_status.txt` / `scope_stat.txt`）

27 个文件，全部落在允许范围内：

- **代码提交 `aca9337`（8 文件，1221 insertions / 16 deletions）**
  - `android/catvod/src/main/java/com/github/catvod/spider/Proxy.java`（M）
  - `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`（M）
  - `ProxyDispatch.java` / `ProxyRuntime.java` / `ProxySecurity.java` / `ProxyServer.java` / `ProxyUnavailableException.java`（A）
  - `android/catvod/src/test/java/com/m3catvod/proxy/ProxyRuntimeSelfTest.java`（A）
- **文档提交 `dd74782`（19 文件，1083 insertions）**：`docs/SOURCE_P2_06_3_4_A_PROXY_RUNTIME.md` + `docs/evidence/source_p2_06_3_4_a/*`（18 项）

**范围外变更 = 0**：`lib/`、`android/app/`、`android/kernel/`、`android/kernel-quickjs/`、`pubspec.yaml`、`test/`（Flutter）在 `bdfbb38..HEAD` 内 diff 为空（`scope_outside_expected.txt`，`outside_expected_count=0`）。

`CatVodEngine.java` 的实际路径为 `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`，本阶段只改 `init()` 里的 216-236 行（见 §2.1）。

---

## 2. 视界代理 URL 归属审计

### 2.1 应用侧：端口来源（**已直接证明**）

`docs/evidence/source_p2_06_3_4_a_r1/proxy_set_old_new.txt`

改动前（`bdfbb38`，`CatVodEngine.java:215-221`）：

```java
// 内核里的 Proxy.getUrl() 依赖这个端口；只登记，不起服务。
try {
    Proxy.set(9978);
} catch (Throwable t) {
    Log.w(TAG, "Proxy.set failed: " + t);
}
loadGuardLibs();
installFallbackJar();
installGaoJar();
```

改动后（HEAD，`:216-236`）：`ProxyRuntime.get().start()` → READY 时 `Proxy.set(runtime.port())`（实测 = 9978）→ 打 `PROXY runtime READY port=9978 preferred=9978 fallback=0 caps=[...]` → 失败只 `Log.w`，随后 `loadGuardLibs()`。

→ **两次提交写入 `Proxy.port` 的值相同（9978），顺序同为「先 set 再 loadGuardLibs」**；Batch A 的 diff 里**没有任何 URL 字符串拼接 / 端口改写 / 归一化代码**（`git diff bdfbb38..HEAD -- android` 只有上面 8 个文件，其中 `Proxy.java` 仅把 `proxy()` 改为委派 `ProxyDispatch`）。

### 2.2 站源侧：URL 由加固壳自己拼（**已直接证明**）

`docs/evidence/source_p2_06_3_4_a_r1/guard_proxy_class.txt`（对 `fallback.jar` 的 `classes.dex` 做 `dexdump -d` 的静态分析）：

```
Class descriptor : 'Lcom/github/catvod/spider/Proxy;'   (位于 guard dex，非应用侧同名类)
  private static int yq = -1;
  public static void drivePort() {
      if (yq >= 6677 && yq < 7000) return;
      for (p = 6677; p < 7000; p++) {          // 只扫 6677..6999
          if (GET("http://127.0.0.1:" + p + "/proxy?do=drive").equals("ok")) { yq = p; return; }
      }
  }
  public static String getOwnProxyUrl(String path) {
      drivePort();
      return "http://127.0.0.1:" + yq + (path.isEmpty() ? "/proxy" : "/" + path);
  }
```

`docs/evidence/.../guard_port_getter.txt`：另一个混淆取值器

```
com.github.catvod.spider.۟ۧ۟۠ۤ.۟ۡۧۥۦ:()I
   const v0, #0xac            // 172
   sget v1, Lcom/github/catvod/spider/ۣۨۨۨ;.ۣۧۤ۟:I
   xor-int/2addr v0, v1       // return 0xac ^ field
```

其调用方（`fallback_full_disasm` 内 `merge.ۤۧ۟ۡ.ۢۥۧۥ`）：

```
invoke-static {}, Lcom/github/catvod/spider/۟ۧ۟۠ۤ;.۟ۡۧۥۦ:()I
move-result v0
if-ltz v0, :fallback        // 取到 >= 0 就用 getOwnProxyUrl()
invoke-static {}, Lcom/github/catvod/spider/Proxy;.getOwnProxyUrl:()Ljava/lang/String;
```

→ 站源侧存在**两条**生成路径：(a) 混淆静态量 `0xac ^ field`；(b) 落在 `yq` 默认 `-1` 时的 `getOwnProxyUrl()`。`yq` 的扫描区间是 **6677..6999**，**不可能产出 9978**。

### 2.3 三种情况实测对照（`three_site_matrix.csv`）

| 站源 | APK / 会话 | playerContent 原始返回（片段） | URL 端口 | 实际接收进程 | HTTP 响应 |
| --- | --- | --- | --- | --- | --- |
| 视界 | `8aeee68d`(3-1) 17:05 | `parse=0, danmaku=127.0.0.1:-1/proxy?do=danmu…url=http%3A%2F%2F127.0.0.1%3A-1%2Fproxy%3Fdo%3Dm3u8…` | **-1** | 无（无效端口，无法连接） | 不可达；Dart `Uri.parse` 得 `port=-1` |
| 视界 | `5cf88e1f`(A) 18:06 | 同上，两处端口均为 `9978` | **9978** | 应用侧 `ProxyServer`（pid 27036, fd 154） | `501 hls_proxy not implemented in batch A` |
| 光影 | `8aeee68d`(3-1) 17:08 | `parse=0, url=127.0.0.1:6678/proxy?do=m3u8&url=https%3A%2F%2Fv14.wsyzym3u8.com…` | **6678** | guard NanoHTTPD（`merge.LX.B`） | `Empty reply from server`（连接被关） |
| Dm84 | `5cf88e1f`(A) 18:07 | `parse=0`，直连 `https://groupvideo.photo.qq.com/...mp4` | 无 | CDN | `206 video/mp4` → `PLAYER init ok 0:23:49.828 1920x1080` |

`shijie_url_compare.txt` 保留了 3-1 与 Batch A 两段原始日志行，可直接比对；本阶段未对任何站源 URL 做改写。

### 2.4 归属判定

| 证明层级 | 内容 |
| --- | --- |
| **已直接证明** | ① URL 由站源侧（guard dex）生成，App 只透传（`catvod_repository.dart:800/810-817`）；② guard 自带 `Proxy.yq=-1` 与 `drivePort()`（6677..6999，要求 `do=drive` 回 `ok`）；③ 两次提交写入 `Proxy.port` 的值都是 9978，且 diff 中没有 URL 生成代码；④ 3-1 会话端口为 `-1`、Batch A 会话端口为 `9978`，两次的 danmaku 外壳结构完全一致 |
| **行为推断（medium）** | 9978 只能来自应用侧 `Proxy.port` 镜像（`0xac ^ field` 那条路径），即 guard 在某个时点读到了应用侧端口；3-1 读到 `-1` 是同一条路径在「应用侧端口尚未被读到/尚未就绪」时的取值 |
| **仍无法确认** | 谁写入 `ۣۨۨۨ.ۣۧۤ۟`（Java 侧无该字段赋值点，可能在 native `ftyguard_v8.so` 或 guard 初始化时反射读取）；因此「为何 3-1 读到 -1、Batch A 读到 9978」只能到此为止 |

**判定：视界 URL 归属 = PARTIAL。** 缺失证据（需插桩或 native 逆向，均越出本阶段只读边界）：guard 写入该静态量的具体指令；3-1 会话中的 guard 初始化时序；`ftyguard_v8.so` 内是否反射 `Proxy.getPort()`。

> 注：§2.4 的 PARTIAL 不改变 Batch A 的验收结论 —— Batch A 没有改 URL 生成，也没有承诺修复 HLS；`-1 → 9978` 只是让「调用落到了真实存在的应用侧服务」，从而把 3-1 的「连不上」变成 Batch A 的「明确的 501」。

---

## 3. Batch B SSRF 安全契约

### 3.1 现有实现（`ProxySecurity.java`，126 行）

| 要求 | 状态 | 证据 |
| --- | --- | --- |
| scheme 仅 http/https | 已实现，**未接线** | `:60-61`；生产代码零调用方 |
| 拒 localhost/回环/私网/链路本地/云元数据 | 已实现，**未接线** | `:69-81`、`:83-94`；单测 `ProxyRuntimeSelfTest.java:270-275` |
| 覆盖 IPv4-mapped IPv6 与非常规写法 | **缺失** | `::ffff:127.0.0.1`、`0.0.0.0/8`、`100.64/10`、`0177.0.0.1`、`2130706433` 均不被 `isBlockedHost` 拦截（`[` 包裹的 IPv6 只做了去括号，未做映射还原） |
| DNS 解析后校验全部目标 IP | 已实现，**未接线** | `:100-116`（`getAllByName` + `isLoopback/isAnyLocal/isLinkLocal/isSiteLocal`） |
| 每次重定向重新校验 | **未实现** | Batch A 无上游请求、无重定向代码 |
| 禁止不受控自动重定向 | **未实现** | 尚无 `HttpURLConnection`；Batch B 必须显式 `setInstanceFollowRedirects(false)` 并逐跳校验 |
| 请求头白名单 | 已实现，**未接线** | `:27-33`、`:43-45` |
| 头大小限制 | 已实现**且生效** | `ProxyServer.java:156/172/176` → 431；`MAX_HEADER_BYTES=4096` |
| 日志不落敏感 query | 已实现**且生效** | `:119-125`；`ProxyServer.java:191` 只打 `do` + `url_len` |
| 连接 / 读取空闲 / 资源生命周期超时 | **未定义**（仅客户端 socket 5 s） | `ProxyServer.java:37/154` 的 `SOCKET_TIMEOUT_MS=5000` 管的是「读请求头」，不是上游 |
| Range 与 Content-Range 透传 | **未实现** | segment 仍 501；无流式转发 |
| 不留通用 URL 代理面 | 已实现 | `ProxyDispatch` `REGISTERED={direct,hls_proxy,segment_proxy}`；未知 400、未注册 501 |

**校验入口接线情况**（`proxysecurity_callers_main.txt` / `proxysecurity_callers_test.txt`）：`validateUpstream`、`validateResolved`、`headerAllowed` 在 `android/catvod/src/main` 内**只有定义、没有调用**，全部引用来自 `src/test`。因此当前只能说「规则先落地」，**不能**说「SSRF 防护完整」。

### 3.2 已有实现的具体缺陷（Batch B 前必须修）

1. **IPv4-mapped / 非常规写法绕过**：`isBlockedHost` 只匹配字符串前缀与 `fc/fd/fe80`+`:`，未做地址规范化。
2. **DNS 校验未接线**：`validateResolved` 无人调用 → 一旦 Batch B 直接 `openConnection(url)`，`127.0.0.1.nip.io`、解析到 `169.254.169.254` 的域名都会放行。
3. **DNS rebinding 窗口**：即便先 `validateResolved` 再连接，两次解析之间仍可被换 IP；Batch B 需「校验即连接」或连接后校验 `InetAddress`。
4. **无重定向策略**：默认 `HttpURLConnection` 会自动跟随，等于把校验点让给上游。
5. **无上游超时定义**：connect / read / idle 三者必须分别给出，否则慢速上游会占满 4 个 worker。

### 3.3 Batch B 必须补充的测试（在现有 88 断言之外）

| # | 用例 | 期望 |
| --- | --- | --- |
| 1 | `http://127.0.0.1:6678/...`、`http://[::1]/`、`http://[::ffff:127.0.0.1]/` | 400/403，且**不发起**连接 |
| 2 | `http://2130706433/`、`http://0177.0.0.1/`、`http://0/`、`http://100.64.0.1/` | 一律拒绝 |
| 3 | `http://127.0.0.1.nip.io/`（解析到 127.0.0.1） | 拒绝，且日志不含完整 URL |
| 4 | 上游 302 → `http://169.254.169.254/` | 不跟随；或跟随但重新校验后拒绝 |
| 5 | 上游 302 链 3 跳 | 有跳数上限并终止 |
| 6 | 上游只回 `Transfer-Encoding: chunked` | 正常结束，不挂死 |
| 7 | 上游 20 s 不响应 | 到 connect/read 超时后 504，worker 释放 |
| 8 | `Range: bytes=0-1023` | 透传并原样返回 `206` + `Content-Range` |
| 9 | 重定向到 https 且证书无效 | 明确失败，不静默降级 |
| 10 | 并发 8 个慢请求 | 队列拒绝返回 503，不 OOM |

---

## 4. Batch B 准入结论

| 项 | 判定 | 依据 |
| --- | --- | --- |
| Batch A 交付 | **PASS** | 生命周期/端口/能力/错误语义按任务书落地；13 组单测 88 断言 + 调度器 30 + 探针 69 = **187 断言**；真机 READY `9978`、`ck→200 ok`、`m3u8/segment→501`、未知 `→400`、6678/10001 不受影响、Dm84 mp4 真实起播 |
| 完整变更范围 | **PASS** | 27 文件（8 代码 + 19 文档）；`lib/`、`android/app/`、`android/kernel*/`、`pubspec.yaml`、Flutter `test/` 零 diff |
| 视界 URL 归属 | **PARTIAL** | 归属与生成机制已定位到 guard dex（`yq=-1` + `drivePort` 6677..6999 + `0xac^field`）；`-1→9978` 的触发点缺插桩/native 证据 |
| SSRF 安全契约 | **PARTIAL** | 规则与单测齐备，但**未接线**；IPv6 映射/非常规写法、重定向逐跳校验、上游超时三类缺口未补 |
| 是否可进入 Batch B | **可以，但带前置条件** | 前置：①修 §3.2 的 1/2/4/5；②把 `validateResolved` 接到实际连接路径并在连接后复核 IP；③补 §3.3 的 10 项测试；④HLS 清单重写与媒体流式仍按 3-3 的 Batch B/C 边界执行 |

> 进入 Batch B 不等于「SSRF 已完整」：Batch B 的验收必须是「校验入口在请求路径上被调用 + 上述测试通过」，而不是「规则类存在」。

---

## 5. 禁止事项与未触发清单

| 项 | 状态 |
| --- | --- |
| 修改生产代码 / ProxyRuntime / ProxyServer / ProxySecurity | 未做（本阶段 `git status` 只有新增证据目录） |
| HLS 清单重写、segment 代理、Range/206 | 未做 |
| 修改视界/光影/Dm84 站源、Quark、调度、健康度、聚合、播放器、导航、TMDB | 未做 |
| 扩大白名单 | 未做（仍 8 源 + 2 质量隔离） |
| 重建 / 安装 APK | 未做（APK SHA 与基线一致 `5CF88E1F…80FA9`） |
| 真机重新抓取视界 URL | **NOT_TRIGGERED**：本阶段用已归档的 3-1 与 Batch A 会话日志对照，未再操作设备 |
| guard 静态量写入点 | **NOT_TESTED**（需插桩或 native 逆向） |
| 3-1 会话 guard 初始化时序 | **NOT_TESTED**（当轮无 `PROXY` 日志，无时间线可比） |
| 光影在 Batch A 的回归 | **NOT_TRIGGERED**：本阶段未重放光影；其 URL 仍指向 6678（3-1 证据），Batch A 未改 guard |

---

## 6. 证据清单

`docs/evidence/source_p2_06_3_4_a_r1/`

| 文件 | 内容 |
| --- | --- |
| `baseline.txt` | HEAD、分支、clean、父提交、祖先关系、APK |
| `scope_name_status.txt` / `scope_stat.txt` | `bdfbb38..HEAD` 全量变更 |
| `scope_outside_expected.txt` | 范围外目录 diff（0 行） |
| `code_commit_files.txt` / `docs_commit_files.txt` | 两个提交各自的文件清单（8 / 19） |
| `proxy_set_old_new.txt` | 改动前后 `Proxy.set` 段落原文 |
| `shijie_url_compare.txt` | 3-1 `-1` 与 Batch A `9978` 的原始日志行 |
| `guard_proxy_class.txt` | guard `spider/Proxy` 的 `yq=-1`、`drivePort()`、`getOwnProxyUrl()` 反汇编 |
| `guard_port_getter.txt` | `0xac ^ field` 取值器与 `if-ltz` 调用点 |
| `three_site_matrix.csv` | 视界/光影/Dm84 三站对照 |
| `ssrf_contract.csv` | 13 条契约的逐条状态 |
| `proxysecurity_callers_main.txt` / `_test.txt` | 校验入口的调用方分布（main 0 处） |

## 7. 复现命令

```bash
git log --oneline -3
git diff --name-status bdfbb38..HEAD
git diff --name-status bdfbb38..HEAD -- lib android/app android/kernel android/kernel-quickjs pubspec.yaml test
git show bdfbb38:android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java | sed -n '215,221p'
git grep -n "validateUpstream\|validateResolved\|headerAllowed" -- android/catvod/src/main
```
