# MarcoMovie 全量补盘审计（承接 8 份既有文档 · 交付版）

> 范围：只读静态审阅结论的二次整理。**不复制任何 GPL 源码，不改仓库任何其它文件，不做 git commit。**
> 唯一素材：`C:\pt\p8\inv_marcomovie.md`（下称 `inv`，216 行）+ `docs/marcomovie/` 下 8 份既有 md。
> 证据格式：`文件:行` 或「类名.方法」。`inv` 中标 `待验证` 的结论在本文件**原样保留**标注，不升级为确定。
> 本文定位：**补漏 20 条 + 页面总表 + 操作总表 + 设置总表 + 索引**。播放/订阅/网盘/同步四大块不复述，只做一句引用。

---

## 1. 版本与来源基线

### 1.1 事实表

| 项 | 值 | 证据 |
|---|---|---|
| 仓库 | `Pilipala9919/MarcoMovie`（默认分支 `main`） | inv §1；`MARCOMOVIE_LATEST_SOURCE_AUDIT.md:7-9` |
| 许可证 | **GPL-3.0-only**（`LICENSE` 34,674 B + `assets/MarcoMovie-GPL-3.0.txt`） | `MARCOMOVIE_LICENSE_AND_REUSE_ASSESSMENT.md:7` |
| 形态 | **五端同仓**：`android/` 361 文件、`flutter/` 386、`lite/` 34、`tvos/` 39、`shared/` 112，另 `scripts/` 163、`docs/` 150 | inv §1 表 |
| 主力端 | `android/` **130 个 `.java`**，`com/pilipala/marcomovie` 下 **111 类全部平铺无子包** | `android/src/main/java/com/pilipala/marcomovie/`（无子目录） |
| 平台 | `minSdkVersion 23` / `targetSdkVersion 28` / `versionCode 87` / `versionName 0.5.25` | inv §2（`AndroidManifest.xml`） |
| 端版本 | android-tv 0.5.25/87、android-mobile 0.5.26/89、android-lite 0.5.7/57 | `android/edition-versions.json` |
| 构建 | **android/ 无 Gradle**（全仓无 `*.gradle`/wrapper/proguard），靠 `scripts/build_android.py` 等自研 Python 流水线 | inv §1 |
| UI | **无 `layout/`、无 `menu/`、无 `strings.xml`**，全部界面由 Java 构建，`values/ids.xml` 只声明 `focus_motion` | inv §1 |
| 取证快照 | 无 HEAD/SHA 记录 → **本次解包快照，见 `inv_marcomovie.md §1`**；包体 `C:\pt\p8\mm.tar.gz` 7,977,956 B（与 `MARCOMOVIE_LATEST_SOURCE_AUDIT.md:17` 的 codeload 体积一致，判定同一快照，属本次核验） | 本次核验 |
| 快照时间 | 文件系统 2026-11-18 17:39；`inv` 记录 1,272 文件解包审计 | 本次核验 + inv §1 |

> 交叉参考（来源不是 `inv`，不做二次确认）：`MARCOMOVIE_LATEST_SOURCE_AUDIT.md:9-11` 记树根 SHA `c701ab53d3a8a67673b8e0acd9271f9f568c1a6b`、最近推送 `2026-11-18T02:30:53Z`。

### 1.2 三份 `dependencies.json` 实际内容摘要

- `android/dependencies.json`（**7 项**，均带 sha256/url/license）：OkHttp 3.14.9、Okio 1.17.2、Gson 2.10.1、jsoup 1.18.3、quickjs（`wang.harlon.quickjs` wrapper-android 3.2.3 + wrapper-java 3.2.3）、**ZXing core 3.5.3**。
- `android/media-dependencies.json`（**36 项**，全 androidx/Kotlin）：media3 **1.5.1** 全家族（common/container/database/datasource/decoder/exoplayer/dash/hls/rtsp/extractor/ui）、media 1.7.0、core 1.8.0、core-ktx 1.5.0、recyclerview 1.3.0、lifecycle-common+runtime 2.3.1、exifinterface 1.3.6、guava 33.3.1-android、failureaccess 1.0.2、listenablefuture 9999.0-empty、annotation 1.6.0/1.3.1/1.6.0、arch core-common+core-runtime 2.1.0、collection 1.2.0、concurrent-futures 1.0.0、customview 1.0.0、customview-poolingcontainer 1.0.0、versionedparcelable 1.1.1、org.jetbrains annotations 13.0、kotlin-stdlib+stdlib-common 1.8.0。
- `android/decoder-dependencies.json`（**2 项原生包**）：`marco-native-decoders` 1.5.1-**armv7-v1** 与 1.5.1-**arm64-v1**，license `LGPL-2.1-or-later; Apache-2.0; BSD-3-Clause`，`java_classes=false`，native_members = `lib/{armeabi-v7a,arm64-v8a}/lib{ffmpegJNI,gav1JNI,vpxV2JNI}.so`（sha256 `2fb8de81…` / `1cafb932…`）。
- 附带：`android/torrent-dependencies.json` 3 项（jlibtorrent 2.0.12.9 + arm/arm64 so，`MIT wrapper; BSD-3-Clause libtorrent`，源 `dl.frostwire.com`）。
- 清单实证：权限含 `MANAGE_EXTERNAL_STORAGE`、`REQUEST_INSTALL_PACKAGES`；`allowBackup=false`、`requestLegacyExternalStorage=true`、`largeHeap=true`；`meta-data com.pilipala.marcomovie.EDITION="tv"`（同一 APK 靠该值区分电视/手机）；**唯一 Activity `MainActivity`**（`launchMode=singleTask`，`MAIN+LAUNCHER+LEANBACK_LAUNCHER`）；`provider .UpdateApkProvider authorities="com.pilipala.marcomovie.updates"`、`exported=false`。

### 1.3 与 8 份既有文档的承接索引（只引用，不复述）

