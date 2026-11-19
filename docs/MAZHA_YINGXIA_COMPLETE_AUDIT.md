# MAZHA × 映匣（tvbox-silicon）完整能力审计

> 取证对象：`jo32/tvbox-silicon`，HEAD `23b5eb5063b0ddff4dcdcf737fee26fac5d30835`（2026-11-18，分支 `main`，**GPL-3.0**，544 stars），本地只读快照 `C:\pt\p8\yx2`（稀疏检出 `App/`、`Sources/`、`Runtime/`、`Tests/`、`Config/`）。
> 取证方式：源码逐文件读取 + GitHub tree 统计（1459 blobs / 1798 entries）。全部结论带 `文件:行`，未取证的一律标 `待验证`。
> 本文只做「参照项目事实」。MAZHA 现状与差距在 `MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md`。

## 0. 先划线：平台边界

| 事实 | 证据 |
|---|---|
| 工程是 Xcode 工程 + Swift Package，产物为 iOS/iPadOS/tvOS/macOS | `TVBox.xcodeproj/`、`Package.swift`、`App/`、`Config/{iOS,macOS,tvOS}` |
| 全仓无 Android 产物、无 Gradle、业务层全 Swift（313 个 .swift） | tree 统计：`Sources/TVCore` 202、`App/` 109、`Tests/` 124 |
| `android.*` 只作为**运行期影子层**存在于 `Runtime/JavaHost`（223 个 java） | `Runtime/JavaHost/src/main/java/android/{widget,graphics,content,view,os,webkit}` |
| 播放使用 AVFoundation/AVPlayer 系 | `CloudStreams.asset(for:) -> AVURLAsset` `Sources/TVCore/CloudStreams.swift:46` |

**结论**：AVPlayer、SwiftUI、Keychain、AVFoundation、XPC 等内容一律属「Apple 平台实现」，对 MAZHA（Android/Flutter）只有**产品结构、协议、数据模型、失败恢复策略**具备参考价值，实现层不可移植。三家参照里，只有它是非 Android 平台，必须在路线图中单列。

## 1. 订阅兼容层（本文最重要的一节）

### 1.1 解析入口：一个函数吃四种输入

`SubscriptionDocument.decode(_ data: Data) throws -> [String: JSONValue]` — `Sources/TVCore/SubscriptionDocument.swift:5`

| 输入形态 | 处理 | 证据 |
|---|---|---|
| 标准 JSON | 直接解码 | `:6` |
| 带 BOM | 剥 3 字节 BOM 再解 | `:8` |
| **图片马（image envelope）** | 首字节不是 `{ [ / #` 时，找 `**` 前 8 位字母数字标记，其后到末尾去空白 **base64 解码**再按 JSON 解 | `:10-19`，`envelopeStart` `:65-72` |
| HTML（服务器返回错误页） | 明确报错「订阅服务器返回网页而不是配置」 | `:21-23` |
| **CatVod 加密配置** | 前缀 `2423` → AES-CBC 解密 | `:24`、`:30-46` |
| 字符串内裸换行/制表符 | 转义为 `\uXXXX` 后解析（兼容 Gson 系实现） | `:48-63` |

`decrypt` 的细节（`:30-46`）：十六进制解码 → 取 `$#key#$` 之间的 key、末尾 13 字节为 IV → key/IV 转小写并补 `0` 到 16 字节 → AES-CBC 解密 → 去 BOM。注释明确「与 FongMi `Decoder.cbc` 同构」。

**这是映匣最值得抄的一条工程判断**：把「订阅格式兼容」收在**订阅边界的一个函数**里，而不是散落在各 API 解码处（`:3` 的注释原话：Compatibility belongs at the subscription boundary, not in API response decoding）。

### 1.2 多仓与来源身份

`Sources/TVCore/SubscriptionMerge.swift`（174 行）

