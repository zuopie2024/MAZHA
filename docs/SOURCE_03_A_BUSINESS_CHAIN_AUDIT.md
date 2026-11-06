# SOURCE-03-A · M3CatVod 现有影视业务链只读审计

- 审计日期：2026-11-06
- 分支：`main`　HEAD：`d8f8832`　工作区：**clean**（审计开始前与提交前均确认）
- 性质：**只读**。未改生产代码、UI、主题、播放器、订阅配置；未清数据、未重装、未退出 Quark、未改系统设置
- 行号口径：全部来自 `Select-String -Pattern ... -LineNumber`（等价 `rg -n`）；PowerShell 控制台打印 UTF-8 中文会显示为乱码，**文件本身是 UTF-8**，本文档引用的中文均以源码实际内容为准

---

## 0. 一页结论

| 问题 | 结论 |
| --- | --- |
| 现有 FongMi 能力复用了多少 | **大量复用「内核层」**：`android/catvod` 模块近乎完整的 catvod/FongMi 派生 Java 代码（Bean / Spider / js.utils.Parser / Demo / AList / WebDAV / MQiTV），由 `CatVodEngine` 统一加载；**未复用其 App/UI 层**（无 Activity/Fragment/Adapter/Dialog 依赖） |
| 是否已有独立业务适配层 | **PARTIAL**：`CatVodRepository` + `catvod_models` + `providers` 构成事实上的适配层，但**没有统一 PlayRequest / PlaybackIntent**，网盘走字符串 scheme 分支 |
| UI 是否直连 FongMi 内部实现 | **否**。但 UI 穿透到业务层内部：11 个 UI 文件 import `m3_catvod/catvod/*`，其中 `mine_view` 直接用 `CatVodRepository`、`player_view` 为捕获 `QuarkAuthRequired` 直接依赖仓库异常类型 |
| 站源资源能否统一转成播放请求 | **站源可以**（`PlayerContent` + header）；**网盘勉强**（`quark://` 被塞进 `id` 字符串，绕开 `PlayerContent` 语义） |
| 网盘能力是否独立于站源 | **部分独立**：授权/目录/转存/直链在原生命中通道 `m3catvod/quark` 独立实现；但「分享 → 剧集」这一步由站源侧 `_expandPanShare` 生产 URL 触发，耦合在仓库里 |
| 玩偶哥哥与 Quark 到底断在哪 | 断在**「分享文件转存」→ 自有网盘**：服务端 `32003 capacity limit`，落不了盘就取不到直链，Media3 无从起播。此前 `10001 签名失败`、`-999` 已分别由「分享域名纠正」和「请求体补字段」修掉 |
| 距目标产品结构缺什么 | 缺：统一 `PlayRequest/PlaybackIntent`、`Resolver` 注册表、Pan Provider 抽象（现只有 Quark）、直链有效期与刷新、统一错误模型、面向 UI 的门面（`KernelFacade` 在生产代码中不存在） |

---

## 1. 当前真实架构（代码结构，不是理想图）

