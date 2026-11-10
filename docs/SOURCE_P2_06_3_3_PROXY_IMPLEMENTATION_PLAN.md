# SOURCE-P2-06-3-3｜公共代理最小修复设计与安全边界

> 设计阶段交付。**未修改任何生产代码、未重建/安装 APK**；新增内容仅本文件、`docs/evidence/source_p2_06_3_3/` 与其中的**独立参考实现+测试**（不参与构建）。
> 上游依据：[P2-06-3-1](SOURCE_P2_06_3_1_M3U8_FAILURE_AUDIT.md)（m3u8 失败定位）、[P2-06-3-2](SOURCE_P2_06_3_2_PROXY_RUNTIME_AUDIT.md)（6678 归属与桩遮蔽）。

## 1. 基线核验

| 项 | 实测值（`evidence/source_p2_06_3_3/baseline.txt`） |
| --- | --- |
| `HEAD` | `8948f46058646f39152f1ea50a69359cf8cb1300` |
| 分支 / 工作区 | `main` / 仅有本次新增的 evidence 目录 |
| 宿主 APK | `17,043,715 B` / `8AEEE68DCE0B2F2F2AF0E1EDAD1BD7309FB49F86935BFA0A3E7316F46E673D48`（与 P2-06-3-2 一致，未重建） |
| 设备 | `SM-W9025` / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-10 14:11:01` |
| 配置指纹 | `fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0`（48 站 / 47 有效，`seed` 停用） |
| 聚合白名单 / 隔离 | 8 源；质量隔离 新6V、AiDj |
| 运行时端口 | `6678`（guard NanoHTTPD，fd 330）、`10001`（Go 弹幕，fd 420）；**`9978` 无监听**（`curl` → `000`） |

结论：与任务书给定起点一致，可以按“只读设计”推进。

## 2. 当前代理架构（问题陈述）

```
站点(playerContent) ──▶ http://127.0.0.1:<port>/proxy?do=m3u8&url=…
                              │
       ┌──────────────────────┴───────────────────────┐
       │ port = -1（视界）/ 6678（光影）                │
       ▼                                              ▼
  无监听 → 立即失败                           guard 的 NanoHTTPD（6678）
                                                     │
                                          dispatch 到 com.github.catvod.spider.Proxy
                                          （应用侧 12 行桩：只实现 do=ck）
                                                     │
                                        do=m3u8/do=jar/do=drive → return null
                                                     ▼
                                        NanoHTTPD 关闭连接 → "Empty reply"
                                                     ▼
                                    Media3: PlatformException(VideoError, Source error)
```

三个既有缺陷：

1. **没有真正的 HLS 代理实现**：应用侧桩只回答 `do=ck`，`do=m3u8` 直接 `null`。
2. **端口不受控**：`Proxy.set(9978)` 只写静态变量不起服务；站点侧读到的是另一份 `-1`。
3. **契约断裂**：`kernel/Spider.proxyUrl()` 生成的 `do=jar` 从未有人服务（`kernel/PATCHES.md:33`、`SiteLoader.kt:31` 都把责任推给播放器层，而播放器层没有实现）。

## 3. 服务生命周期设计（ProxyServer）

### 3.1 状态机

```
UNINIT ──init()──▶ BINDING ──bind ok──▶ READY(port=P)
                      │                    │
                      └──bind fail──────▶ FAILED(reason)
READY ──stop()──▶ STOPPED ──init()──▶ BINDING
```

对外只暴露 **两个** 只读属性：`state`、`port`（`READY` 时为真实端口，否则 `-1`）。

### 3.2 创建与启动

| 项 | 设计 |
| --- | --- |
| 创建时机 | `CatVodEngine.setConfig()` 内、`loadGuardLibs()` **之前**（保证任何 spider 调用前服务已就绪） |
| 启动成功条件 | `ServerSocket` 已 `bind` **且** accept 线程已启动（`isAlive()`）；二者缺一即 `FAILED` |
| 监听地址 | `127.0.0.1`（`InetAddress.getLoopbackAddress()`），backlog 8 —— 不监听 `0.0.0.0` |
| 端口选择 | 首选 `9978`；`BindException` 则 `new ServerSocket(0)` 取临时端口，并把**实际绑定端口**写入 `ProxyRuntime.port` |
| 冲突处理 | 只回退一次；仍失败 → `FAILED(bind)`，**不重试**（避免启动风暴），下次 `init()` 再试 |
| 停止 | `CatVodEngine.release()` / 进程结束；`stop()` 幂等：关 `ServerSocket`、中断 accept 线程、拒绝新连接 |
| 重启 | 服务随进程存活，不做热重启；`init()` 幂等（`READY` 时直接返回） |
| 未启动时行为 | `ProxyRuntime.baseUrl()` 返回 `null`；所有 URL 生成 API 抛 `ProxyUnavailableException`；**绝不**返回 `http://127.0.0.1:-1` |

