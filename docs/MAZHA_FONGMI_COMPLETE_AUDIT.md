# MAZHA × FongMi/TV 5.8.8 完整能力审计（取证版）

> **用途**：给 MAZHA（M3CatVod）做对标缺口盘点与移植可行性判定。
> **唯一素材**：`C:\pt\p8\inv_fongmi.md`（FongMi/TV 5.8.8 只读盘点，HEAD `097917c1c5eb6c94a14b2ede3f371a681dbb751f`）。
> **边界**：本文只写文档，不改代码、不 commit、不引用素材之外的资料（不复述官方 README）。
> **纪律**：FongMi 侧结论标 `代码` / `待验证`；MAZHA 侧一律只写「待核对」+ 核对点，不下结论。

---

## 1 版本与取证边界

### 1.1 版本坐标

| 项 | 值 | 证据 |
|---|---|---|
| 仓库 / HEAD | FongMi/TV `097917c1c5eb6c94a14b2ede3f371a681dbb751f` | 素材头行 |
| 提交日期 / 说明 | 2026-11-13，`Bump app version to 5.8.8` | 素材头行 |
| 分支 / 许可证 | `fongmi` / GPL-3.0 | 素材头行 |
| 应用标识 / 版本码 | `com.fongmi.android.tv` / versionCode 588 | `app/build.gradle` |

### 1.2 模块结构（6 个模块 + 6 个外置运行时）

| 模块 | java 文件 | 职责（证据） |
|---|---|---|
| app | 332 | 宿主：UI、双引擎播放器、站源消费、内置 HTTP 服务、媒体库、DLNA 接收 |
| catvod | 53 | 站源运行时框架：`cv/crawler/Spider.java` SPI、`cv/net/*`、`cv/utils/RuntimeModule.java` |
| chaquo | 8 | Python 运行时桥：`cq/RuntimeEntry`、`cq/Spider`、`cq/Loader`、`cq/Platform` |
| hook | 2 | `Hook.java` 442 行；包名/PM 伪装（`app/App.java:132-140`） |
| nodejs | 9 | 5.8.8 已被 nodejs 插件 APK 取代（`cv/utils/RuntimeModule.java:143-151`） |
| 外置运行时 | 0（不在主 APK） | 六种枚举 `PYTHON/NODEJS/QUICKJS/THUNDER/MPV/BDJ`（`cv/utils/RuntimeModule.java:36-43`） |

- 三处可核对总计：332 + 53 + 8 = **393 个 java 文件**（`fm2` 检出部分），旧解包另有 app 536 / hook 2 / nodejs 9。
- 六种运行时的第二重证据：主 manifest `<queries>` 显式声明 `com.fongmi.runtime.{bdj,python,nodejs,quickjs,thunder,mpv}`（`app/src/main/AndroidManifest.xml:21-27`），catalog meta-data `${runtimeCatalog}`（同文件 `:140`）。

### 1.3 本次稀疏检出只含什么

- 仅 checkout `app/src/main/java`、`catvod/src/main`、`chaquo/src/main`；`app/src/main` 下只有 `java/`、`AndroidManifest.xml`、`ic_launcher-playstore.png` —— **无 `res/`、无 `assets/`、无 `leanback/mobile` flavor、无 `gradle/libs.versions.toml`**。
- 因此三类东西不能取证：① 任何 `R.string.*` / `@style/Theme.App` / `@xml/*` 引用的文案与布局；② flavor manifest 里的 LAUNCHER 与业务 Activity；③ 依赖版本号（media3 / okhttp / room）。

### 1.4 由此必须保持 `待验证` 的清单

| 对象 | 为什么只能待验证 | 素材依据 |
|---|---|---|
| 旧解包 14 组页面（Home/Vod/Video/Live/Search/Keep/Collect/History/Folder/Setting/Module/Cast/Scan/Fragment 组） | 只来自 `C:\pt\p8\TV-fongmi`，版本未知，flavor 未检出 | 素材 §2⑦ 各行「待验证」标注 |
| ~40 个播放设置对话框的布局与文案 | 只有类清单，无 layout/string | 素材 `:143` |
| media3 / okhttp / room 版本号 | 旧解包为 1.8.0 / 5.5.1 / 2.8.5，仅参考 | 素材 `:20` |
| 网页遥控前端能力 | `assets/index.html` 未随检出（兜底路由 `server/Nano.java:147-155`） | 素材 `:175` |
| DLNA 发送端（ControlPoint） | 全局 grep 无 `ControlPoint/RegistryListener`，只确认接收侧 | 素材 `:43,182` |
| 五组功能的「缺失 1 行」 | 素材统计与表行不符，见 §3.0 | 素材 §5 统计 |

> **待验证不得升级**：以上任何一项在后续文档、报告中都不得写成「已实现」「已确认」。

---

## 2 技术栈判定

### 2.1 定制 media3 分支（import 即证据）

- app 内 `androidx.media3.*` import **416 处**，`com.google.android.exoplayer` **0 处** → 已整体迁到 media3 且**非官方公开 API**。
- 非公开扩展（`app/player/PlayerManager.java:9-30`）：`media3.common.DiscMenuController` / `DiscMenuState` / `MediaChapter` / `MediaEdition` / `DecoderMode`、`text.SubtitleContent` / `SubtitleOffsets` / `SubtitleSelectionState`、`ui.danmaku.DanmakuConfig`、`decoder.ffmpeg.FfmpegMotionInterpolationController`、`exoplayer.iso.IsoDiscPreparation`。
- 另有 `androidx.media3.mpvplayer.MpvLibrary`（`app/App.java:18`）。
- 判定：这些类在官方 media3 里不存在 → FongMi 自维护了一个 media3 fork。**用官方 media3 替换会导致弹幕层、蓝光菜单、双字幕、偏移命令、mpv 桥全部编译失败**。