```
┌──────────────────────────── lib/ui （86 dart 文件） ────────────────────────────┐
│ home_view / detail_view / search_view / site_view / history_view / mine_view    │
│ player/player_view → player/controller/player_facade → VideoPlayerController     │
│ pan/quark_tv_login_view · pan/quark_drive_view · pan/pan_login_view ...          │
└───────────────┬──────────────────────────────────────────────┬──────────────────┘
                │ ref.watch(...Provider)                        │ 直接 import 业务层(11 处)
┌───────────────▼──────────── lib/providers （7 文件） ─────────▼──────────────────┐
│ catvod_providers: parsedConfig → subscription → home/category/detail/search/play │
│ history_providers: WatchRecord(位置/时长)   playback_providers   ui_state ...      │
└───────────────┬─────────────────────────────────────────────────────────────────┘
┌───────────────▼──────────── lib/catvod （11 文件，事实适配层） ──────────────────┐
│ CatVodRepository ──(MethodChannel)──> CatVodBridge.kt ──> CatVodEngine.java      │
│   ├ parse/applyConfig/_configScore/resolveSpider（订阅与配置）                    │
│   ├ home/category/detail/search/player（站源业务）                                │
│   ├ _expandPanShare / _playQuark / _playQuarkOwn（网盘编排，唯一跨域点）           │
│ quark_tv_api.dart ──(MethodChannel m3catvod/quark)──> QuarkTvAuth.kt（原生 TV）   │
│ quark_pan.dart / quark_web_api.dart（网页会话扫描流，与上面是两套并行实现）        │
│ kernel_route.dart ──(MethodChannel com.m3catvod/kernel)──> KernelBridge.kt        │
│ maccms.dart（MacCMS 直连客户端，另一条站源通道）                                   │
└───────────────┬─────────────────────────────────────────────────────────────────┘
┌───────────────▼──────── android（Kotlin / Java） ───────────────────────────────┐
│ CatVodEngine.java 59KB：setConfig/home/category/detail/search/player/jar 加载     │
│ JsSpider.java 32KB：quickjs JS 宿主（pdfh/pdfa/pd/pdfl）                          │
│ android/catvod 模块 ≈ FongMi/catvod 派生的 Java 内核（bean/spider/js.utils）       │
│ QuarkTvAuth.kt 47KB：OAuth + 文件 + 分享 + 转存 + 直链（MethodChannel 13 方法）    │
│ KernelBridge.kt（路由探针） / Sniffer.kt（WebView 嗅探）/ GripEngine             │
└─────────────────────────────────────────────────────────────────────────────────┘
```

**架构事实**：M3CatVod 是「Flutter UI + 自研 Dart 业务层 + 派生 Java 内核」三层；内核层接近纯 FongMi/catvod 派生，业务层是自研，UI 是自研 M3。**没有** FongMi 的 App/UI 层。

---

## 2. 三条端到端流程（含断点标注）

### 2.1 订阅导入 → 站点 → 分类/搜索 → 详情 → 选集 → 播放

```
① 用户导入 URL
   ui/subscription/subscription_view.dart
        ↓
② SubscriptionStore.add(url)                        subscription_providers.dart:115
   SharedPreferences: subscription_urls / _active / _health / _site_disabled  :12-15
        ↓
③ parsedConfigProvider                             catvod_providers.dart:42
   ├ active url 优先，其余 ≤8 条逐条 parse
   └ TvBoxConfig.merge(...)                          catvod_providers.dart:75
        ↓
④ CatVodRepository.parse(input)                     catvod_repository.dart:128
   ├ _getText（导航页/图片马/base64 解码）           :382 / :434
   ├ _stripJsonComments                              :506
   ├ extractLinks / _configScore（挑最优配置）        :521 / :553
   └ resolveSpider（拼 ;md5;）                        :582
        ↓
⑤ applyConfig → _applyRoutes → CatVodApi.setConfig  :183 / :206
        ↓  MethodChannel
⑥ CatVodBridge.onMethodCall                         CatVodBridge.kt:35
   → CatVodEngine.setConfig(configJson, spider)     CatVodEngine.java:213
   ├ spider.jar 下载/缓存/校验                        :719-720
   ├ fallback: assets/spiders/fallback.jar|gao.jar  :1021 / :1026 / :1146
   └ JS 站点 → new JsSpider(api, site.ext)          :1011
        ↓
⑦ subscriptionProvider（按 disabledSites 过滤）      catvod_providers.dart:130 / :136
        ↓
⑧ homeContentProvider / categoryProvider / detailProvider / searchProvider
   :166 / :176 / :186 / :196  →  CatVodRepository.home/category/detail/search
        ↓
⑨ detailProvider 命中网盘分享 → _expandPanShare      catvod_repository.dart:693 / :698
        ↓
⑩ playerProvider(query)                            catvod_providers.dart:243
   → CatVodRepository.player(...)                   catvod_repository.dart:769
        ↓
⑪ PlayerFacade → VideoPlayerController.networkUrl(httpHeaders)  player_facade.dart:76
```

**断点/薄弱点**
- ⑨ 是「站源 → 网盘」唯一通道：只要站点详情里出现分享链接，剧集 `url` 直接写成 `quark://<pwdId>/<fid>`（`:722`、`:739`），**没有独立 Resolver 阶段**；
- ⑧ 与 ⑨ 之间没有「资源类型」字段，靠 `id` 前缀判断（`quark://` / `quarkown://`，`:714`、`:717`、`:774`）；
- ⑥ 的 Jar 校验失败会整体回落 fallback jar，**单站失败可隔离，但整批 jar 失败不可见**（仅日志）。

