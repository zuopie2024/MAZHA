# FongMi × M3CatVod 全业务流程与适配映射审计

> 只读审计报告。本轮**未修改任何生产代码**（`lib/**`、`android/app/src/main/**` 全部保持提交状态，`git status` 干净）。
> 审计对象：FongMi/TV `5.8.7` = `8626650ebcbc0d028e16d859e826fcf439720f3a`；M3CatVod 当前 HEAD（双轨 S5 提交之后）。

## 证据标注规则

| 标记 | 含义 |
|---|---|
| ⛳ **码** | 源码核实，给出 `文件:行`（本轮实际读到的行） |
| 🟢 **跑** | 本会话真机运行已验证（有 logcat / 截图） |
| ⟡ **推** | 我的推断，尚未验证，必须视为待核实 |

凡是只有类名相似、没有读到调用链的对应关系，一律写 **待核实**，不写成结论。

---

## 0. 一句话结论

FongMi 的「业务内核」并不是一个模块，而是**三个层次**：`:catvod`（契约/网络/运行时，可独立编译成 AAR）＋ `app.api.*`（`SiteApi`/`VodConfig`/`BaseLoader`/`*Loader`，纯 Java、只依赖 bean 与 catvod）＋ `app.bean.*`（`Result`/`Vod`/`Site`/`Flag`/`Episode`/`Parse`，其中仅 `Site` 绑了 Room 与 `App`）。
M3CatVod 现在的 `KernelFacade` 只对准了第一层，第二层我**自己重写了一遍**（`FongMiKernelFacade.kt`），这就是当前「内核轨道 0/48」之外最大的架构风险：**功能覆盖度不够，而且与上游会产生两份实现**。

---

## 1. 五个必答问题

### A. 是否已理解 FongMi 完整影视业务调用流程？

**是，但有两处明确未验证。**

- 已逐条落到 `文件:行` 的 12 条链路见第 2 章；核心链路（配置 → 站点 → Spider → 首页/分类/搜索/详情/播放地址）全部读完。
- 未验证 1：**jx 解析链路**（`player/parse/ParseJob.java` + `ui/custom/ParseWebView.java`）需要 WebView 与真实解析接口，本轮没有跑过，只在源码层跟踪。
- 未验证 2：**直播链路**（`LiveConfig`/`EpgParser`/`Channel`）只读到入口，未做真机验证；本轮目标为点播，暂列为待核实。

### B. 是否已理解 M3CatVod 所有现有页面的业务需求？

**页面清单与数据入口已核实（第 3 章），三处行为细节待核实。**

- ⛳ 全部 12 个页面/入口的真实文件、Provider、DTO 已列出。
- 待核实 1：`lib/ui/player/player_view.dart:96-98` 对 `content.jx` 只显示「该源要求解析器」，**没有任何解析实现**——需要确认这是「有意不做」还是「未完成」。
- 待核实 2：`lib/catvod/catvod_repository.dart:501` 起的 `_playQuark` 是夸克专用旁路，走的不是 `player` 通道语义，属于 UI 侧特殊分支。
- 待核实 3：`bestSite()`（`android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt:50`）的选择策略需与 FongMi `VodConfig.getHome()` 语义对齐。

### C. 哪些直接由 FongMi 提供 / 需 Adapter 转换 / 必须保留 M3 自有

| 分类 | 内容 |
|---|---|
| **直接由 FongMi 提供**（不重写） | Spider 契约执行（JS/JAR/Python/Node 四种 loader）、`Result/Vod/Flag/Episode` 解析、`OkHttp`+DoH+代理+`NetCache` 网络层、`RuntimeModule` 运行模块管理、`SiteApi` 的业务分支判断（type 0-4）、`Source` 播放源抽取器、本地 `Proxy` + `Nano` 服务器、`Download` 断点续传引擎 |
| **需 Adapter 转换** | `Result/Vod/Flag` → M3 `Vod/EpisodeGroup/CategoryContent/PlayerContent`；`Site` → `SiteSpec`；`History/Keep` ↔ M3 `WatchRecord`/prefs；错误模型；超时与取消语义（`TIMEOUT_VOD=30s`、`TIMEOUT_SEARCH=30s`、epoch 取消） |
| **必须保留 M3 自有** | 全部 `lib/ui/**` 与 `lib/theme/**`（导航、动画、主题、折叠屏、握姿）、播放器 UI 与手势、本地观看历史/进度、夸克网盘整套（Legacy 轨）、订阅录入与解析交互、站点切换交互 |

### D. 当前 KernelFacade 距离最终目标还缺什么？

见第 5 章缺口表（共 16 项）。最要紧的 5 项：

1. **`jx` 解析**：完全没有（M3 侧只弹提示）。
2. **`Result` 字段严重裁剪**：现 `PlaySpec(parse,url,headers,flag,jx,message)`，FongMi `Result` 有 28 个字段。
3. **`Flag`（多线路/剧集对象）缺失**：现用 `$$$`/`#`/`$` 手工切分，丢了 `Flag.position/selected/mergeEpisodes` 语义。
4. **搜索聚合调度缺失**：FongMi 是 `ViewModelSearchRunner`（epoch + 逐站并发 + 单站超时不拖累整体），现只有同步逐站。
5. **本地代理 URL 未接入**：`BaseLoader.requireProxy()` 会在播放前确保 `proxy://` 的运行时就绪，M3 现无此步。

### E. 不改 M3CatVod UI，如何完成全部业务适配？

**分层替换，不碰 UI。**

```
lib/ui/**  (不动)
   ↓ 只认识 Provider
lib/providers/**   ← 唯一改造点：把 catVodRepositoryProvider 的实现从 MethodChannel 换成 KernelFacade
   ↓ 调用 Kotlin 适配层（新）
android/adapter/   ← FongMiKernelFacade（重写为薄壳）+ 端口化的 FongMi 业务层
   ↓ 直接调用上游 Java（不重写）
FongMi :kernel (catvod) + 移植的 app.api/bean 业务层（新模块 :kernel-vod）
```

关键是**把「FongMi 业务层」整体移植成一个模块**，而不是像现在这样在 `KernelFacade` 实现里重写业务分支。这样 UI 只改一层 Provider，业务逻辑与上游保持一致，后续同步成本最低。

---

## 2. FongMi 真实业务流程（12 条）

### 2.1 启动与配置加载

| 步骤 | 证据 |
|---|---|
| `App.onCreate()` → `super.onCreate(); initRuntime();` | ⛳ `App.java:97-99` |
| `initRuntime()` 遍历 `RuntimeModule.values()` 清理非 NODEJS 的运行模块缓存 | ⛳ `App.java:104,113` |
| 崩溃兜底由 AndroidX Startup 初始化 `CaocConfig` | ⛳ `Startup.java:24,29` |
| 配置加载入口 `VodConfig.load(Config, Callback)` | ⛳ `VodConfig.java:70` |
| 实际加载 `load(Config)`：`NodeRuntime.isConfig(url)` 决定走 node 还是 `Decoder.getJson(UrlUtil.convert(url), TAG)` | ⛳ `VodConfig.java:129-136` |
| 解析分派：`checkJson` → `parseDepot`（`urls` 数组的仓库订阅，递归）→ `parseConfig` → `initList` / `initLive` / `initWall` / `initSite` / `initParse` | ⛳ `VodConfig.java:150,163,170,182,192,199,207,216` |
| `initSite` 用 `Json.safeString(object,"spider")` 取整份配置的 spider 地址 | ⛳ `VodConfig.java:208` |
| 对外暴露 `getSites()` / `getParses(int type[,flag])` | ⛳ `VodConfig.java:221,259,263` |

