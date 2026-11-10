# SOURCE-P2-06-3-2｜本地代理运行时归属与 HLS 修复边界审计

> 只读审计。本文件不含任何生产代码改动；所有结论都附证据文件与行号。
> 上游阶段：[SOURCE-P2-06-3-1](SOURCE_P2_06_3_1_M3U8_FAILURE_AUDIT.md)（已确认 m3u8 起播失败发生在 App 生成的本地代理 URL 上）。

## 1. 基线核验

| 项 | 值 | 结论 |
| --- | --- | --- |
| `git rev-parse HEAD` | `456995f` | 与任务书给定起点一致 |
| 分支 | `main` | — |
| `git status --porcelain` | 空 | 干净 |
| 宿主 APK | `17,043,715 B` / `8AEEE68DCE0B2F2F2AF0E1EDAD1BD7309FB49F86935BFA0A3E7316F46E673D48` | 与 P2-06-3-1 基线一致，**未重建** |
| 设备 | `SM-W9025` / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-10 14:11:01` | 未重装 |
| 配置指纹 | `fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0`（48 站 / 47 有效） | 与 P2-06-3-0 一致 |
| 聚合白名单 | 8 源（玩偶、视界、光影、奶酪、Dm84、海绵、新6V、AiDj） | 未变 |
| 质量隔离 | 新6V、AiDj（`AGG summary … isolated=2`） | 未变 |
| P2-06-3-1 证据 | `docs/evidence/source_p2_06_3_1/`（18 文件） | 完整可复用 |

设备进程：`com.m3catvod` pid **31724**（`docs/evidence/source_p2_06_3_2/ports_listen.txt`）。

## 2. 6678 服务所有者证据

### 2.1 端口归属

```
LISTEN 0 50  *:6678   users:(("com.m3catvod",pid=31724,fd=330))
LISTEN 0 128 *:10001  users:(("com.m3catvod",pid=31724,fd=420))
```

`9978` **没有任何监听**（`ls -l /proc/31724/fd` 中不存在对应 socket）。

### 2.2 监听线程（`debuggerd -b 31724`，`thread_6678_owner.txt`）

```
"NanoHttpd Main" sysTid=32001
  #10 java.net.ServerSocket.accept+196
  #11 nterp_helper+4016
  #12 <anonymous:6f28822000> (com.github.catvod.spider.merge.Wl.run+90)
  #13 java.lang.Thread.run+60