### 2.2 第二引擎 mpv

- 经 JNI 接入（`app/player/mpv/MpvPlayerEngine.java:37-64`）。
- 引擎选择统一收敛在 `PlayerEngineFactory.resolve()`（`app/player/engine/PlayerEngine.java:42-60`）：CMG HLS、`smb://`、mpv 不支持的 DRM **强制走 EXO**。
- 统一抽象为 `PlayerEngine`（`app/player/engine/PlayerEngine.java:24-174`），双引擎共享 `PlaybackSnapshot`。

### 2.3 自定义 Renderer 栈

- `ExoRenderersFactory extends androidx.media3.decoder.ffmpeg.FfmpegMotionRenderersFactory`（`app/player/exo/ExoUtil.java:85-133`）：
  - `setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)` `:114`；`setDolbyVisionOutputPolicy(...)` `:115`；解码器预热 `:90`；
  - `buildMiscellaneousRenderers` 追加 **libass 字幕渲染器** `libassPlaybackSession.createClockRenderer()` `:126`；
  - `buildTextRenderers` 追加**次字幕** `new TextRenderer(secondaryTextOutput, looper)` `:132`。
- libass 会话参数（`app/player/ExoPlayerSession.java:184-191`）：`setFontConfig` / `setFontsDirectory` / `setDefaultFontFamily` / `setMaximumRenderPixels` / `setMaximumGlyphCount` / `setMaximumBitmapCacheSizeMb`；字体来自系统字体配置（`app/player/subtitle/AndroidFontConfig.java:22`）与 `ExternalFont`。

### 2.4 六种运行时插件：下载 → 校验 → 挂载

1. 枚举六种运行时与入口类（`cv/utils/RuntimeModule.java:36-43`），nodejs 入口 `com.fongmi.nodejs.RuntimeEntry`（`:143-151`）。
2. 按 catalog 下载**同签名 APK**，校验 **signature + sha256 + ABI + DEX 头**后 `DexClassLoader` 挂载（`cv/utils/RuntimeModule.java:392-543,668-674`）。
3. 安装/升级/卸载由 `app/utils/RuntimeInstaller.java:68-201` 驱动，走 `REQUEST_INSTALL_PACKAGES` / `REQUEST_DELETE_PACKAGES`（`app/src/main/AndroidManifest.xml:6-19`）。
4. 未装插件 → `MissingException`，UI 提示安装模块。BD-J 缺失即 `error_module_missing`（`app/player/PlaybackActivity.java:210-214`）。

### 2.5 站源调用链（BaseLoader 四路分派 → Spider SPI）

起点 `Site` → `SiteApi`，`BaseLoader.getSpider(key,api,ext,jar)`（`app/api/loader/BaseLoader.java:132-145`）做四路分派：

| 站源形态 | 落地类 | 机制 | 证据 |
|---|---|---|---|
| `csp_*`（jar） | `JarLoader` | `DexClassLoader` 反射 `com.github.catvod.spider.<name>`，注入 `Net/Local/JsHost` | `app/api/loader/JarLoader.java:192-205` |
| `.js` | `JsLoader` | QuickJS 插件 | 同上分派点 `:132-145` |
| `.py` | `PyLoader` | chaquo 插件；Python 侧导出 16 个 SPI 函数 | `chaquo/src/main/python/app.py:12-13` |
| `node:` | `NodeLoader` | `NodeRuntime.get().client().spider` | 同上分派点 `:132-145` |
| 直连接口 type 0/1/4 | `SiteApi` 直连 | 不走 SPI | `app/api/loader/BaseLoader.java:47-61` |
| type 3 | 内置 Spider | 走 SPI 且额外取 `homeVideoContent()` | `app/api/SiteApi.java:96-111` |

四路最终统一落到 `cv/crawler/Spider.java` 的 SPI：homeContent / categoryContent / detailContent / searchContent / playerContent / liveContent / proxy / action / danmaku / destroy。这一层是「协议面」，也是后续移植判定的基准线。

---

## 3 能力总账

### 3.0 计数口径（先对齐再看表）

素材 §5 称功能条目 **63**（①24 / ②10 / ③12 / ④4 / ⑤7 / ⑥6），但素材 §2 六张表实列 **58 行**（23 / 9 / 11 / 3 / 6 / 6）：除 ⑥ 持平外，每组恰好多算 1 行，差异稳定，判定为统计把表头行计入或人工计数偏移；素材内无第三处计数可交叉验证 → 记入 §7 待核对。**本文按可引用的表行逐条转写，不补造缺失行。**

### 3.1 ① 播放（素材标称 24 / 本节实列 23）