### 2.2 玩偶哥哥 → 分享 → Quark 授权 → 转存/定位 → 直链 → Media3

```
① 玩偶哥哥详情（站源 JS/JAR 返回分享链接）
        ↓  _expandPanShare（catvod_repository.dart:698）
② QuarkWebApi.shareToken(pwdId, passcode)      :715 / quark_web_api.dart
   QuarkWebApi.listShare(...)                  :717
   生成 Episode(url='quark://<pwdId>/<fid>')    :722（pan 分支）/ :739（deep 分支）
        ↓
③ 用户点选集 → playerProvider → player(...)     catvod_repository.dart:769
   id.startsWith('quark://') → _playQuark(id)   :714
        ↓
④ _playQuark（:846）
   a) quarkTvApi.playUrl(fid)  ── TV token 直取 ──  src=null（文件不在本人盘）
   b) quarkTvApi.pcReady()     ── cookie 是否含 __puus
   c) [未登录] 抛 QuarkAuthRequired → UI「去扫码授权」→ 原生二维码 → 轮询 11003 等待
   d) 已登录 → saveSharePlayByFid(pwdId, fid)   ── MethodChannel
        ↓
⑤ QuarkTvAuth.kt:84-97 分发表
   startAuth / poll / exchange / status / refresh / logout /
   listDir / downloadUrl / playUrl / probeShare / pcReady /
   saveSharePlay / saveSharePlayByFid
        ↓
⑥ 转存：sharepage/token → detail → save → /task 轮询 → 自有网盘 file/sort 定位
        ↓
⑦ ✖ **断点**：/task 返回 status=3 code=32003 errno=-999
      msg="capacity limit[{0}]" → 服务端拒收，文件不落盘
        ↓
⑧ 自有网盘 found=false → 拿不到 ownFid → 无直链 → 无 Media3
```

**已修掉的三层障碍（历史，均可复核）**
1. `errno=10001 签名验证失败` → 分享接口域名从 `drive-pc.quark.cn` 纠正为 `drive.quark.cn`（提交 `6de60b5`）；
2. `errno=-999` 且无 task_id → token 体补 `support_visit_limit_private_share`、save 体补 `pdir_save_all` / `exclude_fids`（提交 `ad988e8`）；
3. 授权入口缺失 → `QuarkAuthRequired` + 原生二维码（`821f205`）。

**当前唯一断点**：⑥→⑦ 的**账号容量**，属外部资源约束（BLOCKED），不是代码缺陷。玩偶线路**不能**视为闭环。

### 2.3 授权中断 → 扫码 → 恢复 → 原始意图恢复

```
播放失败(QuarkAuthRequired)                      catvod_repository.dart:1002
   ↓ playerProvider.error
player_view 判 error is QuarkAuthRequired         player_view.dart（:7-9 import show QuarkAuthRequired）
   ↓ 「去扫码授权」→ showQuarkTvLogin(context)
QuarkTvLoginView（native QR / 轮询 / confirmed / exchange）
   ↓ 成功返回 true
ref.invalidate(playerProvider(query))  ← 用同一 PlayerQuery(siteKey, flag, id) 重放
```

- **上下文保留**：`PlayerQuery` 三元组（siteKey/flag/id）随 provider family 保留，重放即可回到原剧集；**这是当前唯一可用的「播放意图」载体**，但没有持久化，进程被杀即丢。
- **未实现**：授权后自动重试的退避、失败原因分类（授权/容量/网络/解析）、跨页面恢复（从历史进入时不带原始 siteKey 语义）。

---

## 3. 文件级证据清单

### A. 订阅源管理