### 3.3 与 guard 6678 的共存

- 两个服务**端口不同、互不代理**：6678 归 guard，9978（或临时端口）归应用。
- 应用不再依赖 6678 的 `/proxy` 行为；即使 guard 未来改端口/关服务，应用侧代理仍可用。
- 站点仍可能生成 `127.0.0.1:6678/...`：由 §7 的**窄归一化**改写到应用端口；未就绪时不改写、直接报“代理未就绪”。

## 4. 代理协议定义（首期）

```
GET /proxy?do=m3u8|segment&url=<percent-encoded>&h=<base64url headers>
```

| 字段 | 规则 |
| --- | --- |
| `do` | 仅 `m3u8`、`segment`；其它值（含 `jar`/`drive`/`danmu`）→ **`400 text/plain`** `unsupported do=xxx`，**不再 `return null`** |
| `url` | 必填；解码规则见 §4.1；非法 → `400 bad url` |
| `h` | 可选，base64url(无 padding) 的 `Key:Value\nKey:Value`；仅接受白名单头（§8），超 4 KB → `400` |
| `Range` | 仅 `segment` 处理；格式非法 → `416` |
| 超时 | 连接 5 s、整体 15 s；超时 → `504` |

### 4.1 解码规则（**踩坑修正**）

**边解边停，最多两次**：若已以 `http://`/`https://` 开头则原样返回；否则 unquote 一次再看，仍未成型才再解一次。

> 反例（本目录测试抓到）：无脑解两次会把 `?hash=ab%2Fcd` 变成 `?hash=ab/cd`，改变上游语义。测试 `test_decode_does_not_break_query_with_percent` 固定该行为。

### 4.2 统一请求/响应模型

```java
final class ProxyRequest {
  String kind;            // m3u8 | segment
  String targetUrl;       // 已解码、已校验
  Map<String,String> headers;  // 白名单过滤后
  String method;          // GET / HEAD
  String rangeHeader;     // 可空
  int timeoutMs;          // 默认 15000
  boolean expectPlaylist; // 由 kind 推导，但允许按 Content-Type 纠正
}

final class ProxyResponse {
  int status;
  String contentType;
  long contentLength;     // -1 = chunked
  Map<String,String> headers; // Content-Range / Accept-Ranges / Cache-Control
  InputStream body;       // 流式，禁止整体读入内存
}
```

## 5. HLS URI 重写设计

### 5.1 基准 URL

**以重定向后的最终 URL 为基准**（不是原始请求 URL）。跨 host 跳转（如光影子清单把分片指向 `v14.wsyzyts.vip`）必须按最终 URL 解析相对路径。

### 5.2 标签 → 代理类型映射

| 位置 | 例子 | 代理类型 |
| --- | --- | --- |
| `#EXT-X-STREAM-INF` 的下一行 | `3000k/hls/mixed.m3u8` | `do=m3u8` |
| `#EXT-X-MEDIA:…URI="…"` | `audio/en.m3u8` | `do=m3u8` |
| `#EXT-X-I-FRAME-STREAM-INF:…URI="…"` | `iframes.m3u8` | `do=m3u8` |
| `#EXT-X-RENDITION-REPORT:…URI="…"` | `../low/index.m3u8` | `do=m3u8` |
| `#EXT-X-KEY:…URI="…"` | `key.bin`（AES-128） | **`do=segment`**（二进制，不能按清单返回） |
| `#EXT-X-SESSION-KEY` / `#EXT-X-MAP:URI="init.mp4"` | fMP4 init | `do=segment` |
| `#EXT-X-PART` / `#EXT-X-PRELOAD-HINT` | LL-HLS 分片 | `do=segment` |
| 普通行 | `seg-1.ts?hash=…` | `do=segment` |