| 功能 | 入口 | 实现（路径:行） | 失败恢复 | 证据等级 |
|---|---|---|---|---|
| 起播 | 详情选集 → PlaybackActivity | `app/player/PlaybackActivity.java:652`；`app/player/PlayerManager.java:839-852` | 直链空 → `error_play_url` | 代码 |
| 起播超时 | 播放页 | `app/player/PlayerManager.java:774-777`；`app/Constant.java:383`（15s） | 未 READY → `error_play_timeout` + stop | 代码 |
| 硬解/软解 | 解码设置面板 | `app/setting/DecodeSetting.java:27-33`；`app/setting/PlayerSetting.java:98-101` | `onDecodeChanged` → 必要时重建引擎 | 代码 |
| 倍速 | 倍速面板 / 通知栏 | `app/setting/SpeedSetting.java:10-18`；`app/player/PlayerManager.java:522-548` | 长按临时倍速，松开复原 | 代码 |
| 音轨 | `TrackDialog` | `app/player/PlayerManager.java:562-591`；`app/db/Migrations.java:48-58` | 首帧未就绪 → `pendingTrackRestore` 重试 `:1028-1056` | 代码 |
| 字幕（主/次/外挂/搜索） | SubtitleSettingPanel / SubtitleSearchDialog | `app/player/PlayerManager.java:506-591`；`app/setting/SubtitleSetting.java:323-332`；`app/api/SubtitleApi.java:32-96` | 搜索→下载→unzip→挂载 | 代码 |
| 字幕全文/转写 | 字幕面板「转写」 | `app/player/PlayerManager.java:486-504`（media3 `SubtitleContent` 扩展） | 不支持则按钮置灰 | 代码 |
| 音字幕偏移 | `SubtitleOffsetPanel` | `app/player/PlayerManager.java:679-705`（TEXT/AUDIO_OFFSET 扩展命令） | 主/次字幕独立偏移 | 代码 |
| 画面比例 | 视频设置面板 | `app/setting/PlayerSetting.java:12-17,112`；直播独立键 `app/setting/LiveSetting.java:40` | — | 代码 |
| 画质切换 | 播放页画质列表 | `app/player/VodPlaybackController.java:319-328` | 过期结果 `cannotApply` 丢弃 `:789-794` | 代码 |
| DLNA 投屏接收 | 局域网设备发现 | `app/server/dlna/DLNAServiceConfiguration`；`app/server/SocketHttpStreamServer.java:27,38-40` | 收到 SOAP → 拉流 → 播放；**发送端待验证** | 代码（接收）/待验证（发送） |
| PiP / 后台播放 | 设置→背景播放（0/1/2） | `app/setting/PlayerSetting.java:124-141`；`app/player/PlaybackService.java:66,126-139` | 无导航且无媒体客户端才 shutdown `:371-373` | 代码 |
| 播放记录/续播 | 历史页 / 详情页 | `app/player/VodPlaybackController.java:473-478,655-670`；`app/bean/History.java:28-77` | 60 天过期 `:93-95`；按剧名跨源合并 `:117-129` | 代码 |
| 自动下一集 | 播放结束 / 片尾 | `app/player/VodPlaybackController.java:389-391,436-452` | 片尾到点仍有下一集则直接 next `:503-535` | 代码 |
| 预加载无缝换集 | 设置→预加载 | `app/setting/PreloadSetting.java:16-79`；`app/player/PlayerManager.java:296-298,716-733,1067-1082`；`app/player/engine/ExoPlayerEngine.java:244-293` | `onPreloadError` 回退普通起播；**仅 EXO** | 代码 |
| 错误重试 | 播放错误提示 | `app/player/PlayerManager.java:1176-1193,744-750`；`app/player/engine/ExoPlayerEngine.java:394-407`；`app/player/VodFallbackPolicy.java:371-376,586-603` | 首次 REFRESH 重取地址，第二次才报错；refresh 仅一次 `:1139-1141` | 代码 |
| 广告过滤 | 设置→广告过滤（默认开） | `app/ui/custom/BrowserWebView.java:677`；`app/ui/custom/ParseWebView.java:148`；`app/bean/RuleConfig.java:32-41` | Cloudflare 资源豁免不拦 | 代码 |
| 片头片尾跳过 | 播放页「片头/片尾」 | `app/player/VodSkipPolicy`；`app/Constant.java:21-25`（<15min→3min…） | 未设置则跳过判定关闭 | 代码 |
| 运动补偿/插帧 | 设置→运动补偿 | `app/setting/PlayerSetting.java:79-92`；`app/ui/dialog/MotionSettingPanel` | 不支持机型提示 `player_motion_unavailable` | 代码 |
| 自定义按键 / mpv 脚本 | `PlaybackButtonsPanel`(620) | `app/player/PlayerManager.java:181-200`；`app/player/mpv/MpvScripts`（322 行） | 脚本失效显示 failed 后缀 | 代码 |
| 蓝光原盘菜单 | 播放 ISO 时按菜单键 | `app/player/PlaybackActivity.java:154-185`；`app/player/PlayerManager.java:173-179,210-214` | BD-J 缺失 `error_module_missing`；超时 `play_disc_menu_timeout` | 代码 |
| 网页内播放回退 | 内嵌 WebView | `app/player/PlaybackActivity.java:533-561,1202-1222`；`app/ui/custom/BrowserWebView.java:110-118,255-322,589-805` | 渲染崩溃 `onRendererGone` → 转原生/报错 | 代码 |
| 时移/回看 | 直播节目单点「回看」 | `app/player/TimeshiftPlayback.java:97-197`；`app/bean/Timeshift.java:20-31` | 取不到直链 `onTimeshiftError`，旧请求静默丢弃 | 代码 |

> 素材另在「播放器设置项全清单」中列了 30+ 弹幕 SP 键（`app/setting/DanmakuSetting.java:42-303`）与 media3 `ui.danmaku.DanmakuConfig`（`app/player/PlayerManager.java:9-30`），但未在 ① 表内独立成行；本节不擅自补行，只在此登记。