| 结论 | 文件:行 | 符号 | 调用方 → 被调用方 | 状态 |
| --- | --- | --- | --- | --- |
| 订阅持久化（URL/激活/健康/停用） | `lib/providers/subscription_providers.dart:12-15` | `_urlsKey/_activeKey/_healthKey/_offKey` | UI → SharedPreferences | PASS |
| 单站停用/启用 | `subscription_providers.dart:20-25` | `disabledSites / isSiteEnabled / setSiteEnabled` | source_sheet 长按 → Store | PASS（真机验过） |
| 订阅健康 | `subscription_providers.dart:74` | `markHealth` | parse 结果 → Store → UI 标红 | PASS |
| 多订阅合并 | `lib/providers/catvod_providers.dart:75` | `merged.merge(parsed.config)` | parsedConfigProvider | PASS（单条失败不拖垮整体） |
| 配置解析/评分/图片马 | `lib/catvod/catvod_repository.dart:382,434,553,582` | `_getText/_base64Blobs/_configScore/resolveSpider` | parse() | PASS |
| 内核装载 | `CatVodEngine.java:213` | `setConfig(configJson, spider)` | CatVodBridge | PASS |
| Jar 下载/缓存 | `CatVodEngine.java:719-720` | `spider.jar` / `.tmp` | setConfig | PASS |
| Jar 校验（md5） | `lib/catvod/catvod_repository.dart`（`resolveSpider` 保留 `;md5;`）+ `SiteLoader.ensureJar` md5 校验 | — | setConfig 前 | PASS |
| 内置兜底 jar | `CatVodEngine.java:1021,1026,1146` | `fallback.jar` / `gao.jar` / `fallbackLoader` | 加载类失败时 | PASS |
| JS 站点运行 | `CatVodEngine.java:1011` | `new JsSpider(api, site.ext)` | 站点初始化 | PASS（含 pdfh/pdfa/pd/pdfl） |
| 单站异常隔离 | `catvod_repository.dart` `_dispatch` + `_guardBroken`（:968） | — | 每次业务调用 | PARTIAL（整批 jar 失败不可见） |

### B. 点播站源业务

| 结论 | 文件:行 | 符号 | 状态 |
| --- | --- | --- | --- |
| 内核门面（Dart 侧） | `lib/catvod/catvod_api.dart:16` | `CatVodApi`（init/setConfig/home/bestSite/category/detail/search/sniff/player/dispose） | PASS |
| 内核实现 | `CatVodEngine.java:47,105,458,477,501,630,664` | `get/bestSite/home/category/detail/search/player` | PASS |
| JS 宿主 API | `android/catvod/.../JsSpider.java`（32KB） | pdfh/pdfa/pd/pdfl/setItem/getItem | PASS |
| 解析器 util | `android/catvod/.../js/utils/Parser.java` | `parseDomForUrl/parseDomForArray` | PASS |
| MacCMS 旁路 | `lib/catvod/maccms.dart:17,134` | `MacCmsClient.home/category/detail/search/player` | PARTIAL（另一条通道，未与内核统一） |
| 路由探针 | `lib/catvod/kernel_route.dart:15,115,187` | `RouteMode/KernelRouteClient/SiteRouteStore` | PARTIAL（观测用，不参与播放决策） |
| `SiteCompat` | 全仓 **未找到** | — | NOT_FOUND |

### C. 统一内容模型与播放意图

| 结论 | 文件:行 | 符号 | 状态 |
| --- | --- | --- | --- |
| 内容 DTO | `lib/catvod/catvod_models.dart:26,206,294` | `Vod / HomeContent / CategoryContent` | PASS |
| 剧集 DTO | `catvod_models.dart:146,153` | `Episode / EpisodeGroup` | PASS |
| 播放结果 DTO | `catvod_models.dart:324,333` | `PlayerContent(parse,url,header,playUrl,jx)` | PASS |
| `PlayRequest` / `PlaybackIntent` | 全仓 **未找到** | — | NOT_FOUND |
| 播放意图载体（事实） | `lib/providers/catvod_providers.dart:243` | `PlayerQuery(siteKey,flag,id)` family | PARTIAL |
| 播放历史/续播 | `lib/providers/history_providers.dart:7,94,173` | `WatchRecord(positionMs/durationMs) / upsert` | PASS |
| 站源与网盘统一模型 | `catvod_repository.dart:714-719` | `id` 前缀 `quark://` `quarkown://` | PARTIAL（字符串约定，非模型） |

### D. 网盘能力（Quark）

