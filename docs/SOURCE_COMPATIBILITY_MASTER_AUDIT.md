# M3CatVod 全站 TVBox 站源兼容性总审计（SOURCE-AUDIT-01 · 准备阶段）

> 阶段范围：**只读**。本文件是审计准备稿：把可核实的运行时事实、订阅解析链路、判定口径与取证方法固定下来，逐站矩阵保留骨架，待正式执行阶段用真实运行证据填充。
> 判定纪律：没有实际运行证据一律 **NOT_TESTED**，不得用"配置解析成功""编译通过""站源数量"冒充功能完成。

## 1. 订阅与站点计数的实测事实

| 项 | 实测值 | 证据 |
| --- | --- | --- |
| 当前生效订阅 | `http://www.xn--sss604efuw.cc/tv` | `FlutterSharedPreferences.xml` 的 `flutter.subscription_active`；`flutter.subscription_urls` 只有这一条；健康记录 `{...:{ok:true,at:1794221975136}}` |
| 订阅类型 | URL（`kind=url`，长度 31） | `source_03_b.log`：`SOURCE_03_B subscription.read len=31 kind=url` |
| 站点总数 | **48** | `source_03_b.log`：`SOURCE_03_B site.initialize sites=48 lives=6 parses=0` |
| 直播类 | **6** | 同上 `lives=6` |
| 解析线路 | **0** | 同上 `parses=0` |
| 已禁用站点 | 0 | `flutter.site_disabled = ["seed"]`（仅列表前缀标记，无实际禁用项） |

### 1.1 该订阅的真实形态

`http://www.xn--sss604efuw.cc/tv` 返回的是 **HTML 导航页**，不是 TVBox JSON。解析链（`lib/catvod/catvod_repository.dart:129` `parse()`）：

1. 直接贴 JSON（`{` 开头）→ 本地解析；
2. 抓取配置地址（`_getText`，UA `okhttp/3.15`，`catvod_repository.dart:392`）；
3. 正文不是 JSON → `extractLinks(body, baseUrl:)` 抽取页面链接，按"像配置的程度"排序，逐个抓取并 `TvBoxConfig` 试解析，取第一个 `isValid` 的；
4. 成功后把 `sourceUrl` 记进 `ParsedConfig`，再由 `applyConfig` 交给内核（`catvod_repository.dart:188`），内核 `setConfig(kernelJson, spider: config.spider)`。

**取证缺口（BLOCKED）**：48 个站点实际来自导航页里的哪一条链接，本轮没有拿到确证。主机侧复现失败：

| 候选链接 | 主机结果 |
| --- | --- |
| `https://cdn09022024.gitlink.org.cn/api/v1/repos/xxxooo/in/raw/in.bmp` | HTTP 404 |
| `http://cdn.qiaoji8.com/tvbox.json` | DNS 解析失败（域名已不可用） |
| `https://gh-proxy.net/https://raw.githubusercontent.com/yoursmile66/TVBox/refs/heads/main/XC.json` | 返回 JS 反爬跳转页，`sites=0` |
| 导航页内 42 条链接逐条试抓（含 `okhttp/3.15` UA） | 无一条命中 `"sites"` |

同一导航页在不同 UA 下长度不同（默认 UA 12,486 字节 / `okhttp/3.15` 19,951 字节），说明内容对客户端敏感；设备侧能解析出 48 站，主机侧不能。**不臆造 key/type/api/ext**。

## 2. 站源类型模型（TVBox 约定 + 本仓实现）

本站 `TvBoxSite`（`lib/config/tvbox_config.dart:84` 起）字段：`key / name / type / api / ext / searchable / quickSearch / filterable / playerType`，其中 `canSearch => searchable == 1`、`isSpiderSite => api.startsWith('csp_') || api.startsWith('js_')`。

| type | 含义 | 处理位置 | 运行依赖 |
| --- | --- | --- | --- |
| 0 | XML 站（cms10 接口） | Dart 侧直接 HTTP + XML 解析 | 无原生依赖 |
| 1 | JSON 站（cms10 接口） | Dart 侧直接 HTTP + JSON 解析 | 无原生依赖 |
| 3 | **内置 Spider 站**（`csp_XXX` / `js_XXX`） | `CatVodEngine` + `DexClassLoader` | 订阅 jar / 内置 fallback、gao |
| 4 | **JS 站**（脚本源） | `JsSpider`（QuickJS） | `kernel-quickjs` + `libquickjs.so` |
| 直播（`lives`） | 频道列表（m3u/txt/json） | Dart 侧直播数据模型 | 无原生依赖 |
| 网盘/工具 | 玩偶哥哥一类网盘点播、夸克直链 | `catvod_repository` + Quark 授权链 | QuarkTvAuth（本阶段不动） |

