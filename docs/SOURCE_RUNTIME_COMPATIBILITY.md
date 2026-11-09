# 站源运行时兼容性（Java / JS Spider）

> 依据：本仓源码（行号为当前 `main`）。所有结论均可按文件路径复核；未实测的项明确标注。

## 1. 调用链总览

```
Flutter (Dart)
  lib/catvod/catvod_api.dart
    MethodChannel('com.m3catvod/catvod')
      ├─ init(dir, connectTimeoutMs=8000, readTimeoutMs=15000)
      ├─ setConfig(configJson, spider)     ← 站点表 + spider jar 地址
      ├─ home(site) / category(site, tid, page, extend)
      ├─ detail(site, vodId) / search(site, keyword, quick)
      ├─ player(site, flag, id, urls) / sniff(url, ...) / dispose(site)
      ▼
android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt   （MethodChannel 实现，runAsync 分发）
      ▼
android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java （单例宿主）
      ├─ DexClassLoader：订阅 jar（csp_XXX）/ fallback.jar / gao.jar
      ├─ spiderThread（HandlerThread，必须带 Looper）
      └─ JsSpider（type 3）：QuickJS + jsoup 宿主函数
```

旁路（非生产链路）：`android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt` 只做站点路由测算，注释明确「不做任何网络请求、不创建 Spider」，不参与播放。

## 2. Java Spider 加载

| 环节 | 实现 | 位置 |
| --- | --- | --- |
| 加载器 | `DexClassLoader`（每份 jar 一个 loader） | `CatVodEngine.java:78-83` |
| 订阅 jar | `installSpiderJar(spider)`，`setConfig` 时调用，重复地址不重复下载 | `CatVodEngine.java:213-218` |
| 内置备用 1 | `assets/spiders/fallback.jar`（670 KB）→ `fallbackLoader`，对付加固包 | `CatVodEngine.java:81,203` |
| 内置备用 2 | `assets/spiders/gao.jar`（261 KB）→ `gaoLoader`，内含可用的 Wogg | `CatVodEngine.java:82-83,204` |
| 类名映射 | `api` 前缀 `csp_XXX` → `com.github.catvod.spider.XXX` | `CatVodEngine.java:36` 注释与反射逻辑 |
| 实例缓存 | `Map<String, Spider> spiders`（`ConcurrentHashMap`） | `CatVodEngine.java:59` |
| 线程约束 | `HandlerThread("spider")` + `Handler`，spider 必须在带 Looper 的线程跑 | `CatVodEngine.java:66-73` |
| 硬超时 | 独立线程池包裹调用，超时中断并记日志 | `CatVodEngine.java:61` |
| 诊断 | `spiderLoaderOf(key)` 返回真实类名 + ClassLoader，未实例化返回 `none` | `CatVodEngine.java:139-146` |
| 初始化副作用 | 建 `cacheDir` 下 `tv` 数据库（jar 里 `Init.init` 会 `openOrCreateDatabase("tv")`）；设置 `http.agent` 系统属性 | `CatVodEngine.java:164-190` |

**结论**：Java Spider 具备完整的 加载 → 实例化 → 缓存 → 超时 → 诊断 闭环。缺的不是机制，而是每个 jar 的实际可用性证据。

## 3. JS Spider（type 4）

| 环节 | 实现 | 位置 |
| --- | --- | --- |
| 宿主 | `JsSpider extends Spider`，架在 `quickjs-android 1.4.6`（自带 `libquickjs.so`） | `android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:28-41` |
| 线程 | `QuickJS.createRuntime()` 绑定创建线程，所有 JS 调用排到该 worker | `JsSpider.java:51-72` |
| DOM 解析 | jsoup 实现 `pd / pdfh / pdfa / pdfl`，规则语法与 TVBox 一致 | `android/catvod/src/main/java/com/github/catvod/js/Function.java:20-34` |
| 失败策略 | 未实现的 CSS 选择器**显式抛错**，不静默返回空 | `JsSpider.java:39` |

宿主函数签名（`Function.java`）：

| 函数 | 签名 | 用途 |
| --- | --- | --- |
| `pd` | `pd(html, rule, urlKey)` | 取属性值（含 `Url:` 前缀、`Text:` 等规则） |
| `pdfh` | `pdfh(html, rule)` | 取单个节点文本/属性 |
| `pdfa` | `pdfa(html, rule)` | 取节点列表（数组） |
| `pdfl` | `pdfl(html, rule, ...)` | 取列表的多个字段 |

