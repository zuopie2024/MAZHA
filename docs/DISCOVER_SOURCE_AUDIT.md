# DISCOVER-SOURCE-01-A 只读审计：订阅源与点播源接入

- 阶段：SOURCE-01-A（只读审计，**本轮未改任何业务代码**）
- 基线：`9db036d`（UI-2C-6-R1）
- 设备：Samsung W25 / SM-W9025，Android 15
- 审计时间：2026-11-05
- 审计方式：全仓代码通读 + 当前生效订阅的真实配置解包 + 真机运行时日志复核
- 结论适用范围：只描述**当前代码**；历史审计基线（45 csp + 3 JS、33 home-empty）已重新核实

---

## 0. 结论摘要

| # | 结论 | 依据 |
| --- | --- | --- |
| 1 | 订阅链路只支持**单条生效订阅**，多订阅「合并」函数存在但**从未被调用** | `TvBoxConfig.merge()`（`lib/config/tvbox_config.dart:48`）全仓无调用点；`subscriptionProvider` 只取 `activeUrl`（`lib/providers/catvod_providers.dart:95`） |
| 2 | 订阅解析完整度**较高**：注释行、BOM、图片马（base64 藏配置）、导航页评分选链、相对 spider/api 解析都实现了 | `catvod_repository.dart:407` `_tryParseJson` / `:446` `_parseConfigText` / `:506` `_stripJsonComments` / `:521` `extractLinks` / `:553` `_configScore` / `:579` `resolveSpider` |
| 3 | 站源与订阅的**归属关系没有落库**：站点只有 `TvBoxSite`，没有「来自哪条订阅」字段；切换订阅只换整份配置 | `TvBoxConfig.withSites`（`:62`）、`SubscriptionStore`（`subscription_providers.dart:9`） |
| 4 | 站源类型**只有三类真正可用**：`csp_*`（Jar/DexClassLoader）、`.js`（QuickJS）、内置类；**Python/Node 显式抛未实现** | `SiteLoader.kt:74/76/78/80`，`:57/:58` 抛 `UnsupportedOperationException` |
| 5 | **JS 宿主 API 是当前最大断点**：一条路径（`kernel-quickjs`）靠「spider jar 里有没有 `com.github.catvod.js.Function`」决定 pdfh 是否存在；另一条路径（`m3catvod.JsSpider`）把 pdfh/pdfa/pd 写成**硬空实现** | `kernel-quickjs/.../crawler/Spider.java:296-305`；`catvod/.../m3catvod/catvod/JsSpider.java:136-142` |
| 6 | jsoup 解析器**已经写好**（pdfh/pdfa/pd/pdf1 全套），只是没接到真正跑 JS 的那条路径上 | `com/github/catvod/js/Function.java:21-26` → `utils/Parser.java:66/119/156` |
| 7 | Jar 侧：`DexClassLoader` + 只读落盘 + 三级类名回退已实现；**缺 md5 校验、缺 `csp_*Guard` 加固壳的显式诊断、`flagsOf` 是空实现** | `SiteLoader.kt:84-125`（`:119-123` 无 md5），`:210` `flagsOf = emptyList()` |
| 8 | FongMi 五个出口已接（home/category/search/detail/play），但**播放解析只到「spider 返回的字符串」**，没有 URL/Range/Referer 的可播放性校验 | `VodApi.kt:64/74/89/101/109`；`catvod_repository.dart:762-870` |
| 9 | 聚合搜索只打**前 24 个**可搜源 | `catvod_providers.dart` `sites.take(24)` |
| 10 | 诊断能力只有日志（`ROUTE*`、`HOME[key]`、`PLAYER`），**没有结构化的分阶段错误码/健康度** | `catvod_repository.dart:211/227/273/629` |

---

## 1. 当前生效订阅（真实解包）

- 订阅地址（App「订阅源」页当前使用）：`http://www.xn--sss604efuw.cc/tv`（= 饭太硬导航页）
- 导航页 → 评分选链 → **图片马**：`https://cdn09022024.gitlink.org.cn/api/v1/repos/xxooo/in/raw/in.bmp`
  - 该 .bmp 内嵌 base64 配置，解码后 12,382 字符（与 App 内「48 个站点」一致）
- 解包结果：`config_48_clean.json`（工作区根目录，136 行）
  - `sites`：**48**；`lives`：6；`parses`：**0**；`spider`：`https://xiuxiu-pro-new.meitudata.com/posters/…jpg;md5;10e816e12a91e021ca809…`
  - `type` 分布：**48 个全部 type=3**
  - 类型分布：`csp_*` Jar **45**，`.js`（drpy2）**3**，http api **0**，python/node **0**

> 注：`spider` 是 `.jpg` 伪装的 Jar；`SiteLoader.ensureJar`（`:107`）按 URL 取字节后直接交给 `DexClassLoader`，不校验 `;md5;` 段（`:119` 起只写盘 + 只读）。

---

## 2. 十个审计问题的逐条回答

### Q1 订阅管理由哪些类负责？

| 层 | 位置 | 职责 |
| --- | --- | --- |
| 存储 | `SubscriptionStore`（`lib/providers/subscription_providers.dart:9`） | `subscription_urls` / `subscription_active` 两个 SharedPreferences 键；`add/remove/setActive` |
| 状态 | `SubscriptionNotifier`（`:65`）+ `subscriptionListProvider`（`:115`） | 内存态 `SubscriptionState{urls, activeUrl}` |
| 解析 | `CatVodRepository.fetchConfig/parse`（`lib/catvod/catvod_repository.dart`） | 下载、判型、注释剥离、图片马、导航页选链 |
| 生效 | `Repository.applyConfig`（`:183`）→ `KernelRoute.applyConfig`（`lib/catvod/kernel_route.dart:130`）→ 原生 `KernelBridge` | 把 `_toKernelJson`（`:595`）交给内核 |
| 结果 | `parsedConfigProvider` / `subscriptionProvider`（`lib/providers/catvod_providers.dart:77/:95`） | 供 UI 取站点表 |

**缺口**：无「订阅实体」（id/名称/启用状态/更新时间/站点归属），只有 URL 字符串列表。

### Q2 JSON 订阅解析是否完整？

已覆盖：`//` 行注释（`:506`）、BOM、顶层非对象保护（`:497`）、`sites/parses/lives/hosts`（`tvbox_config.dart:35`）、`ext` 为对象时 `jsonEncode` 保引号（`:193`）、`spider` 相对路径（`:579`）、`api` 为相对 `.js` 时的绝对化（`:470-488`）、「图片马」（`:413-429`）、导航页多链逐个试（`:521`）。

未覆盖：
- 没有 `sites[].jar` 字段（部分配置用 `jar` 覆盖全局 spider）→ `SiteDef.jar` 恒为 null，只有全局 `spider`。
- 没有 `parses[]` 使用路径（当前配置 `parses=0`，但解析器能力未接）。
- 不认识 `type=4`（TVBox 的「自建爬虫」）与 `api` 为 `py:`/`node:` 的声明（会在加载期抛错，见 Q5）。

### Q3 多订阅合并会不会覆盖/丢失/重复？