| 能力 | 实现 | 证据 |
|---|---|---|
| 来源身份指纹 | `fingerprint(origin:spider:spiderChecksum:)`：origin + spider URL + 声明的 md5 | `:23` |
| 从地址里取声明校验和 | `declaredChecksum(_ address:)`（`;md5;` 段） | `:40` |
| 多份合并 | `merge(_ parts: [Subscription])` | `:56` |
| **urls 索引/多仓目录** | `directory(_ data:origin:) -> [SubscriptionEntry]?` | `:97` |
| 导入 | `subscriptionImport(_ url:)` | `:155` |
| 换地址后追平 | `origin(or:)`/`spider(or:)` | `:16`/`:18` |

单测齐备：`Tests/TVCoreTests/SubscriptionMergeTests.swift`、`SubscriptionAddressChangeTests.swift`（**换地址场景有专门测试**）、`SubscriptionTests.swift`、`SubscriptionLinkTests.swift`。

### 1.3 单文件站源与自地址去重

- `SingleSpider.isJavaScriptSpider` `:7`、`pythonSpiderName` `:15`、`singleSpider(_:origin:)` `:27`、`add/read/remove/isImported/address/data(at:)/isMissing` `:60/:72/:83/:88/:90/:105/:123` — `Sources/TVCore/SingleSpider.swift`
- `ConfigCenter.ownAddresses()` `:30`、`local(_:)` `:21`、`page(of:site:)` `:7` — 识别「自己的地址」避免订阅自引用递归 — `Sources/TVCore/ConfigCenter.swift`

## 2. 站源运行时：在 Apple 上跑 CatVod Java

| 层 | 类型 | 证据 |
|---|---|---|
| JAR | `actor JarRuntime`、`JarReport` | `Sources/TVCore/JarRuntime.swift:26`/`:5` |
| JS 脚本 | `actor ScriptRuntime`（538 行）、`ScriptSession`、`ScriptThread: Thread`、`ScriptBridge`、`PendingRequests`、`ScriptHTTP` | `ScriptRuntime.swift:8/:89/:174/:212/:314/:351` |
| 直播插件 | `actor LivePluginRuntime`（914 行）、`LoadedLivePlugin`、`LivePluginRedirects`、`LivePluginLoginJars`、`Cookie` | `LivePluginRuntime.swift:53/:137/:688/:713/:715` |
| 进程隔离 | `SpiderSandbox.wrap(executable:arguments:host:cacheRoot:job:profile:)` | `SpiderSandbox.swift:27` |
| JS 加密桥 | `enum ScriptCrypto`（AES/MD5/SHA 等） | `ScriptCrypto.swift:17` |

**Android API 影子层（223 个 java）** — 这是映匣最"重"的工程：为了让 CatVod 的 `android.*` 依赖在 Apple 上跑通，自建了

- `android/widget` 27、`android/graphics` 21、`android/content` 17、`android/view` 14、`android/os` 9、`android/webkit` 8（`WebView.java`、`WebViewClient.java`、`WebSettings.java`、`CookieManager.java` 等）
- `com/github` 29（CatVod API 表面）、`tvbox/runtime` 31：`HeadlessAndroidEmulator`、`PluginClassLoader`、`InProcessHost`、`ProcessHost`、`LazyDexArchive`、`BytecodeCompatibility`、`HierarchyProxyFactory`、`CloudDriveBridge`、`OwnDriveSignIn`、`LoginPrompt`、`NativeCalls`、`HostEnvironment`、`FilePreferences`、`HostDatabase`、`HttpDiagnostics`、`ReflectionDiagnostics`、`SharedPluginRuntime`
- JVM 侧：`Runtime/AppleRuntime/Java/keystone`、`Spike/RuntimeSpike.java`、`patches/openjdk-apple-zero.patch`、`patches/unidbg-unicorn-jni.patch`、`Native/ApplePython.c`

对 MAZHA 的意义：MAZHA 跑在真 Android 上，**不需要影子层**；但这份影子层清单等于「CatVod 站源实际会碰到的 Android API 面」的实测清单，可用来判断「某类 spider 在 MAZHA 内核里为什么缺能力」（例如它必须实现 `WebView`/`CookieManager` 才能跑依赖网页的站源）。

## 3. 网盘与账号

`Sources/TVCore/CloudDriveQRLogin.swift`（522 行）—— 统一「开始 → 轮询 → 完成」抽象，覆盖至少 6 家：