### 3.2 ② 直播（素材标称 10 / 本节实列 9）

| 功能 | 入口 | 实现（路径:行） | 失败恢复 | 证据等级 |
|---|---|---|---|---|
| 直播源解析（JSON/M3U/TXT/Spider） | 设置→直播源 / 首页 tab | `app/api/parser/LiveParser.java:98-157` | 解析失败逐项 try/catch 置 null | 代码 |
| Kodi/VLC 兼容字段 | 同上 | `app/api/parser/LiveParser.java:182-206,266-276,295-304` | 单字段失败不中断整体 | 代码 |
| 分组 / 收藏组 | 直播页左侧分组 | `app/api/LiveApi.java:25-31`；`app/bean/LiveConfig.java:200-206` | 空组剔除 | 代码 |
| 频道切换 / 数字换台 | 遥控数字键 | `app/bean/LiveConfig.java:224-231`；`app/player/LivePlaybackController` | 首尾 `wrap()` 环绕 | 代码 |
| EPG 节目单 | 直播页节目表 | `app/api/LiveApi.java:40-43`；`app/api/parser/EpgParser.java:107-172,295-303` | 缓存解析失败自动重下 `:111-114`；全流程可中断 `:141-143` | 代码 |
| 播完自动下一节目 | — | `app/player/LivePlaybackController.java:107,215` | 无下一节目则停在末节目 | 代码 |
| 回看 / 时移 | 节目单点历史节目 | `app/api/LiveApi.java:53-62`；`app/bean/Catchup.java:31-39,110-135` | 无 catchup 则按钮不出 | 代码 |
| 直播弹幕 | 播放页弹幕开关 | `cv/crawler/Spider.java:141`；`app/player/LiveDanmaku.java:115-178` | 关闭订阅即 stop；时移回放屏蔽 `app/player/PlayerManager.java:950` | 代码 |
| TVBus P2P 直播 | 播放 `tvbus://` 源 | `app/player/extractor/TVBus.java:65-69`；`app/server/Nano.java:122` | 错误码以 `-` 开头 → `error_play_tvbus`；切线路需 `System.exit(0)` | 代码 |

### 3.3 ③ 订阅与站源（素材标称 12 / 本节实列 11）

| 功能 | 入口 | 实现（路径:行） | 失败恢复 | 证据等级 |
|---|---|---|---|---|
| 配置/订阅加载 | 设置→配置地址 | `app/api/BaseConfig.java:89-99`；`app/api/VodConfig.java:129-143` | 失败 `error_config_get` `:110-126`；区分超时与取消 `:138-148` | 代码 |
| 多仓 urls | 配置地址填 `urls` | `app/api/VodConfig.java:150-168`；`app/api/LiveConfig.java:161-168` | 空列表报 `Depot urls is empty`；单仓失败不影响已加载 | 代码 |
| 站点组织/去重 | 站点开关 | `app/api/VodConfig.java:207-214`；`app/bean/Site.java:36-117` | `saveSettings` 串行快照写 `:356-372` | 代码 |
| 首页/分类/筛选 | 首页 tab | `app/api/SiteApi.java:83-111,114-132` | spider 崩溃 `Prefers.crash` 抑制重入 `:96-101` | 代码 |
| 搜索聚合 | 搜索页 / 跨站搜 | `app/api/SiteApi.java:301-321`；`app/viewmodel/ViewModelSearchRunner`（48 行） | 单站失败跳过 | 代码 |
| 详情/线路/选集 | 详情页 | `app/api/SiteApi.java:140-168`；`app/player/VodPlaybackController.java:255-286,752-759` | 详情空 → 同名搜索兜底 `:586-603` | 代码 |
| 播放地址与解析 | 播放页 | `app/api/SiteApi.java:181-247`；`app/player/parse/ParseJob.java:103-168`；`app/api/VodConfig.java:233-236`（`Parse.god`） | 换解析器/换源；超时 `TIMEOUT_PARSE_DEF` | 代码 |
| Spider 类型矩阵 | — | `app/api/loader/BaseLoader.java:47-61,132-145`；`chaquo/src/main/python/base/spider.py:103-120` | 运行时未装 → `MissingException` | 代码 |
| 代理/反代 | 播放（图片/直链） | `cv/crawler/Spider.java:54-78`；`app/api/loader/BaseLoader.java:163-183` | `do=js/py` 分流到对应 loader | 代码 |
| 缓存与刷新 | 下拉刷新 / HTTP 远程 | `app/server/process/Action.java:91-108` | 事件总线路由 `RefreshEvent` | 代码 |
| 失效处理 | 播放报错 | `app/player/VodFallbackPolicy`；`app/bean/SourceUrl.java:655-670` | 全失败 → `error_play_url` | 代码 |

### 3.4 ④ 网盘与账号（素材标称 4 / 本节实列 3）

| 功能 | 入口 | 实现（路径:行） | 失败恢复 | 证据等级 |
|---|---|---|---|---|
| 网盘 provider（夸克/阿里/115/百度/UC…） | 无（宿主不做） | `app/src/main/java` 全量 grep 关键词 `quark / aliyun / 115 / baidu / uc.cn / alist / refresh_token / oauth / drive`，仅 3 处无关命中；直链/反代出口 `cv/crawler/Spider.java:54-78` | 能力外置到 CatVod Spider（**待验证**） | 代码（否定证据） |
| 账号/授权/Cookie | 站源侧透传 | `cv/utils/Auth.java`（144 行）；`app/api/LiveApi.java:46-62` | 无 OAuth/二维码登录代码 | 代码 |
| 分享解析/直链/代理 | 站源侧决定 | `app/player/extractor/Source.java:32-53` | `proxy://` 反代兜底 | 代码 |