> 语义要点：配置里的 `spider` 是**全局 jar 地址**，每个站点只写 `api=csp_Xxx`；`urls[]` 是「配置仓库」不是站点。M3 的 `tvbox_config.dart` 只解析了 `sites`，**没有 `urls` 递归、没有 `doh`、没有 `rules`、没有 `parses`、没有 `wall`**（⛳ `lib/config/tvbox_config.dart` 全文 5,918 B）。

### 2.2 站点解析、保存与管理

| 步骤 | 证据 |
|---|---|
| `Site.objectFrom(JsonElement, String spider)` 把 JSON + 全局 spider 合成站点对象 | ⛳ `Site.java:141` |
| 站点字段共 18 个：`key,name,lang,api,ext,jar,click,playUrl,type,hide,indexs,timeout,searchable,changeable,quickSearch,danmaku,categories,header,style,selected` | ⛳ `Site.java:42-117` |
| `ext` 若为 http 则运行时拉取回填 `fetchExt()` | ⛳ `Site.java:322-327` |
| `Site.spider()` = `BaseLoader.get().getSpider(key,api,ext,jar)` | ⛳ `Site.java:348-350` |
| `Site.recent()` = 记录「最近使用的 loader」用于 jar 预加载 | ⛳ `Site.java:343-346` |
| 持久化走 Room：`save()` / `saveSettings(List)` → `SiteDao.insertOrUpdate` | ⛳ `Site.java:351,363`；`db/dao/SiteDao.java`(296 B) |
| 全量查询 `findAll()` → `AppDatabase.get().getSiteDao().findAll()` | ⛳ `Site.java:160-162` |

> 风险点：`Site` 是 **Room 实体**（`@Entity/@PrimaryKey`，⛳ `Site.java` import 段），直接搬进内核模块会把 Room + `AppDatabase` + `App` 一起拖进来。移植时必须给它一个 `SiteStore` 端口。

### 2.3 首页请求

| 步骤 | 证据 |
|---|---|
| UI：`SiteViewModel.homeContent()` → `SiteApi.homeContent(VodConfig.get().getHome())` | ⛳ `SiteViewModel.java:55-57` |
| `SiteApi.homeContent(Site)`：spider 站点走 `site.recent().spider().homeContent(false)`；type=4 走 `call(site.fetchExt())`；其余走 HTTP `OkHttp.newCall(api, header)` | ⛳ `SiteApi.java:83-110` |
| 非 spider（type≤2）结果走 `Result.fromType(type, content)`，再 `fetchPic` 补图 | ⛳ `SiteApi.java:99-106` |
| 分类过滤：`setTypes()` 按站点 `categories` 白名单过滤 | ⛳ `SiteApi.java:348-356` |

### 2.4 分类、筛选、分页

| 步骤 | 证据 |
|---|---|
| `SiteViewModel.categoryContent(key,tid,page,filter,extend)` | ⛳ `SiteViewModel.java:59-61` |
| `SiteApi.categoryContent(...)`：spider → `spider.categoryContent(tid,page,filter,extend)`；type=1 → `params.put("f", json(extend))`；type=4 → `params.put("ext", base64(json(extend)))`；统一 `params.put("ac", ac(type))` | ⛳ `SiteApi.java:114-131` |
| 返回 `Result`，`pagecount` 驱动「加载更多」 | ⛳ `Result.java:104`；`Constant` 无分页上限 |
| 筛选数据来自 `Result.filters`（`LinkedHashMap<String,List<Filter>>`）+ `Class.filters` | ⛳ `Result.java:52-54`；`bean/Filter.java`(3,137 B) |

> M3 现状：`CategoryContent(page,pageCount,limit,total,list)` + `FilterGroup/FilterValue` 已具备同构 DTO（⛳ `lib/catvod/catvod_models.dart:279-301,168-192`），**可直接映射**，缺的只是 `Result.filters` 到 `FilterGroup` 的转换（现由 spider JSON 直接解，没走 `Class.filters` 的关联逻辑）。

### 2.5 搜索请求

| 步骤 | 证据 |
|---|---|
| 单站：`SiteViewModel.searchContent(site,keyword,quick,page)` → `SiteApi.searchContent(...)`，`quick && !site.isQuickSearch()` 直接返回空 | ⛳ `SiteViewModel.java:71-73,100-106` |
| 多站聚合：`SiteViewModel.searchContent(List<Site>,keyword,quick)` → `ViewModelSearchRunner.start(...)` | ⛳ `SiteViewModel.java:75-77` |
| `ViewModelSearchRunner`：每次 start 先 `cancelFutures()`，用 `epoch` 递增丢弃迟到结果；每站一个 task，`Constant.TIMEOUT_SEARCH`(30s) 超时 | ⛳ `ViewModelSearchRunner.java:16,27-33,43-52`；`Constant.java:15` |
| 站点实现：`SiteApi.searchContent(site,keyword,quick,page)` 里 `keyword=Trans.convert(keyword,site.getLang())`，有 page 时调三参 `searchContent(keyword,quick,page)` | ⛳ `SiteApi.java:301-322` |
| 搜索结果补 `vod.setSite(site)`，供 UI 标源 | ⛳ `SiteApi.java:320-321` |
| 站点动作：`SiteApi.action(key,action)` → spider `action(action)` | ⛳ `SiteApi.java:324-331` |

> M3 现状：`aggregateSearchProvider`（⛳ `lib/providers/catvod_providers.dart:116-140`）在 Dart 侧 `Future.wait` 式并发，**没有 epoch 取消、没有单站超时隔离**，与上游语义有差距。

### 2.6 详情与线路/剧集组织

| 步骤 | 证据 |
|---|---|
| `VideoViewModel.detailContent(key,id)` → `SiteApi.detailContent`，结果包成 `VodDetailResult` | ⛳ `VideoViewModel.java:51-63` |
| `SiteApi.detailContent`：spider → `detailContent(List.of(id))`；`detailContent` 后 **`Source.get().parse(vod.setFlags())`**（在拿到详情时就把 `vod_play_from/vod_play_url` 展开成 `List<Flag>`） | ⛳ `SiteApi.java:151-167` |
| `Vod.setFlags()` 把 `vod_play_from`（`$$$` 分隔）与 `vod_play_url` 合成 `List<Flag>` | ⛳ `Vod.java:67-69,86`；`Flag.java:61-65,91-99` |
| `Flag` 内含 `flag/show/urls/episodes/selected/position`，`setEpisodes(String)` 按 `#` 分集、`$` 分「名$地址」 | ⛳ `Flag.java:29-39,87-99` |
| `Flag.mergeEpisodes(items, rev)` 支持「合并解析出的额外剧集」 | ⛳ `Flag.java:142-150` |
| `Result.resolvedEpisodes` + `VodPlaybackController.resolveEpisodes()` 支持「先播放再补剧集」 | ⛳ `Result.java:65`；`VodPlaybackController.java:157-173` |

> M3 现状：`EpisodeGroup(flag,label,episodes)`（⛳ `catvod_models.dart:145-153`）已经是同构结构，**但切分逻辑写死在 Dart**（`$$$`/`#`/`$`），且没有 `Flag.position/selected` 与 `resolvedEpisodes` 增量补集。

### 2.7 播放地址解析、请求头、代理、解析器