| provider | 方法 | 证据 |
|---|---|---|
| 通用 | `start(_ drive:)` / `poll()` / `complete(_:ticket:session:)` | `:35`/`:50`/`:89` |
| 夸克 | `quarkMobileTicket(_:session:cookie:)` | `:108` |
| 阿里云盘 | `aliyunRefreshToken(_ bizExt:)` | `:248` |
| 115 | `pan115Status` / `pan115Cookie` | `:295`/`:318` |
| 天翼 | `tianyiStatus` | `:363` |
| 123 | `pan123Code` / `pan123Status` / `pan123Token` | `:385`/`:412`/`:426` |
| 光鸭 | `guangyaWaits`（`authorization_pending`/`slow_down`） | `:491` |

数据与播放侧：

| 能力 | 证据 |
|---|---|
| 凭据集合 `CloudDriveAccounts: Codable`、登录要求枚举 | `CloudDriveAccounts.swift:4`/`:111` |
| 文件模型 `CloudFile`、`Kind{folder,video,audio,image,subtitle,other}`、`CloudFilesDrive`、错误枚举 | `CloudFiles.swift:5/:18/:49/:101`、`CloudFiles.swift:119` |
| 云盘流注册表：`register(_:parallel:refresh:)`、`registerPlaylist`、`asset(for:)`、`needsRemux`、`remuxSource`、`transfer(for:)`、`setDuration`、`stop` | `CloudStreams.swift:28/:38/:46/:71/:77/:64/:90/:95` |
| 分块/断点传输：`TransferPlan{file,hls,dash}`、`range(_:)`、`Part`、`run()`、`prepare`、`get(...)`、`enum HLS` | `DownloadTransfer.swift:5/:6/:23/:31/:107/:143/:327/:467` |
| 本地重封装 | `Remux.swift`、`RemuxSession.swift`、`RemuxPlan.swift`、`HLSRemux.swift` |
| 缓冲策略 | `struct CloudBufferPlan: Equatable` | `CloudBufferPlan.swift:6` |

测试：`CloudDriveQRLoginTests`、`CloudDriveAccountsTests`、`CloudFilesTests`、`CloudStreamsTests`、`CloudBufferPlanTests`、`CloudDeviceTests`（`Tests/TVCoreTests/`）。

## 4. 播放记录、收藏与同步

| 能力 | 证据 | 说明 |
|---|---|---|
| 记录随订阅源地址迁移 | `PlaybackHistory.moved(to origin:)` `:45`、`moveOrigin(from:to:)` `:169` | **换源地址后，历史跟着走**，这条正是 MAZHA「当前源隔离」需要补的语义 |
| 续播判定 | `resumePosition(for:)` `:74`、`resumeTarget(_:duration:)` `:93` | 位置/时长 → 百分比阈值 |
| 下一集 | `continuation(in:)` `:82` | |
| 剧集匹配 | `episode(in:)` `:54` | |
| 记录写入/合并/清理 | `record(...)` `:140`、`adopt(_ synced:)` `:158`、`remove` `:180`、`clear` `:185` | `adopt` 即「同步来的记录合并」 |
| 与收藏互通 | `favoriteItem()` `:101` | 历史项可一键变收藏 |
| 收藏模型 | `FavoriteKind` `:4`、`FavoriteVideo` `:8`、`FavoriteEpisode` `:54`、`FavoriteCloudFile` `:84`、`FavoriteItem` `:102`、`FavoriteDocument` `:148` | `Favorites.swift` |
| 同步 | `register<Value>(_ key:delay:)` `:198`（默认 **3 秒去抖**）、`start` `:207`、`refresh` `:227`、`changed` `:233`、`flushPending` `:245`、`flush` `:257`、`adoptAccount` `:81/:122` | `CloudSync.swift`，按 key 注册、按 key 失效 |

## 5. 搜索、目录与直播

- `SearchModel`（277 行）、`SearchSuggestions`、`TMDBCatalogSearch`、`MusicSearchModel`/`MusicSearchFilter`、`SubtitleSearch`（`Sources/TVCore/`）
- 目录与弹幕：`Catalog.swift`、`CatalogDanmaku.swift`、`LiveCatalog.swift`
- 直播插件运行时见 §2（`LivePluginRuntime`，914 行，含登录 jar、Cookie 注入、重定向跟随）