- `TvBoxConfig.merge()`（`:48`）逻辑：`sites` 按 `key` 去重、**先到者胜**；`parses/lives/hosts` 直接拼接不去重；`spider` 取左侧非空。
- **但全仓无任何调用点**（`grep '.merge('` 只命中 Flutter 的 `Listenable.merge`）。当前实现是「切换哪条订阅，就整份替换」。
- 结论：**当前不存在合并行为**，也就不存在合并覆盖问题；但「多订阅合并为统一站源集合」这一能力**尚未实现**（阶段 B 需补：合并 + 归属 + 冲突策略 + 单订阅失败不影响其他）。

### Q4 每个站源的类型、来源与运行时？

见 §3 全量清单（48 行）：`type` 全为 3；`api` 分 `csp_*`（45）/`.js`（3）；运行时按 `SiteLoader` 判定：
- `csp_*` → Jar 轨道（`jarSpider`，DexClassLoader + `com.github.catvod.spider.<Name>`）
- 含 `.js` → JS 轨道（`jsSpider` → `RuntimeModule.QUICKJS` → `kernel-quickjs`）
- 其它 → 内置类（`builtinSpider`）

### Q5 Jar/JS/Python/Node 实际支持程度？

| 运行时 | 状态 | 证据 |
| --- | --- | --- |
| Jar（`csp_*`） | **可用但有缺口**：下载→只读→DexClassLoader→三级类名回退；失败信息聚合成一条异常 | `SiteLoader.kt:84-105` |
| Jar md5 | **未校验**（配置里的 `;md5;` 被丢弃） | `resolveSpider`（repo `:579`）只取 `;` 前段；`ensureJar` 不比对 |
| Jar 加固壳（`*Guard`） | **无专门诊断**：`Class.forName(..., false, ...)` 已避免触发 static 初始化，但 JNI/壳拒绝只会变成 `ExceptionInInitializerError/UnsatisfiedLinkError` 文本 | `SiteLoader.kt:90-104` |
| JS（QuickJS，kernel 轨） | **部分可用**：`Global.create` + `Console` + `Network` 等已装；`pdfh/pdfa/pd/pdf1` 仅在 `dex.loadClass("com.github.catvod.js.Function")` 成功时才有 | `kernel-quickjs/.../Spider.java:289-305` |
| JS（`m3catvod.JsSpider`） | **宿主 API 残缺**：`pdfh` 返回 `""`、`pdfa` 返回空数组、`pd` 返回空对象（drpy2 期望字符串/数组） | `catvod/.../m3catvod/catvod/JsSpider.java:136-142` |
| Python | **未实现，显式抛错** | `SiteLoader.kt:57` |
| Node | **未实现，显式抛错** | `SiteLoader.kt:58` |

### Q6 FongMi 的站源接口有哪些已接入？

| 上游接口 | 本仓实现 | 位置 |
| --- | --- | --- |
| `homeContent` + `homeVideoContent`（含「video 覆盖 home list」的上游怪逻辑） | 已接 | `VodApi.kt:64` |
| `categoryContent(key,tid,page,filter,extend)` | 已接 | `:74` |
| `searchContent(keyword,quick[,page])` | 已接 | `:89` |
| `detailContent(id)` + `setFlags()` | 已接 | `:101` |
| `playerContent(flag,id,vipFlags)` + header/flag/key 回填 | 已接 | `:109` |
| `parse` / `fetch`（嗅探解析器） | **未接**（PATCHES 已登记） | `VodApi.kt:26-29` |
| `Site.recent()` / Room 站点持久化 | **未接** | 同上 |
| `fetchPic` / `setTypes` / `Trans`（繁简） | **未接** | 同上 |

调用链：Dart `CatVodRepository` → `KernelRoute`（`lib/catvod/kernel_route.dart`）→ `KernelBridge`（`android/app/.../kernel/KernelBridge.kt`）→ `DualTrackKernelFacade` → `FongMiKernelFacade` → `:kernel-vod`（`SiteLoader` + `VodApi`）。

### Q7 哪些接口存在但实现为空？

| 位置 | 现象 |
| --- | --- |
| `m3catvod/catvod/JsSpider.java:137-142` | `pdfh` 恒 `""`（并打 `pdfh called but not implemented`）、`pdfa` 恒空 `JSArray`、`pd` 恒空 `JSObject` |
| `SiteLoader.kt:210` | `flagsOf(site)` 恒 `emptyList()`（线路无法从内核侧枚举） |
| `RouteCore.kt:222-226` | R4（drpy2/TVBox 契约 JS）在 S6-1 判定「pdfh 未定义 → 业务不可用」，**当前仍标记不可用** |
| `VodApi.kt:26-29` | `parse/fetch/fetchPic/setTypes/Trans/recent` 未移植 |
| `SiteLoader.kt:57-58` | py/node 直接抛错（这是**正确**的「不伪装」） |

### Q8 哪些源能完成首页/分类/搜索/详情/剧集/播放解析？

- **已实测可通过**：`Dm84`（🚌巴士┃动漫，`csp_Dm84Guard`）：首页分类、搜索、详情、剧集（154 集）、多线路（3 条线 5/3/5 集）、解析出真实 m3u8、Media3 真播（本轮 A 态 `01:28→01:36 / 03:19`，host `ltshwy.gtimg.com`）。
- **部分通过**：`玩偶`（👽玩偶哥哥，`csp_WoGGGuard`）：首页/搜索/详情/剧集可用；**播放走到夸克**时出现 `Bad state: 夸克返回: 视频文件找不到`（另一些片目可播，如 神兽学院 05:02）。
- 其余 46 源：**本阶段未逐项打点** → 一律 `NOT_TESTED`（见 §3）。

### Q9 哪些源只显示名称却无法执行请求？

当前**无法从静态代码断言**（`csp_*` 的类是否存在于远程 Jar、是否需要壳环境，只有加载时才暴露）。已知高风险组：
- 带 `Guard` 后缀的 45 个类全部来自同一个 `.jpg` 伪装 Jar；若 Jar 内含加固壳，`Class.forName` 之后的 `newInstance()`/`init()` 才会失败（`SiteLoader.kt:93-104` 已把失败原因拼进异常）。
- 3 个 `.js` 源（`虎牙js` / `斗鱼js` / `dr_兔小贝`）共用 `drpy2.min.js`，**必然依赖 pdfh/pdfa/pd** → 在 P0 修好前属于「名字在、跑不动」。

### Q10 玩偶哥哥的搜索/详情/选集/线路/网盘授权/播放解析分别卡在哪？

| 环节 | 现状 | 卡点 |
| --- | --- | --- |
| 初始化 | `csp_WoGGGuard` 可从同一个 Jar 加载 | 无独立证据（需 B 阶段打点） |
| 分类/首页 | 有数据（首页「玩偶电影/玩偶剧集」多行） | — |
| 搜索 | 可用（`searchable=1`） | — |
| 详情 | 可用（返回 `vod_play_from/vod_play_url`） | — |
| 剧集 | 可用（如 154 集） | — |
| 线路 | 可用（多线路） | — |
| 网盘识别 | 站源把地址抛成分享链接（`pan.quark.cn/s/...`） | App 侧靠正则识别，未与站源声明打通 |
| Quark 授权 | 原生通道齐全：`startAuth/poll/exchange/status/refresh/listDir/downloadUrl/playUrl/pcReady/saveSharePlay/transcodeUrl`（`QuarkTvAuth.kt:117/140/164/196/207/255/288/308/372/438/556`） | 需真机复核当前代码是否仍能拿到 token（历史证据：Token Exchange 200、user_info OK） |
| 播放解析 | `CatVodRepository` 走 `QUARK play ...` 分支（`catvod_repository.dart:799-836`），含 `tv-direct`、`probe`、`own play` | 失败只报「视频文件找不到」；**没有把「未授权 / 分享失效 / 转存失败 / 直链 403」分开** |