| 既有文档 | 已写透的部分 | 本文增量 |
|---|---|---|
| `MARCOMOVIE_LATEST_SOURCE_AUDIT.md` | 仓库基线、代码规模、类清单、测试面 | §1.1 快照一致性核验；§6 文档漂移 |
| `MARCOMOVIE_PLAYBACK_COMPARISON.md` | 播放内核、软解、重取、header | §3.2 播放操作取证；§5 播放类键默认值 |
| `MARCOMOVIE_SUBSCRIPTION_ENGINE_COMPARISON.md` | 引擎分发、搜索调度、身份 | §4-6 `GuardEngine` 适配矩阵；§4-4 `Cms` DoH |
| `MARCOMOVIE_ACCOUNT_NETDISK_COMPARISON.md` | 四盘、Keystore、二维码 | §3.5 同步操作取证；§4-7 下载引擎 |
| `MARCOMOVIE_DATA_SYNC_COMPARISON.md` | 同步协议、墓碑、备份 | §4-3 `ConfigTransferServer` 上限与 peer 校验；§4-9 backup schema |
| `MARCOMOVIE_LICENSE_AND_REUSE_ASSESSMENT.md` | GPL 传染边界、复用方式 | §7「不可复制」栏逐条落到类 |
| `MAZHA_FUNCTION_GAP_MATRIX.md` | 16 项差距与优先级 | §4 补 20 条候选（不改其优先级） |
| `MAZHA_IMPLEMENTATION_ROADMAP.md` | 阶段 0–4 与验收 | 本文**不下实施结论**，仅供其后续引用 |

---

## 2. 全量页面清单（44 条 / 26 个承载类）

导航模型：**单 Activity + 自研栈**，非 Fragment、非 Compose。`MainActivity.open(Screen,boolean)` `MainActivity.java:1134` → `capture():1142`（存焦点 tag + scrollY）→ `s.back.push` → `render.run()` → `restore(s):1153`（按 tag 回焦）；返回走 `onBackPressed:1196`。

| # | 页面/视图 | 类:行 | 作用 | 入口 |
|---|---|---|---|---|
| 1 | 应用外壳 | `MainActivity.java:20` | 栈/焦点/线程池/崩溃守卫 | manifest LAUNCHER |
| 2 | TV 首页 | `HomeScreen.java:19`（`AmbientPoster:1843`） | 最近历史 + 分类书架 + 筛选条 | `MainActivity.java:1515` `new HomeScreen(this,site).show()` |
| 3 | 首页导航栏 | `HomeDock.java:8` | 7 项 rail（`labels:14`、`keys:15-23`） | `HomeScreen` 内 |
| 4 | 分类选择 | `CatalogScreen.java:33` | `renderPage(s.name,"CHOOSE A CATEGORY")` | `MainActivity.java:1550` `categories()` |
| 5 | 列表/搜索网格 | `CatalogScreen.java:75` | `"EXPLORE THE LIBRARY"`，分页 | `MainActivity.java:1558` `videos(...)` |
| 6 | 观看历史页 | `CatalogScreen.java:332` | 续播/删除/清空 | `HomeScreen.java:636`；`MainActivity.java:1487` |
| 7 | TV 详情页 | `DetailScreen.java:31` | 全幅 hero + 多行选集 + 收藏 | `MainActivity.java:1574/:1578` |
| 8 | 迷你详情 | `MiniDetails.java:28` | 播放中按返回的全幅详情 | `PlaybackController.java:947` |
| 9 | 播放页 | `PlaybackController.java:29` | 解析 + 起播总控 | `PlaybackController.java:747` |
| 10 | 播放控制层 | `PlaybackControls.java:20`（`ModernIconButton:722`） | 控制条全部动作 | `PlaybackController.java:1124` |
| 11 | 播放浮层分区 | `PlayerChrome.java:9`（`StateGlyph:1252`、`PadlockGlyph:1298`） | 三区可见性/焦点唯一所有者 | `PlaybackController.java:1085` |
| 12 | 播放气泡 | `PlayerBubble.java:9`（`IntAction:10`） | 提示气泡 | 播放页 |
| 13 | 触控手势层 | `TouchPlayerGesture.java:27`、`SeekGesture.java:7` | 手机手势/进度拖动 | 播放页 |
| 14 | 磁力播放页 | `PlaybackController.java:756` | `renderPage(video.title,"MAGNET PLAYBACK")` | `:754` |
| 15 | 收藏页 | `FavoritesScreen.java:15` | `renderPage("我的收藏")` | `HomeDock.java:120` |
| 16 | 全局搜索页 | `GlobalSearchScreen.java:16` | 跨源并发搜索 + 遥控键盘 | `MainActivity.java:1694`；`:1681/:1685` |
| 17 | 手机扫码输入网页 | `SearchInputServer.java:294/:319` | 局域网 HTML 输入页 | `GlobalSearchScreen.java:1194` |
| 18 | 直播源列表 | `LiveController.java:32` | `renderPage("直播")` | `HomeDock.java:119`；`MainActivity.java:1591` |
| 19 | 直播频道页 | `LiveController.java:78/:128` | 分组/频道 | `LiveController.java:64/:101/:183/:194/:335` |
| 20 | 无线投屏页 | `CastScreen.java:19/:28` | 投屏开关/设备名/接收 | `HomeDock.java:122`；`MainActivity.java:1616` |
| 21 | 设置主页 | `SettingsScreen.java:104` | 6 入口聚合 | `HomeDock.java:123`；`MainActivity.java:2090` |
| 22 | 首页与壁纸 | `SettingsScreen.java:493-575` | 界面大小/列数/柔和光 | `:105` |
| 23 | 首页壁纸 | `SettingsScreen.java:577-604` | 本地图/URL/压暗/复位 | `:559` |
| 24 | 播放与字幕 | `SettingsScreen.java:606-742` | 解码/倍速/字幕/弹幕 | `:106` |
| 25 | 搜索与数据 | `SettingsScreen.java:743-872` | 线程/超时/扩展/历史 | `:107` |
| 26 | 解码组件 | `SettingsScreen.java:111-115` | 已加载解码器清单 | `:637` |
| 27 | 运行日志/诊断 | `SettingsScreen.java:881-895` | 最近异常 | `:852` |
| 28 | 更新中心 | `UpdateScreen.java:26` | 检查/下载/校验/安装 | `SettingsScreen.java:108` |
| 29 | 网盘账号面板(TV) | `AccountPanel.java:35` | 四盘登录/二维码 | `AccountPanel.java:320/:450/:478` |
| 30 | 云同步对话框 | `CloudSyncDialog.java:42` | WebDAV/LAN 同步 | 设置页 |
| 31 | 手机配对二维码 | `PhoneConfigDialog.java:14` | 配置推到手机 | `MainActivity.java:1528`；`MobileIosSettings.java:1228` |
| 32 | 片源浮层 | `SourcePicker.java:10` | 切源/管理（不压栈） | `SourcePicker.java:170/:179/:749/:844/:1156` |
| 33 | 筛选对话框 | `VideoFilterDialog.java:7` | 片源自带筛选值 | 首页/列表 |
| 34 | 内联筛选条 | `InlineFilters.java:14` | 三行筛选折叠 | `HomeScreen` 内 |
| 35 | 通用对话框 | `AppDialog.java:12` | 列表/确认/输入 | 全局 |
| 36 | 启动动画 | `StartupIntro.java:10`（`BrandView:104`） | 无视频解码的品牌动效 | `:21` |
| 37 | 手机主页 Tab | `MobileShell.java:1102` | Hero 卡 + 分类胶囊 + 3 列网格 | `MobileShell.java:218` `show(a)` |
| 38 | 手机搜索 Tab | `MobileShell.java:2185` | 并发搜索 + 历史 + 线路筛选 | `switchTab(1)`；`:222` |
| 39 | 手机直播 Tab | `MobileShell.java:2986` | 频道搜索/导入/长按切线路 | `switchTab(2)` |
| 40 | 手机「我的」Tab | `MobileShell.java:3469` | 收藏/下载双页签 | `switchTab(3)` |
| 41 | 手机设置 Tab | `MobileShell.java:3779/3810` | 6 分区（`:3855/3887/3919/4003/4031/4151`） | `switchTab(4)` |
| 42 | 手机设置二级页 | `MobileIosSettings.java:37`（`PaneBuilder:112`） | Level2 全屏页 + 5 子页（`MobileShell.java:100`） | `MobileShell` 内 |
| 43 | 手机详情页 | `MobileDetailScreen.java:52` | 88.5 KB，触控选集/下载 | 手机网格点击 |
| 44 | 手机下载页（2 个） | `MobileDownloads.java:22/:50/:308` | 选集下载器 + 下载列表 | 详情页/我的 |