### 3.5 ⑤ 数据（素材标称 7 / 本节实列 6）

| 功能 | 入口 | 实现（路径:行） | 失败恢复 | 证据等级 |
|---|---|---|---|---|
| 历史 | 历史页 / 车机 | `app/bean/History.java:93-95,117-129`；`app/db/Migrations.java:21` | 60 天过滤；按剧名跨 cid 合并 | 代码 |
| 收藏 / 收藏夹 | 收藏页 / 播放页收藏键 | `app/bean/Keep.java:150-162,84-91`；`app/bean/LiveConfig.java`（直播收藏） | 源站 id 变更 → `replace()` 迁移 | 代码 |
| DB | — | `app/db/AppDatabase.java:25-48`（7 表，version 36） | `fallbackToDestructiveMigration` + 主线程查询 | 代码 |
| 备份 | 设置→备份 | `app/utils/BackupManager.java:24-25,71-73,75-102` | 最多保留 7 份，超出滚动删除 | 代码 |
| 局域网同步 | 设置→同步模式 | `app/server/process/Action.java:139-151,164-170,188-227` | `OK` 校验 + `TIMEOUT_SYNC=2s`；`force=true` 先清本地 | 代码 |
| 设置同步/导出 | 同上 | `app/bean/Backup.java:20-42` | 备份含 `prefers` 全部 SP | 代码 |

### 3.6 ⑥ 设置与工具（素材标称 6 / 本节实列 6）

| 功能 | 入口 | 实现（路径:行） | 失败恢复 | 证据等级 |
|---|---|---|---|---|
| 全局设置 SP | 设置根 | `app/setting/Setting.java:22-132`（doh/ua/keyword/hot/wall/theme/site_mode/sync_mode/incognito/update/adblock/zhuyin） | — | 代码 |
| 调试工具 | 播放器 debug / `/log` | `app/player/PlayerManager.java:186-202`；`app/server/LogSession.java:36-321` | 8 位 code 分享、三 buffer、游标分页 | 代码 |
| 设备信息 | `/device`、`/remote/info` | `app/server/Nano.java:123`；`app/server/process/Remote.java:95` | — | 代码 |
| 遥控/键位 | 播放页按键映射、`/remote/key` | `app/player/PlaybackActivity.java:745,154-185`；`app/server/process/Remote.java:83-95` | — | 代码 |
| 壁纸/主题 | 设置 | `app/setting/Setting.java:54-90`；`ColorGenerator`（动态取色） | 取色失败回落静态色 | 代码 |
| 工具类 | — | `app/utils/*`：`app/utils/RuntimeInstaller.java:68-201`、`app/utils/BackupManager.java:24-25`、`Updater` / `QRCode` / `FileChooser` / `SubtitleArchive` / `Traffic` | — | 代码 |

### 3.7 页面计数（fm2 5 个 + 旧解包 14 组 + 对话框 1 组 = 21 行；素材标称 22）

页面行的证据是「类清单」，素材未给逐页行号；下表锚点取该类在实现中的可引用行，**纯类名而无实现锚点者一律留在 `待验证`**。

| 类别 | 条目 | 锚点（路径:行） | 证据等级 |
|---|---|---|---|
| fm2 播放页 | `PlaybackActivity`(abstract,1350) | `app/player/PlaybackActivity.java:154-185`（蓝光菜单）、`:533-561`（WebView 回退）、`:652`（起播） | 代码 |
| fm2 壳页 | `CrashActivity`、`RestartActivity` | `app/src/main/AndroidManifest.xml:89-99`（`error_activity` / `restart` 独立进程声明） | 代码 |
| fm2 其他 | `ExternalActivity`、`WebActivity`(380) | `app/src/main/AndroidManifest.xml:108-119`（外部 Intent 入口）、`app/server/Nano.java:147-155`（WebView 兜底路由） | 代码 |
| 播放继承 | `VideoActivity`(1740/1985) / `LiveActivity`(1166/1244) | 仅父类锚点 `app/player/PlaybackActivity.java:652`；子类文件未检出 | 待验证（flavor 未检出） |
| 旧解包页面 | Home(558/316)、Vod(249)、Search(320/50)、Keep(102/141)、Collect(192)、History(123)、Folder(79)/File(73/90)、Setting(325)/SettingFragment(379)、Module(89)/ModuleFragment(104)、Cast(538)、Scan(91)、四类播放设置 Activity+Fragment、Type/Vod/Search/Collect/EpisodeFragment | 页面文件未检出，仅能给父类锚点 `app/player/PlaybackActivity.java:652`；素材对该组只给类名与行数，无 `路径:行` | 待验证 |
| 对话框 | ~40 个（音频/视频/字幕/弹幕/解码/倍速/按键/内容/轨道/章节/版本、`SpiderDialog`(684)、`CloudflareDialog`、`ParseDialog`、`LocalConnectDialog`、`EditionDialog`、`ModuleDialog`） | 有实现锚点者：`app/ui/dialog/PlaybackButtonsPanel.java:295-520`、`app/ui/dialog/MotionSettingPanel.java:36-110`；布局未检出 | 代码（清单）+ 待验证（布局） |

---

## 4 FongMi 独有 23 条（MAZHA 侧只登记待核对）