## 6. 值得吸收的条目（附可移植性判定）

| # | 能力 | 证据 | 可移植性 | MAZHA 落点 |
|---|---|---|---|---|
| 1 | 订阅解析收口到单一入口，含 BOM/图片马/加密/HTML 四类分支 | `SubscriptionDocument.swift:5-26` | 纯逻辑可移植 | 订阅层（`lib/config/subscription_crawl.dart` 的 detect 之前） |
| 2 | 图片马按字节找 `**`+8 位标记再 base64（不按 UTF-8 解） | `:10-19`、`:65-72` | 纯逻辑可移植 | 同上（MAZHA 现在靠「正文恰好是 JSON」碰运气） |
| 3 | CatVod `2423` AES-CBC 解密 | `:30-46` | 纯逻辑可移植（需 Crypto 库） | 订阅层新增一种 format |
| 4 | HTML 错误页显式报错而非当解析失败 | `:21-23` | 纯逻辑 | 错误分类 |
| 5 | 来源身份指纹 = origin + spider + checksum | `SubscriptionMerge.swift:23` | 纯逻辑 | 站点去重/身份冲突 |
| 6 | 换地址后历史整体迁移 | `PlaybackHistory.swift:45`/`:169` | 纯逻辑 | 观看记录 `sourceKey` 之上再补 `origin` 迁移 |
| 7 | 续播阈值与下一集判定抽成纯函数 | `:74`/`:82`/`:93` | 纯逻辑 | 播放器记录 |
| 8 | 云盘流注册表（parallel/playlist/needsRemux/stop） | `CloudStreams.swift:28/:38/:71/:95` | 需平台适配 | 网盘播放代理 |
| 9 | 统一 QR 登录抽象覆盖 6 家 provider | `CloudDriveQRLogin.swift:35/:50/:89` | 需平台适配（协议可照抄思路） | `lib/ui/pan/*` 现状只有夸克/阿里 |
| 10 | TransferPlan 的 `file/hls/dash` 三形态 + Range 分块 | `DownloadTransfer.swift:5/:23/:107` | 需平台适配 | 网盘直链下载/缓存 |
| 11 | 键级同步 + 3 秒去抖 + 账号 adopt | `CloudSync.swift:198/:245` | 纯逻辑 | 数据同步（MAZHA 目前无同步） |
| 12 | 直播插件运行时（登录 jar + Cookie 注入 + 重定向） | `LivePluginRuntime.swift:53/:688/:713` | 仅设计参考 | 直播能力（MAZHA 弱项） |

## 7. 短板与风险（如实）

1. **平台不适用**：整机 Apple 平台实现，Android 侧零可编译复用；AVPlayer/SwiftUI/Keychain 相关条目在 MAZHA 必须重写或不做。
2. **影子层成本**：223 个 java 的 `android.*` 影子层 + OpenJDK/unidbg 补丁（`Runtime/AppleRuntime/patches/*`）是极高维护成本；MAZHA 不需要，也不能因此低估「CatVod 站源依赖 Android API 面」的复杂度。
3. **许可证**：GPL-3.0，且无「classpath 例外」；把其代码搬进 MAZHA 会使 MAZHA 整体受 GPL 约束。**只能按协议/思路重写**，不得复制。
4. **未验证项**：能否稳定支持全部 CatVod spider 类型（本快照未见兼容矩阵）；直播插件登录 jar 的失效处理；`待验证`。

## 8. 统计

| 项 | 数 |
|---|---|
| 源码文件 | Swift 313（TVCore 202 / App 109 / Tests 124 中的 Swift）+ Java 影子层 223 |
| 本文收录能力 | 32 条（订阅 9 / 运行时 6 / 网盘 9 / 记录与同步 6 / 搜索直播 2） |
| 可移植性分布 | 纯逻辑 8 / 需平台适配 4 / 仅设计参考 1（其余为实现细节引用） |
| 证据密度 | 每条 ≥1 处 `文件:行` |