| 步骤 | 证据 |
|---|---|
| `VideoViewModel.playerContent(request)` → `SiteApi.playerContent(key,flag,id,builtin,qualityPosition)` | ⛳ `VideoViewModel.java:66-68,105-110` |
| `loadPlayerContent`：type 3 → `spider.playerContent(flag,id,VodConfig.get().getFlags())`；type 4 → 直接 HTTP；其它 → `call(site,params)`；随后 `result.setHeader(site.getHeader())` | ⛳ `SiteApi.java:210-245` |
| 拿到 `Result` 后 `VodPlaybackController.applyPlaybackResult` 依次处理：质量位、push 重定向、`resolvedEpisodes`、状态、渲染、起播位置、预加载 | ⛳ `VodPlaybackController.java:152-165` |
| 播放规格 `PlaySpec.from(Result,...)` 收 `realUrl/header/format/drm/subs/danmaku/auth/timeshift` | ⛳ `PlaySpec.java:59-75` |
| URL 若需鉴权：`PlaySpec.getUri()` 用 `auth.getUrl(url,headers)` 现算 | ⛳ `PlaySpec.java:102-105` |
| 请求头：`getHeaders()` 合并 `auth.getHeaders(url,headers)` | ⛳ `PlaySpec.java:122-127` |
| 播放源抽取：`Source.fetch(Result,id)` 选择 `Extractor`（Push/Strm/TVBus/Thunder/Video/WebView/YouTube） | ⛳ `Source.java:26,59,108-131,165-182` |
| 本地代理：`BaseLoader.proxy(params)` 按 `siteKey`/`do=js|py` 分派；`requireProxy(url)` 在播放前按 `proxy://` 补运行时就绪 | ⛳ `BaseLoader.java:163-183` |
| 代理端口：`Server.java` 里 `Proxy.set(port)`，`Proxy.getUrl(true)` 拼本地地址 | ⛳ `server/Server.java:55`；`catvod/.../Proxy.java:7-19` |
| jx 解析：`ParseJob.start(result,useParse)` → `setParse` 取站点 `click` → `jsonParse`/`superParse`/WebView 嗅探 | ⛳ `ParseJob.java:66-160` |

> **关键差异**：M3 的播放器直接 `VideoPlayerController.networkUrl(url, httpHeaders: headers)`（⛳ `player_view.dart:312-314`），既不做 `Source` 抽取、也不做 `proxy://` 代理、也不跑 `ParseJob`。这是「拿到 URL ≠ 能播」的三处硬缺口。

### 2.8 JS / Java / JAR / Node / Python 加载执行

| 步骤 | 证据 |
|---|---|
| 路由判定：`isJs=api.contains(".js")`、`isPy=.py`、`isNode=startsWith("node:")`、`isCsp=startsWith("csp_")`，都不匹配 → `new SpiderNull()` | ⛳ `BaseLoader.java:47-61,132-145` |
| JS：`getJsLoader()` 先 `RuntimeModule.QUICKJS.require()` 再 `new JsLoader()` | ⛳ `BaseLoader.java:63-67` |
| PY：同型先 `RuntimeModule.PYTHON.require()` | ⛳ `BaseLoader.java:69-73` |
| NODE：`RuntimeModule.NODEJS.require()` 后 `nodeLoader.getSpider` | ⛳ `BaseLoader.java:133-136` |
| JAR：`jarLoader.getSpider` + `parseJar` + `dex(jar)`（DexClassLoader） | ⛳ `BaseLoader.java:201-211` |
| 加载并发去重与生命周期：`SpiderLoader.load(key,ctx,ext,factory)` 用 `loading.computeIfAbsent`；`closeLoader/destroySpider/retireSpider` 负责取消与释放 | ⛳ `SpiderLoader.java:19-22,24,28,70,88,111-160` |
| 运行模块装配：`RuntimeModule.createEntry()` 里 `DexClassLoader` + `Class.forName(entryClass,true,loader)`，并硬校验 `implementation.getClassLoader()!=loader` 就抛「Runtime implementation is bundled in the host」 | ⛳ `catvod/.../utils/RuntimeModule.java`（5.8.7 版） |

> 🟢 **跑**：本会话已用真机验证 QuickJS 这条链（`MODULE installed=true` / `ENTRY loaded in 60ms` / `CHECK 6*7=42` / 真实 JS 站点五出口 5/5，见 `P1A_独立QuickJS_Runtime_验证报告.md`、`P2_S6-1_drpy2模块加载与五出口验证报告.md`）。
> 其余三种 loader（JAR 真站点、Python、Node）在本会话**未跑通真实站点**，属待核实。

### 2.9 网络、缓存、Cookie、会话

| 组件 | 证据 |
|---|---|
| `OkHttp`：`get()/dns()/client([timeout])/player()/newCall×8/cancel/string×2/toBody/interceptors/selector/authenticator` | ⛳ `catvod/.../net/OkHttp.java`（261 行） |
| DoH：`OkDns.java`(2,229 B) | ⛳ 目录清单 |
| 缓存：`NetCache.java`（`NetCache implements AutoCloseable`，`close()` L222） | ⛳ `NetCache.java:24,222` |
| 代理选择/鉴权：`OkProxySelector`(4,644 B)、`OkAuthenticator`(2,390 B)、`ProxyAuthenticator`(907 B)、`ProxyRedirectInterceptor`(5,580 B) | ⛳ 目录清单 |
| Cookie/头：`NetRequest`(5,922 B)、`NetOptions`(6,930 B)、`CacheOptions`(1,550 B)、`NetStore`(3,298 B) | ⛳ 目录清单 |
| 站点级 header：`Site.header` → `OkHttp.newCall(api, site.getHeader(), params)` | ⛳ `SiteApi.java:54-57` |

> M3 现状：走 `OkHttp`（同一份内核，S3 已由内核接管）+ `NetHooks` 域名改写（本地独有能力，已登记 `android/kernel/PATCHES.md`）；**没有 `NetCache` 这一层的显式使用**（⟡ 推断：缓存能力未被业务层调用）。

### 2.10 取消、并发、资源释放、异常

| 机制 | 证据 |
|---|---|
| `ViewModelTaskRunner`：同类型任务用 `AtomicInteger` id 自增丢弃迟到结果；`cancel(type)` 只增 id；`cancelAll()` | ⛳ `ViewModelTaskRunner.java:16,27-43,45-52` |
| 搜索用独立 runner（epoch 模型） | ⛳ `ViewModelSearchRunner.java:27-33` |
| 生命周期收口：`onCleared()` 里 `stopSearch()` + `tasks.cancelAll()` | ⛳ `SiteViewModel.java:90-96`；`VideoViewModel.java:119-122` |
| Loader 层取消：`SpiderLoader.load` 里 `FutureTask.cancel(true)`；`closed` 后 `checkOpen()` 抛 `CancellationException("Crawler loader is closed")` | ⛳ `SpiderLoader.java:41-56,102-104` |
| 播放层取消：`Source.stop()/exit()`、`ParseJob` 的 `calls` 集合逐条 cancel | ⛳ `Source.java:146-163`；`ParseJob.java:45,103-160` |

### 2.11 下载、收藏、历史分别由谁负责