| # | 能力 | 证据 | MAZHA 是否可能已有（待核对项） | 移植难度 |
|---|---|---|---|---|
| 1 | 同签名 APK 插件化运行时 | `cv/utils/RuntimeModule.java:392-543,668-674`；`app/utils/RuntimeInstaller.java:68-201` | 待核对：是否有运行时下载→签名/sha256/ABI/DEX 校验→DexClassLoader 挂载链 | 需平台能力 |
| 2 | 定制 media3 分支 + 自定义 RenderersFactory | `app/player/PlayerManager.java:9-30,486-705`；`app/player/exo/ExoUtil.java:85-133` | 待核对：依赖是否为官方 media3、有无自建 RenderersFactory 与 libass 时钟渲染器 | 需平台能力 |
| 3 | 直播时移（1s 滑动窗口 + 模板重取） | `app/player/TimeshiftPlayback.java:97-197` | 待核对：播放器是否可改写 `isDynamic/isSeekable/windowStartTimeMs` 并注入 SEEK | 需平台能力 |
| 4 | Catchup 模板引擎 | `app/bean/Catchup.java:31-39,110-135` | 待核对：EPG 数据模型是否带 catchup 字段与格式化能力 | 纯逻辑可移植 |
| 5 | Kodi/VLC 级 M3U/TXT 兼容 | `app/api/parser/LiveParser.java:182-206,266-276` | 待核对：直播源解析是否只吃自有 JSON、能否解析 `#EXTVLCOPT/#KODIPROP` | 纯逻辑可移植 |
| 6 | XMLTV EPG 全链路 | `app/api/parser/EpgParser.java:107-172,295-303` | 待核对：是否有 XMLTV 解析、gzip、tvg-id 别名匹配、icon 补台标 | 纯逻辑可移植 |
| 7 | 内置 HTTP 服务 12 个处理器 | `app/server/Nano.java:47-61`；`app/server/process/*` | 待核对：是否内嵌 HTTP 服务、端口 9978-9998 自适应策略 | 纯逻辑可移植 |
| 8 | 8 位 code 远程日志 | `app/server/LogSession.java:36-321` | 待核对：是否有远程日志拉取、分页游标、gap 标记 | 纯逻辑可移植（采集侧需平台） |
| 9 | 局域网历史/收藏双向同步 | `app/server/process/Action.java:139-227` | 待核对：是否有设备发现 + `mode=0/1/2` 同步协议 | 纯逻辑可移植 |
| 10 | Android Auto/车机媒体库 | `app/browse/VodBrowse.java:32-142`；`app/src/main/AndroidManifest.xml:121-138` | 待核对：是否有 MediaLibraryService / automotive_app_desc 接入 | 需平台能力 |
| 11 | mpv 脚本按钮体系 | `app/ui/dialog/PlaybackButtonsPanel.java:295-520` | 待核对：是否有 mpv 引擎及其脚本桥（bindings/reload） | 需平台能力 |
| 12 | 运动补偿/插帧 | `app/ui/dialog/MotionSettingPanel.java:36-110` | 待核对：ffmpeg 解码扩展与插帧控制器是否启用 | 需平台能力 |
| 13 | WebView 播放器接管 | `app/ui/custom/BrowserWebView.java:110-118,255-322,589-805` | 待核对：WebView 嗅探是否只取 URL、不注入脚本控 `<video>` | 纯逻辑可移植（注入层） |
| 14 | 剧中剧链接协议 `[a=cr:{json}/]` | `app/utils/Sniffer.java:26`；`chaquo/src/main/python/base/spider.py:103-108` | 待核对：富文本渲染是否支持自定义可点 span | 纯逻辑可移植 |
| 15 | 7 个内置直链提取器 | `app/player/extractor/Source.java:32-53` | 待核对：现有提取器覆盖（magnet/ed2k/thunder/strm/tvbus/youtube/webview） | 纯逻辑可移植（tvbus 需平台） |
| 16 | 解析器并发竞速（type 4） | `app/player/parse/ParseJob.java:149-168` | 待核对：解析器调度是串行还是并发先成功者胜 | 纯逻辑可移植 |
| 17 | ASSRT 字幕库接入 + 字幕包 | `app/api/SubtitleApi.java:32-190` | 待核对：字幕是否只支持本地外挂文件、有无请求代次防串 | 纯逻辑可移植 |
| 18 | 广告过滤下沉到 WebView 请求层 | `app/ui/custom/WebViewRules.java:25-28` | 待核对：是否有 `shouldInterceptRequest` 级拦截与规则合并 | 纯逻辑可移植 |
| 19 | 站源弹幕实时订阅 | `cv/crawler/Spider.java:141`；`app/player/LiveDanmaku.java:115-178` | 待核对：SPI 是否有 `AutoCloseable` 订阅位与 generation 令牌 | 纯逻辑可移植 |
| 20 | 播放状态快照跨引擎迁移 | `app/player/PlayerManager.java:1084-1122,752-760` | 待核对：是否存在第二引擎与热切换需求 | 需平台能力 |
| 21 | 包名/PM 伪装钩子 | `app/App.java:132-140`；旧 `hook/Hook.java`（442 行） | 待核对：是否有 hook 模块与 PM 代理实现 | 仅设计参考 |
| 22 | 多仓订阅与 cid 隔离 | `app/bean/Config.java:93-108,283-287` | 待核对：DB 是否有 config/cid 维度、历史收藏是否按 cid 隔离 | 纯逻辑可移植 |
| 23 | DRM 双栈（ClearKey + 远程 license） | `app/api/parser/LiveParser.java:295-381`；`app/player/exo/ExoMediaSourceFactory`（144 行） | 待核对：是否有 MediaDrm/ClearKey 接入与自定义 license headers | 需平台能力 |