附带视图层（组件非页面，不计 44）：`HomeAmbient.java:11` 氛围色、`ImmersivePoster.java:41` 海报引擎、`GlassSelection.java:7`、`FocusMotion.java:9`、`TvScrollView.java:8`。

---

## 3. 用户可见操作清单（118 条 = 38 + 24 + 8 + 28 + 20）

### 3.1 TV 设置页（`SettingsScreen.java`，38 条）

| 组 | 条数 | 操作与证据 |
|---|---|---|
| 导航 | 6 | 首页与壁纸 `:105`、播放与字幕 `:106`、搜索与数据 `:107`、软件更新 `:108`、解码组件 `:637`、运行日志 `:852` |
| 首页与壁纸 | 11 | 界面大小 `:495`（`UI_SCALE_PERCENT` 100/110/120，写值后 `a.recreate()` `:534`）、Dock 位置 `:540`、导航栏字体 `:541`、每行海报 `:547`、首页壁纸 `:553`、推荐卡片 `:561`、减少透明 `:563`、开屏动画 `:568`、海报柔光 `:569`、减少动态 `:570`、壁纸子页 `:579-596`（选图 `pick(44,"image/*")`、URL 导入、压暗 40/60/80、恢复默认、启用 `files/wallpaper.jpg`） |
| 播放与字幕 | 17 | 界面样式 `:609`、画面输出 `:616`、解码模式 `:650`、缓冲 `:700`（`BUFFER_SECONDS` 15-50）、倍速 `:710`、4K HDR 隧道 `:634`、优先兼容音频 `:635`、优先 AAC `:636`、自动下一集 `:692`、右上 HUD `:694`、常显时间 `:696`、弹幕 `:726`、字幕四组 `SUBTITLE_SIZE/BOTTOM/STYLE/WEIGHT`（`:700/:710`） |
| 搜索与数据 | 7 | 来源扩展 `:776`（切换调 `a::closeEngines`）、仅 HTTPS 插件 `:777`、搜索线程/超时（`SEARCH_THREADS/SEARCH_TIMEOUT`）、观看历史 `:800`→`a::historyPage`、导入/导出/备份 `:757/:764/:770/:778/:784/:790/:795/:801/:826/:837/:853/:973`（均为 `link(title,detail,key,action)`） |

### 3.2 TV 首页 / 列表 / 详情 / 播放（24 条）

| 组 | 条数 | 操作与证据 |
|---|---|---|
| 首页 | 6 | 分类胶囊、海报网格、`InlineFilters` 三行筛选、观看历史 `HomeScreen.java:636`、Hero 推荐卡 `buildHeroShowcaseCard:1769`、源切换（焦点 tag `source-switcher`，`MainActivity.java:1168`） |
| 列表 | 3 | 分页翻页、筛选条、条目聚焦预览（`CatalogScreen.java:75-330`） |
| 详情 | 4 | 播放入口（tag `detail-play`，`MainActivity.java:1165`）、选集网格、收藏切换、换源 |
| 播放 | 11 | 播放/暂停、快进快退（`SeekGesture`）、倍速（`PlaybackControls.java:2863/:3003`）、音轨、字幕轨、弹幕开关（`:2924/:2949`）、`ASPECT`（`:1195/:3073`）、`PICTURE_EFFECT`（`:1345/:2965`）、`AUDIO_EFFECT`（`:1329/:2967`）、解码模式（`:1237/:1246`）+ 引擎（`:1204/:1247/:2897`）、`REPEAT_MODE`（`:1154/:2534/:2690/:3005/:3045/:3060`）、`SKIP_INTRO/SKIP_OUTRO`、锁屏（`PlayerChrome.PadlockGlyph:1298`；返回被拦截 `MainActivity.java:1197`）、迷你详情（`:947`） |