> 影响面：JS 类站源的搜索/详情/选集全部依赖这四个函数。任何一条规则语法不兼容，都会让该类站点整体失败 —— 这是最典型的"一次修复多站受益"点。

## 4. 超时与异常

| 参数 | 值 | 来源 |
| --- | --- | --- |
| Spider 连接超时 | 8000 ms | `lib/config/app_config.dart:19` |
| Spider 读取超时 | 15000 ms | `lib/config/app_config.dart:20` |
| 搜索超时 | 20000 ms | `lib/config/app_config.dart:23` |
| 内核硬超时 | 线程池 + 超时中断（引擎内） | `CatVodEngine.java:61` |
| JSON 解码 | `decodeKernelJson` 仅去 BOM/空白 | `lib/catvod/catvod_api.dart` |

## 5. 依赖与模块

| 模块 | 作用 |
| --- | --- |
| `:app` | Flutter 壳 + `CatVodBridge` + `java.srcDir("../catvod/src/main/java")` |
| `:kernel` | 上游 catvod 业务内核源码（namespace `com.github.catvod.crawler`） |
| `:kernel-quickjs` | QuickJS 运行时（`runtime-release.aar` 1.2 MB + `wrapper-java.jar`） |
| `:kernel-vod` | 点播内核 |
| `:adapter` | 适配层 |

运行期依赖（`android/app/build.gradle.kts`）：gson 2.14.0、guava 33.7.2-android、jsoup 1.23.2、okhttp 5.5.0、smbj 0.15.0、sardine-android 0.9、quickjs-android 1.4.6、`desugar_jdk_libs_nio 2.1.5`（NIO 脱糖是 C6 硬要求）。

jar 资产：`assets/spiders/fallback.jar` 670 KB、`gao.jar` 261 KB、`kernel-test/spider.jar` 2 KB；`android/catvod/libs/catvod-api.jar`、`quickjs-api.jar`。

## 6. 公共兼容问题（按影响面排序）

| 优先级 | 问题 | 影响 | 修复层级 |
| --- | --- | --- | --- |
| P0 | JS 规则的 CSS 选择器覆盖不全 | 所有 type 4 站源 | `Function.java`（宿主） |
| P0 | 订阅导航页候选链接探测失败即整体失败 | 全部站源 | `catvod_repository.parse()` |
| P1 | spider jar 下载失败无降级 | type 3 站源 | `CatVodEngine.installSpiderJar` |
| P1 | 请求头/Referer 缺失导致 403 | 部分接口站 | 统一 `_getText` 头注入 |
| P2 | 站点 ext 透传格式差异（`{"json":"…"}`） | 个别 spider | `setConfig` 原样透传（现状已正确，需回归） |
| P2 | 直播 6 条与其他类型混在同一站点表 | 聚合搜索误入直播 | 聚合层按 type 过滤 |

## 7. 未验证项

- 每个内置 jar 实际包含哪些 spider 类、能否实例化：**NOT_TESTED**（需执行阶段用 `spiderLoaderOf` + 反射枚举）。
- JS 站数量与分布：**NOT_TESTED**（缺站点明细）。
- 直播 6 条的具体数据源：**NOT_TESTED**。

## 10. 执行阶段实测（2026-11-09，基线 `3be2778`）

### 10.1 真实调用链（含探针）

```
Flutter: CatVodApi.init/subscription → MethodChannel('com.m3catvod/catvod')
  → CatVodBridge (android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt)
    → CatVodEngine.get() 单例 (android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java)
       ├─ installSpiderJar(config.spider)     ← P0 缺陷：整串 URL 含 ;md5; → 404
       ├─ installFallbackJar()  assets/spiders/fallback.jar (685,819 B)
       ├─ installGaoJar()       assets/spiders/gao.jar       (266,777 B)
       ├─ loadClass(csp_X) → 宿主 classpath → dexLoader → gaoLoader → fallbackLoader
       │                     （:938-959 多候选：X / X+Guard / csp_X）
       └─ probeSites()  :309  homeContent 8 s → detailContent 8 s（玩偶 + playerContent 12 s）
```

### 10.2 jar 安装失败（实测日志）

```
W M3CatVod: spider jar failed: https://xiuxiu-pro-new.meitudata.com/posters/937f5abf…jpg;md5;9d5f341a…
  -> java.io.IOException: HTTP 404
```