判定口径：**不能把 48 站一律当普通影视站**——直播 6 条、解析 0 条已经说明结构异构。

## 3. 逐站能力矩阵（骨架，待执行阶段填充）

每条站源按同一张表登记。**当前 46 条未取证明细的行一律 NOT_TESTED**，只有两条基准站有真实证据。

| # | key | name | type | api / ext | jar / spider | 初始化 | 首页 | 分类 | 搜索 | 快搜 | 详情 | 选集 | 播放 | 特殊能力 | 结论 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `Dm84` | 巴士｜动漫 | 1（JSON） | 见运行时日志 `media.resolve` | 无 | PASS | PASS | PASS | NOT_TESTED | NOT_TESTED | PASS | PASS | PASS | — | **基准站：全流程 PASS** |
| 2 | 玩偶哥哥 | 玩偶哥哥 | 网盘/4 | Quark 授权链 | 无 | PASS | PASS | PASS | NOT_TESTED | NOT_TESTED | PASS | PASS | PASS | 网盘点播 PASS | **基准站：网盘链路 PASS** |
| 3–48 | 待提取 | 待提取 | 待提取 | 待提取 | 待提取 | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED |

### 3.1 状态定义

| 状态 | 含义 |
| --- | --- |
| PASS | 真机实测成功，有日志/截图/原始请求为证 |
| PARTIAL | 部分可用（如只有首页、只有部分分类、只有部分剧集能播） |
| BLOCKED | 受外部条件限制无法测（域名失效、需要账号、需要授权、网络不可达） |
| FAIL | 实测失败，且能定位失败点 |
| NOT_TESTED | 尚未测（默认状态，不得升级为 PASS 除非有证据） |
| NOT_APPLICABLE | 该能力对该类型不适用（如直播站没有选集） |

### 3.2 取证方法（执行阶段照此跑）

1. **站点明细提取**（本机已具备 root，`adb shell su -c` 可用）：
   - 抓解析期日志：`su -c 'logcat -c'` → 应用内下拉刷新订阅 → `su -c 'logcat -d | grep -E "SOURCE_03_B|ROUTEOBS"'`；
   - 若仍只有计数，则订阅解析后比对 `FlutterSharedPreferences.xml` 与站点表快照；
   - 兜底：用 `su` 拉 `files/catvod/*.jar` 与页面缓存，配合导航页链接逐一探测（记录 UA、状态码、字节数）。
2. **逐站能力**：对每个 site 依次执行 `init → home → category → search → detail → player`，每条记录耗时、返回条数、首条 URL 主机名；PASS 必须附一次真实播放起播。
3. **失败归类**：按第 5 节 A–I 分类打标签，同一现象归一类，禁止一 site 一补丁。

## 4. 运行时兼容结论（详见 `SOURCE_RUNTIME_COMPATIBILITY.md`）

- Dart 侧只有一条原生出口：`lib/catvod/catvod_api.dart` → `MethodChannel('com.m3catvod/catvod')`，方法 `init / home / bestSite / category / detail / search / sniff / player / dispose`。
- 超时：连接 8000 ms、读取 15000 ms（`lib/config/app_config.dart:19-20`），搜索另有 20000 ms（`:23`）。
- Java Spider：`CatVodEngine` 用 `DexClassLoader` 加载订阅 `spider` jar，按 `csp_XXX` 反射 `com.github.catvod.spider.XXX`；内置 `fallback.jar`（670 KB）与 `gao.jar`（261 KB）作为备用 loader。
- JS Spider：`JsSpider` 跑在 `quickjs-android 1.4.6` 上，`QuickJS.createRuntime()` 与线程绑定；宿主注入 `pd / pdfh / pdfa / pdfl` 四个 DOM 函数（jsoup 实现），未实现的 CSS 选择器**显式抛错**。
- 依赖：gson 2.14.0、guava 33.7.2-android、jsoup 1.23.2、okhttp 5.5.0、smbj 0.15.0、sardine-android 0.9、desugar_jdk_libs_nio 2.1.5。