> 设计修正：初版把所有属性 URI 都按 `do=m3u8` 包装，会让播放器把 `key.bin` 当清单解析而失败。测试 `test_ext_x_key_relative` 已固定为 `do=segment`。

### 5.3 必须保持不动的部分

`#EXT-X-VERSION`、`#EXT-X-TARGETDURATION`、`#EXT-X-MEDIA-SEQUENCE`、`#EXT-X-DISCONTINUITY`、`#EXTINF` 的时长、`#EXT-X-BYTERANGE` 的数值、注释行、行序、换行风格（LF/CRLF）。

### 5.4 防嵌套

若待包装 URI 已是 `http://127.0.0.1:<appPort>/proxy`（或任意回环 + `/proxy`），**原样输出**，深度上限 1。避免 `proxy?url=proxy?url=…` 无限套娃。

### 5.5 参考实现与验证

- 参考实现：`docs/evidence/source_p2_06_3_3/tools/hls_rewrite_ref.py`（Python，仅用于验证规则，不进入构建）
- 测试：`tools/test_hls_rewrite.py` —— **27 例全通过**（`hls_rewrite_tests.txt`）
- 真实清单演练（`rewrite_demo.txt`）：

| 清单 | 大小 | 重写结果 |
| --- | --- | --- |
| 视界 master | 97 B | `variant=1` → `do=m3u8`（`3000k/hls/mixed.m3u8`） |
| 光影 master | 102 B | `variant=1` → `do=m3u8`（`2000k_1080/hls/index.m3u8`） |
| 视界 sub | 33,659 B | `segment=363`，`?hash=…` 查询串完整保留 |

## 6. 媒体流式转发设计

| 项 | 设计 |
| --- | --- |
| 缓冲 | 8–32 KB `byte[]` 循环读写；**禁止** `readAllBytes()` |
| Range | 播放器请求头原样发上游；上游 `206` → 回 `206` + `Content-Range` + `Content-Length`；上游不支持 Range（`200`）时按 `200` 全量流式 |
| Content-Type | 透传上游；缺失按扩展名兜底：`.ts→video/mp2t`、`.aac→audio/aac`、`.m4s/.mp4→video/mp4`、`.key→application/octet-stream` |
| 压缩 | 媒体**不 gzip**；清单可 gzip（但需正确设置 `Content-Encoding` 与长度） |
| 连接释放 | 客户端断开导致的写失败 → 立即关闭上游流（`try-with-resources`），不重试 |
| 并发 | 固定 8 线程池 + 32 队列；满 → `503`（附 `Retry-After: 1`） |
| 取消 | 播放器切换剧集时旧请求由写失败自然终止；单请求 15 s 超时兜底 |
| 内存上限 | 常驻 ≈ 8 × 32 KB ≈ 256 KB（不含 socket 缓冲），无缓存区 |

## 7. 代理能力与 URL 生成契约

| 能力 | 首期状态 | 说明 |
| --- | --- | --- |
| `direct` | ✅ | 直连（Dm84 mp4、Quark 直链），不经代理 |
| `hls_proxy` | ✅ 新注册 | `do=m3u8` |
| `segment_proxy` | ✅ 新注册 | `do=segment` |
| `jar_proxy` | ❌ 未注册 | `do=jar` 明确 `400`（不再静默 null） |
| `drive_proxy` | ❌ 未注册 | `do=drive` 明确 `400` |

**生成规则**：

1. 只有 `ProxyRuntime.state == READY` 且 `port > 0` 才允许生成 URL；否则抛 `ProxyUnavailableException`（调用方回落到“播放失败：代理服务未就绪”，不得伪造 URL）。
2. 生成 API 只有 `ProxyUrl.of(capability, target, headers)`；未注册能力直接抛错。
3. **禁止**无条件字符串替换 `-1`/`6678`/`9978`。