| 功能 | 归属 | 证据 |
|---|---|---|
| 下载引擎 | **内核**：`catvod/net/Download.java`（48,230 B，`create/tag/directory/maxBytes/size/threads/resume/start/cancel/pause/getSpeed`） | ⛳ `Download.java:58,113-243` |
| 下载的调用方 | 全部是「资源下载」而非「影片下载」：`JarLoader`(L127 jar)、`TVBus`(L50 so)、`EpgParser`(L119)、`UpdateService`(L99 APK)、`WallConfig`(L90)、`SubtitleApi` | ⛳ grep 结果 12 处 |
| 用户侧下载（影片）UI | **App 层**：`server/process/Fetch.java`(7,151 B)、`Upload.java`(17,949 B)、`Local.java`(14,447 B)、`Remote.java`(19,559 B)（浏览/传输，WebDAV/SMB 等） | ⛳ `server/process/*` |
| 收藏 | **App 层**：`bean/Keep.java`(4,871 B) + `db/dao/KeepDao` + `ui/activity/KeepActivity` + `CollectFragment` | ⛳ `Keep.java:26-92`；`mobile/ui/activity/KeepActivity.java`；`mobile/ui/fragment/CollectFragment.java` |
| 历史 | **App 层**：`bean/History.java`(11,613 B，含 `position/duration/speed/scale/opening/ending/revSort/revPlay`) + `HistoryDao` + `HistoryActivity` | ⛳ `History.java:31-68,89-121` |
| 本地库 | Room：`AppDatabase`(2,251 B) + 8 个 Dao（`Config/Device/History/Keep/Live/Site/Track`） | ⛳ `db/AppDatabase.java`；`db/dao/*` |

> M3 现状：历史是 `WatchRecord` + `SharedPreferences`（最多 100 条，⛳ `lib/providers/history_providers.dart:6,77-108`）；**没有收藏**（全仓 `收藏|favorite` 命中 0）。

### 2.12 哪些属于 FongMi 内核，哪些属于 FongMi 原生 App

这是本次审计最重要的一条结论。

| 层 | 内容 | 能否脱离 FongMi App 复用 |
|---|---|---|
| **L1 `:catvod`** | `crawler/Spider`、`net/*`(17)、`utils/*`(19)、`bean/{Doh,Header,Proxy}`、`Proxy`、`Runtime` | ✅ 已经证明：本会话 `:kernel` 编译成 AAR 并跑通 |
| **L2 `app.api.*`** | `SiteApi`(356 行)、`VodConfig`(334)、`BaseLoader`(224)、`SpiderLoader`(168)、`Jar/Js/Py/NodeLoader`、`LiveConfig`/`WallConfig`/`RuleConfig`/`BaseConfig` | ⚠️ 理论上可移植（只依赖 catvod + bean + gson），但 `BaseLoader` 引用了 `LiveConfig`/`VodConfig`，`VodConfig` 引用 `App`/`Prefers`/Room 配置表 |
| **L3 `app.bean.*`** | `Result/Vod/Site/Flag/Episode/Parse/Sub/Drm/Timeshift/Url/Class/Filter/History/Keep` | ⚠️ 除 `Site`(Room)+`History/Keep`(Dao) 外，其余基本是纯 POJO（`Result` 只依赖 gson/simple-xml/`Auth`/`Trans`） |
| **L4 `app.player.*` / `app.playback.*`** | `PlayerManager`(1,190 行)、`PlayerEngine`、`ParseJob`、`Source`、`VodPlaybackController`(751 行) | ❌ 强依赖 Media3 fork / MPV / Activity 生命周期；**播放器二进制不可源码构建**（已登记 `P1_播放器依赖隔离清单.md`） |
| **L5 `app.ui.*` / `app.server.*` / `app.db.*`** | 全部 UI、本地 HTTP 服务器（NanoHTTPD 17 个 process）、Room | ❌ 属于 FongMi App 自身，不搬 |

> 结论：**「FongMi 内核」= L1 + L2 + L3（可移植）+ L4（不可移植）**。要真正做到「FongMi 负责业务」，必须把 L2 + L3 移植成独立模块，而不是继续在我自己的 `KernelFacade` 里重写 L2。

---

## 3. M3CatVod 现有页面与功能（真实代码）

| # | 页面/入口 | 文件 | 数据入口 | DTO | 交互要点 |
|---|---|---|---|---|---|
| 1 | 首页（多源网格） | `lib/ui/home/home_view.dart`(29 KB)、`lib/ui/site/site_view.dart:141` | `subscriptionProvider`(L146) | `TvBoxConfig` | 点源进站点内容页；长按换源 |
| 2 | 站点内容页（分类横带） | `lib/ui/site/site_view.dart:22` | `homeContentProvider(siteKey)`(L77) | `HomeContent` | 三横带海报 + 更多 |
| 3 | 分类列表 | `lib/ui/site/site_view.dart`（同一页滚动） | `categoryProvider(CategoryQuery)`(`catvod_providers.dart:90`) | `CategoryContent` | 分页/筛选 |
| 4 | 搜索（聚合） | `lib/ui/search/search_view.dart:29`,`_search`(L114) | `aggregateSearchProvider`(L127) | `List<AggregateHit>` | 本地最近词（`_historyKey`），按源分组 |
| 5 | 详情 | `lib/ui/detail/detail_view.dart`(38 KB) | `detailProvider(DetailQuery)`(`catvod_providers.dart:99`) | `Vod` + `EpisodeGroup` | 海报主色驱动 `hero`，选集抽屉 |
| 6 | 播放 | `lib/ui/player/player_view.dart`(40 KB, 1,177 行) | `playerProvider(PlayerQuery)`(`catvod_providers.dart:150`) | `PlayerContent` | `networkUrl`+`httpHeaders`(L312-314)；手势/倍速/线路/选集 |
| 7 | 播放历史 | `lib/ui/history/history_view.dart` | `watchHistoryProvider`(`history_providers.dart:137`) | `WatchRecord` | 最多 100 条，5s 一次 upsert |
| 8 | 站点管理（换源） | `lib/ui/shell/source_sheet.dart` | `subscriptionProvider` | `TvBoxSite` | 长按底栏「首页」触发；整屏 82% |
| 9 | 订阅/配置管理 | `lib/ui/subscription/subscription_view.dart` | `parsedConfigProvider`(L15)/`lastParseProvider` | `ParsedConfig` | 输入 URL/JSON、解析耗时、多订阅切换 |
| 10 | 设置（外观/播放） | `lib/ui/settings/settings_view.dart`、`player_settings_view.dart`、`lib/ui/theme/theme_center_view.dart` | `appearanceProvider`/`playbackSettingsProvider` | 本地 prefs | 主题/纯黑/玻璃/字阶；四个开关 |
| 11 | 我的 | `lib/ui/mine/mine_view.dart` | 多 Provider | — | 夸克网盘入口、关于 |
| 12 | 夸克网盘（Legacy 专线） | `lib/ui/pan/*`(5 文件)、`lib/catvod/quark_*.dart`(5 文件) | `MethodChannel('m3catvod/quark')` → `QuarkTvAuth.kt`(902 行) | `QuarkFile` 等 | TV 扫码授权/目录/直链/转存播放 |

**M3 数据通道**（当前生产链路）：

```
UI → Provider → CatVodRepository → MethodChannel('catvod') → CatVodBridge.kt → CatVodEngine.java → spider
```

⛳ 通道方法：`init`(L35)、`setConfig`(L43)、`bestSite`(L50)、`home`(L51)、`category`(L55)、`detail`(L65)、`search`(L72)、`player`(L80)、`sniff`(L89)、`dispose`(L98)（`android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt`）。
⛳ 仓库方法：`parse`(L61)、`applyConfig`(L112)、`home`(L338)、`category`(L359)、`detail`(L377)、`search`(L453)、`player`(L471)、`_expandPanShare`(L401)、`_playQuark`(L501)、`_playQuarkOwn`(L540)。

---

## 4. 双向适配映射表（以 M3 页面为主线）

图例：✅ 已具备 / ⚠️ 需转换 / ❌ 缺失 / ⭕ 待核实