### 3.3 直播（8 条）

| 组 | 条数 | 操作与证据 |
|---|---|---|
| TV 数字键直选台 | 6 | `chooseLiveChannel:1661`、`chooseLiveStream:1665`、`commitLiveNumber:1673`、`liveStep(int):1657`、`liveKey(KeyEvent):1677`、`clearLiveNumber:1669` |
| 手机端 | 2 | ＋导入直播 `MobileShell.java:3118`、长按切线路 `MobileShell.java:3421-3422` |

### 3.4 手机壳（`MobileShell.java`，28 条）

| 组 | 条数 | 操作与证据 |
|---|---|---|
| Tab 与导航 | 4 | 5 Tab `TAB_NAMES:111`、`switchTab:1043`、clamp 0..4 `:1048`、搜索高亮 Home `:1059` |
| 导入 | 3 | `showMobileImportDialog:418`、`pasteConfigFromClipboard:506`、`importTextOrUrl:618` |
| 搜索 | 4 | `:2231` 按钮、`:2502` 筛选搜索线路、`:2621` 历史搜索、`:2693` 清历史 |
| 直播 | 3 | `:3015` 搜索频道、`:3041` 加载态、`:3165` 失败提示 |
| 我的 | 3 | `:3498` 收藏、`:3499` 下载、`:3686` 原源缺失自动全网搜索 |
| 设置 | 8 | 6 分区入口 `:3855/:3887/:3919/:4003/:4031/:4151`、更新 `:4159`、TV 设置兼容入口 `:4174` |
| 图标映射 | 1 | `SettingIconView.kindForSetting:4495`（按 key 取图标） |

### 3.5 网盘 / 同步 / 导入导出（20 条）

| 组 | 条数 | 操作与证据 |
|---|---|---|
| 网盘账号 `AccountPanel` | 5 | 四盘登录、扫码取凭据、`LoginShow` `:478`、`accountAction(action)` `:320/:450` |
| 凭据存储 `SecureStorage` | 2 | WebDAV 口令存取 `:396/:401/:466` |
| 云同步 `CloudSyncDialog` | 7 | 地址/账号/密码、`WEBDAV_AUTO` `:96/:113/:262/:293/:372`、`WEBDAV_SYNC_SUBS` `:102/:114/:298/:1187`、立即同步、状态 `SYNC_LAST_STATUS` `:361/:994` |
| 局域网投送 `ConfigTransferServer` | 2 | 配置投送/同步（`Importer:15`、`SyncHandler:19`） |
| 本地包 `LocalSourcePackage.java:13` | 1 | 本地包导入 |
| 更新 `UpdateScreen` | 3 | 检查、下载、取消（`UpdateManager.cancel:284`） |

> **计数一致性（本文不改数）**：本文按 `inv` 汇总口径记账 38/24/8/28/20 = 118。逐条明细相加得 41/24/8/26/20 = 119（TV 设置多 3 条来自父项与子页重复计数、手机壳少 2 条未展开子项），差额标 `待验证`，不回填、不合并。

---

## 4. 八份既有文档未覆盖的 20 条

判定方法：在 `docs/marcomovie/*.md` 全文检索关键词，命中 0 次 = 完全未覆盖。