| 能力 | 文件:行 | 符号 | 状态 |
| --- | --- | --- | --- |
| 授权入口（原生） | `lib/ui/pan/quark_tv_login_view.dart` + `lib/ui/mine/mine_view.dart`（行 `重新授权`） | `showQuarkTvLogin` | PASS |
| 二维码生成 | `QuarkTvAuth.kt:85` | `startAuth` | PASS（`qr.len≈4828`） |
| OAuth 轮询 | `QuarkTvAuth.kt:86` | `poll(queryToken)`；11003→waiting | PASS（400=等待态已证） |
| Token 交换/持久化 | `QuarkTvAuth.kt:87,88,89` | `exchange/status/refresh`（Keystore） | PASS |
| 用户信息 | `QuarkTvAuth.kt:88` | `status()`（昵称/容量） | PASS |
| 目录读取 | `QuarkTvAuth.kt:91` | `listDir(fid)` | PASS（真机 11 项） |
| 分享解析 | `QuarkTvAuth.kt:94` + `quark_pan.dart:225,240` | `probeShare/shareToken/listShare` | PASS |
| 分享转存 | `QuarkTvAuth.kt:96,97` | `saveSharePlay / saveSharePlayByFid` | **BLOCKED**（32003 capacity） |
| 文件定位 | `QuarkTvAuth.kt`（file/sort `found=` 日志） | — | FAIL（前置转存失败） |
| 直链获取 | `QuarkTvAuth.kt:93` | `playUrl(fid)` | PARTIAL（自有盘可，分享盘否） |
| 直链刷新 | — | 无过期刷新 | NOT_FOUND |
| 网盘文件 → Media3 | `player_facade.dart:76` | `networkUrl(httpHeaders)` | PASS（自有盘 `01.mp4` 真机播出） |
| 第二套网页会话实现 | `lib/catvod/quark_pan.dart:33` + `quark_web_api.dart` | `QuarkPan.newSession/poll/exchangeTicket` | PARTIAL（与原生 TV 实现并行、职责重叠） |

### E. Media3 播放衔接

| 结论 | 文件:行 | 符号 | 状态 |
| --- | --- | --- | --- |
| 播放入口唯一性 | `lib/ui/player/controller/player_facade.dart:76,81` | `VideoPlayerController.networkUrl(url, httpHeaders)` → `initialize()` | PASS |
| Header 传递 | `catvod_repository.dart:846+`（Quark 组 `User-Agent/Referer`）→ `PlayerContent.header` → facade | PASS |
| 站源 URL 进入同一入口 | `catvod_providers.dart:243` → `player()` → `PlayerContent` → facade | PASS |
| 网盘 URL 进入同一入口 | `quark://` → `_playQuark` → `PlayerContent` → facade | PARTIAL（走同一 facade，但绕过 parse/jx 语义） |
| 播放前探测 | `catvod_repository.dart:807` | `_probePlayable`（Range 0-1，仅诊断） | PARTIAL（只记日志不拦截） |
| 失败处理 | `catvod_repository.dart:989,1002` | `SourcePlayException / QuarkAuthRequired` | PARTIAL（两类，无网络/解析分类） |
| 直链过期刷新 | — | 无 | NOT_FOUND |
| 是否依赖 FongMi 播放器内部 | — | 否（`video_player` 插件，Kotlin 侧无 media3 直接引用） | PASS |

### F. UI 与业务层耦合

| 结论 | 证据 | 判定 |
| --- | --- | --- |
| 无 FongMi Activity/Fragment/Adapter/Dialog 依赖 | 全仓 `FlutterActivity` 之外无 FongMi UI 类引用；`android/app/.../MainActivity.kt` 仅 2.4KB | PASS |
| UI 穿透业务层 | `ui/mine/mine_view.dart:3,4`（`catvod_repository.dart`、`quark_tv_api.dart`）；`ui/player/player_view.dart:8`（`show QuarkAuthRequired`）；`ui/pan/pan_login_view.dart:9`、`pan_web_login_view.dart:7`（`quark_pan.dart`）；`ui/pan/quark_drive_view.dart:3`、`ui/detail/pan_play.dart:2-4`、`ui/detail/detail_view.dart:9-12`、`ui/pan/quark_web_host.dart:6` | **PARTIAL（耦合泄漏）** |
| DTO 直接引用 | `home_view.dart:7`、`search_view.dart:8`、`site_view.dart:10`、`detail_view.dart:9`、`player_view.dart:7` 仅 import `catvod_models.dart` | 可接受（DTO 边界） |
| `KernelFacade` 生产门面 | 生产代码 **未找到**；仅 `lib/dev/kernel_selftest.dart:6-8` 注释提及 `FongMiKernelFacade` 自检 | NOT_FOUND |
| Repository / Service / Resolver / Coordinator | 只有 `CatVodRepository`；**无 Resolver / Coordinator / Service 层** | PARTIAL |