---

## 5 已知限制 12 条（照录要点 + 证据）

1. **无自动化测试，且无 res/assets**：`app/src/main` 只有 `java/`、`AndroidManifest.xml`、`ic_launcher-playstore.png` → 无 `test/androidTest` 源集，**也就无法用布局/文案佐证任何 UI 结论**；反证是字符串引用仍在（`app/player/PlaybackActivity.java:210-214` 的 `error_module_missing`、`app/player/PlayerManager.java:774-777` 的 `error_play_timeout`），但 `res/values` 未检出。
2. **TODO/标记实测为零**：对 `app/src/main/java`、`catvod/src/main`、`chaquo/src/main` 的 java/python 全量 grep `TODO|FIXME|XXX|HACK|@Deprecated|暂不支持|待实现|未实现` → **0 命中**（检索型证据，无行号；对照活代码如 `cv/utils/RuntimeModule.java:36-43` 的六运行时枚举）；「未完成项」只能从行为反推。
3. **网页遥控前端未检出**：`assets/index.html` 未随检出（兜底路由 `app/server/Nano.java:147-155`）→ 其页面能力**待验证**。
4. **DB 策略激进**：`fallbackToDestructiveMigration(true)` + `allowMainThreadQueries()`（`app/db/AppDatabase.java:47-48`）—— 升级失败即清库、主线程查询。
5. **TVBus 切线路必须重启**：`System.exit(0)`（`app/player/extractor/TVBus.java:65-69`）。
6. **mpv 能力弱于 EXO**：不支持 SOFTWARE 解码与 DRM（`app/setting/DecodeSetting.java:36-38`；`app/player/mpv/MpvPlayerEngine.java:259-261` 恒 FATAL）；预加载/无缝换集仅 EXO（`app/player/PlayerManager.java:296-298`）。
7. **隧道与 mpv Texture 渲染互斥**：tunnel 只在 Surface 生效（`app/setting/PlayerSetting.java:98-101`）。
8. **备份最多保留 7 份**：超出滚动删除（`app/utils/BackupManager.java:71-73`）。
9. **EPG 缓存窗口窄**：仅当天且 6 小时内有效，跨天必重下（`app/api/parser/EpgParser.java:145-147`）。
10. **DLNA 发送端缺实现**：本检出只有接收侧 `SocketHttpStreamServer`（`app/server/SocketHttpStreamServer.java:27,38-40`），未见 `ControlPoint/RegistryListener` → 投屏发送**待验证**。
11. **上游升级被锁死**：媒体库与播放页依赖 media3 定制扩展（danmaku/iso/mpv），无法用官方 media3 替换（`app/player/PlayerManager.java:9-30` 的 import 全部非官方公开 API）。
12. **稀疏克隆缺 flavor 与依赖清单**：缺 `leanback/mobile` flavor 与 `gradle/libs.versions.toml`（构建/目录级证据，素材无行号）→ 页面清单只能取旧解包、版本号只能标 `待验证`；其后果可定位在 `app/player/PlayerManager.java:9-30`——引用的是 fork 私有 API，版本必须与 fork 严格对齐，无法用公开版本号反推；唯一可读的版本事实是 `app/build.gradle`（applicationId `com.fongmi.android.tv`、versionCode 588）。

---

## 6 对 MAZHA 的三条硬结论

### 6.1 平台/生态级能力，短期不可追平

不是「代码量大」的问题，而是需要**长期自维护一条 fork 与一套分发签名体系**：

- **定制 media3 分支**：416 处 import + 十余个非公开类（`app/player/PlayerManager.java:9-30`），一旦对标就要同步维护弹幕层、ISO 导航、双字幕、偏移命令、mpv 桥五套扩展；换官方 media3 即整体编译失败。
- **插件化运行时**：六种引擎不打包，靠同签名 APK + signature/sha256/ABI/DEX 四重校验后 DexClassLoader 挂载（`cv/utils/RuntimeModule.java:392-543`；`app/utils/RuntimeInstaller.java:68-201`），并且 manifest 需要 `<queries>` 声明六个包（`app/src/main/AndroidManifest.xml:21-27`）——这是分发体系，不是单点代码。
- **直播时移**：把直播改写成 1s 滑动窗口、seek 时按 `{time}` 模板重新取直链（`app/player/TimeshiftPlayback.java:97-197`），依赖播放器对 `windowStartTimeMs` 与 SEEK 命令的底层控制。
- **Android Auto 车机媒体库**：`VodBrowse` 自建 `VE:/VP:/VS:/VD:` 节点（`app/browse/VodBrowse.java:32-142`）+ manifest 双 service 与 `automotive_app_desc`（`:121-138`）。

判定：这四项**只能参考设计、按自己的能力边界重做**，不能按工期承诺追平；且 GPL-3.0 下代码不可直接搬入，只能照机制重写。（本仓库既有 P2_S11 许可证清单可作为合规对照，不在本文展开。）

### 6.2 纯协议/纯逻辑，可以按协议直接实现

下列能力不依赖私有 fork，输入输出面清晰，是 MAZHA 性价比最高的对标面：