| # | 功能 | 证据（路径:行） | 为什么重要 | 对 MAZHA 的候选价值 |
|---|---|---|---|---|
| 1 | **DLNA/UPnP 投屏接收** | `CastService.java:43-63`、`CastScreen.java:19/:28` | `SSDP`/`DLNA` 在既有文档命中 0；这是「手机推电视」的完整服务端，含 DMR/GENA/XXE 加固 | 候选：投屏接收是 MAZHA 缺的产品面；双模（DMR + `/cast/<token>`）可作为接口形态参考 |
| 2 | **扫码输入局域网 HTTP 服务** | `SearchInputServer.java:27-100`、`:215-240`、`GlobalSearchScreen.java:1194` | 电视输入难题的通用解法；安全闸门密度罕见 | 值得借鉴：token+TTL+Host+Sec-Fetch-Site+Origin+CT 组合 |
| 3 | **配置投送/局域网同步服务** | `ConfigTransferServer.java:12/:96/:143-165` | `DATA_SYNC` 只提用途，无 8MB 上限与 peer 校验 | 值得借鉴：`MAX_SYNC_BYTES` 与 site-local/loopback/link-local 判定 |
| 4 | **RFC 8484 DoH 与反 DNS 污染** | `Cms.java:2193-2264`（`buildDnsWireQuery:2253`、`isPoisonedAddress:2205`） | `DoH`/`8484` 命中 0；直连优先判定与防污染在抓取链路上是刚需 | 值得借鉴 + 需验证：wire query 构造、双响应格式、污染地址拒绝表 |
| 5 | **更新通道与 APK 校验链** | `UpdatePolicy.java:9-70`、`UpdateManager.java:394-424` | `verifyApk` 命中 0；4 条 feed 回退 + 4 重校验是完整信任链 | 候选：MAZHA 自有更新器可照此四重校验（思路，不搬码） |
| 6 | **`GuardEngine` 数据适配器迁移矩阵** | `GuardEngine.java:10`、`adapterFor:44`、`hasUnsupportedOriginOverride:23` | 订阅文档只列引擎名，未写「哪些插件被降级为数据源」 | 候选：MAZHA 的 csp 兼容层可参考「白名单适配 + 故意不迁移」策略 |
| 7 | **离线下载引擎** | `DownloadManager.java:49-72`（`:62-66` 常量、`:56-60` 状态机） | 仅 1 次非机制提及；HLS 分片合成 + AES-128 是真实能力 | 需验证：AES-128 取 key 与分片合并的正确性未实测 |
| 8 | **插件对话框样式劫持** | `PluginDialogStyler.java:43`（45.7 KB） | 全文无此名；是「插件 UI 不可控」的补偿层 | 候选：仅作问题陈述——第三方 Dialog 不可控时的兜底思路 |
| 9 | **backup schema 兼容分支** | `Prefs.isBackupObject`、`Prefs.extractBackupConfigJson` | `DATA_SYNC` 只写 `marco-movie-backup`，未写 v0/v1 与注释剥离 | 值得借鉴：接受 `"MarcoMovie-1"` 与 v0/v1 双格式，自实现 JSON 注释剥离 |
| 10 | **扫码输入的 token/TTL/CSRF 设计** | `SearchInputServer.java:66-100`、`:165-240` | 属新功能，未进源码审计 | 值得借鉴：16 字节随机 → 32 hex 路径、TTL 10 分钟、过期 410 |
| 11 | **tvOS 端完整实现** | `tvos/Package.swift`、`AppViewModel.swift:7-15`、`MarcoTVCore/Network/*` | `tvos` 命中 0；Swift Package + 内嵌 QuickJS 的 C 桥 | 候选：跨端核心库分层参考（不可复制） |
| 12 | **Lite 独立 App** | `lite/src/main/java/.../LiteActivity.java:22-37`、`lite/src/main/AndroidManifest.xml` | `lite` 仅 1 次；第二独立 APK、SurfaceView 自绘播放器 | 候选：极简端形态与 ZXing 依赖面 |
| 13 | **Flutter/鸿蒙端工程与 UI 面** | `flutter/pubspec.yaml`、`flutter/lib/ui/*.dart`、`flutter/ohos/` | `flutter` 仅 1 次，`ohos` 未提 | 候选：`media_kit 1.1.11` 与 HarmonyOS NEXT 目标的可移植性 |
| 14 | **共享 DRPY/一致性资产** | `shared/catpaw/drpy-core.js`、`shared/conformance/case_01_bom/` | 全文未提 `shared/` | 需验证：60 个 conformance 用例是否可作 MAZHA 的站点矩阵 |
| 15 | **无 Gradle 的自研构建流水线** | 全仓无 `*.gradle`；`scripts/build_android.py`（14.9 KB） | 只提了文件树，未点明「零 gradle」后果 | 候选：不可照搬；反向印证 MAZHA 保留 Gradle 的合理性 |
| 16 | **诊断日志容量与转发机制** | `AppLog.java:13`（`CAPACITY=200`）、`:21-23` | `AppLog` 命中 0；环形缓冲 + 反射转发 logcat，无 Android 依赖可在 JVM 跑 | 值得借鉴：可测的日志内核（MAZHA 日志缺 JVM 可测层，属候选） |
| 17 | **图片解码内存预算** | `ImageDecodePolicy.java:5-34`（详情 2 MB / 列表 800 KB 像素上限、`targetWidth` 1080/480） | `STATUS:23` 只提存在，未给数字 | 值得借鉴：按用途给采样上限，而非全局统一 |
| 18 | **片头片尾记录上限与隐私语义** | `VideoSkipStore.java:16-31`（`MAX_ENTRIES=500`、`MAX_SKIP_SECONDS=600`） | 2 次提及均无上限与「私密空间仅内存、退出即清」 | 值得借鉴：`recordKey` 对 `live` 返回空（直播不记录） |
| 19 | **首页行数/分区设置空转** | `Prefs.KEYS[]`/`INT_RANGES`（`HOME_ROWS 1-4`、`HOME_SECTIONS 0-5`）vs 唯一引用 `HomeScreen.java:341-354` | 无人比对「声明 vs 读取」 | 重要缺陷样本：设置进备份却无布局读取，MAZHA 需有「设置项被消费」的静态校验 |
| 20 | **`WALLPAPER_ENABLED` 默认值分裂** | `false`：`MainActivity.java:1005`、`MobileShell.java:5434/5468`、`SettingsScreen.java:555/592`、`ImageLoader.java:414`；`true`：`SettingsScreen.java:601/1098`、`MobileIosSettings.java:419` | 静态审阅未做同键多调用点比对 | 重要缺陷样本：同键默认值双写，跨端行为不一致 |

**九条重点补充（`inv` 未展开的量化点）**：