| M3 页面 | 需要的数据 | 现在从哪取 | FongMi 提供者 | FongMi 数据结构 | 需 DTO 转换 | 字段/语义差异 | 需保留 M3 实现 | 走 LegacyBridge | 验证状态 |
|---|---|---|---|---|---|---|---|---|---|
| 首页（源列表） | 站点清单 | `subscriptionProvider`（本地解析的 TVBox JSON） | `VodConfig.getSites()`⛳L221；`Site.objectFrom`⛳L141 | `List<Site>`(18 字段) | ⚠️ `Site→SiteSpec` | M3 `TvBoxSite` 只有 `key/name/api/type/searchable` 等少数；缺 `ext/jar/click/playUrl/timeout/danmaku/header/style/categories` | 是（订阅录入交互） | 否 | 🟢 48 站已 load（`loadConfig sites=48`） |
| 站点内容页 | 分类 + 推荐位 + 筛选 | `homeContentProvider` | `SiteApi.homeContent`⛳L83 | `Result{types,list,filters,msg}` | ⚠️ `Result→HomeContent` | M3 `HomeContent{categories,list,filters}` 已有同构，但 `Result.types` 是 `Class{filters}` 对象，M3 是「分类+筛选 map」 | 否 | 视站点 | ⭕ 内核轨 0/48（guard 不可实例化）；Legacy 轨 4 站完整可用 |
| 分类列表 | 分页列表 | `categoryProvider` | `SiteApi.categoryContent`⛳L114 | `Result{list,pagecount}` | ⚠️ `Result→CategoryContent` | M3 额外要 `page/limit/total`，FongMi 只保证 `pagecount` | 否 | 视站点 | 🟢 Legacy 轨 tid=6→14,882 B 等 7 个分类 |
| 搜索（聚合） | 多源结果 | `aggregateSearchProvider`（Dart 并发） | `SiteViewModel.searchContent(List<Site>,...)`⛳L75 + `ViewModelSearchRunner`⛳L16 | `Result{list}` + `site` 标记 | ⚠️ | M3 无 epoch 取消、无单站 30s 超时隔离 | 是（交互层） | 视站点 | 🟢 Legacy 聚合搜索可用 |
| 详情 | 剧集/线路/简介 | `detailProvider` | `SiteApi.detailContent`⛳L135 + `Source.parse(vod)`⛳L166 | `Result{list[Vod{flags,...}]}` | ⚠️ `Vod+Flag→EpisodeGroup` | `Flag{flag,show,urls,episodes,selected,position}`；M3 在 Dart 手切 `$$$`/`#`/`$`，缺 `position/selected/mergeEpisodes` | 否 | 视站点 | 🟢 Legacy 轨 detail 2002 B / 2242 B 等 |
| 播放 | 可播 URL + 头 + 解析 | `playerProvider` | `SiteApi.playerContent`⛳L171 + `PlaySpec`⛳L63 + `Source.fetch`⛳L108 + `ParseJob`⛳L66 + `BaseLoader.requireProxy`⛳L170 | `Result{url,header,parse,jx,subs,danmaku,drm,format,timeshift,auth}` | ⚠️ `Result→PlayerContent` | **M3 只用 `url/header/parse/jx(仅提示)`**；缺 `drm/auth/timeshift/format/subs/danmaku/proxy/parse 执行` | 播放器 UI 与手势 | 夸克走 Legacy | 🟢 4K 出画（`PLAYER init ok size=3840x1598`），但带宽 0.16–0.25 MB/s |
| 历史 | 进度/剧集/线路 | prefs `WatchRecord` | `bean/History`⛳L36-68 + `HistoryDao` | `History{key,vodPic,vodName,vodFlag,episodeUrl,position,duration,speed,scale,opening,ending,revSort,revPlay,cid}` | ⚠️ 双向 | FongMi 有片头/片尾跳过区间、倍速、画面比例；M3 `WatchRecord` 只有基础字段（`history_providers.dart:6` 起） | 是（本地存储） | 否 | ⭕ |
| 收藏 | 收藏列表 | **无** | `bean/Keep`⛳L26-38 + `KeepDao` | `Keep{key,siteName,vodName,vodPic,createTime,type,cid}` | ❌ 全缺 | M3 无收藏功能 | 需新增 UI | 否 | ❌ |
| 站点管理 | 站点切换/隐藏 | `source_sheet.dart` | `VodConfig.getSites()` + `Site.isHide/selected`⛳L280-288 | `List<Site>` | ⚠️ | M3 只有「换源」，无隐藏/排序/搜索开关 | 是 | 否 | 🟢 |
| 配置管理 | 订阅 URL / 解析 | `subscription_view.dart` + `CatVodRepository.parse`⛳L61 | `VodConfig.load`⛳L70 + `Config`(7,545 B) | `Config{url,name,...}` | ⚠️ | FongMi 支持 `urls[]` 仓库订阅递归、`doh`、`rules`、`parses`、`wall`；M3 只解析单层 `sites` | 是（录入交互） | 否 | 🟢 48 站 |
| 设置 | 外观/播放偏好 | prefs | `setting/*`（10 个类） | 各类 Setting | ⚠️ 不建议搬 | FongMi 设置与它自己的播放器/弹幕/字幕绑定 | 是 | 否 | 🟢 |
| 我的 | 多入口 | 多 Provider | — | — | — | — | 是 | 否 | 🟢 |
| 夸克网盘 | 目录/直链 | `MethodChannel('m3catvod/quark')` | FongMi **无对应**（L1/L2 无网盘驱动） | — | — | — | 是（整套保留） | 是（Legacy） | 🟢 TV 授权/转存/播放已验证 |

---

## 5. 架构缺口

### 5.1 KernelFacade 覆盖度（现状 vs 需要）

| # | 能力 | 现状（`android/adapter/.../KernelFacade.kt`） | 缺口 |
|---|---|---|---|
| 1 | 配置加载 | `loadConfig(configJson): List<SiteSpec>` | 只吃已解析 JSON；不含 `urls[]` 递归、`doh/rules/parses/wall` |
| 2 | 首页 | `home(key)` | 无 `Result.msg`；无 `types/filters` |
| 3 | 分类 | `category(key,tid,page,filter,extend)` | 无 `pagecount` 以外的 `limit/total`；无 `filters` 关联 |
| 4 | 搜索 | `search(key,keyword,quick,page)` 单站 | **无多站聚合 + epoch 取消 + 单站超时** |
| 5 | 详情 | `detail(key,vodId)` | 未暴露 `Flag.position/selected`、`resolvedEpisodes` |
| 6 | 播放 | `play(key,flag,episodeUrl,vipFlags)` | 无 `drm/auth/timeshift/format/subs/danmaku/skipSegments/torrentFile/direct` |
| 7 | jx 解析 | **无** | `ParseJob` 整条链路缺失 |
| 8 | 本地代理 | **无** | `proxy://` 未接入，`requireProxy` 未调用 |
| 9 | 播放源抽取 | **无** | `Source` 六个 extractor 未接 |
| 10 | 站点动作 | **无** | `SiteApi.action` 未暴露 |
| 11 | 运行模块管理 | `quickJsProbe()` 探针 | 无 Python/Node 可用性、无模块安装/校验/更新 |
| 12 | Cookie/会话 | **无** | 无 `NetStore`/Cookie 持久化接口 |
| 13 | 历史/收藏 | **无** | 需端口化存储 |
| 14 | 直播 | **无** | `LiveConfig`/`EpgParser` 未接（本轮范围外） |
| 15 | 取消/释放 | `close()` 里逐 spider `destroy+close` | 无 per-call 取消 token |
| 16 | 错误模型 | 抛 `IllegalStateException`/`UnsupportedOperationException` | 未对齐 `Result.error(msg)` + `Notify.getError` |

### 5.2 DTO 字段缺失（逐项）