- 原因：`installSpiderJar` 未解析 `;md5;<hash>`，`new URL()` 把后缀算进路径；方法内也没有 md5 校验。
- 结果：`dexLoader == null`，异常栈里的 `DexPathList` 只剩 `fallback-spider.jar`。
- 交叉验证：去掉后缀请求同一 URL → HTTP 200，Content-Length 1,411,181。
- 设备残留 `spider.jar` 1,399,753 B / md5 `10e816e12a91e021ca809ca07f58762d`（≠ 配置声明的 `9d5f341a…`），属历史文件，不被当前流程更新。

### 10.3 订阅 jar 结构（加固壳）

| 条目 | 大小 |
| --- | --- |
| `classes.dex` | 36,972 B |
| `assets/ftyguard_v7.so` | 81,520 B |
| `assets/ftyguard_v8.so` | 102,440 B |
| `assets/ftyshinidie.guard` | 1,279,849 B |

- dex 内含 52 个 `com/github/catvod/spider/*` 类，**均无 `csp_` 前缀**（`AppSxGuard`、`AllliveGuard`、`BiliGuard`、`BpanSoGuard`、`AiDjGuard` …）。
- 说明类名解析（剥前缀 + 多候选）不是缺陷来源；缺的是"把 jar 装上"。

### 10.4 类别名与回退

日志示例：`ALIAS com.github.catvod.spider.WoGG -> com.github.catvod.spider.Wogg (gao)`。
→ 玩偶这类站点走的是 `gao.jar` 里的非加固实现，因此在 jar 未加载的情况下仍能工作，这也解释了"24 站能实例化"的分布。

### 10.5 运行时层结论

| 层 | 状态 | 证据 |
| --- | --- | --- |
| DexClassLoader / jar 安装 | **FAIL（公共）** | 上述 404 行；17 站缺类 |
| 类名解析（csp_ 前缀/别名） | PASS | `:938-959` 多候选 + ALIAS 日志 |
| QuickJS 宿主 `pd/pdfh/pdfa/pdfl` | NOT_TESTED | 3 条 JS 源未进探针 |
| 超时与隔离 | PARTIAL | 每站 8 s 硬超时生效（4 站按预期超时），但无并发编排 |
| fallback/gao 覆盖 | PARTIAL | 覆盖 24 站可实例化，其中 20 站首页为空 |

## 11. P0 修复实现（SOURCE-P0-01）

`installSpiderJar` 现在是四段式：

1. **解析**：`SpiderJarSpec.parse(raw)` 拆出真实 URL 与期望 MD5（无 `;md5;` 为旧格式，`md5=null`）；非法输入直接拒绝并记录原因。
2. **下载**：只请求真实 URL，写 `spider.jar.download`，写完 `flush + fd.sync`；非 2xx 抛 `IOException("HTTP <code>")`。
3. **校验**：`SpiderJarSpec.md5Of` 流式计算，比较失败 → `spider jar md5 mismatch` 日志 + 删除临时文件 + **保留旧 jar 与旧 loader**。
4. **安装/回滚**：旧 jar 改名 `.bak` → 换入新文件 → 建 `DexClassLoader` 并跑 `Init`/context 注入；任一步失败则删新文件、还原 `.bak`、恢复 `dexLoader` 与 `spiderRef`，并打 `spider jar failed: …`。

真机结果：`spider jar ready: url=… md5=9d5f341a… actual=9d5f341a… size=1411181 bytes`，缺类站从 17 降到 0。

## 12. P1-01 运行期结论（SOURCE-P1-01）

### 12.1 探针口径限制

`probeSites()` 用 `countVodIds` 只统计 `"vod_id"`（`CatVodEngine.java:378-389`）：

```java
String home = withTimeout(() -> spider.homeContent(true), 8);
int ids = countVodIds(home);
```

因此 `ids=0` 无法区分三种情况：①只返回 `{"class":[…]}` 分类；②返回空列表；③上游真的没内容。探针也不记录 `homeContent` 的返回长度与是否含 `"class"` 键，**这是口径限制而非站源缺陷**。P1-01 中 6 个站点因此只能定到 BLOCKED。

### 12.2 三类运行期异常（实测原文）