- `CastService`：① DMR 面 SSDP `239.255.255.250:1900` + `device.xml`/SCPD + GENA 订阅 + **XXE 加固**的 SOAP（`AVTransport:1`/`RenderingControl:1`/`ConnectionManager:1`）；② 扫码面 `/cast/<token>` 推 `.m3u8/.mp4` 并带 `Referer/UA`（`:50-51`），`MAX_HTTP_BODY=65536`（`:57`）；设备名/UUID 持久化 `CAST_DEVICE_NAME`/`CAST_DEVICE_UUID`（`:40`、`:1617`）。
- `SearchInputServer` 四闸门：路径白名单 `:165-171` → 过期 410 `:172-175` → **Host 必须严格等于本机地址:端口** `:176-181` → `Sec-Fetch-Site` 白名单 `:215-221`；再加 `Origin == http://host` `:222-226`、拒绝 `Transfer-Encoding` `:227-230`、Content-Type 白名单 `:231-240`。绑定 `0.0.0.0:0`（随机端口）、线程池上限 3（`:53-64`）、`MAX_BODY_BYTES=8192`（`:33-34`）、关键词上限 80 码点；端点 `/`、`/push`、`/state`（`:166-167`）。
- `ConfigTransferServer`：`MAX_SYNC_BYTES = 8MB`（`:12`）、Host/Origin/peer 三校验（`:143-165`）、**peer 必须是 site-local/loopback/link-local**（`:96`）、挂 `Importer`/`SyncHandler`（`:15/:19`）。
- `Cms` DoH：Header ID=0 依据 RFC 8484 §4.1（`:2255`）、`application/dns-message` 与 `application/dns-json` 双响应（`:2242-2247`）、超时 3.5 s（`:2223-2224`）、响应上限 64 KB（`:2236`）；反污染 `isPoisonedAddress:2205` 拒绝 any-local/multicast/`255.255.255.255`，回环仅在 endpoint 本身回环时放行（`isLoopbackEndpoint:2193`）；另有 `isLoopbackUrlHost:2742`、直连优先 `:2760/:2779`。
- `UpdateManager.verifyApk:394` 四重：size+SHA-256（`:395`）→ 包名/`versionCode` 严格递增/`versionName`/`minSdk`（`:405-414`）→ **EDITION 与当前端一致**（`:415-421`）→ **签名证书集合完全相等**（`:422-423`，`getSigningCertificateHistory` 兼容多签名 `:429-437`）；`UpdatePolicy`：`MAX_APK=128MB`、镜像 `https://marcotv.wlj9919.top/movie/`、feed `https://raw.githubusercontent.com/Pilipala9919/mtv/main/movie/updates/`、通道仅 `stable|preview`（`:14-18`）、4 条 feed 依次回退（`:30-36`）、APK 文件名白名单（`:38-60`）、重试绝不跨端切换（`:62-70`）；`UpdateRelease:17-23` 拒绝 `schema!=1` 与 platform 不匹配，且明确「legacy feed 缺 mobile 段不得复用 TV 包」。
- `GuardEngine` 矩阵：`adapterFor:44` 把 `csp_Dm84/Auete/Bttwoo/AppGZ/T4/AppTT/FY/NewCz…` 映射到 `dm84-v1/auete-v1/bttwoo-v1/appgz-v1/t4-v1/apptt-v1/fy-v1`；`hasUnsupportedOriginOverride:23` 对 auete/bttwoo 带 `siteUrl` 覆盖的站点**故意不迁移**；类注释（`:10`）声明「未知 Android 插件保留原宿主」。
- `DownloadManager`：仅手机/平板界面使用，**TV 界面永不打开**（`:49-53`）；直链 HTTP Range 续传，**HLS 按分片抓取合成单文件并支持 AES-128**；任务存 `downloads.json`（`:70`）、媒体落应用私有目录（免运行时权限）；`PARALLEL=2`、`SEGMENT_THREADS=3`、`MAX_PLAYLIST=8MB`、`MAX_SEGMENT=64MB`（`:62-66`）、5 态状态机（`:56-60`）、`VIDEO_EXT` 13 种容器（`:68`）。
- `HOME_ROWS`/`HOME_SECTIONS`：在 `KEYS[]` 与 `INT_RANGES`（1-4 / 0-5）内，但全仓唯一非 `Prefs.java` 引用是 `HomeScreen.java:341-354 appearance()` 的快照取值（仅作缓存 key），**不存在 `getInt(Prefs.HOME_ROWS…)` 的布局读取** → 两个设置对界面无效果（`待验证`：不排除反射/字符串键读取）。
- `WALLPAPER_ENABLED`：`false`（`MainActivity.java:1005`、`MobileShell.java:5434/5468`、`SettingsScreen.java:555/592`、`ImageLoader.java:414`）vs `true`（`SettingsScreen.java:601/1098`、`MobileIosSettings.java:419`）→ 同键两套默认值，跨端首启行为不一致。

---

## 5. 设置项总表（70 键 = 38 备份 + 13 运行时 + 9 同步 + 10 手机壳）

`Prefs.java` 是唯一注册中心。**38 个键进 `KEYS[]`（备份范围），另有 32 个键故意不入 `KEYS[]`（13 运行时 + 9 同步 + 10 手机壳，UI 重置不清同步元数据）**。范围校验在 `INT_RANGES` 静态块；`PLAY_SPEED` 只接受 0.5–2.0f；`UI_SCALE_PERCENT` 走 `TvLayoutPolicy.percent()`。

### 5.1 `KEYS[]`（38 项，进备份）