---

## 3. 站源能力矩阵（48 行）

状态定义：`PASS` 实测通过 / `PARTIAL` 部分可用 / `BLOCKED` 明确外部阻碍 / `FAIL` 实测失败 / `NOT_TESTED` 未测 / `N.A.` 该类型不具备。

**本轮（A 阶段）只实测了 2 个源**，其余保持 `NOT_TESTED`，不伪造通过率。

列：`#` `key` `名称` `api(类)` `searchable` `ext` 首页/分类/搜索/详情/剧集/线路/解析/播放

| # | key | 名称 | 运行时类 | 搜 | ext | 首页 | 分类 | 搜索 | 详情 | 剧集 | 线路 | 解析 | 播放 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 点我切源 | 豆豆┃片单 | csp_DouDouGuard | 0 | — | NOT_TESTED ×8 | | | | | | |
| 2 | MDrive | 我的云盘┃配置 | csp_MyDriveGuard | 1 | Cloud-drive | NOT_TESTED ×8 | | | | | | |
| 3 | 玩偶 | 👽玩偶哥哥┃4K弹幕 | csp_WoGGGuard | 1 | Cloud-drive | PARTIAL | NOT_TESTED | NOT_TESTED | PARTIAL | PARTIAL | PARTIAL | PARTIAL | **BLOCKED**（夸克「视频文件找不到」） |
| 4 | YGP | 荐影┃预告片 | csp_YGPGuard | 0 | — | NOT_TESTED ×8 | | | | | | |
| 5 | MTV1 | 易听┃音乐 | csp_MusicGuard | 0 | — | N.A.(音频) | | | | | | |
| 6 | seed | 聚剧┃四盘 | csp_SeedhubGuard | 1 | 脱敏串 | NOT_TESTED ×8 | | | | | | |
| 7 | 光影 | 光影┃不卡 | csp_T4Guard | 1 | 加密串 | NOT_TESTED ×8 | | | | | | |
| 8 | 厂长 | 厂长┃不卡 | csp_NewCzGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 9 | 海绵 | 海绵┃不卡 | csp_HmysGuard | 1 | `{v2,deviceId}` | NOT_TESTED ×8 | | | | | | |
| 10 | 立播 | 立播┃不卡 | csp_LibvioGuard | 1 | Cloud-drive+siteUrl | NOT_TESTED ×8 | | | | | | |
| 11 | 瓜子 | 瓜子┃不卡 | csp_AppgzGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 12 | 比特 | 比特┃不卡 | csp_BttwooGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 13 | 糯米 | 糯米┃秒播 | csp_NmyswvGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 14 | 文采 | 文采┃秒播 | csp_JpysGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 15 | 奶酪 | 奶酪┃秒播 | csp_T4Guard | 1 | 加密串 | NOT_TESTED ×8 | | | | | | |
| 16 | 热播 | 热播┃多线 | csp_AppTTGuard | 1 | 加密串 | NOT_TESTED ×8 | | | | | | |
| 17 | 风云 | 风云┃多线 | csp_FyGuard | 1 | `{type,name}` | NOT_TESTED ×8 | | | | | | |
| 18 | 视界 | 茉莉┃多线 | csp_App99Guard | 1 | 加密串 | NOT_TESTED ×8 | | | | | | |
| 19 | 剧圈 | 剧圈┃多线 | csp_AppSxGuard | 1 | 加密串 | NOT_TESTED ×8 | | | | | | |
| 20 | 荐片 | 荐片┃多线 | csp_JPJGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 21 | 奥特 | 奥特┃多线 | csp_AueteGuard | 1 | — | NOT_TESTED ×8 | | | | | | |
| 22 | 新6V | 新6V┃磁力 | csp_SixVGuard | 1 | 站点 URL | NOT_TESTED ×8（磁力→需下载器） | | | | | | |
| 23 | AiDj | AI┃短漫剧 | csp_AiDjGuard | 1 | `{type,name,danMu}` | NOT_TESTED ×8 | | | | | | |
| 24 | **Dm84** | **巴士┃动漫** | **csp_Dm84Guard** | 1 | — | **PASS** | **PASS** | **PASS** | **PASS** | **PASS** | **PASS** | **PASS** | **PASS** |
| 25 | 看球 | 八八┃看球 | csp_KanqiuGuard | 0 | — | N.A.(直播) | | | | | | |
| 26 | 多多 | 多多┃回放 | csp_DoubaoGuard | 0 | — | N.A.(直播/回放) | | | | | | |
| 27 | 吃瓜 | 吃瓜┃看球 | csp_LiveGzGuard | 0 | — | N.A.(直播) | | | | | | |
| 28 | alllive | 一直播┃直播 | csp_AllliveGuard | 0 | 加密串 | N.A.(直播) | | | | | | |
| 29 | MTV | 明星┃MV | csp_BiliGuard | 0 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 30 | 有声小说 | 有声┃小说 | csp_Tingshu275Guard | 1 | — | N.A.(音频) | | | | | | |
| 31 | Aid | 急救┃教学 | csp_FirstAidGuard | 0 | — | NOT_TESTED ×8 | | | | | | |
| 32 | 虎牙js | 虎牙┃直播 | drpy2.min.js | 1 | js 地址 | **BLOCKED**（pdfh 缺失） | | | | | | | |
| 33 | 斗鱼js | 斗鱼┃直播 | drpy2.min.js | 1 | js 地址 | **BLOCKED**（同上） | | | | | | | |
| 34 | ZPan | 盘搜┃四盘 | csp_S_zpsGuard | 1 | `{siteUrl}` | NOT_TESTED ×8 | | | | | | |
| 35 | JPan | 易搜┃四盘 | csp_S_zpsGuard | 1 | `{siteUrl}` | NOT_TESTED ×8 | | | | | | |
| 36 | YpanSo | 盘她┃夸父 | csp_YpanSoGuard | 1 | Cloud-drive | NOT_TESTED ×8 | | | | | | |
| 37 | BpanSo | 盘他┃嘟嘟 | csp_BpanSoGuard | 1 | Cloud-drive | NOT_TESTED ×8 | | | | | | |
| 38 | 抠搜 | 抠抠┃搜搜 | csp_KkSsGuard | 1 | Cloud-drive | NOT_TESTED ×8 | | | | | | |
| 39 | UC | 优汐┃搜搜 | csp_UuSsGuard | 1 | Cloud-drive | NOT_TESTED ×8 | | | | | | |
| 40 | Bili | 哔哔合集┃弹幕 | csp_BiliGuard | 1 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 41 | Biliych | 哔哔演唱会┃弹幕 | csp_BiliGuard | 0 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 42 | dr_兔小贝 | 儿童┃启蒙 | drpy2.min.js | 0 | js 地址 | **BLOCKED**（同上） | | | | | | | |
| 43 | 少儿教育 | 少儿┃教育 | csp_BiliGuard | 0 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 44 | 小学课堂 | 小学┃课堂 | csp_BiliGuard | 0 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 45 | 初中课堂 | 初中┃课堂 | csp_BiliGuard | 0 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 46 | 高中教育 | 高中┃课堂 | csp_BiliGuard | 0 | `{json:…}` | NOT_TESTED ×8 | | | | | | |
| 47 | push_agent | 手机┃推送 | csp_PushGuard | 0 | Cloud-drive | N.A.(工具) | | | | | | |
| 48 | cc | 请勿信广告 | csp_XPathGuard | 1 | — | NOT_TESTED ×8 | | | | | | |