| DTO | 现状字段 | FongMi 侧 | 缺 |
|---|---|---|---|
| `PlaySpec`（adapter） | `parse,url,headers,flag,jx,message` | `PlaySpec{headers,danmakus,metadata,subs,format,key,url,drm,auth,timeshift,endingMs,isoEditionIndex}` | `drm/auth/timeshift/format/subs/danmaku/endingMs` |
| `VodItem` | `vodId,name,pic,remarks` | `Vod` 15 字段 | `typeName/year/area/director/actor/content/playFrom/playUrl/tag/style/land/circle/ratio/action` |
| `VodDetail` | `...,groups` | `Vod + List<Flag>` | `Flag.position/selected`、`vodTag/action` |
| `CategoryContent`（Dart） | `page,pageCount,limit,total,list` | `Result.list + pagecount` | `filters`（`Class.filters`） |
| `PlayerContent`（Dart） | `parse,url,header,playUrl,jx` | `Result` 28 字段 | `drm/auth/timeshift/subs/danmaku/skipSegments/format/artwork/jxFrom/flag/position` |

### 5.3 误把「App 层能力」当内核能力的风险（已发生）

| 我已做 | 风险 |
|---|---|
| 在 `FongMiKernelFacade` 里自己实现 `loadConfig`/`jarSpider`/`jsSpider`/`episodes()` | 这是重写 L2+L3；上游 5.8.6→5.8.7 的 loader 大改（`JarLoader +135/−76`、`JsLoader +72/−25`、`SpiderLoader` 新增）无法自动继承 |
| 自己切 `$$$`/`#`/`$` | 丢了 `Flag` 的语义（`mergeEpisodes`、`position`、`find(remarks,strict)`） |
| 认为「拿到 url 就能播」 | 缺 `Source`/`proxy`/`ParseJob`（第 2.7 节三条证据） |

### 5.4 UI 直接依赖 FongMi 内部实现的风险

当前 `lib/**` 对 `com.fongmi`、`catvod` 的引用 **0 处**（仅经 MethodChannel 字符串）——这是好状态。风险在于新方案如何保持：**只允许 `lib/providers/**` 触碰 `KernelFacade`**，禁止 `lib/ui/**` 出现任何 FongMi 类型。

### 5.5 同一业务重复实现（需要收敛）

| 业务 | M3 现有 | FongMi 对应 | 处置 |
|---|---|---|---|
| 站点配置解析 | `lib/config/tvbox_config.dart`(5,918 B) | `VodConfig`+`Site.objectFrom` | 收敛到内核，M3 只保留「输入/展示」 |
| Spider 调度 | `CatVodEngine.java`(1,214 行) | `BaseLoader`+`SpiderLoader` | 收敛到内核，`CatVodEngine` 退化为 Legacy 专用 |
| 剧集切分 | `catvod_models.dart` 内联 | `Flag` | 收敛到内核 DTO |
| 网络 | `catvod/net/OkHttp`（已由内核接管，S3） | 同一份 | 已收敛 ✅ |
| QuickJS | `com.quickjs`（`JsSpider` 674 行） | `com.fongmi.quickjs` | 待 S6 切换（已知未完成） |

### 5.6 播放器专项（不得把「有 URL」当「能播」）

| 层 | FongMi | M3 现状 | 结论 |
|---|---|---|---|
| URL 来源 | `SiteApi.playerContent` → `Result.url` | 同（经 MethodChannel） | ✅ |
| 请求头 | `PlaySpec.getHeaders()` + `auth.getHeaders()` | `httpHeaders` 直传（`player_view.dart:314`） | ⚠️ 无 `auth` 动态鉴权 |
| Cookie | `NetStore` + OkHttp 会话 | 无 | ❌ |
| 重定向/代理 | `proxy://` + `Nano` 本地服务器 + `ProxyRedirectInterceptor` | 无 | ❌ |
| 格式/容器 | `format` + `Source` extractor（Strm/ISO/BT/YouTube…） | `video_player` 直接喂 URL | ⚠️ 非直链格式必失败 |
| DRM | `Drm`(1,854 B) + `ClearKey`(1,731 B) | 无 | ❌ |
| 解码 | Media3 fork + FFmpeg/MPV（12 个 `.so`） | Media3 1.9.2（Flutter 插件） | ⚠️ 4K 出画可行（🟢 已验证 3840×1598），但特殊编码/音频轨不可控 |
| 解析(jx) | `ParseJob` + WebView 嗅探 | 仅提示文本 | ❌ |

> 结论：**播放器不能靠「迁移内核」解决**，只能靠「内核把 `PlaySpec` 完整交出来 + M3 播放器按 `PlaySpec` 做事」。播放器二进制属独立议题（`P1_播放器依赖隔离清单.md`）。

### 5.7 必须保留 M3 自有实现的功能

1. 全部视觉/动画/主题/折叠屏/握姿（`lib/ui/**`、`lib/theme/**`、`GripEngine.kt`）。
2. 播放器 UI 与手势（`player_view.dart` 的视觉与交互层）。
3. 夸克网盘（`QuarkTvAuth.kt` + `lib/ui/pan/*` + `quark_*.dart`）。
4. 订阅录入/解析交互与本地历史。
5. 站点切换/搜索交互。

---

## 6. 四张图

### 6.1 FongMi 原生业务调用流程

```
HomeActivity(mobile)                                    ⛳ mobile/.../HomeActivity.java:58
  └─ FragmentStateManager → VodFragment/TypeFragment/SearchFragment/CollectFragment/SettingFragment
       └─ SiteViewModel                                    ⛳ model/SiteViewModel.java:19
            ├─ homeContent()      → SiteApi.homeContent        ⛳ SiteApi.java:83
            ├─ categoryContent()  → SiteApi.categoryContent    ⛳ SiteApi.java:114
            ├─ detailContent()    → SiteApi.detailContent      ⛳ SiteApi.java:135
            ├─ searchContent()    → SiteApi.searchContent      ⛳ SiteApi.java:301
            ├─ action()           → SiteApi.action             ⛳ SiteApi.java:324
            └─ searchContent(List)→ ViewModelSearchRunner      ⛳ ViewModelSearchRunner.java:16
                                     (epoch + per-site timeout 30s)
  VideoViewModel (detail + playback)                        ⛳ model/VideoViewModel.java:18
       ├─ detail  → VodDetailResult ← SiteApi.detailContent
       └─ playback→ SiteApi.playerContent → VodPlaybackController ⛳ playback/vod/VodPlaybackController.java:27
                                          ├─ Source.get().parse(vod)   ⛳ player/extractor/Source.java:92
                                          ├─ parse → PlaySpec          ⛳ player/media/PlaySpec.java:63
                                          ├─ ParseJob(jx)              ⛳ player/parse/ParseJob.java:66
                                          └─ PlayerManager → ExoPlayer/MPV  ⛳ player/PlayerManager.java:74

SiteApi ──(type==3)──→ site.recent().spider()   ⛳ bean/Site.java:343,348
              └─ BaseLoader.getSpider(key,api,ext,jar)   ⛳ api/loader/BaseLoader.java:132
                    ├─ csp_ → JarLoader(DexClassLoader)  ⛳ BaseLoader.java:201,209
                    ├─ .js  → JsLoader ← RuntimeModule.QUICKJS  ⛳ BaseLoader.java:63
                    ├─ .py  → PyLoader ← RuntimeModule.PYTHON   ⛳ BaseLoader.java:69
                    └─ node:→ NodeLoader ← RuntimeModule.NODEJS ⛳ BaseLoader.java:133
                        └─ SpiderLoader(并发去重/取消/释放)      ⛳ api/loader/SpiderLoader.java:70
SiteApi ──(type 0-2,4)──→ OkHttp.newCall(api,header,params)  ⛳ SiteApi.java:54
```