| 类型 | 站点 | 原文 | 说明 |
| --- | --- | --- | --- |
| 上游超时 | 剧圈/文采/奥特/立播 | `IllegalStateException: 源站 8 秒没有响应（站点可能已宕机或换域名）` | `withTimeout` 硬超时抛出；属外部不可达，不是运行时缺陷 |
| 单站空配置 | cc | `NullPointerException: Attempt to read from field 'java.util.LinkedHashMap com.github.catvod.spider.merge.j.a.h' on a null object reference in method 'String com.github.catvod.spider.XPath.homeContent(boolean)'` | `XPath` 系列 Spider 依赖一个由 `ext` 初始化的配置对象，该对象为 null。与宿主无关 |
| 基类版本差异 | 糯米 | `NoSuchMethodError: No super method init(Landroid/content/Context;)V in class Lcom/github/catvod/crawler/Spider; … declaration of 'com.github.catvod.crawler.Spider' appears in /data/app/…/base.apk` | 该站 class 按含单参 `init(Context)` 的 Spider 基类编译，宿主基类只有 `init(Context,String)`。属**单站兼容**，需要适配层（反射兜底调用两参版本） |

### 12.3 详情返回的空壳形态

| 形态 | 实例 | 判读 |
| --- | --- | --- |
| 空列表 JSON | 奶酪：`{"code":1,"msg":"数据列表","page":1,"pagecount":0,"limit":"20","total":0,"list":[]}`（79 B） | 首页有条目、详情 `list` 为空 → 详情无效 |
| 返回空串 | seed（0 B） | 该类需单独标记，不得计为通过 |
| 空壳 11 B | 点我切源 | 详情不足以构成播放 |
| 有列表但无播放源 | 吃瓜（体育直播）：`"vod_play_from":"","vod_play_url":""` | 有赛程无播放地址，需当时段 |

### 12.4 运行时层状态更新

| 层 | 状态 | 依据 |
| --- | --- | --- |
| jar 加载与 MD5 校验 | PASS（P0 修复后） | `spider jar ready` … `actual=9d5f341a…` |
| 类名解析与别名 | PASS | 42/48 可实例化，缺类 0 |
| 每次调用隔离（8 s 硬超时） | PASS | 4 站按预期超时且不影响其它站点 |
| 探针可观测性 | **PARTIAL（口径限制）** | 只统计 `vod_id`，缺 `class`/长度记录 |
| Spider 基类兼容 | **PARTIAL** | 糯米证明存在"更高版本基类"的站点 |
| 并发/限流编排 | NOT_APPLICABLE（当前串行探针） | 聚合阶段才需要 |

### 12.5 结论

P0 修复后，**运行期已无公共缺陷**；剩余问题全部落在①上游不可达（4）、②单站实现（2）、③详情空壳（4）、④网盘未登录（4）、⑤探针口径（6）。下一阶段若要做聚合或分类/搜索探针，第一件事是把探针口径升级（记录返回长度、`class` 键、异常类型），而不是继续修站源。

## 13. 探针实现（SOURCE-P1-02 升级后）

### 13.1 阶段与超时

`CatVodEngine.probeSites()` 逐站串行跑 7 个阶段，每个阶段独立记录、独立超时，
**任一阶段失败不中断**：

| 阶段 | 调用 | 超时 |
| --- | --- | --- |
| `instantiate` | `engine.spider(key)`（含 ext 注入） | 由 `withTimeout` 包裹 |
| `init` | 与实例化同一调用 | 同上 |
| `home` | `spider.homeContent(true)` | 8 s |
| `category` | `spider.categoryContent(tid, "1", true, {})` | 8 s |
| `search` | `spider.searchContent(vodName, true, "1")` | 8 s |
| `detail` | `spider.detailContent([vodId])` | 8 s |
| `player` | `spider.playerContent(flag, vodId, [])` | 10 s |

参数来源都是**站点自己的数据**，不造假参数：

- `tid` 取该站首页第一个 `class[].type_id`；
- 关键词取该站首页（或分类第一页）第一条 `vod_name`；
- 首页只返回 `class` 时，`detail/player` 的数据源回退到分类第一页。

取不到就记 `NOT_APPLICABLE` 并写原因，不制造"站点失败"。

### 13.2 日志格式

```
PROBE {"site_key":"…","stage":"home","status":"PARTIAL",…,"note":"仅返回分类（1 个），无 vod_id",…}
PROBE_SUMMARY tested=48 pass=25 partial=13 blocked=5 fail=5 elapsed_ms=283090
```