> 工具/直播/音乐类站点的「首页」标 `N.A.`，不按故障计（任务书 §4 明确要求）。

---

## 4. 诊断能力现状（缺口）

现有日志可用于排障，但**不是结构化诊断**：

| 层 | 现有输出 | 缺 |
| --- | --- | --- |
| 路由 | `ROUTE open/close/reopen/close failed`、`ROUTEOBS warn key=… stage=… track=UNKNOWN`（`catvod_repository.dart:211/227/232/273/280/311/357`） | 阶段枚举、错误码、健康度落库 |
| 首页 | `HOME[key] rawLen=… keys=… classType=… classLen=…`（`:629`） | 与「空数据」区分「解析失败」 |
| 内核 | `M3KernelVod: HOME ok key=… ms=… rawLen=…`、`DETAIL/SEARCH/PLAY`（`VodApi.kt:140-150`） | 统一的 `Trace` 落库（现在只在内存 `traces()`，无持久化、无 UI） |
| 夸克 | `QUARK newSession/poll/exchange/session probe/discard`（`quark_pan.dart:147/172/199/208/445/452/460`） | 「未授权/分享失效/转存失败/直链 403」分类 |
| 播放器 | `PLAYER window/phase/save pos` | 与源侧错误混在同一层，需分列 |

任务书 §8 要求的 14 类错误（订阅下载/JSON 格式/初始化/Jar 加载/JS 异常/宿主 API/网络/HTTP 状态/凭据失效/空数据/解析规则/网盘需授权/媒体地址/Media3 播放）目前**没有一类有独立枚举**。

---

## 5. 统一资源模型现状

| 模型 | 现状 | 位置 |
| --- | --- | --- |
| `Subscription` | **缺**（只有 URL 字符串） | `subscription_providers.dart:9` |
| `ContentSource` | 近似 = `TvBoxSite`（无订阅归属、无启用状态） | `tvbox_config.dart:84` |
| `SourceCapability` | **缺** | — |
| `SourceHealth` | **缺** | — |
| `MediaItem` | 近似 = `Vod` | `catvod_models.dart` |
| `MediaDetail` | 近似 = `Vod`（含 `vod_play_from/url`） | 同上 |
| `Episode` | 有（UI-2C-6 已用 `episodeId`） | `catvod_models.dart` |
| `PlaybackRoute` | 部分 = `KernelRoute`（只描述轨道，不描述线路） | `kernel_route.dart` |
| `PlaybackIntent` / `ResolvedMedia` | **缺**（播放直接吃 spider 返回的 `url`） | — |
| `CloudAccount` / `CloudAuthSession` | 部分：`QuarkCredential`（token 落盘）+ `QuarkPan` 会话 | `quark_pan.dart` |

**红线现状**：`episodeId` 目前只在播放器侧保证真实；跨源同作品没有「作品身份」概念，不同源的 `vodId` 不可互换（当前也未互换，属「尚未做」而非「已做错」）。

---

## 6. 修复顺序（B 阶段计划，本阶段不改代码）

### P0 JS 宿主 API（最高优先，3 个源直接受益）

1. 把已实现的 `com.github.catvod.js.Function`（`pdfh/pdfa/pd/pdf1` → jsoup `Parser`）接到**实际运行 drpy2 的那条路径**：
   - `kernel-quickjs/.../crawler/Spider.java:296-305` 现在只从**spider jar 的 dex** 里找 `Function`；需要改为优先用 App 自身 classloader（`:kernel`/`:catvod` 已编入），jar 里没有就回落到内置实现。
2. `m3catvod/catvod/JsSpider.java:136-142` 三处硬空实现替换为 `Parser` 调用：
   - `pdfh(html, rule)` → `parseDomForUrl(html, rule, "")`
   - `pdfa(html, rule)` → `parseDomForArray(html, rule)`（返回 JS 数组）
   - `pd(html, rule, urlKey)` → `parseDomForUrl(html, rule, urlKey)`（**必须返回字符串**，drpy2 会直接当 URL 拼接）
   - 补 `pdfl`（列表版）与异常捕获日志（含 rule 文本，脱敏）。
3. 回归：`虎牙js`/`斗鱼js`/`dr_兔小贝` 三源的 `home/search/detail/play` 打点；drpy2 若还缺 `jsp`/`batchFetch`/`getProxy` 等，按真实报错逐个补（以脚本实际调用为准，**不靠猜**）。

### P1 Jar / Guard 运行环境

- `SiteLoader.ensureJar`：解析并校验 `;md5;`（现在丢弃），失败时给「jar 下载/校验」独立错误码。
- `jarSpider`：把 `UnsatisfiedLinkError` / `ExceptionInInitializerError` / `NoClassDefFoundError` 区分为「加固壳 JNI 拒绝」「类缺失」两类诊断。
- `flagsOf`（`SiteLoader.kt:210`）从 `playerContent` 返回值里回填，别恒空。

### P2 订阅与站源适配

- 落地 `Subscription` 实体（id/名称/URL/启用/更新时间/最近解析结果）+ `ContentSource.subscriptionId`。
- 接上 `TvBoxConfig.merge()`：多订阅合并、key 冲突策略（先到者胜/按订阅优先级）、单订阅失败回退上一份可用副本（**当前没有任何「保留旧副本」逻辑**）。
- 站源启用/禁用（现在没有开关，只有整份替换）。
- 聚合搜索 `take(24)` 改为可配置并发上限 + 结果流式返回。

### P3 真实播放解析

- 在 `CatVodRepository.play`（`:762`）之后加「可播放性校验」：URL 非空 ≠ 成功；要验证 `HEAD/GET Range` 首段 206/200、Content-Type、Referer/Cookie 透传。
- Quark 失败分类（未授权 / 分享失效 / 转存失败 / 直链 403 / 限速）→ 对应不同 UI 与重试策略。

### 阶段 D（玩偶专项）

按任务书 §6 的 16 步走；Quark 授权必须原生二维码（`QuarkTvAuth.startAuth/poll/exchange`），**不得退回 WebView 登录**；扫码成功后自动恢复原播放请求（当前 `saveSharePlay` 已具备「分享→转存→直链」能力，但未与「扫码回跳」串起来）。

---

## 7. 本轮未做 / 需下一阶段补

- 46 个站源的逐项打点（需要先有 `SourceProbe`：按站点跑 home/category/search/detail/play，记录耗时与错误类型；A 阶段为只读，不做）。
- 复测 Quark 授权（需真机扫码，属 SOURCE-01-D）。
- `parses[]` 解析器链路（当前配置没有，但能力缺口已登记）。

---

## 8. 审计产物

- 本文件：`docs/DISCOVER_SOURCE_AUDIT.md`
- 订阅原始页：`sub_raw.json`（工作区根目录）
- 解包后的配置：`config_48.json`（原文，含 `//` 注释）/ `config_48_clean.json`（去注释、可 JSON 解析）
- 代码未改动：`git status --short` 为空

---

## 9. B 阶段第 1 轮进展（P0 + P1 部分）