### 6.2 M3CatVod 现有 UI 页面与业务入口

```
AppShell(app_shell.dart) ── NavigationDock(首页/记录/搜索/我的)
  ├─ HomeView / SiteGridView ──subscriptionProvider──▶ TvBoxConfig(本地解析)
  │     └─ SiteContentView ──homeContentProvider──▶ CatVodRepository.home ─┐
  │           └─ categoryProvider ────────────────▶ .category             │
  ├─ SearchView ──aggregateSearchProvider(Dart 并发)─▶ .search            │
  ├─ HistoryView ──watchHistoryProvider(prefs,100 条)                     │
  ├─ MineView ──▶ Quark(PanLogin/QuarkDrive) ──▶ MethodChannel('m3catvod/quark')
  ├─ DetailView ──detailProvider──▶ .detail                               │
  │     └─ PlayerView ──playerProvider──▶ .player                          │
  │            └─ video_player(Media3 1.9.2) + httpHeaders                 │
  ├─ SourceSheet(长按底栏) ──▶ 换源                                        │
  └─ Settings / ThemeCenter / PlayerSettings ──▶ 本地 prefs               │
                                    CatVodRepository ──MethodChannel('catvod')──▶ CatVodBridge.kt
                                                                                   └─▶ CatVodEngine.java ──▶ spider
```

### 6.3 最终架构（建议）

```
┌──────────────────────────────── M3CatVod :app (Flutter + com.m3catvod) ───────────────────────────────┐
│ lib/ui/**            ← 完全不动（Material 3 / 动画 / 折叠屏 / 握姿 / 播放器视觉）                      │
│ lib/providers/**     ← 唯一改造点：catvod_providers 的实现从 MethodChannel 切到 KernelFacade 通道     │
│ lib/catvod/catvod_repository.dart ← 保留接口壳，内部改为调用 KernelFacade（DTO 不变）                  │
│ android/app/.../CatVodBridge.kt ← 阶段 1 保留（Legacy 轨 + 灰度开关），阶段 2 起只服务 Legacy           │
└──────────────────────────────────────────┬────────────────────────────────────────────────────────────┘
                                           │ MethodChannel('m3catvod/kernel')  或 JNI/直接调用
┌──────────────────────────────────────────▼────────────────────────────────────────────────────────────┐
│ :adapter  (com.m3catvod.adapter)                                                                       │
│   KernelFacade（对外唯一契约，DTO 全在 adapter 内）                                                    │
│   DualTrackKernelFacade + DefaultSiteRouter  ← 双轨（已落地）                                          │
│   LegacyBridge ← 仅 Guard 站点；实现在 :app 侧（用 CatVodEngine），不下沉进内核                        │
│   FongMiKernelFacade ← 改为「薄壳」：只做 DTO 映射 + 生命周期，不重写业务分支                          │
└──────────────────────────────────────────┬────────────────────────────────────────────────────────────┘
                                           │ 直接 Java 调用（同进程）
┌──────────────────────────────────────────▼────────────────────────────────────────────────────────────┐
│ :kernel (catvod)         上游 L1 原样：Spider 契约 / net / Runtime / Proxy / utils                     │
│ :kernel-quickjs          上游 quickjs 原样（+ 自建兼容模块 com.fongmi.runtime.quickjs）                │
│ :kernel-vod  ★新增      上游 L2+L3 移植：SiteApi / VodConfig / BaseLoader / SpiderLoader / Loader*      │
│                          + bean{Result,Vod,Site*,Flag,Episode,Parse,Sub,Drm,Timeshift,Url,Class,Filter} │
│                          * Site 需替换 Room 与 App 依赖为 SiteStore 端口                                │
│ :kernel-player  ✗不建    播放器二进制不可源码构建（Media3 fork / FFmpeg / MPV），单独立项              │
└────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### 6.4 用户从首页点击到播放的完整时序（目标态）

```
用户                UI(Flutter)            Adapter/KernelFacade         FongMi 业务层                网络/运行时
 │ 点海报            │                        │                          │                            │
 ├──────────────────▶│ detailProvider         │                          │                            │
 │                   ├──detail(key,id)───────▶│ SiteApi.detailContent ──▶│ site.spider()              │
 │                   │                        │                          ├─ JarLoader/Dex ───────────▶│
 │                   │                        │                          ├─ JsLoader ────────────────▶│ QuickJS 模块
 │                   │                        │                          │  Source.parse(vod)         │
 │                   │                        │◀── Vod + Flag[episodes] ─┤  (Flag 切分在核内)         │
 │                   │◀── EpisodeGroup[] ─────┤                          │                            │
 │ 点选集            │                        │                          │                            │
 ├──────────────────▶│ playerProvider         │                          │                            │
 │                   ├──play(key,flag,id)────▶│ SiteApi.playerContent ──▶│ spider.playerContent()     │
 │                   │                        │                          │  → Result{url,header,jx,   │
 │                   │                        │                          │    parse,drm,auth,subs}    │
 │                   │                        │◀─────────────────────────┤                            │
 │                   │                        │ Source.fetch(result)     │  proxy:// → 本地代理       │
 │                   │                        │ ParseJob(jx)? ───────────▶ WebView/接口解析            │
 │                   │◀── PlaySpec(全字段) ───┤                          │                            │
 │                   │ video_player(url,headers)                          │                            │
 │                   │◀─────────────────────── 首帧 ────────────────────────────────────────────────▶│
 │                   │ 每 5s 写 WatchRecord（本地）                        │                            │
```

---

## 7. KernelFacade 最终接口清单（建议版）

```kotlin
// —— 配置与站点 ——
fun loadConfig(source: ConfigSource): KernelState          // URL / JSON / 仓库(urls[]) 三种来源
fun sites(): List<SiteSpec>                                // 含 ext/jar/click/playUrl/timeout/header/categories
fun setSiteEnabled(key: String, enabled: Boolean)
fun configMeta(): ConfigMeta                               // url / version / siteCount / sha256

// —— 业务出口（全部返回 ResultDto，不再削减字段）——
fun home(key: String): ResultDto
fun category(key: String, tid: String, page: String, filter: Boolean, extend: Map<String,String>): ResultDto
fun detail(key: String, id: String): ResultDto             // ResultDto.vod + flags
fun search(key: String, keyword: String, quick: Boolean, page: String): ResultDto
fun searchAll(keyword: String, quick: Boolean, onSite: (String, ResultDto) -> Unit): SearchHandle   // epoch 取消
fun action(key: String, action: String): ResultDto

// —— 播放 ——
fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): ResultDto
fun resolve(key: String, id: String, result: ResultDto): ResultDto   // = resolvePlayerContent
fun preload(key: String, flag: String, id: String): ResultDto
fun ensureProxy(url: String)                                // proxy:// 运行时就绪
fun fetchSource(result: ResultDto): String                  // = Source.fetch（extractor 抽取）
fun parseJx(result: ResultDto, useParse: Boolean): ParseHandle       // = ParseJob
fun danmaku(url: String, emit: (JSONObject) -> Unit): AutoCloseable

// —— 运行时与模块 ——
fun runtimeState(): Map<String, ModuleState>                 // python/nodejs/quickjs/thunder/bdj/mpv
fun installModule(id: String): ModuleState
fun probeQuickJs(): String?

// —— 历史/收藏（端口化，存储由 App 决定）——
fun historyUpsert(record: HistoryDto)
fun historyList(cid: Int): List<HistoryDto>
fun keepToggle(item: KeepDto)
fun keepList(type: Int): List<KeepDto>