- 一行一条，`PROBE ` 前缀 + 单行 JSON，便于 `grep`/`jq` 直接处理。
- 字段见 `docs/SOURCE_P1_02_PROBE_UPGRADE.md` §2.2；`raw_preview` 与
  `exception_message` 各截 220 字符。
- 敏感信息（`token/cookie/auth/password/key/sign`…、`Bearer`）在落日志前替换为 `***`。

### 13.3 状态口径（判定代码在 `ProbeAnalysis`）

| 情形 | 判定 |
| --- | --- |
| 首页只有 `class` | **PASS**（分类型站源的正常结构） |
| 首页 `list` 为空 | PARTIAL（云盘类未登录则 BLOCKED） |
| 返回 `[]` / `{}` | PARTIAL（结构合法但无字段） |
| 返回空串 / HTML | FAIL（结构异常） |
| 网络硬超时 | BLOCKED（外部不可达） |
| 详情 `list` 为空 | FAIL |
| 播放返回非空 | PARTIAL（只到 URL 层） |

`PLAY_URL_RETURNED` / `PLAY_URL_RESOLVED` 由探针给出；
`PLAYER_PREPARED` / `PLAYBACK_STARTED` 一律 `NOT_TESTED`——没有播放器侧证据就不判 PASS。

### 13.4 两个顺带修掉的缺陷

1. `firstVodId` 会把 `"vod_id":""` 后面的 `"type_id"` 当成 id（日志里出现过 `vod_id=type_id`）。
   现在改为逐个候选跳过空值、JSON 结构字符与 `type_id/type_name/vod_id/list/class` 占位串。
2. `[]` 以前被当成 FAIL，导致空分类站被误判；现在按"结构合法、无字段"记 PARTIAL。

### 13.5 成本

48 站全量一轮约 **283 s**（336 条阶段记录），跑在后台线程，不阻塞前台；
探针只在显式触发时执行，订阅初始化路径不调用它。

## 14. 搜索调用链与聚合现状（SOURCE-P2-01 只读）

### 14.1 单站搜索

```java
// CatVodEngine.java:881
public String search(String key, String keyword, boolean quick) throws Exception {
    String first = withTimeout(() -> spider(key).searchContent(keyword, quick), 25);
    if (isEmptySearch(first) && quick) {
        String second = withTimeout(() -> spider(key).searchContent(keyword, false), 25);
        if (!isEmptySearch(second)) { Log.i(TAG, "search retry(quick=false) hit: " + key); return second; }
    }
    return first;
}
```

- 先 quick=true，**空了才**再发一次 quick=false；两次都空就返回空。
- **没有页参数**：`searchContent(keyword, quick)` 是站源接口本身的签名，宿主无处传 page。
- 成功路径**不打日志**（只有重试命中才打），所以"某站搜索返回多少条"在日志里不可见——
  这是 P2 只能靠探针与 UI 取证的根本原因。
- Dart 侧：`catvod_api.dart:84 search({siteKey, keyword, quick})`，仓库层 `catvod_repository.dart:766`。

### 14.2 聚合（已存在，非本阶段新增）

`lib/providers/catvod_providers.dart:206 aggregateSearchProvider`：

- 取 `searchableSitesProvider` 的**前 24 个**源并发，单源 `.timeout(12s)`，逐个 `repo.search(...)`；
- 每个源包一层 `try/catch`，失败静默丢弃（**"无结果"与"请求失败"在 UI 上不可区分**）；
- 结果拼成 `List<AggregateHit>`，`AggregateHit{site: TvBoxSite, vod: Vod}` 携带来源身份；
- 搜索页 `search_view.dart:229` 按 `hit.site.key` 分组，签上显示「源名 + 条数」，默认选最多的源；
- 点海报：`DetailView(siteKey: hit.site.key, vodId: hit.vod.vodId, vodName: …)`（`search_view.dart:294`）。

### 14.3 详情与播放的来源绑定

- `detailProvider`：`({String siteKey, String vodId})` → `repo.detail(siteKey, vodId)` → `CatVodEngine.detail(key, ids)`，日志 `detail[<key>] ids=[…]`。
- `playerProvider`：`({String siteKey, String flag, String id})` → `player[<key>] flag=… id=… vip=[]`。
- 实机验证（2026-11-09）：`detail[海绵] ids=[167204]`、`player[海绵] flag=秒播 id=…@@@167204`。