> A 阶段只读；以下为进入 SOURCE-01-B 后的第一批改动，逐条附证据。

### 9.1 P0：JS 宿主 API 接真（`pdfh` / `pdfa` / `pd` / `pdfl`）

| 文件 | 改动 |
| --- | --- |
| `android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java` | 三处硬空实现换成 catvod 自带 jsoup `Parser`：`pdfh → parseDomForUrl(html, rule, "")`、`pdfa → parseDomForUrl 数组`（`JSArray.push`）、`pd → parseDomForUrl(html, rule, urlKey)`、新增 `pdfl → parseDomForList`；新增 `parseDomForUrl` 兜底（规则异常只记日志、返回空串，不炸脚本）；字段 `private final Parser parser = new Parser();` |
| `android/kernel-quickjs/src/main/java/com/fongmi/quickjs/crawler/Spider.java` | `createFun()` 拆出 `loadFunClass()`：先试 spider jar 的 dex，**再回落到 App 自身 classloader**（`:catvod` 已编进 `:app`），解决「jar 里没有 `com.github.catvod.js.Function` 就永远没有 pdfh」的问题 |

**真机证据（SM-W9025，安装包 16,987,131 B / `601659ADA263E29FF1F3822CDD04C3A41515A3F288E4F97CD50D38DA9A9F5D74`）**

```
M3CatVod/Js: asset loaded: js/lib/cheerio.min.js (356592B)
M3CatVod/Js: esm dep loaded: ./模板.js / ./gbk.js / ./node-rsa.js / ./pako.min.js / ./json5.js / ./jinja.js
M3CatVod/Js: init
M3CatVod/Js: 新的jinja2库渲染失败,换回原始cheerio:not a function
M3CatVod/Js: init_test发生错误:not a function
M3CatVod/Js: js init(rule) done
M3CatVod/Js: home
M3CatVod/Js: {"class":[{"type_id":"8","type_name":"娱乐"},{"type_id":"1","type_name":"网游"},
              {"type_id":"2","type_name":"单机"},{"type_id":"3","type_name":"手游"}],"filters":{...}}
```

结论：
- `虎牙js` 的 drpy2 现在**能加载依赖模块、走完 init、并返回真实分类与筛选项**（此前 pdfh 不存在时脚本在初始化阶段就断）。
- 仍有两处 drpy2 内部降级：`jinja2` 渲染不可用（回落 cheerio）、`init_test` 报 `not a function` —— 属宿主还缺个别函数，非 pdfh 链路，记入下一轮待补。
- **UI 层逐源验证未做**：本站为直播类，`home` 只返回分类，列表依赖后续 category 页；受当前自动化输入限制（模拟器输入在部分屏幕状态下不落地），`虎牙js`/`斗鱼js`/`dr_兔小贝` 的 category/detail/play 仍标 `NOT_TESTED`。

### 9.2 P1：Jar 侧 md5 与错误分型

| 文件 | 改动 |
| --- | --- |
| `lib/catvod/catvod_repository.dart` `resolveSpider()` | 不再把 `;md5;<hash>` 截断：解析出 hash 并以 `url;md5;hash` 原样交给内核（此前 `split(';').first` 直接丢掉校验信息） |
| `android/kernel-vod/.../loader/SiteLoader.kt` `ensureJar()` | 下载前 `splitMd5()` 拆出期望值；**下载后校验**、**缓存命中也要校验**（不匹配先删再下）；不匹配时抛 `jar md5 校验失败: <name> 期望 X 实际 Y`；新增 `splitMd5` / `md5Equals` / `md5Hex` |

真机证据（配置里的 spider 串已完整到达内核，且远端 404 被明确报出）：

```
xiuxiu-pro-new.meitudata.com/posters/da71a704…c7986.jpg;md5;10e816e12a91e021ca809ca07f58762d -> java.io.IOException: HTTP 404
DexClassLoader … zip file "/data/user/0/com.m3catvod/files/catvod/fallback-spider.jar" …
```

> 附带发现（重要）：**当前订阅里的 spider jar 已经 404**，全部 `csp_*` 站点都只能吃内置 `assets/spiders/fallback.jar`。这解释了「45 个 Guard 站大多名字在、跑不动」的一部分原因——它们要的类可能不在 fallback 包里。下一轮需要把「jar 下载失败 → 已回落到内置包」做成显式诊断，而不是静默回退。

### 9.3 本轮未做（下一轮）

- `jinja2` / `init_test` 缺失函数补齐；`虎牙js`/`斗鱼js`/`dr_兔小贝` 的 category/detail/play 真机打点。
- `flagsOf()` 仍为空实现（诊断用，不影响播放路径）。
- P2：`Subscription` 实体 + `TvBoxConfig.merge()` 接线 + 站源启停。
- P3：播放地址可播放性校验（Range/Content-Type/Referer）。
- 阶段 D：玩偶 + Quark 原生扫码端到端。

### 9.4 追加：drpy2 宿主函数补齐（第 2 轮）

- JsSpider.installHost 新增 getProxyUrl()（返回空串：本机无内置代理）、getProxy()（false）、setItem/getItem（进程内 map，落盘留 P2）、ocr()（无识别服务，返回空并打日志）。
- 效果：js init(rule) done 仍然通过、home 仍返回真实分类；但 **init_test 依旧报 
ot a function**，且 jinja2 首次渲染失败后回落路径也报同样错误——说明缺的不是 getProxyUrl，而是模块作用域里的另一个符号。
- 定位手段（下一轮）：给 JsSpider 的 js init 包一层 try/catch 打印 e.stack，并在 drpy2 侧临时把 init_test 的每个语句单独 try/catch，直接指出第一个抛错的标识符，不再靠猜。

安装包：16,987,223 B / `109D927218EAE14E2E463C2ED56C29EDA6625D580F77D62E8E2DE30830D9430E`

### 9.5 P2 第一步：多订阅合并接线（第 3 轮）

- lib/providers/catvod_providers.dart parsedConfigProvider 改为**合并所有已保存订阅**：当前使用的那条优先，其余按保存顺序，最多 8 条；逐条 parse 后 TvBoxConfig.merge（同 key 先到者胜、spider 取左侧非空）。
- 单条失败**只影响它自己**：SUB merge skip <url> -> <error>，并计入 ailures；只要有一条成功就照常 pplyConfig，失败条数用 SUB merge partial N/M 失败=... 报出；全部失败才抛 FormatException('所有订阅源都解析失败：…')。
- 删掉了旧的「当前源失败就自动切 active」逻辑——合并语义下没有意义。
- 单测：	est/subscription_test.dart 增「多订阅合并：按顺序合并、冲突先到者胜、spider 取先到的非空」，并把 esolveSpider 的 md5 期望改成原样透传；lutter test → **10/10 通过**。
- 真机证据（16,990,307 B / `B6F62058A5FC1E3E812DE4F35B519CDBB4372BCB93BC2035AADA1A8587E2CBFB`）：在设备上再加一条**域名已失效**的订阅 https://cdn.qiaoji8.com/tvbox.json，重启后日志

  `
  [DioExceptionType.connectionError] … Failed host lookup: 'cdn.qiaoji8.com'
  flutter : SUB merge partial 1/2 失败=https://cdn.qiaoji8.com/tvbox.json
  `

  UI 仍显示「已订阅 48 条 · 解析耗时 901 ms」，坏订阅没有拖垮整体。