**当前判断**：`CatVodEngine` 已具备"Java Spider + JS Spider + 直连接口站"三类运行时，架构上足以承载全站兼容；缺的是**逐站证据**与**公共缺陷修复**，不是推倒重来。

## 5. 公共问题分类与"一次修复多站受益"候选

| 类 | 现象 | 可能根因 | 一次修复多站受益 |
| --- | --- | --- | --- |
| A 订阅配置 | 站点表不完整、链接失效 | 导航页换域名、JSON 被反爬替换 | 解析链加"多候选并行探测 + 失败回退" |
| B Spider 缺失 | `csp_XXX` 找不到类 | 订阅 jar 未下载/版本不匹配 | `installSpiderJar` 下载失败降级到内置 fallback |
| C Java 运行环境 | `NoClassDefFoundError`、Looper 崩溃 | DexClassLoader 缺依赖、spider 需主线程 Looper | 统一 `spiderThread` + 依赖白名单注入 |
| D JS 宿主 API | `pdfh` 抛错、选择器不支持 | jsoup 语法差异、缺 `pdfl` 分支 | 补全 CSS 选择器语义即可恢复整类 JS 站 |
| E 网络/请求头 | 403、302 到验证页 | UA/Referer/Cookie 缺失、TLS 指纹 | 统一请求头注入 + 重定向策略 |
| F 站点自身失效 | 域名死、接口 500 | 上游关站 | 无法修复，标 BLOCKED/FAIL 并给替代 |
| G 详情/选集/播放适配 | 详情有数据但选集空、播放地址为空 | `vod_play_from/url` 分隔符、`#` 槽位解析 | 解析器统一容错（`catvod_models.dart` 已做过一轮） |
| H 网盘/授权 | 夸克直链 401/403 | 授权过期、风控 | 保留 `quark:file:<fid>` 身份、只刷新直链 |
| I 其他 | 编码、gzip、分页 | — | — |

## 6. 全站聚合搜索的前置条件（详见 `SOURCE_AGGREGATION_SEARCH_PLAN.md`）

现有模型已具备：站点表（含 `searchable/quickSearch`）、单站 `search` 通道、20 s 搜索超时。
缺：并发调度与单站隔离、增量结果回传、去重、来源身份透传（`siteKey + vodId + flag + episodeId`）。

## 7. 十个问题的当前答案

1. **48 站有多少真正可用？** 只有 2 条基准站有实测证据（巴士动漫、玩偶哥哥）。其余 46 条 NOT_TESTED——本轮不具备逐站取证条件。
2. **多少能搜索？** 未测。代码层 `search` 通道对全部 48 站开放，但"能搜"必须有返回结果证据。
3. **多少能详情+选集？** 同上，未测。
4. **多少能真正播放？** 2 条基准站 PASS（巴士动漫直链播放、玩偶哥哥网盘播放）。
5. **哪些只是缺公共运行环境？** 待执行阶段用 A–I 归类后回答；当前可预期的公共项是 D（JS 宿主选择器）与 E（请求头/重定向）。
6. **哪些需要单独适配？** 待定；直播 6 条与网盘类按不同类型单独适配。
7. **哪些已失效？** 未测。已知 `cdn.qiaoji8.com` 已 DNS 失效（订阅候选之一）。
8. **`CatVodEngine` 是否够用？** 架构够用：Java Spider（DexClassLoader）、JS Spider（QuickJS）、直连接口站三条路径齐备，且已内置 fallback/gao 两个备用 jar。
9. **聚合搜索缺什么？** 并发调度、单站超时隔离、增量返回、去重、来源身份透传。
10. **如何不破坏巴士/玩偶/夸克迁移？** 只用"新增旁路"方式加能力：不动 `catvod_repository` 现有播放/历史/授权路径，聚合搜索走独立调度层，逐站修复以公共层为主、单站补丁需单独评审。

## 8. 本阶段未做的事（按任务书要求）

- 未修改任何生产代码、订阅、用户数据；未删除/替换站源。
- 未触碰 FongMi/CatVod 播放内核、QuarkTvAuth、玩偶授权、直链刷新、历史身份。
- 未改播放器、液态导航与折叠屏逻辑。
- 未升级依赖、未引入第三方 Spider。
- 未进入修复阶段，未开始聚合搜索开发。