| 键 | 默认 | 范围 | 作用 | 证据 |
|---|---|---|---|---|
| `UI_SCALE_PERCENT` | 100（`待验证`） | 100/110/120 | 界面整体缩放，写值后 `a.recreate()` | `SettingsScreen.java:495`、`:534` |
| `TV_DOCK_POSITION` | `待验证` | 右侧/顶部 | Dock 位置 | `SettingsScreen.java:540` |
| `NAV_SCALE_PERCENT` | `待验证` | 85/100/115/130/140 | 导航栏字体 | `SettingsScreen.java:541` |
| `HOME_COLUMNS` | `待验证` | 5-8 | 每行海报数 | `SettingsScreen.java:547`、`Prefs.INT_RANGES` |
| `HOME_ROWS` | `待验证` | 1-4 | **空转**（无 `getInt` 布局读取） | `Prefs.KEYS[]`/`INT_RANGES`；`HomeScreen.java:341-354` |
| `HOME_SECTIONS` | `待验证` | 0-5 | **空转**（同上） | 同上 |
| `SHOW_HERO_BANNER` | `待验证` | bool | 首页推荐卡（仅非 TV） | `SettingsScreen.java:561` |
| `REDUCED_TRANSPARENCY` | `待验证` | bool | 关玻璃模糊，回调 `GlassworkSurface.invalidateBackdrop` | `SettingsScreen.java:563` |
| `WALLPAPER_ENABLED` | **分裂**：false / true（`待验证` 哪端生效） | bool | 壁纸开关 | `MainActivity.java:1005`、`SettingsScreen.java:555/:601/:1098`、`ImageLoader.java:414`、`MobileShell.java:5434/5468`、`MobileIosSettings.java:419` |
| `TV_PLAYER_STYLE` | `待验证` | 现代悬浮/经典双层 | 播放界面样式 | `SettingsScreen.java:609` |
| `VIDEO_OUTPUT` | 0 | 保真/兼容 | 画面输出 | `SettingsScreen.java:616`、`PlaybackController.java:1078` |
| `DECODER_MODE` | 0 | `待验证` | 解码模式 | `SettingsScreen.java:650`、`MoviePlayer.java:142` |
| `BUFFER_SECONDS` | 30 | 15-50 | 缓冲秒数 | `SettingsScreen.java:700`、`MoviePlayer.java:199` |
| `PLAY_SPEED` | `待验证` | 0.5-2.0f | 默认倍速 | `SettingsScreen.java:710` |
| `TUNNELED_PLAYBACK` | false | bool | 4K HDR 隧道模式 | `SettingsScreen.java:634`、`MoviePlayer.java:234` |
| `SOFTWARE_AUDIO` | false | bool | 优先兼容音频解码 | `SettingsScreen.java:635`、`DecoderRenderersFactory.java:50` |
| `PREFER_AAC` | false | bool | 优先 AAC 音轨 | `SettingsScreen.java:636`、`MoviePlayer.java:232` |
| `AUTO_NEXT` | true | bool | 自动播放下一集 | `SettingsScreen.java:692`、`PlaybackControls.java:2776` |
| `TV_PLAYER_TOP_RIGHT_HUD` | true | bool | 右上角进度与时间 | `SettingsScreen.java:694`、`PlayerChrome.java:1163` |
| `PLAYER_ALWAYS_SHOW_CLOCK` | `待验证` | bool | 播放页常显时间 | `SettingsScreen.java:696` |
| `DANMAKU_DEFAULT` | true | bool | 自动加载来源弹幕 | `SettingsScreen.java:726`、`PlaybackControls.java:2924` |
| `SUBTITLE_SIZE` | `待验证` | 25-65 | 字号 | `SettingsScreen.java:700/:710` 区间 |
| `SUBTITLE_BOTTOM` | `待验证` | 0-180 | 底距 | 同上 |
| `SUBTITLE_STYLE` | `待验证` | 0-7 | 字幕样式 | 同上 |
| `SUBTITLE_WEIGHT` | `待验证` | 0-100 | 字重 | 同上 |
| `SUBTITLE_OFFSET_X` | `待验证` | -100~100 | 水平偏移 | `Prefs.INT_RANGES` |
| `ASPECT` | `待验证` | 0-4 | 画面比例 | `PlaybackControls.java:1195/:3073` |
| `PICTURE_EFFECT` | `待验证` | 0-3 | 画质特效 | `PlaybackControls.java:1345/:2965` |
| `AUDIO_EFFECT` | `待验证` | 0-3 | 音效 | `PlaybackControls.java:1329/:2967` |
| `REPEAT_MODE` | `待验证` | `待验证` | 循环模式 | `PlaybackControls.java:1154/:2534/:2690/:3005/:3045/:3060` |
| `SKIP_INTRO` | `待验证` | 0-180 | 片头跳过秒 | `Prefs.INT_RANGES` |
| `SKIP_OUTRO` | `待验证` | 0-180 | 片尾跳过秒 | `Prefs.INT_RANGES` |
| `EXPERIMENTAL_CSP` | `待验证` | bool | 来源扩展，切换调 `a::closeEngines` | `SettingsScreen.java:776` |
| `ONLY_ALLOW_HTTPS_PLUGINS` | `待验证` | bool | 仅允许 HTTPS 插件 | `SettingsScreen.java:777` |
| `SEARCH_THREADS` | 6 | 2-6 | 搜索并发 | `GlobalSearchScreen.java:774` |
| `SEARCH_TIMEOUT` | 20 | 10-30 | 搜索超时（秒） | `GlobalSearchScreen.java:803` |
| `EPISODES_DESCENDING` | false | bool | 选集倒序 | `DetailScreen.java:649` |
| `PLAYER_ENGINE` | 0 | `待验证` | 播放引擎选择 | `PlaybackController.java:1153` |

### 5.2 运行时键（13 项，不入备份）

| 键 | 默认 | 范围 | 作用 | 证据 |
|---|---|---|---|---|
| `CAST_ENABLED` | true | bool | 投屏接收开关 | `CastScreen.java:37` |
| `CAST_DEVICE_NAME` | `"Marco Movie 电视端"` | 字符串 | DLNA 设备名 | `CastScreen.java:40`、`CastService.java:40` |
| `CAST_DEVICE_UUID` | `待验证` | UUID | DLNA 设备身份持久化 | `CastService.java:1617` |
| 其余 10 项 | `待验证` | `待验证` | `inv` 未枚举名称，需回 `Prefs.java` 逐个核对 | `inv` §5.1 汇总口径 |

### 5.3 同步键（9 项，不入备份）

| 键 | 默认 | 范围 | 作用 | 证据 |
|---|---|---|---|---|
| `WEBDAV_AUTO` | `待验证` | bool | 自动 WebDAV 同步 | `CloudSyncDialog.java:96/:113/:262/:293/:372` |
| `WEBDAV_SYNC_SUBS` | `待验证` | bool | 是否同步公开订阅项 | `CloudSyncDialog.java:102/:114/:298/:1187` |
| `SYNC_LAST_STATUS` | `待验证` | 字符串 | 最近同步状态展示 | `CloudSyncDialog.java:361/:994` |
| 其余 6 项 | `待验证` | `待验证` | 地址/账号/口令等（口令疑似走 `SecureStorage`） | `inv` §5.1；`SecureStorage.java:396/:401/:466` |

### 5.4 手机壳键（10 项，不入备份）

`待验证`：`inv` 只给出数量（10）与「故意不入 `KEYS[]`」的设计意图，未枚举键名；需回 `Prefs.java` 与 `MobileShell.java` 交叉核对后才能补表。

---

## 6. 已知限制与文档漂移

**`CHANGELOG.md`（909 行，无 `Unreleased` 段，最新条目 2026-11-17 tvOS/HarmonyOS 首发）**

- `:555`「已知限制：原订阅仍有 **33 条 Guard/Android 插件未完成跨平台移植**；**Android CatPaw 暂不支持 16 KB 内存页设备**；Python 原生扩展、lxml 和完整 DRPY 同步宿主不属于通用已支持能力。文件导入、目录浏览、播放地址解析和实际媒体起播分别验证，不保证任意第三方来源可用。」
- `:323/:332/:542` 三处重复「其余尚未完成跨平台移植的 33 条 Guard / Android 插件不属于本版已完成范围」。
- `:261`「Appgz 加密协议…实际线路未完成验证，**暂不开放应用入口**」。
- `:740` 历史事故：0.4.16 安装包**误用与正式版不同签名** → 应用内更新下载 100% 后签名校验失败（现由 `UpdateManager.verifyApk:422` 兜住）。