---

## 4. 能力验收矩阵

| # | 能力 | 状态 | 依据 |
| --- | --- | --- | --- |
| 1 | 订阅导入/持久化/多订阅合并 | PASS | 2、3 节证据 |
| 2 | 站点停用/健康状态 | PASS | 真机 `S7_01/S7_03/S7_04` |
| 3 | Jar 下载缓存 + md5 + fallback | PASS | `CatVodEngine.java:719,1021,1146` |
| 4 | JS 站点 pdfh/pdfa/pd/pdfl | PASS | `JsSpider.java` + 真机 `js init(rule) done` |
| 5 | 分类/搜索/详情/选集（巴士动漫） | PASS | 真机播放记录 + 提交历史 |
| 6 | 站源播放地址 → Media3 | PASS | 巴士动漫真机播出 |
| 7 | 解析页嗅探（parse=1） | PARTIAL | `sniff()` 存在，验证样本有限 |
| 8 | 统一 PlayRequest/PlaybackIntent | NOT_FOUND | 全仓无该类 |
| 9 | 网盘授权（二维码/轮询/交换/持久化） | PASS | `QuarkTvAuth.kt:85-89` + 真机 `qr.len=4828` |
| 10 | 网盘目录读取 | PASS | 真机 11 文件 |
| 11 | 分享解析（token/detail） | PASS | 分享域名纠正后 `http=200 code=0` |
| 12 | 分享转存到自有网盘 | **BLOCKED** | `/task` `32003 capacity limit`（外部容量） |
| 13 | 转存后文件定位 | FAIL | 前置失败，`found=false` |
| 14 | 自有网盘直链 → Media3 | PASS | `01.mp4` 真机 `init ok dur=55:40` |
| 15 | 直链过期刷新 | NOT_FOUND | 无实现 |
| 16 | 授权中断恢复原播放意图 | PARTIAL | `invalidate(playerProvider)` 重放；无持久化 |
| 17 | 播放历史续播 | PASS | `history_providers.dart` + 真机续播 |
| 18 | 站源与网盘统一模型 | PARTIAL | `id` 前缀约定 |
| 19 | UI 与内核解耦 | PARTIAL | 无 FongMi UI 依赖，但 11 处 UI 穿透业务层 |
| 20 | 统一错误模型 | PARTIAL | 仅 2 类异常 |
| 21 | 多网盘 Provider 抽象 | NOT_FOUND | 仅 Quark；`cloud_drive.dart` 只是凭据+目录模型 |
| 22 | Resolver / Coordinator / Service 分层 | NOT_FOUND | — |

> 明确纪律：13/15/21/22 与 8 均为 NOT_FOUND/FAIL，不因「曾经跑通过一次」升格为 PASS。

---

## 5. 七个必答问题

1. **FongMi 复用度**：内核层几乎全量派生（`android/catvod` 的 bean/spider/js.utils，`CatVodEngine`/`JsSpider`）；App 层零复用。
2. **独立适配层**：存在事实上的适配层（`CatVodRepository` + DTO + providers），但缺 PlayRequest/Resolver，网盘靠字符串 scheme，属 PARTIAL。
3. **UI 是否依赖 FongMi 内部**：不依赖 FongMi UI/内核类；但穿透到自研业务层内部（11 处），仍不是干净门面。
4. **站源资源能否统一进播放**：能——`PlayerContent` + `header` → `player_facade.dart:76` 单一入口。
5. **网盘是否独立于站源**：授权/目录/转存独立（原生通道）；「分享→剧集」由站源侧触发，`_expandPanShare` 是唯一跨域点。
6. **玩偶↔Quark 断点**：`_expandPanShare`（:698）产 `quark://` → `_playQuark`（:846）→ `saveSharePlayByFid` → `/task` 返回 `32003 capacity limit` → 不落盘 → 无直链。签名（10001）与参数（-999）两层已修，剩容量一层属外部约束。
7. **缺的关键组件**：PlayRequest/PlaybackIntent、Resolver 注册表、Pan Provider 抽象、直链生命周期管理、统一错误模型、UI 门面（Facade）、资源调度（多线路/健康度/回退）。