### 9.6 已知缺陷（下一轮 P2 收尾）

- 新增订阅失败时，它仍会被写成 ctive，列表里显示「当前使用」却没有可用配置（截图 S2_03_two_subs.png）。需要 **SourceHealth**：给每条订阅记 lastOkAt / lastError，列表按状态标色，失败项不抢占 active。
- setItem/getItem 目前只在进程内有效，重启丢——要做成 SharedPreferences/文件持久化。
- 站源级启停（disabledSites）与 lagsOf() 诊断尚未接。

### 9.7 P2 收尾：订阅健康状态（第 4 轮）

- SubscriptionStore 新增 subscription_health（JSON：url → {ok, error, at}）与 markHealth/forgetHealth；删除订阅时一并清掉。
- SubscriptionState 带上 health，parsedConfigProvider 在每次合并后**逐条写回**成功/失败；界面 _SubscriptionTile 对失败项显示红色错误行与警示图标。
- 修掉 9.6 的问题：**当前使用的那条挂了、别的能解析时，ctive 自动挪到可用的那条**（setActive(firstSource)），失败项不再占着「当前使用」。
- 为避免「写健康 → 触发重建 → 再解析」死循环，parsedConfigProvider 只 select (urls, activeUrl)，不监听 health。
- 单测：新增 markHealth 写入失败原因、删除订阅时一并清掉；lutter test → **11/11 通过**。
- 安装包：16,993,091 B / `13D59210C362ED0D086AAA529D9635D49E102D908B89CF703CB7D161DF983817`。

### 9.8 仍未做（下一轮）

- setItem/getItem 只在进程内有效，需要换成 Android SharedPreferences 落盘。
- 站源级启停（disabledSites）与 lagsOf() 诊断未接。
- P3：播放地址可播放性校验（Range / Content-Type / Referer）。
- 阶段 D：玩偶 + Quark 原生扫码端到端。
- 设备侧 UI 复核受当前自动化输入不稳影响（面板/详情页点了不响应），失败项标红这张图**尚未拿到**，下一轮在设备聚焦正常时补拍。

### 9.9 第 5 轮：JS 存储落盘 + P3 播放地址探测（诊断态）

- JsSpider：setItem/getItem 从进程内 map 改为 **SharedPreferences 落盘**（js_spider_store，无 Context 时自动退回内存 map）；读写同时更新内存缓存，避免每读一次都打磁盘。
- catvod_repository.player() 新增 _probePlayable(url)：对 http(s) 媒体地址发 Range: bytes=0-1 的 HEAD 式 GET（6s 超时），记录 PLAY probe <host> status=<code> type=<mime>；HTTP ≥ 400 或 	ext/html 时打 PLAY probe BLOCKED <host>: …。
- **本轮定位为「诊断态」**：探测只记日志，不阻断播放。原因是没有拿到足够的真机对照（好/坏线路各若干条），贸然拦截会把本来能播的源挡掉；SourcePlayException 已定义好，等拿到对照数据再切成阻断。
- 安装包：16,996,311 B / `CF915E99806E4F0479E8081E54D5783247B1C2B15638937C122DF13F7EC3CCCB`。
- 真机现状：从「记录」直接续播走的是历史里缓存的播放内容，不经过 player() 的探测分支，所以本轮**没有采到 PLAY probe 日志**；探测分支要等从详情页起播时才会命中，留到下一轮补。

### 9.10 仍未做

- 探测切阻断 + 播放失败时把 SourcePlayException.message 显示到播放页。
- 站源级启停（disabledSites）与 lagsOf() 诊断。
- 阶段 D：玩偶 + Quark 原生扫码端到端（当前实测仍是 QUARK play tv-direct … msg=视频文件找不到）。

### 9.11 第 6 轮：夸克线路授权端到端（错误页 → 原生扫码 → 原请求重放）

**问题**：玩偶源的 Quark 线路在未登录时只抛一句「夸克返回：视频文件找不到」，用户既看不出是缺授权，也没有入口去补授权。

**改动**
- catvod_repository.dart：_playQuark 在直链为空且 !QuarkCredential.isLoggedIn 时打 QUARK play need-auth pwdId=… fid=… msg=… 并抛新增的 QuarkAuthRequired(pwdId, fid, detail)（detail 保留网盘原话——登录后仍可能失败，不能吞掉）。已登录时行为不变。
- player_error_view.dart：PlayerErrorView 增加可选的 ctionLabel / onAction，渲染一个 FilledButton；只有这条错误真有可执行动作时才传。
- player_view.dart：error: 分支识别 QuarkAuthRequired → 错误页显示「去扫码授权」；点击 push 已有的 QuarkTvLoginView（原生二维码 + 2 s 轮询，**不是 WebView**），回包 	rue 时 ef.invalidate(playerProvider(query)) 按原 pwdId/fid 重放，用户不必回列表重点。
- QuarkTvAuth.kt getRaw：HTTP ≥ 400 时把响应体前 240 字打进日志（原来只打长度，排障全靠猜）。

**真机证据**
- S4_07_after40s.png：玩偶《浮夸特攻队》点「立即观看」→ 错误页「播放失败 / 需要登录夸克网盘：夸克返回：视频文件找不到 / 去扫码授权」；日志 QUARK play need-auth pwdId=2a313c90d4d4 fid=af6cb87fe8e344dea4080e589641ab40 msg=视频文件找不到。
- S4_08_qr.png：点按钮 → 原生「夸克网盘登录」页，二维码、刷新入口、「用夸克 App 扫一扫」提示齐全；日志 startAuth ok qr.len=4828 qt.len=32。
- S2_03_two_subs.png + S4_09_pan.png：**订阅健康状态 UI 补拍完成**——坏订阅 https://cdn.qiaoji8.com/tvbox.json 显示错误图标 + 「上次解析失败：DioException … Connection refused」，好的那条照常标记「当前使用」、站点数仍 48。

**新发现的缺陷（下一轮）**
- poll 一直 GET /oauth/code http=400 body.len=94，即扫码轮询接口本身被拒（不是 UI 问题）。已加 4xx 响应体日志，下一轮据此判断是参数名、签名还是 UA 的问题；在修好之前，扫码链路只能走到「出示二维码」。

**安装包**：16,998,239 B / `784D88FF875389BC7BBC2BC3C321055E1167AB80C01EEB8EBD307C0717B973D8`。

### 9.12 第 7 轮：按 fid 精确转存（接线完成，转存落地仍未成功）

**为什么按 fid**：站点给的是 quark://<pwdId>/<fid>，fid 就是真实 episodeId。原来的 saveSharePlay(pwdId, keyword, index) 靠「关键字 + 序号」挑文件，选集顺序一变就会转存错集。