**`docs/STATUS.md`**

- `:23` 称「`Prefs` 28 项白名单」，实际 `KEYS[]` **38 项** → **文档落后于代码 10 项**（本文 §5.1 逐条可数）。
- `:37-39`「仍在完善：全部网盘授权流程、任意扩展或直播列表、长时间播放、所有解码器、DRM 授权样本和磁力视频的电视端表现均未完成穷尽验证。配置导入成功不等于可用。」
- `:13` 磁力播放需 **API 26+**；`:14` 更新「仅对同签名更新包放行；不静默后台安装」；`:15` Flutter 端**不支持 Android 专属 `.jar` 插件**。

**`docs/COMPATIBILITY.md`**：Android JAR/csp 插件「**不是 Android 虚拟机**」，仅明确适配器可用（`:14`）；Python 侧 lxml/原生扩展/DRPY 完整宿主仍需逐项适配（`:21`）；Emby 转码媒体的解码/跳转/字幕/多音轨**未用真实服务器验证**（`:25`）。

**`DISCLAIMER.md`（6 条）**：工具不含资源；配置与内容须自备；不绕过付费/访问控制/DRM；扩展不代表背书；不豁免法定义务。

**代码级限制（`inv` 本次新发现）**

1. `grep TODO|FIXME|XXX|@Deprecated` 在 130 个 java 中**零命中** → 无显式技术债标记，所有限制只能从行为反推。
2. `targetSdk 28`（`AndroidManifest.xml`）远低于当前主流上架要求（外部规则，`待验证` 其分发渠道影响）。
3. `allowBackup=false` + `MANAGE_EXTERNAL_STORAGE` 组合 → 系统备份不覆盖应用数据，**迁移只能靠应用内 `marco-movie-backup` / WebDAV**（`Prefs.isBackupObject`）；换机即等于「必须手动导入」。
4. `HOME_ROWS`/`HOME_SECTIONS` 空转、`WALLPAPER_ENABLED` 默认值分裂（见 §4-19/§4-20、§5.1）。

> 迁移含义：`targetSdk 28` 的旧存储模型 + `requestLegacyExternalStorage=true` 意味着它**不能直接照抄给新 target 的工程**；而零技术债标记 + `STATUS` 与代码计数不一致，意味着「以文档为准」会低估设置面 10 项、高估其布局可配置性 2 项。

---

## 7. 对 MAZHA 的初步结论（只到「候选 / 借鉴 / 不可复制」三层）

| 可借鉴设计（思路层） | 需验证的算法/协议（先证后用） | GPL 代码不可复制 |
|---|---|---|
| 单 Activity + 自研栈 + 焦点 tag 快照（`MainActivity.java:1134-1153`） | RFC 8484 wire query 与 ID=0（`Cms.java:2253-2255`）——`待验证` | `CastService`（82.5 KB）全文及 DMR/GENA/SOAP 实现 |
| 局域网服务三闸门：token + TTL + Host/Origin/peer（`SearchInputServer.java:176-226`、`ConfigTransferServer.java:96/:143`） | 反污染地址判定表（`Cms.java:2205/:2193`）——`待验证` 是否覆盖 AAAA/CNAME 链 | `SearchInputServer`、`ConfigTransferServer` 全文 |
| 下载/更新前的多重校验顺序（`UpdateManager.java:394-423`） | APK 签名证书集合相等判定（`:422-437`）——`待验证` 多签名历史行为 | `UpdateManager`/`UpdatePolicy` 常量与文件名字面量 |
| 备份 schema 兼容 + JSON 注释剥离（`Prefs.isBackupObject`） | HLS AES-128 取 key 与分片合成（`DownloadManager.java:62-68`）——`待验证` 未实测 | `DownloadManager` 全文 |
| 「设置项是否被消费」的静态校验意识（`HOME_ROWS` 空转反例） | 插件数据适配白名单矩阵（`GuardEngine.java:44`）——`待验证` 覆盖面 | `GuardEngine` 映射表与 `GuardEngine.java:10` 注释 |
| 图片按用途分级采样预算（`ImageDecodePolicy.java:5-34`） | 扫码输入 32 hex + 10 min TTL 的熵与重放窗口——`待验证` | `ImageDecodePolicy` 常量 |
| 日志内核可 JVM 侧测试（`AppLog.java:13-23`） | — | `AppLog` 实现 |
| 回环代理仅重定位 CSP 宿主、不代理任意回环（`LocalProxy.java:133`） | 206/Range 语义（`:199/:226`）——已在 `MARCOMOVIE_PLAYBACK_COMPARISON.md:14` 记录 | `LocalProxy` 全文 |

**边界**：本文件只做候选与索引，**不下实施结论**；是否落地、优先级与验收仍归 `MAZHA_FUNCTION_GAP_MATRIX.md` / `MAZHA_IMPLEMENTATION_ROADMAP.md` 与后续评审。任何落码实现必须独立重写，不逐行翻译、不搬运常量与注释（`MARCOMOVIE_LICENSE_AND_REUSE_ASSESSMENT.md:13-36`）。

---

## 8. 本文遗留的 `待验证` 清单（交接用）

1. `targetSdk 28` 对分发渠道的实际影响（外部规则，`inv` §7-②）。
2. TV 设置 38 与明细 41、手机壳 28 与明细 26 的差额归属（§3 计数一致性）。
3. 运行时 13 / 同步 9 / 手机壳 10 共 32 个键的**键名与默认值**未枚举（§5.2–5.4）。
4. `SettingsScreen.java:700/:710` 同时被标注为「缓冲/倍速」与「字幕四组」锚点，行号重叠需回源码确认（§3.1）。
5. `DownloadManager` HLS AES-128 与 `Cms` DoH 仅静态阅读，**未实跑**。
6. `HOME_ROWS`/`HOME_SECTIONS` 空转结论未排除反射/字符串键读取路径（§4-19）。