// —— 生命周期 ——
fun cancel(scope: CancelScope)                               // SEARCH / DETAIL / PLAYBACK / PRELOAD
fun close()
```

---

## 8. 待核实清单（明确未验证）

| # | 内容 | 为什么没验证 |
|---|---|---|
| 1 | `ParseJob`（jx）全链路能否在无 FongMi Activity 的环境跑通 | 需要 WebView 宿主 + 真实解析接口 |
| 2 | `Source` 六个 extractor 在本机的实际可用性 | 需要 Strm/ISO/BT/YouTube 等真实样本 |
| 3 | Python / Node loader 真实站点 | 模块未安装（`crawler/chaquo`、`nodejs` 均需独立运行模块） |
| 4 | JAR loader 对「非 guard 的真 jar」是否正常 | 现网 45 站全是 guard 壳，无干净 jar 样本 |
| 5 | 直播（`LiveConfig`/`Epg`/`Channel`） | 本轮范围外 |
| 6 | `NetCache` 是否真的被业务调用 | 只读了 `close()`，未做调用点全量 grep |
| 7 | 把 `app.api`（L2）移植成 `:kernel-vod` 的实际工作量 | 未做移植 spike；`BaseLoader`↔`VodConfig`↔`LiveConfig` 相互引用需要解耦 |
| 8 | `Site` 去 Room 化的影响面 | 未统计 `SiteDao` 调用点 |

---

## 9. 不改代码的前提下，下一步最该做什么（建议，未执行）

1. **先做 `:kernel-vod` 移植 spike（只编译、不接线）**：把 `SiteApi`/`VodConfig`/`BaseLoader`/`SpiderLoader`/`Loader*` + `bean{Result,Vod,Flag,Episode,Parse,...}` 搬进新模块，`Site` 用 `SiteStore` 端口替掉 Room，`App/Prefers` 用最小 `KernelContext` 替掉。**如果这一步编译通，`FongMiKernelFacade` 就能瘦成 30 行的映射壳**，双轨也能真正「以上游为准」。
2. **DTO 扩到 `PlaySpec` 全字段**（`drm/auth/timeshift/format/subs/danmaku`），播放器按字段决定行为，而不是猜。
3. **jx 解析单独立项**：需要 WebView 宿主，属 UI 侧能力，不适合塞进内核模块。
4. **给 `SiteViewModel` 的取消/超时语义建 Dart 侧等价物**（epoch + per-site timeout），否则聚合搜索在弱网下会无限等。

---

## 附录：本轮证据索引（文件:行）

**FongMi（`_fongmi_src/TV-8626650ebcbc0d028e16d859e826fcf439720f3a/app/src/main/java/com/fongmi/android/tv/`）**
`App.java:97,99,104,113` · `Startup.java:24,29` · `Constant.java:9,15,19`
`api/SiteApi.java:54,62,66,71,83,114,135,140,171,176,181,190,199,204,210,249,262,285,301,324,333,348`
`api/config/VodConfig.java:70,129,130,136,150,163,170,182,192,199,207,208,216,221,259,263`
`api/loader/BaseLoader.java:29,31-35,47-61,63,69,75,79,83,132,147,156,163,170,201,209,213,217`
`api/loader/SpiderLoader.java:19-22,24,28,41,57,70,88,102,106,111,118,128,144,154`
`bean/Site.java:37,42-117,141,160,322,343,348,351,363` · `bean/Result.java:40,45-114,124,132,145,149,153,157,164,174,180,186`
`bean/Vod.java:38-87,116,121` · `bean/Flag.java:25-39,61,65,87,91,142` · `bean/Episode.java`(4,289 B) · `bean/Parse.java:25-37,39,43,50`
`bean/History.java:31-68,89-121` · `bean/Keep.java:26-38,40-92` · `bean/Drm.java`(1,854 B) · `bean/ClearKey.java`(1,731 B)
`model/SiteViewModel.java:19,55,59,63,67,71,75,79,83,90,100,109` · `model/VideoViewModel.java:18,51,56,66,71,81,86,91,96,105,119,125`
`model/ViewModelSearchRunner.java:16,27-33,43-52` · `model/ViewModelTaskRunner.java:16,27-45,51`
`playback/vod/VodPlaybackController.java:27,76,84,130,152,157,167`
`player/media/PlaySpec.java:26-39,59,63,70,102,122` · `player/PlayerManager.java:74,102,113,124,128`
`player/parse/ParseJob.java:42-53,66-160` · `player/extractor/Source.java:26,40,55,59,92,108,116,146,165`
`service/PlaybackService.java:66,70-93` · `server/Server.java:55` · `server/Nano.java:26,28`
`db/AppDatabase.java`(2,251 B) · `db/dao/{SiteDao 296 B, HistoryDao 1,081 B, KeepDao 1,197 B, ConfigDao 1,245 B, LiveDao 816 B, TrackDao 748 B, DeviceDao 952 B, BaseDao 1,117 B}`
`catvod/net/{Download 48,230 B, Net 46,299 B, NetSocket 13,079 B, NetCache 10,069 B, OkHttp 10,210 B, NetOptions 6,930 B, NetRequest 5,922 B, NetExchange 5,866 B, ProxyRedirectInterceptor 5,580 B, NetTrace 4,152 B, NetStore 3,298 B, NetMap 2,693 B, OkProxySelector 4,644 B, CacheOptions 1,550 B, OkDns 2,229 B, OkAuthenticator 2,390 B, ProxyAuthenticator 907 B}`
`catvod/utils/{RuntimeModule 35,618 B, Trans 17,310 B, Crypto 12,785 B, Path 10,630 B, Auth 7,842 B, UriUtil 6,670 B, ...}`
`app/src/mobile/java/.../ui/activity/{HomeActivity 11,586 B, HistoryActivity, KeepActivity, SearchActivity, VideoActivity, LiveActivity}`
`app/src/mobile/java/.../ui/fragment/{VodFragment 11,272 B, TypeFragment 7,614 B, SearchFragment 8,829 B, CollectFragment 7,698 B, SettingFragment 12,494 B, ...}`

**M3CatVod（`M3CatVod/`）**
`lib/providers/catvod_providers.dart:9,15,68,73,81,90,99,108,116,150` · `lib/providers/history_providers.dart:6,77,85,108,137`
`lib/catvod/catvod_repository.dart:61,112,338,359,377,453,471,501,540` · `lib/catvod/catvod_models.dart:22-51,138-153,156-160,168-192,196-204,279-301,309-321`
`lib/ui/player/player_view.dart:96-98,312-314` · `lib/ui/site/site_view.dart:22,77,141,146,243` · `lib/ui/search/search_view.dart:29,114,127`
`android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt:35,43,50,51,55,65,72,80,89,98`
`android/adapter/src/main/kotlin/com/m3catvod/adapter/{KernelFacade.kt, KernelDtos.kt, SiteCompat.kt, DtoMapper.kt, FongMiKernelFacade.kt, DualTrack.kt, QuickJsProbe.kt}`

---

## 声明

- 本轮**只读**：未修改 `lib/**`、`lib/theme/**`、`android/app/src/main/**` 任何文件；未接入 UI、未切换数据源、未删除 Legacy、未改双轨方案、未替换站点配置。
- 文中 `⛳` 项均为本轮实际读到的源码行；`🟢` 项为本会话真机验证过的运行结果；`⟡/待核实` 项**没有**被当作结论使用。
- 未取得 FongMi 配置正文（`http://www.饭太硬.cc/tv` 被 360 WAF 拦截，见 `P2_S5_双轨过渡设计与站点清单.md`），因此本文**不含**任何来自真实配置的站点清单推断。