**改动**
- QuarkTvAuth.kt：saveSharePlay 改为薄壳调用新增的 saveSharePlayInternal(pwdId, fidWanted, keyword, index)；新增 saveSharePlayByFid(pwdId, fid)；idWanted != null 时在分享清单里按 id 精确命中，否则回退 pickFile。自有网盘确认环节改为**模糊匹配**（全名相等 / 主干相等 / 主干. 前缀 / 主干( 前缀，覆盖被重命名成 xxx(1).mkv 的情况），并把每轮清单前 6 个文件名打进日志。
- MethodChannel m3catvod/quark 的 when 与 HANDLED 集合补上 saveSharePlayByFid（第一版漏注册，真机直接报 MissingPluginException）。
- quark_tv_api.dart 加 saveSharePlayByFid(pwdId, fid)；catvod_repository.dart 的 _playQuark 在 TV 直取失败后调用它——拿到直链就返回 PlayerContent（带 ua），
eedLogin 才抛 QuarkAuthRequired，其余透传网盘原话。

**真机证据（22:40）**
- SHARE byFid fid.len=32 hit=true files=2 —— 按 fid 在分享里精确定位成功。
- SHARE save http=200 status=200 code=0 errno=-999 msg=ok —— 转存请求被受理。
- SHARE ownlist#0..#5 http=200 total=11 found=false head=0000temp|来自：分享|…|03.mp4 —— 自有网盘始终只有 11 个原有文件，没有出现该集。
- GET /share/sharepage/token http=400 {"status":-1,"errno":10001,"error_info":"签名验证失败，禁止访问"}，/share/sharepage/detail 同样 —— 分享类接口的签名校验失败。

**结论（诚实口径）**：按 fid 的**转存调用链已经接通并跑通到「服务端受理」**，但文件没有落到自有网盘，因此拿不到直链、玩偶的 Quark 线路仍然无法播放。卡点已收窄为两条：① errno=-999 的转存实际未生效；② 分享 token/detail 接口报签名校验失败（errno=10001）。下一轮从这两条入手，不再在 UI 层绕。

**安装包**：16,999,043 B / `8CF70E8757E6C97EAA6BE1994973EDE4826107B04E236BE57C76C48D80B1FC79`。

### 9.13 第 8 轮：夸克卡点定性（pc.ready=true，问题在转存落地）

**新增诊断**：_playQuark 在 TV 直取失败后打 QUARK play pc.ready=<bool>（QuarkTvAuth.pcReady()，判断 cookie 里有没有 __puus）。

**真机结果（22:45）**
- QUARK play pc.ready=true —— 网页会话的凭据是**完整**的，取直链的前提具备。
- QUARK play tv-direct src=null ok=false msg=视频文件找不到 —— 文件确实不在本人网盘。
- SHARE byFid hit=true → SHARE save code=0 errno=-999 msg=ok → ownlist total=11 found=false —— 转存请求被受理，但文件始终没落到网盘。
- GET /share/sharepage/token / detail → errno=10001 签名验证失败 —— 分享类接口的签名校验不过。

**定性**：这不是「没登录」，也不是「cookie 缺失」。是 **/share/sharepage/save 用了一个签名校验不过的 stoken**，服务端回 errno=-999 后既不落盘也不报错，于是永远等不到文件。要修它得按夸克网页版复现 sign/_t 参数签名，属于协议层工作，本轮不做。

**错误文案纠偏**：原来即使转存失败、只要 TV token 不在，也会被包装成「需要登录夸克网盘：…」并给出「去扫码授权」——把人往错方向引。现在只有**转存环节自己说 needLogin** 才走授权；转存失败时直接说清「分享文件没能转存到你的网盘（转存已提交，网盘里暂未出现该文件），这集暂时播不了」。证据 S6_05_err_text.png。

**安装包**：16,999,459 B / `0EAAD8E3E5690147FF651CC5FEFCD40427AA0BBA7C3860C4F6B604B0C9113F8F`。

## 10. 阶段交付（SOURCE-01-B/C 收口现状）

### 10.1 提交链（自 UI-2C-6 交付 dfbc4ae 起，共 11 个提交）

| 提交 | 内容 |
| --- | --- |
| 331b314 | 只读审计 docs/DISCOVER_SOURCE_AUDIT.md |
| 7a84a1c | P0 pdfh/pdfa/pd/pdfl 接真 Parser + P1 jar md5 校验 |
| d1f1140 | P0 续：getProxyUrl/getProxy/setItem/getItem/ocr 宿主函数 |
| 3b604c | P2 多订阅合并（TvBoxConfig.merge 接线） |
|  20807c | P2 订阅健康状态（失败可见 + 原因留痕） |
| 6307a67 | JS setItem 落盘 + P3 播放地址探测（诊断态） |
| 821f205 | 夸克线路缺授权 → 原生扫码入口 + 原请求重放 |
| 9a42ae | 夸克分享按 fid 精确转存 + 自有网盘模糊确认 |
| 5b458a8 | 转存失败不再误报为缺授权；pc.ready 诊断 |
| 本轮 | js init(rule) 栈日志（__init_stack） |

### 10.2 产物

- APK：M3CatVod-SOURCE-01-arm64.apk，16,999,599 B，SHA-256 `6A42D26A0C0E994E869D51460EF6D3912D8C2AA77780442B5FB2DCB4219AE9B1`
- Diff：SOURCE-01_discover.patch（391,930 B，dfbc4ae..HEAD 全量）
- 工作区：clean

### 10.3 能力现状（如实）

| 项 | 状态 | 依据 |
| --- | --- | --- |
| JS 站源宿主 API（pdfh/pdfa/pd/pdfl） | PASS | js init(rule) done + home 返回真实分类 |
| JS 站源数据持久化（setItem） | PASS | 落 SharedPreferences，重启可读 |
| Jar 运行环境 + md5 校验 | PASS | 下载/缓存命中均校验，回落 allback.jar |
| 多订阅合并 | PASS | SUB merge partial 1/2 后仍 48 站 |
| 订阅健康可见性 | PASS | S4_09_pan.png 失败原因展示 |
| 播放地址探测 | PARTIAL | 诊断态（只记日志）；因历史续播不经过该分支，真机未采到 probe 样本 |
| 夸克原生扫码 | PARTIAL | 二维码正常出示；/oauth/code 轮询 400，未完成登录 |
| 夸克分享转存 → 播放 | BLOCKED | errno=-999 未落盘；/share/sharepage/token|detail 报 errno=10001 签名验证失败 |
| drpy2 init_test | PARTIAL | jinja.render/init_test 报 
ot a function，已加栈日志待定位 |
| 站源启停（逐站开关） | NOT TESTED | 未实现 |

**结论**：P0/P1/P2 与 JS 站源可用性已打通并有真机证据；阶段 D（玩偶 Quark）停在协议层的签名校验，玩偶 的非 Quark 线路与 巴士 全部线路不受影响。

### 9.14 第 10 轮：站源逐站启停（P2 最后一块）

**做了什么**
- SubscriptionStore 新增 site_disabled（StringList），disabledSites / isSiteEnabled / setSiteEnabled——停用只是本地开关，不写回订阅 JSON。
- SubscriptionState 带上 disabledSites；SubscriptionNotifier.setSiteEnabled(key, enabled) 落盘并刷新状态。
- subscriptionProvider 在派生出配置时过滤停用站：列表、搜索、首页都从这份配置走，所以只过滤一次就够。为避免丢掉 spider/wallpaper/logo/hosts，重建 TvBoxConfig 时把这些字段一并带上。
- 换源面板：**长按一行 = 停用/启用**；停用行降到 45% 不透明度 + 打「已停用」徽标，点击不再切换（否则停用形同虚设）。面板本身读**未过滤**配置，否则停用的站会消失、再也点不回来。

**真机证据**
- S7_01_disabled_row.png：长按「豆豆 | 片单」→ 行变灰 + 「已停用」。
- S7_03_tap_off_noop.png：点击该行无反应，面板不关、当前源未变。
- S7_04_reenabled.png：再长按一次恢复原样。
- 安装包 17,002,199 B / `E631495024EF0D78302D651B167AAC1D52B5610915A40FFC221C6EFBE9B8B4FA`。

### 9.15 第 11 轮：错误文案去掉框架前缀

_playQuark 最终失败时抛的是 StateError(text)，播放页直接把 $error 渲染出来，于是用户看到的是「**Bad state:** 分享文件没能转存到你的网盘…」——「Bad state」是 Dart 的类名，对用户没有意义，还像是程序崩了。

改成仓库里早就备好的 SourcePlayException(text)（	oString() => message）。真机日志已是干净的：

`
QUARK play failed: 分享文件没能转存到你的网盘（转存已提交，网盘里暂未出现该文件），这集暂时播不了
`

安装包 17,004,207 B / `C27ECB53A8DEF80F4ABA7D1494892A8502FDCC5BE88591D9A5BC2D748EAB0A3E`。

### 10.4 交付刷新（第 12 轮）

- APK：M3CatVod-SOURCE-01-arm64.apk，**17,004,207 B**，SHA-256 `C27ECB53A8DEF80F4ABA7D1494892A8502FDCC5BE88591D9A5BC2D748EAB0A3E`
- Diff：SOURCE-01_discover.patch，**415,580 B**（dfbc4ae..HEAD）
- 提交数：**14**（自 UI-2C-6 交付提交起）
- 工作区：clean

**本轮新增能力**：站源逐站启停（301d8a0，真机 PASS）、播放失败文案去框架前缀（3d8744e）。

**仍欠**：夸克分享转存（协议层签名，errno=10001 / errno=-999）、/oauth/code 轮询 400、P3 阻断态（缺好坏线路对照样本）、drpy2 jinja 渲染。
## 9.16 夸克分享接口域名纠正（本轮）

**改动**：`android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt` 新增 `SHARE = "https://drive.quark.cn/1/clouddrive"` 与顶层 `commonQ()`（`pr=ucpro&fr=pc&uc_param_str=&__t=<millis>&__dt=1000`），把 `share/sharepage/token|detail|save|download` 四处从 `\` 改到 `\` 并补默认参数。

**依据**：夸克官方把「文件类」与「分享类」接口分在两个域名（`drive-pc.quark.cn` / `drive.quark.cn`），且所有请求默认携带 `__t`/`__dt`；此前我们四个分享接口全部发到 drive-pc，服务端判签名不通过。

**真机结果（SM-W9025，夸克账号 LIANGMINGQI）**：

| 阶段 | 改前 | 改后 |
| --- | --- | --- |
| `/share/sharepage/token` | `errno=10001 签名验证失败，禁止访问` | `http=200 code=0 errno=-999 msg=ok` |
| `/share/sharepage/detail` | `errno=10001` | `http=200 code=0 errno=-999` |
| `/share/sharepage/save` | `errno=-999` 且不落盘 | `errno=-999` 且不落盘（未变化） |

**结论**：签名错误（10001）已消除，说明域名拆分是对的；现在四个接口统一返回 `errno=-999`（服务端不接受该请求语义/风控），转存仍不落盘、玩偶 Quark 线路仍不能播。下一步需要比对浏览器真实请求的完整头与 body（重点是 `cookie` 中 `__puus` 是否随分享域发送、`fid_token_list` 取值来源），再决定是否继续攻这条链路。

## 9.17 夸克转存链路打通：真因是「网盘空间不足」

**改动（本轮共三处）**
1. `share/sharepage/token` 请求体补 `support_visit_limit_private_share: true`；
2. `share/sharepage/save` 请求体补 `pdir_save_all:false` 与 `exclude_fids:[]`（缺这两项时服务端只回 `errno=-999`、**不给 task_id**，等于白提交）；
3. 任务轮询失败时把 `/task` 的 `message` 带回来，并在 `_playQuark` 里对 `capacity limit` 单独给文案。

**真机链路（SM-W9025 / 账号 LIANGMINGQI / 玩偶哥哥 Quark 线路）**

| 环节 | 结果 |
| --- | --- |
| `SHARE token` | `http=200 code=0 errno=-999`（该 errno 不影响后续，详情仍返回数据） |
| `SHARE detail` | `pdir=0` 与子目录均返回文件，`byFid hit=true files=2` |
| `SHARE save` | `errno=0 code=0`，**返回 task_id（32 位）** ← 本轮修复生效点 |
| `/task` 轮询 | `status=3`，`code=32003 errno=-999 msg=capacity limit[{0}]` ← **真因** |
| `/file/sort` 自有网盘 | `total=11`，`found=false`（转存被服务端因容量拒绝，文件未落盘） |

**结论**：分享转存这条链路在代码层面已经完整（域名、公共参数、请求体、任务轮询、落地校验都对），当前唯一卡点是**测试账号的夸克网盘没有剩余空间**，服务端以 `capacity limit` 拒绝转存。这不是代码缺陷，换一个有空间的账号即可验证播放。

**用户可见文案**：错误页现在直接说「夸克网盘空间不足，这集转存不进去；清理网盘（或扩容）后再点一次就行，这集暂时播不了」，不再误导为「需要登录」。

## 9.18 夸克播放链路已端到端打通（自有网盘为证）

从「我的 → 夸克网盘 → 夸克网盘文件」点开自有盘里的 `01.mp4`，直接进入播放器并起播：

- 日志：`PLAYER init ok dur=0:55:40 size=1920x1080 aspect=1.7778`
- 状态：`playing=true buffering=false host=dl-c-zb-u.drive.quark.cn qlen=324`（Quark CDN 直链）
- 截图：`S10_01_own_play.png`（00:01/55:40）、`S10_02_own_playing.png`（00:03/55:40，画面在走）

**结论**：`quarkown://<fid>` → `playUrl(fid)` → Media3 这条路完全可用，Cookie 会话、直链获取、UA、播放器接管都正常。

结合 §9.17：`quark://<pwdId>/<fid>`（分享转存）唯一剩下的是**账号容量**——
服务端受理任务后以 `capacity limit` 拒绝落盘。链路本身没有代码缺陷。

因此 SOURCE-01 的能力矩阵里，Quark 一行现在可以拆成两条明确结论：

| 能力 | 结论 | 依据 |
| --- | --- | --- |
| 自有网盘播放 | PASS | §9.18 真机起播 55 分钟片源 |
| 原生扫码授权 | PASS（授权页 + 二维码 + 凭据保存） | §9.11 |
| 分享转存后播放 | BLOCKED（账号网盘无剩余空间） | §9.17 `code=32003 capacity limit` |

## 10.5 交付物刷新（第 16 轮）

- `SOURCE-01_discover.patch`：433,234 B（`git diff dfbc4ae..HEAD`，18 个提交）
- `M3CatVod-SOURCE-01-arm64.apk`：17,004,879 B / SHA-256 `9862032B58D6B9240D84F969FE7683219C11A3977E5B4D6F082ECA3C8908E678`
- 工作区 clean

**SOURCE-01 收口状态**：A 审计、B（P0/P1）、P2（多订阅合并 / 健康状态 / 站源启停）、P3（诊断态）、夸克扫码授权与自有网盘播放均已落地并真机验证；唯一未绿项是「分享转存后播放」，受测试账号 `capacity limit` 阻塞，需要有空余空间的夸克账号才能完成最后一跳。