- **Catchup 模板引擎**：`${(b)格式}/${(e)格式}/${utc:}/${utcend:}` + `type=append|default` + regex/replace + PLTV 7 天预设（`app/bean/Catchup.java:31-39,110-135`）。
- **EPG 解析全链路**：XMLTV(simple-xml) + gzip 魔数 `0x8B1F` + `tvg-id`/`tvg-name`/名称三级别名匹配 + `<icon src>` 补台标 + 缺 stop 用下一条 start 补齐（`app/api/parser/EpgParser.java:107-172,295-303`）。
- **LiveParser 兼容字段**：`ua/parse/click/header/format/origin/referer/forceKey`、`#EXTHTTP:`、`#EXTVLCOPT:`、`#KODIPROP:inputstream.adaptive.*`，`mpd/dash→APPLICATION_MPD`、`hls→APPLICATION_M3U8`（`app/api/parser/LiveParser.java:182-206,266-276`）。
- **解析器竞速**：type 4 = 全部 JSON 解析器 + WebView 嗅探并发跑，先成功者胜（`app/player/parse/ParseJob.java:149-168`），配合 `refreshAttempted` 只允许一次重取（`app/player/PlayerManager.java:1139-1141`）。
- **内置 HTTP 处理器语义**：`/action?do=refresh|sync|search|cast`、`/log` 8 位 code + 游标分页、`/spider-api` 在线调试（`app/server/Nano.java:47-61`；`app/server/process/Action.java:91-108,139-227`）。

判定：这五项是「协议即规格」，可先落数据模型（Catchup/EPG/Timeshift 字段）再落解析器，风险集中在字段兼容而非架构。

### 6.3 网盘能力为 0 的否定证据意味着什么

- 否定证据的强度：`app/src/main/java` 全量 grep `quark|aliyun|115|baidu|uc.cn|alist|refresh_token|oauth|drive` **仅 3 处无关单词命中** → FongMi 宿主**不做网盘**，这不是「没做完」，而是架构上就不在客户端。
- 能力归属：网盘能力外置到 CatVod Spider，宿主只消费 `Spider.playerContent` 返回的直链或 `proxyUrl` 反代（`cv/crawler/Spider.java:54-78`）；**具体由哪个 Spider 提供属待验证**，本次检出无法取证。
- 因此：**MAZHA 的网盘是自建，方向不同，不可用 FongMi 对标网盘完成度**。可对标的只有「站源侧是否存在 provider」这一层（即 Spider 契约能否承载 refresh_token/分片直链），而不是「客户端网盘页做没做」。把 FongMi 当网盘完成度基准会得出方向性错误结论。

---

## 7 待验证登记与计数核对

### 7.1 计数核对

| 口径 | 数值 | 说明 |
|---|---|---|
| 素材标称功能条目 | 63（24/10/12/4/7/6） | 素材 §5 统计行 |
| 本文实列功能行 | **58**（23/9/11/3/6/6） | 逐表可引用行，见 §3.1–3.6 |
| 差额 | 5 行 | 五组各差 1 行，判定为统计口径偏移，**待核对** |
| 素材标称页面条目 | 22 | 素材 §5 |
| 本文实列页面行 | **21** | fm2 5 + 旧解包 14 组 + 对话框 1 组，见 §3.7 |
| 独有能力 / 限制 | 23 / 12 | 与素材一致，逐条可引用 |

### 7.2 待验证登记（不得升级）

| # | 待验证项 | 取证障碍 | 复验所需 |
|---|---|---|---|
| 1 | 旧解包 14 组页面（Home/Vod/Video/Live/Search/Keep/Collect/History/Folder/Setting/Module/Cast/Scan/Fragment 组） | flavor 未检出 | 补检 `app/src/leanback`、`app/src/mobile` |
| 2 | ~40 个对话框布局与文案 | 无 `res/layout`、`res/values` | 补检 `app/src/main/res` |
| 3 | media3 / okhttp / room 版本号 | 无 `gradle/libs.versions.toml` | 补检该文件或 `build.gradle` 依赖块 |
| 4 | 网页遥控前端能力 | `assets/index.html` 未检出 | 补检 `app/src/main/assets` |
| 5 | DLNA 发送端（ControlPoint） | 全局 grep 无命中 | 旧解包全量检索 |
| 6 | 网盘能力归属（哪个 Spider 提供） | 宿主为否定证据，外部仓库不在检出内 | 需 Spider 侧样本 |
| 7 | 功能计数 63 vs 58 的差额 5 行 | 素材内无第三处计数 | 回原始仓库重数表行 |

---

## 8 结论摘要

1. FongMi 5.8.8 的能力重心不在「站源协议」，而在**播放器内核（定制 media3 + mpv + libass/ffmpeg Renderer）**与**运行时插件分发体系**——这两块是生态级投入，对标只能按机制重写。
2. 真正能快速复用的是**直播协议面**：Catchup 模板、EPG 解析、Kodi/VLC 兼容字段、解析器竞速、内置 HTTP 处理器语义，五项都有明确证据行且不依赖私有 fork。
3. FongMi 的**网盘完成度不可作为 MAZHA 的基准**：宿主侧为硬否定证据（grep 0 命中），能力在外部 Spider；MAZHA 自建网盘与 FongMi 不在同一坐标系。
4. 本篇所有 FongMi 侧结论均可回溯到 `路径:行`；所有 MAZHA 侧判断保持「待核对」，未做任何「已有/没有」的断言。

---

*本文档仅基于 `C:\pt\p8\inv_fongmi.md` 单一素材；未改动任何代码，未执行 commit。*