```

- 线程名 `NanoHttpd Main` → 服务实现是 **NanoHTTPD**（同一 dump 中还有 `NanoHttpd Main Listener`、`NanoHttpd Request Processor (#`、`NanoHttpd Shutdown` 线程名）。
- 监听方法在 `com.github.catvod.spider.merge.Wl.run`，位于 **`<anonymous:6f28822000>`**：这是**运行期内存 dex 映射**，不是任何磁盘 jar。

### 2.3 类来源排除（`jar_inventory.txt`）

| 载体 | 大小 | `merge/Wl` | `merge/*` | `mergeguard/*` | `NanoHttpd` | `/proxy` |
| --- | --- | --- | --- | --- | --- | --- |
| APK `classes.dex` | 6,865,052 B | 0 | 0 | 0 | 0 | — |
| APK `classes2.dex` | 284,136 B | 0 | 0 | 0 | 0 | — |
| `spider.jar`（guard 包） | 1,411,181 B | 0 | 0 | **25** | 0 | 0 |
| `fallback-spider.jar` | 685,819 B | 0 | **936（848 类）** | 0 | 3 | 3 |
| `gao/gao.jar` | 266,777 B | 0 | 506 | 0 | 0 | 2 |

结论：`merge.Wl` **只能由 guard 运行期注入的内存 dex 提供**。guard 的磁盘缓存里只有一个 102,440 B 的 ELF（`/data/data/com.m3catvod/cache/.ftyfnwg1menk99gd`，magic `\x7fELF`），没有可读的 guard dex（`guard_runtime_note.txt`）。

### 2.4 6678 的处理器不是 guard 自己的 Proxy

实测（`proxy_curl_matrix.txt`）：

| 请求 | 结果 |
| --- | --- |
| `GET /proxy?do=ck` | `200 text/plain; charset=utf-8`，body **`ok`**（2 B） |
| `GET /proxy?do=m3u8&url=…` | `000`（连接建立后被关闭，curl 报 `Empty reply from server`） |
| `GET /proxy?do=jar` | `000` |
| `GET /proxy?do=drive` | `000` |
| `GET /` | `500` + `Content-Encoding: gzip` + `Transfer-Encoding: chunked` |

仓库里 `com.github.catvod.spider.Proxy.proxy(Map)` 的**全部**实现就是：

```java
if ("ck".equals(params.get("do"))) return new Object[]{200, "text/plain; charset=utf-8", new ByteArrayInputStream("ok".getBytes(...))};
return null;
```

`ck → ok`、其余 `null`（NanoHTTPD 收到 `null` 即关闭连接 → `000`）与实测逐条吻合。
而 guard 自带的那份 `Proxy`（`spider.jar`）只做一件事：`invoke-static Init.proxyInvoke(Map)` → `DexNative.proxyInvoke`（native），**不可能**只支持 `ck`。

**判定（PASS，行为证据）**：6678 的 HTTP 服务器由 guard 运行期启动，但 `/proxy` 的**分发目标**被解析到了**应用侧那份 `Proxy` 桩**（同类名遮蔽），guard 自带实现从未被调用。

## 3. 三端口关系图

```
┌─────────────────────────── com.m3catvod (pid 31724) ───────────────────────────┐
│                                                                                │
│  guard 内存 dex                                                                │
│   └─ merge.Wl (NanoHTTPD)  ── listen ──▶  :6678   ◀── 站源生成的 /proxy?do=…   │
│          │                                                                     │
│          └─ dispatch(do) ──▶ com.github.catvod.spider.Proxy.proxy(Map)         │
│                                  │  (应用侧桩：只实现 ck)                       │
│                                  ├─ do=ck   → 200 "ok"                          │
│                                  └─ 其它     → null → 服务器关连接 (000)        │
│                                                                                │
│  app: CatVodEngine.setConfig()                                                 │
│   └─ com.github.catvod.Proxy.set(9978)  ── 仅登记静态变量，**不起服务**        │
│        └─ getUrl() = http://127.0.0.1:9978/proxy     (9978 无监听 → 000)       │
│                                                                                │
│  Go 弹幕服务  ── listen ──▶ :10001      /  →  "弹幕服务器"                     │
│                                        /proxy → 404 "main.go 处理 GET 请求错误"│
└────────────────────────────────────────────────────────────────────────────────┘
```

- **6678**：guard 的代理入口（唯一真正在跑的 `/proxy` 服务）；处理器 = 应用侧桩。
- **9978**：只是 `Proxy.set(9978)` 写入的常量，供 `Proxy.getUrl()` 拼接；没有监听者 → 任何指向它的 URL 必然失败。
- **10001**：Go 实现的弹幕服务（`main.go` 字样），与 `/proxy` 无关（`port_identity.txt`）。

## 4. ClassLoader 归属分析

| 类 | 所在位置 | 加载方式 | 备注 |
| --- | --- | --- | --- |
| `com.github.catvod.spider.Proxy`（桩，只 ck） | APK dex | 应用 `PathClassLoader` | 6678 实际命中者 |
| `com.github.catvod.Proxy`（端口静态） | APK dex | 应用 `PathClassLoader` | `set(9978)` 写的是这一份 |
| `com.github.catvod.spider.Proxy`（委托 native） | `spider.jar`（77 类） | `DexClassLoader`（`CatVodEngine.java:1068 dexLoader = candidate`） | 与上者**同名不同副本** |
| `com.github.catvod.spider.merge.Wl`（服务器） | 匿名内存 dex `<anonymous:6f28822000>` | guard 运行期注入 | 不在任何 jar |
| `merge/*`（848 类，含 ServerSocket 实现） | `fallback-spider.jar` | `DexClassLoader`（`CatVodEngine.java:1662 fallbackLoader`） | 备用实现，本次未命中 |

父优先（parent-first）解析链让 `merge.Wl` 里的 `Proxy` 引用先命中**应用侧桩**；`spider.jar` 那份位于子加载器，只有显式指定加载器时才会被用到。这与 `do=jar` 也返回 `000` 相互印证——若命中 guard 实现，`do=jar` 本应可用。

**证据强度**：`merge.Wl` 归属 = PASS（线程栈 + 类来源排除）；「`Proxy` 静态被两份副本分裂」= **PARTIAL/derived**（无法只读取到内存 dex 的常量池，见 §7）。

## 5. 两份 Proxy 的实际调用链

**A. guard 站点（视界/光影）**

```
playerContent (站点代码, guard 内存 dex)
  → "http://127.0.0.1:<port>/proxy?do=m3u8&url=…&headers=…"   ← 由站点自己拼
  → CatVodEngine.player(key, flag, id, vipFlags)        (CatVodEngine.java:968)
  → CatVodBridge.player → lib/catvod/catvod_api.dart:105-111
  → lib/catvod/catvod_repository.dart:795-817  PlayerContent.fromJson
       · url 非空 → _probePlayable(url)  (Range: bytes=0-1) → 仅日志，不改写
       · 原样返回
  → lib/providers/catvod_providers.dart:485-515 playerProvider（只记健康度）
  → lib/ui/player/controller/player_facade.dart:78 Uri.parse → Media3 初始化 → Source error
```

**B. 内核自带的 `proxyUrl()` 契约（当前无人消费）**

```
android/kernel/.../crawler/Spider.java:67-79
  proxyUrl(params) → Uri.parse(Proxy.getUrl(local)) + do=jar + siteKey
  → http://127.0.0.1:9978/proxy?do=jar&siteKey=…     (9978 无监听 → 必然失败)
```

`android/kernel/PATCHES.md:33` 与 `android/kernel-vod/.../SiteLoader.kt:31` 都明确写着「未移植 `Proxy.getUrl` 代理解析，`proxy://` 由播放器层负责」，但播放器层（Dart/Media3）**没有任何 `proxy://` 分支** —— 契约在移植时被两头遗漏。

## 6. HLS 请求协议设计（供修复实现参考，本阶段不落地）

### 6.1 入口与参数

```
GET /proxy?do=m3u8&url=<percent-encoded>&headers=<base64(UA:…\nReferer:…\nCookie:…)>
```

- `url` 需**两次**解码（站点侧常把已编码的 URL 再包一层：P2-06-3-1 实测为 `https%253A%2F%2F…`）。
- `headers` 为可选，解出后仅用于上游请求，**不得**回写日志。

### 6.2 清单类响应（`#EXTM3U`）

1. 请求上游 → 跟随 301/302（上限 5 跳），记录**最终 URL** 作为相对路径基准。
2. 若 `Content-Type` 为 `application/vnd.apple.mpegurl` 或 body 以 `#EXTM3U` 开头：
   - 逐行处理：`#EXT-X-STREAM-INF` 下一行的 URI（master→variant）、`#EXT-X-MEDIA:…URI="…"`、`#EXT-X-I-FRAME-STREAM-INF:…URI="…"`、`#EXT-X-KEY:…URI="…"`、`#EXT-X-MAP:…URI="…"`、以及普通分片行；
   - 每个 URI 解析为绝对地址（相对 `最终URL`），再包装成 `/proxy?do=m3u8&url=<encode(abs)>&headers=<原 headers>`；
   - **防嵌套**：若 URI 的 host 已是 `127.0.0.1` 且 path 为 `/proxy`，原样输出、不再包装（深度上限 1）。
3. 返回 `200 application/vnd.apple.mpegurl`，`Content-Length` 用重写后的字节数；**不 gzip**。

> 关键点：只把上游清单原文透传会让播放器按**上游相对路径**去请求 `127.0.0.1:6678` 下的不存在的子清单/分片 —— 这是 P2-06-3-1 中 E 层问题的成因。

### 6.3 媒体类响应（TS / AAC / fMP4）

- **透传 `Range`**：把播放器的 `Range` 原样发给上游；上游 `206` 时回 `206` + `Content-Range` + `Content-Length`（`Accept-Ranges: bytes`）。
- `Content-Type` 按上游透传（`video/mp2t`、`audio/aac`、`video/mp4`），缺失时按扩展名兜底。
- 判断缓冲：`Content-Length` 已知则设置，否则 `Transfer-Encoding: chunked`；**不要**对媒体体做 gzip。
- 流式拷贝（8–32 KB 缓冲），禁止整段读入内存。

### 6.4 错误与超时

| 情况 | 返回 |
| --- | --- |
| 上游 4xx/5xx | 同状态码 + `text/plain` 短说明（便于日志定位） |
| 连接/读超时（8 s 连接、15 s 整体） | `504` |
| URL 非法 / 非 http(s) / 缺参 | `400` |
| 上游返回 HTML（反爬页） | `502`，附前 200 字符摘要（去掉敏感 header） |

### 6.5 安全边界

- 只接受 `http/https`；拒绝 `file:`、`content:`、`socket:`。
- 仅监听 `127.0.0.1`（已有服务监听 `*:6678`，修复时不要扩大暴露面）。
- 单请求并发上限 4，上游超时 15 s，清单体积上限 2 MB（媒体不限）。

## 7. 视界 `-1` 根因结论

**结论：`port` 静态变量分裂（PARTIAL）—— 站点运行时读到的是「从未被 `set` 的副本」，其默认值就是 `-1`。**

证据链：

1. `android/kernel/src/main/java/com/github/catvod/Proxy.java:7` 的默认值就是 `private static int port = -1;`，`getUrl()` 直接拼 `": " + getPort()` → `127.0.0.1:-1/proxy`。
2. `CatVodEngine.java:217` **确实**执行了 `Proxy.set(9978)`（catch 会打 `Proxy.set failed`，日志中不存在）。
3. 若站点用的是同一份静态，URL 应为 `:9978`；实测是 `:-1` → 站点用的是**另一份** `Proxy`。
4. 另证：`9978` **无监听**，`do=ck` 与 `do=jar` 都拿不到响应，说明指向 `:9978` 的 URL 在任何情况下都不可用 —— 即便端口不是 `-1`，走 9978 同样失败。

**未能证明的部分（如实标注）**：guard 内存 dex 里是否真的内置了一份 `com.github.catvod.Proxy`（只读手段读不到内存 dex 的常量池，磁盘 cache 里只有 ELF）。因此「哪一份类加载器持有 `-1`」标 **PARTIAL/derived**，但「端口不是应用侧那份 9978」是**直接可观测事实**。

**对修复的影响**：修好 `do=m3u8` 之后，视界仍会因 `:-1` 失败。必须同时提供**端口归一化**（见 §9 第 4 条）。

## 8. 两种修复方案对比

| 维度 | 方案 A：修现有 `/proxy` 服务（应用侧接管 9978） | 方案 B：Dart 侧新增 HLS 适配层 |
| --- | --- | --- |
| 代码改动 | 3 个 Java 文件（`spider/Proxy.java` 扩展、新增 `HlsProxy.java`、新增 `ProxyServer.java`）+ `CatVodEngine` 启动/归一化 | 新增 Dart 代理（`HttpServer` + 流式 Range）+ `playerProvider` 改写 |
| 运行时兼容 | 与内核 `do=jar` 契约一致，jar/js 源都能受益 | 只覆盖 Dart 拿到的 URL，jar 源内部的 `proxyUrl()` 仍然坏 |
| 站源影响 | 正向：所有依赖 `/proxy` 的站点恢复 | 中性 |
| 网盘影响 | 无（Quark 走直链 + header） | 无 |
| 播放器影响 | 无（URL 仍是一个 http 地址） | 无（但需要播放器在代理重启后重试） |
| 并发/资源 | 线程池 + 流式，开销可控；9978 归应用所有 | Dart isolate 内 IO，Range 流式需手写 |
| 安全风险 | 只绑 127.0.0.1；需防 SSRF 到内网（限制 host 白名单/拒绝私网） | 同上 |
| 回滚难度 | 低（删 3 个文件 + 一行启动） | 中（涉及播放链路） |
| 是否能修 `-1` | 能（归一化到应用自己的端口） | 能（Dart 侧改写） |

## 9. 推荐方案（A′）：应用侧自建 `/proxy`，把 9978 变成真服务

> 只输出方案，本阶段不改代码。

1. **`android/catvod/src/main/java/com/github/catvod/spider/HlsProxy.java`（新增）**
   `Object[] handle(String rawUrl, Map<String,String> headers)`：按 §6 实现「取上游 → 判清单 → 重写 URI → 流式返回」。
2. **`android/catvod/src/main/java/com/github/catvod/spider/Proxy.java`（扩展，现有 12 行）**
   `do=ck` 保持原样；新增 `do=m3u8` → `HlsProxy`；`do=jar` → 按 `siteKey` 取已加载 Spider 并调用其 `proxy(params)`（补齐内核契约）；`do=danmu` → 明确 `501`（不伪装成功）。
3. **`android/catvod/src/main/java/com/m3catvod/catvod/ProxyServer.java`（新增）**
   在 `127.0.0.1:9978` 起一个最小 HTTP 服务（可直接复用仓库已有的 NanoHTTPD 依赖声明，或 `ServerSocket` + 手写解析），把 `/proxy` 请求交给第 2 步的分发器；由 `CatVodEngine.setConfig()` 在 `Proxy.set(9978)` 之后 `start()`（幂等，失败只打日志）。
4. **端口归一化（关键，修 `-1`）**
   在 `CatVodEngine.player(...)` 返回前（或 Dart `catvod_repository.player()`）对 `url`/`playUrl` 做**窄替换**：仅当匹配 `^http://127\.0\.0\.1:(-1|6678|9978)/proxy` 时，改写为 `http://127.0.0.1:9978/proxy`，其余 URL 一字不动。这样既修视界的 `-1`，也不依赖 guard 的 6678。
5. **不改**：`SpiderTaskScheduler`、聚合白名单、质量隔离、健康度、Quark 链路、播放器 UI、导航、TMDB。

**最小改动文件清单**：`spider/HlsProxy.java`(新)、`spider/Proxy.java`、`m3catvod/ProxyServer.java`(新)、`CatVodEngine.java`（两处：启动服务 + player 归一化）、可选 `lib/catvod/catvod_repository.dart`（若归一化放 Dart 侧）。

## 10. 对现有站源 / 网盘 / 播放器的影响分析

- **8 源白名单**：Dm84（mp4 直链）、玩偶（Quark 直链）不经过 `/proxy`，行为不变；视界/光影经 `/proxy` 后从「必然失败」变为「可解析清单」。
- **jar 源**：补齐 `do=jar` 后，`Spider.proxyUrl()` 生成的 URL 首次真正可用（此前 100% 失败）。
- **js 源**：`JsSpider.java:189-190` 仍返回空串/`false`，行为不变（本次不扩 JS 代理能力）。
- **网盘**：Quark 授权、Token、`pan_identity` 全部不触碰。
- **播放器**：只接收一个合法 http URL；Range/206 由代理保证，播放器代码零改动。
- **风险**：本地 9978 暴露面仅 `127.0.0.1`；需拒绝 `file:`/私网地址以防 SSRF；上游超时需限流，避免播放器重试放大。

## 11. 回归测试矩阵（修复后执行）

| # | 场景 | 期望 |
| --- | --- | --- |
| 1 | 视界 m3u8（`FF有广`） | `PLAYER init ok`，可拖动（Range 206） |
| 2 | 光影 m3u8（`wsym3u8`） | 同上；跨 host 分片（`v14.wsyzyts.vip`）可取 |
| 3 | Dm84 mp4 | 与 P2-06-2.1 一致（`dur=0:23:49`，无回退） |
| 4 | 玩偶（Quark，未授权） | 仍停在授权二维码，不误报成功 |
| 5 | jar 源 `do=jar` | 返回 `200`，站点图片/接口正常 |
| 6 | 聚合 8 源搜索 | `src=8 isolated=2 unhealthy=0`，耗时与基线同量级 |
| 7 | 连续 10 轮搜索 | 无同 key 并发、无 25 s 卡死、`keys=[]` |
| 8 | 断网 | `NETWORK_ERROR` 分类，代理返回 504 而非崩溃 |
| 9 | 后台探针 | 48 站 `PROBE_SUMMARY` 无 `busy` 污染 |
| 10 | 弹幕（10001） | 不受影响 |

## 12. 结论状态清单

| 项 | 状态 | 依据 |
| --- | --- | --- |
| 6678 由 guard 运行期启动（`merge.Wl` + NanoHTTPD） | **PASS** | 线程栈 + 类来源排除（§2.2/2.3） |
| 6678 的 `/proxy` 分发到应用侧 `Proxy` 桩 | **PASS**（行为）/ PARTIAL（符号级） | `ck→ok`、`jar/m3u8/drive→000` 与桩实现逐条吻合 |
| `spider.jar` 自带 `Proxy` 未被调用 | **PASS** | `do=jar` 也失败；其实现委托 native，不应如此 |
| 9978 无监听、仅登记 | **PASS** | `ss` + `curl 000` + 源码 `CatVodEngine.java:215-220` |
| 10001 = Go 弹幕服务 | **PASS** | `main.go 处理 GET 请求错误: 未知的 path: /proxy` |
| 视界 `-1` = 端口静态分裂 | **PARTIAL** | 默认值 `-1` + 9978 无监听 + URL 实测；内存 dex 不可读 |
| HLS 子资源经代理后的行为 | **NOT_TESTED** | 代理尚未实现 |
| `PLAYER_PREPARED` / `PLAYBACK_STARTED` | **NOT_TESTED** | 未接入回调 |
| 夸克授权后播放 | **NOT_TESTED** | 需人工确认授权，本阶段禁止 |
| 修复后的完整回归 | **BLOCKED** | 只读阶段，未改代码、未重建 APK |

---

### 附：证据索引（`docs/evidence/source_p2_06_3_2/`）

| 文件 | 内容 |
| --- | --- |
| `ports_listen.txt` | `ss -ltnp` 三端口快照 + 进程 fd |
| `proxy_curl_matrix.txt` | ck / m3u8 / jar / drive / 9978 / 10001 实测矩阵 |
| `port_identity.txt` | 6678 与 10001 的响应头差异（NanoHTTPD vs Go） |
| `thread_6678_owner.txt` | `NanoHttpd Main` 线程栈（含 `merge.Wl.run`） |
| `debuggerd_backtrace.txt` | 完整 backtrace（178 KB） |
| `jar_inventory.txt` | 三个 jar 的条目、dex 体积与关键字符串计数 |
| `proxy_callchain.txt` | 两份 Proxy 与调用链源码摘录（带行号） |
| `guard_runtime_note.txt` | 设备 jar、cache 中的 ELF、`merge.Wl` 归属推导 |
| `spider_dev.jar` / `fallback_spider.jar` / `gao_device.jar` | 设备侧原始 jar |
| `spider_classes.dex` / `fallback_classes.dex` | 抽出的 dex |
| `spider_disasm.txt` | `spider.jar` 的 dexdump（77 类） |
| `ftyguard_v7.so` / `ftyguard_v8.so` | guard native 载荷 |
| `java_stack_raw.txt` | SIGQUIT 原始输出（栈进 tombstoned，仅留档） |
| `tools/_accept_threads.py`、`tools/_jar_inv.py` | 生成上述文本的只读脚本 |