### 14.4 运行时风险（不改代码，仅记录）

1. `AggregateHit` 的来源身份在**列表层**，`Vod` 本体没有 `sourceKey`；任何"把 Vod 单独传下去"的新代码都会丢来源。
2. `siteKey` 是纯字符串，**没有订阅版本号**：订阅删站/换站后，旧结果可能回源到同名 key 的新站。
3. 24 源上限 + 12 s 超时是硬编码，站源数量增加后会系统性地漏源。
4. 失败被静默吞掉，用户看到"没有结果"时无法区分"真没有"与"源超时"。


## 15. 聚合协调器的运行期口径（P2-02）

### 15.1 并发与预算

- `concurrency = 6`、`perSourceTimeout = 9 s`、`overallBudget = 15 s`。
- 预算到点：仍 `searching` 的源标 `timeout / BudgetExceeded`，先 emit 一帧 `done=true` 再 `close()`，**不等慢源**；晚到的结果一律丢弃。

### 15.2 线程模型限制（实测）

- 内核只有**一个 Spider 线程**（`spiderThread` 带 Looper）。后台 7 阶段探针（`probeSites`，48 站约 270–310 s）会把这个线程占满，期间的聚合搜索会整批 9 s 超时。
- 实测：同一关键词在探针运行期 `sid=2` 全 8 源 timeout；重启后 `sid=1` 正常 9.5 s 完成。
- 结论：探针与搜索不能同时跑；后续若要在真机复测搜索，必须先 force-stop 让探针中止。

### 15.3 日志口径

```
AGG search sid=… src=key(name) kw=… ver=… dur=…ms status=… n=…
AGG summary sid=… kw=… ver=… src=… hit=… empty=… timeout=… fail=… auth=… n=… ms=…
```

- 关键词截断 40 字；不含 Cookie/Token/密码/授权头。
- `ver` 是 `configVersion`（FNV-1a 32 位，输入为全部 `key|api|searchable`）。

### 15.4 与旧实现的差异

| 维度 | 旧 | 新 |
| --- | --- | --- |
| 参与源 | `take(24)` 按订阅顺序 | 白名单 ∩ searchable（8 个） |
| 超时 | 每源 12 s，无整体预算 | 每源 9 s + 整体 15 s 硬预算 |
| 失败 | 静默 catch | `failed` + `errorType` 记日志与 UI |
| 取消 | 无 | 新会话作废旧会话 |
| 结果身份 | `AggregateHit.site` | `sourceKey + vodId + configVersion` |
| 去重 | 无 | `标题|年份` 保守归并，保留全部来源 |


## 16. 运行时调度（SOURCE-P2-03）

原实现是"一次调用一条线程 + 超时不中断"：`withTimeout()` 每次 `new HandlerThread("catvod-call")`，
超时只 `future.cancel(true)`，跑着的 Spider 继续占用实例与连接；`spider(key)` 又是 `synchronized`，
48 站首次初始化全被这把锁串行化。叠加订阅加载后自动全量跑探针，就出现"探针在跑时前台搜索 8 源全部 9 s 超时"。

现在所有 Spider 调用统一走 `SpiderTaskScheduler`：

| 维度 | 规则 |
| --- | --- |
| 并发 | 总上限 6；**后台最多 1**，其余槽位留给前台 |
| 串行 | 同一 siteKey 同一时刻只能有一个调用（含探针与前台） |
| 优先级 | 前台队列永远先出队；后台在每站/每阶段前 `yieldToForeground()` + `awaitBackgroundIdle(8000)` |
| 超时 | 调用方按预算放弃等待，任务不强杀，key 保持占用直到真正结束（日志 `orphan=1`） |
| 取消 | 只清空尚未开始的后台任务，已在跑的不受影响 |
| 日志 | `SPIDER queue/start/done/timeout/yield/snapshot`，线程名 `spider-<key>-<slot>` |

实测（同一关键词、探针同时运行）：修复前 8 源全部 `dur=9001ms timeout`；修复后
`src=8 hit=3 empty=3 timeout=0 fail=2 n=5 ms=5925`。

`spiderThread`（带 Looper 的那条）仍然只是给加固壳 `new Handler()` 用的兜底线，
业务调用不跑在上面——这一点与 P2-02 的判断一致。