---

## 6. 目标架构差距表

| 能力 | 处置建议 | 原因 | 影响范围 |
| --- | --- | --- | --- |
| catvod Java 内核（bean/spider/js） | **保留 FongMi 原实现** | 成熟、体积大、与站源生态兼容 | 不动 |
| `CatVodEngine` / `JsSpider` | 保留（必要时 Adapter） | 已修 pdfh/pdfa/pd + fallback jar | 内核层 |
| `CatVodRepository` | **重构为 M3CatVod 自有实现**（拆分） | 当前 1 个类承担订阅/站源/网盘/播放四职责（934 行） | 业务层 |
| 网盘能力 | **通过 Adapter 适配**（Pan Provider） | 目前 Quark 硬编码在仓库内 | 业务层 + 原生通道 |
| 播放结果模型 | **重构为 M3CatVod 自有实现**（PlayRequest/PlaybackIntent） | 现为 `PlayerContent` + scheme 字符串 | 业务层 + 播放器入口 |
| 播放器（video_player/ExoPlayer） | 暂时维持现状 | 单入口已成立，未阻碍审计目标 | 播放器 |
| UI 直连业务层（11 处） | 逐步收敛为 Facade/Provider | 影响可测性与替换成本 | UI 层 |
| `maccms.dart` 旁路 | 暂时维持现状（标注） | 未与内核统一，但未造成冲突 | 站源层 |

---

## 7. SOURCE-03 后续拆分（最小可执行）

### SOURCE-03-B · 巴士动漫端到端业务闭环
- 前置：无（当前已能播）
- 范围：`catvod_providers.dart`（查询/错误）、`catvod_repository.dart`（错误分类）、`player_facade.dart`（失败提示）、`player_view.dart`
- 验收：分类→搜索→详情→选集→起播全绿；断网/坏源/解析失败三类错误可区分且可见；`_probePlayable` 由诊断态切「有对照数据后的阻断」
- 风险：误伤能播源（需 ≥20 组对照样本，m3u8/mp4 各半）

### SOURCE-03-C · 玩偶哥哥 + Quark 端到端闭环
- 前置：**一个有剩余容量的夸克账号**（当前账号 `32003` 阻塞，代码侧已到「服务端受理」）
- 范围：`QuarkTvAuth.kt`（转存/定位/直链）、`catvod_repository.dart:_playQuark`、`quark_tv_api.dart`
- 验收：`/task` 成功 → `ownlist found=true` → `playUrl` 非空 → Media3 起播；失败分支给出容量/授权/网络三类文案
- 风险：外部接口变动、账号风控；不得以「授权成功」替代「播放成功」

### SOURCE-03-D · 统一业务适配层与资源调度
- 前置：B/C 至少一个闭环
- 范围：新增 `PlayRequest/PlaybackIntent`、`MediaResolver`（站源/网盘注册表）、`PanProvider` 抽象、错误模型；`CatVodRepository` 拆分
- 验收：站源与网盘以同一 `PlaybackIntent` 进入 `player_facade`；新增网盘只需实现 Provider；UI 不再 import `catvod/*` 具体实现
- 风险：改动面最大，需 B/C 的回归基线

---

## 8. 本轮未验证项

- 玩偶 Quark 分享转存的**成功路径**（被 `32003` 阻塞，无法取得 `found=true` 证据）
- 直链过期后的刷新（代码不存在）
- `parse=1` 嗅探在多样本上的稳定性
- 折叠屏合盖/展开下的播放与授权浮层（本轮未动设备设置）
- 其它 47 个站点的实际可用性（只审计结构，未逐站点验证）
- `maccms.dart` 旁路在真实站点上的使用比例

---

## 9. 状态

- 生产代码：**零改动**；仅本文件
- 工作区：提交后 clean
- 未启动 SOURCE-03-B
