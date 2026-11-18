# 订阅与站源引擎对标（MarcoMovie vs MAZHA）

## 1. MarcoMovie 实现

| 能力 | 实现与证据 |
|------|-----------|
| 配置库/身份 | `ConfigLibrary.java`：`identity(String origin, String raw)`（:47）对 `origin + raw` 生成稳定身份；`hash(raw)`（:79）；`remove(String id)`（:108）；`rememberIfAbsent(raw, origin, name, selected)`（:134）；`isLocalFileOrigin`（:43） |
| 多引擎分发 | `SourceController`（74 KB）+ `SourceEngine` + `QueuedSourceEngine` + `SourceGate` + `SingleFlight` |
| CMS/JSON | `Cms.java`（125 KB）、`JsonCmsEngine`、`HttpT4Engine` |
| 脚本引擎 | `JsEngine`（79 KB，QuickJS，资产在 `assets/js-host/`：`catvod.mjs`、`cat-lib.mjs`、`cheerio-bridge.mjs`、`jsonpath.mjs`、`lodash-shim.mjs`、`http-shim.mjs`）、`DrpyEngine`（DRPY）、`CatPawEngine`、`CspEngine`（69 KB，CSP jar） |
| Python | `assets/python-host/`：`skulpt.min.js` + `skulpt-stdlib.js` + `parser.js` + `spider.js` + 编译模块 `compiled-modules.js`（917 KB） |
| Emby | `EmbyEngine` + `EmbyChecks` |
| 搜索调度 | `SearchCoordinator.java`：`baseThreads = 6`（:32），`configureThreads` 夹在 `2..6`（:89）；**两套线程池**：`NETWORK`（:36）与 `HTTP_NETWORK`（:50），注释说明宿主可取消的 HTTP 请求与「可能不响应中断/超时」的原生插件分池（:48-49）；状态枚举含 `TIMEOUT`（:14） |
| 搜索变体/拼音 | `SearchVariants`、`PhoneticSearchIndex`、`PinyinKeyboardModel`（本地拼音词典，`assets/search/`） |

## 2. MAZHA 现状

| 能力 | MAZHA | 状态 |
|------|-------|------|
| 订阅抓取/递归 | `lib/config/subscription_crawl.dart`（`SubscriptionCrawler`，深 2、节点 12、25s 预算、节点日志、index 语义） | **已具备且更强**（真机验证 8 节点/672 站） |
| 当前源隔离 | `lib/providers/catvod_providers.dart` 的 `ActiveSourceController`（generation、switching/loading/ready/failed） | **已具备**（B2 新增，真机验证） |
| 内核执行 | Java `CatVodEngine` + `SpiderTaskScheduler`（并发 6、taskId、取消、abandoned 语义） | **已具备**（B 阶段完成） |
| 脚本运行时 | 仅 `csp_*`（Java jar）与 `js_*`/`.js`（内核 JS 线程） | **缺失 DRPY3 / Python / CatPaw 独立运行时** |
| 配置身份 | `lib/config/config_fingerprint.dart`（`canonicalJson` 指纹） | **已具备**（用于合并去重） |
| 全局搜索 | `AggregateSearchCoordinator`（并发 6、单源 20s、总 45s、取消下传、`AGG summary` 诊断） | **已具备**（比 MarcoMovie 的诊断更强） |
| 站点能力声明 | 仅 `TvBoxSite.searchable/quickSearch/filterable` | **不完整** |

## 3. 结论

- **值得引入（P1）**：`ConfigLibrary.identity(origin, raw)` 的「来源+原文」双因子身份，用于跨设备同步与删除墓碑（MAZHA 当前只有内容指纹）。
- **值得引入（P2）**：`SearchCoordinator` 的**双池隔离**思路（可取消的 HTTP vs 可能不响应中断的原生插件）——MAZHA 目前只有一个 6 线程调度器，第三方 spider 不响应中断时会长期占槽（B 阶段已用 `pending=1` 暴露该问题）。
- **不值得引入**：CatPaw / Skulpt Python 运行时（体积大、与 MAZHA 现有 jar 生态重叠）。
- **可以借鉴但需自研**：DRPY3 运行时（MAZHA 缺，且 `dr_兔小贝` 这类 `api` 直接写 js 地址的源已在真机出现）。