**旧 URL 兼容（窄归一化）**：仅当同时满足 ①`state==READY` ②host ∈ {`127.0.0.1`,`localhost`} ③port ∈ {`-1`,`6678`,`9978`} ④path == `/proxy` 时，把 origin 替换为应用实际端口；记录一行 `PROXY legacy_rewrite from=:6678 to=:<P> reason=site_stale_port`。未就绪 → 不改写，抛错并提示。

## 8. 安全边界

| 面 | 规则 |
| --- | --- |
| 监听 | 仅 `127.0.0.1`，不接受外部连接 |
| 上游协议 | 仅 `http`/`https`；`file:`/`content:`/`ftp:` → `400` |
| SSRF | 拒绝目标 host 为回环、`10/8`、`172.16/12`、`192.168/16`、`169.254/16`、`::1`、`metadata.google.internal`（测试已覆盖回环+元数据） |
| 请求头 | 白名单：`User-Agent`、`Referer`、`Cookie`、`Origin`、`Accept`、`Accept-Language`；其它丢弃；单头 ≤ 4 KB，总量 ≤ 8 KB |
| 日志 | 只打 `scheme://host/path`（**去掉 query 值**）；Cookie/Token 永不落日志；`h` 参数不打印 |
| Range | 只接受 `bytes=start-end`（可省略 end）；非法 → `416`；单请求单 Range |
| 放大 | 每个连接串行处理；并发上限 8；上游超时 15 s；禁止递归跟随代理 URL |
| 资源泄漏 | 所有 socket/stream 走 `try-with-resources`；`stop()` 关闭 listener 并等待线程 ≤ 2 s |

## 9. 三批实施计划（每批独立提交/测试/回滚）

### Batch A：代理服务基础设施（不解析任何清单）

- 新增 `ProxyRuntime`（state/port/capabilities）、`ProxyServer`（bind/accept/停止）、`ProxyUnavailableException`。
- `CatVodEngine.setConfig()` 启动服务（幂等），`release()` 停止。
- `/proxy` 只回 `400 unsupported do`、`400 bad url`、`503 busy` —— **此时 HLS 仍不可播**，用于单独验证生命周期。
- 测试：JVM 自测（绑定成功、9978 被占用→临时端口、未 READY 时生成 URL 抛错、未知 do 返回 400、stop 幂等）。
- 回滚：revert 该提交（无行为耦合）。

### Batch B：HLS 清单代理

- 新增 `HlsProxy.rewritePlaylist(...)`（§5 全部规则）+ `do=m3u8` 路由。
- 用本目录三份真实清单做夹具（视界 master/sub、光影 master）。
- 测试：清单重写单测（标签映射、相对/绝对、重定向基准、AES key 走 segment、防嵌套、CRLF）。
- 回滚：revert B；A 保留无副作用（`do=m3u8` 回到 400）。

### Batch C：媒体转发与真机验证

- 实现 `do=segment`：Range/206、Content-Type、chunked、超时/取消、并发上限。
- 开启窄归一化（§7）。
- 真机：视界、光影各起播一次（记录 `PLAYER init ok` + 首帧时间 + 拖动 30 s）；Dm84/玩偶回归。
- 回滚：revert C（A/B 仍可服务清单，但无媒体流）。

> 三批**不得**合并为一个提交；每批提交信息带 `P2-06-3-3-A/B/C` 前缀。

## 10. 回归矩阵

| # | 链路 | 代码依赖 | 验证方法 |
| --- | --- | --- | --- |
| 1 | Dm84 MP4 直连 | `PlayerContent.playUrl` 不经代理（`url` 为 `groupvideo.photo.qq.com`） | 播放到 20 s，`PLAYER init ok dur=0:23:49` 不变 |
| 2 | 玩偶夸克网盘 | `_playQuark*`/`pan_identity`/`QuarkTvAuth`（本方案零改动） | 未授权时仍弹二维码；授权后另测 |
| 3 | 普通站源 MP4 | 同 1 | 任取 1 站 `playerContent` 直链播放 |
| 4 | 详情回源 | `aggregate_search_coordinator.detailArgsOf` | 聚合搜索→点海报→`AGG detail … ok=true` |
| 5 | 站源 JAR 下载与 MD5 | `CatVodEngine.ensureJar`（不涉及代理） | 冷启动后 `spider.jar` 大小/哈希不变 |
| 6 | `SpiderTaskScheduler` | 并发 6/9 s/15 s（零改动） | 10 轮搜索 `keys=[]`、无同 key 并发 |
| 7 | 搜索协调器 | `SourceSearchStatus`（零改动） | `AGG summary src=8 isolated=2 unhealthy=0` |
| 8 | 健康度与持久化 | `source_health`（零改动） | 重启后 `AGG health restore ok` |
| 9 | 折叠屏播放器布局 | `player_page`/`navigation_dock`（零改动） | 展开/折叠各播一次，比例正常 |
| 10 | 导航栏 | `navigation_dock.dart`（零改动） | 首页/搜索/我的 切换正常 |

## 11. 风险与回滚

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| R1 站点仍用 6678 且依赖 guard 的 `do=jar` | 该站播放仍失败（与现状一致，无回退） | 不在本期接管 `jar`；记录 `400 unsupported do=jar` 便于后续排期 |
| R2 9978 被其它应用占用 | 端口漂移 | 回退临时端口 + 归一化读运行时端口 |
| R3 AES-128 密钥被当清单 | 播放失败 | 属性 URI 分类（§5.2），测试固定 |
| R4 LL-HLS `PRELOAD-HINT` | 低延迟直播异常 | 按 segment 代理；播放器重试即可 |
| R5 大分片 OOM | 崩溃 | 流式 + 无缓存（§6） |
| R6 播放器重试风暴 | 线程/连接堆积 | 8 线程 + 32 队列 + 503 |
| R7 端口暴露 | 局域网可访问 | 只绑回环 |

**回滚**：三批各自独立提交，任一可单独 revert；Batch C 另有编译期开关 `PROXY_HLS_ENABLED`（默认 true，回滚时置 false 即回到 Batch B 行为）。

## 12. 结论状态清单

| 项 | 状态 |
| --- | --- |
| 服务生命周期设计（绑定即就绪、端口回退、停止） | **PASS**（设计 + 参考测试） |
| 能力注册与 URL 生成保护（4 例） | **PASS**（`hls_rewrite_tests.txt` 27/27） |
| HLS 标签映射与 URI 绝对化（含 EXT-X-KEY/MAP/MEDIA/I-FRAME） | **PASS**（单测 + 真实清单演练） |
| 解码规则（防二次解码破坏 query） | **PASS**（回归测试固定） |
| 媒体流式/Range/206 | **PARTIAL**（仅设计，未实现） |
| 安全边界（协议白名单/SSRF/头白名单） | **PARTIAL**（SSRF 与协议有测试；头白名单仅设计） |
| 真机视界/光影起播 | **NOT_TESTED**（设计阶段禁止改代码/重建 APK） |
| guard 6678 的 `do=jar` 兼容 | **BLOCKED**（不在本期范围，需单独排期） |
| 现有 8 源与网盘回归 | **NOT_TESTED**（未改动生产代码） |

---

### 证据索引（`docs/evidence/source_p2_06_3_3/`）

| 文件 | 内容 |
| --- | --- |
| `baseline.txt` | HEAD/分支/工作区/APK SHA/设备/端口/9978 探测 |
| `hls_rewrite_ref.py` | 参考实现（重写 + 能力契约 + 解码规则） |
| `test_hls_rewrite.py` | 27 例设计验证测试 |
| `hls_rewrite_tests.txt` | 测试输出（27 passed） |
| `rewrite_demo.txt` | 三份真实清单的重写统计与首行样例 |
| `sj_master.m3u8` / `sj_sub.m3u8` / `gy_master.m3u8` | 设备侧抓取的真实清单夹具 |
| `sj_master.rewritten.m3u8` / `sj_sub.rewritten.m3u8` / `gy_master.rewritten.m3u8` | 重写产物（可直接 diff 观察） |
| `tools/run_rewrite_demo.py` | 生成上述产物的脚本 |
