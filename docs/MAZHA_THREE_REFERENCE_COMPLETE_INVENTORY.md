# 三家参照项目去重功能总账（FongMi / MarcoMovie / 映匣）

> 本文是**唯一入口**：把三家参照项目的能力合并、按功能域重新组织、去重后成一本总账。后续任何差距矩阵只从本表取行，不再回读三份原始盘点。
> 本文只写**参照项目事实 + 共识度**，不评价 MAZHA 现状（那是差距矩阵的事），不含代码，不含改造建议。
> 素材：`C:\pt\p8\inv_fongmi.md`（63 功能 + 22 页面 + 23 独有 + 12 限制）、`C:\pt\p8\inv_marcomovie.md`（44 页面 + 118 操作 + 20 条未覆盖 + 70 设置键）、`C:\pt\p8\inv_yingxia_raw.md`（Swift/Apple 核心层取证）。

## 1. 取证基线

| 项目 | 版本 / HEAD | 许可证 | 平台 | 本次取证范围 | 证据等级口径 |
|---|---|---|---|---|---|
| FongMi/TV | 5.8.8，HEAD `097917c1c5eb6c94a14b2ede3f371a681dbb751f`（2026-11-13，分支 fongmi） | GPL-3.0 | Android（leanback / mobile 双 flavor） | 稀疏克隆 `C:\pt\p8\fm2`，仅 `app/src/main/java`、`catvod/src/main`、`chaquo/src/main`；另有旧解包 `C:\pt\p8\TV-fongmi`（版本未知，只用于页面清单，标待验证） | A 代码级（读实现 + 行号）；C 目录级；D 待验证 |
| MarcoMovie | 无 git HEAD，解包快照 `C:\pt\p8\mm`（`Pilipala9919/MarcoMovie`，1,272 文件；android 0.5.25/87、mobile 0.5.26/89、lite 0.5.7/57） | GPL-3.0-only | Android TV + Android 手机 + lite + tvOS + Flutter（含 HarmonyOS NEXT），**五端同仓** | 全仓只读静态审阅（含 `shared/`、`scripts/`、`docs/releases/` 108 篇） | A 文件:行；B 类名.方法；D 待验证 |
| 映匣（tvbox-silicon） | HEAD `23b5eb5063b0ddff4dcdcf737fee26fac5d30835`（2026-11-18，分支 main，544 stars） | GPL-3.0 | Apple（iOS / iPadOS / tvOS / macOS），Swift 313 个 | 稀疏克隆 `C:\pt\p8\yx2`，检出 `App/`、`Sources/`、`Runtime/`、`Tests/`、`Config/` | A 文件:行；C 文件级（有文件无行号）；D 待验证 |

**许可证与代码复用边界（硬约束）**：三家**全部是 GPL-3.0 系**（FongMi GPL-3.0、MarcoMovie GPL-3.0-only、映匣 GPL-3.0）。**本仓库不得复制其代码**（含逐行改写、变量重命名式搬运、smali/dart/java 片段内联）；只可借鉴思路、协议形态、数据模型与失败恢复策略，并按本项目自身许可证**独立重写**。本文引用的 `路径:行` 是**取证坐标**，不是可搬运的代码位置。

**证据等级怎么读**：带行号的 `路径:行` = A 级；只有「类名.方法」= B 级；只有文件路径（映匣素材多为这种）= C 级；标 `待验证` = D 级，不可直接当结论用。**每家一列里出现「—」表示该家素材没有对应取证，不等于该家一定没有**——这是理解本表共识度最重要的前提。

**路径前缀约定**（下文证据列直接写短路径，行号与素材一致）：

- FongMi：`app/` = `app/src/main/java/com/fongmi/android/tv/`；`cv/` = `catvod/src/main/java/com/github/catvod/`；`cq/` = `chaquo/src/main/java/com/fongmi/chaquo/`。素材给出的类名已按其职责还原到 `app/` 下的实际包（`player/`、`player/engine/`、`player/exo/`、`player/extractor/`、`api/`、`api/config/`、`api/loader/`、`api/parser/`、`setting/`、`server/`、`server/process/`、`ui/playback/`、`ui/custom/`、`ui/dialog/`、`bean/`、`db/`、`utils/`、`browse/`）；**行号一律照抄素材，未做二次定位**。
- MarcoMovie：`X.java:N` 默认 = `android/src/main/java/com/pilipala/marcomovie/X.java:N`（111 个类全部平铺无子包）；跨端证据给全路径（`lite/`、`tvos/`、`flutter/`、`shared/`、`scripts/`、`docs/`）。
- 映匣：`Sources/TVCore/X.swift:N` = 核心层；`Runtime/JavaHost/` = Apple 侧 Java/Android 影子层。

## 2. 功能域总账

**共识度定义**：三家都有 = 三家都有可用形态（不要求同实现）；两家有 = 恰好两家有取证；独有 = 只有一家有取证。行内标注 `独有·FongMi` / `独有·Marco` / `独有·映匣` 以便按项目统计。

**三条最容易被误判成「三家都有」的能力**（先在此点明，后文不再重复）：

1. **弹幕**（2.5）：FongMi 有完整渲染层（`ui.danmaku.DanmakuConfig`）、Marco 有开关与自动加载、映匣只有**数据目录** `Sources/TVCore/CatalogDanmaku.swift`（渲染层未取证）→ 只能算两家有。
2. **云/局域网同步**（11.7）：三家都有"同步"这个词，但 FongMi 是**局域网 HTTP 推送**、Marco 是**WebDAV 拉取**、映匣是**键级云端去抖**，三者语义不同，不能合成一个"都有"的结论。
3. **JAR 站源**（9.1）：三家都能跑 `csp_*`，但 Marco 的 `docs/COMPATIBILITY.md:14` 明说「不是 Android 虚拟机，仅明确适配器可用」，是**白名单适配**而非真 JVM → 形态差距必须在矩阵里单列。

### 2.1 首页与导航（8 条：三家 0 / 两家 4 / 独有 4）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 首页 Hero 推荐位 | 有（type3 额外取 homeVideoContent） | 有 | — | 两家有 | FongMi `app/api/SiteApi.java:83-111`；Marco `HomeScreen.java:1769`（`buildHeroShowcaseCard`） |
| 首页分类书架 + 筛选条 | 有 | 有 | — | 两家有 | Marco `HomeScreen.java:19`、`InlineFilters.java:14`；FongMi `app/api/SiteApi.java:83-111` |
| 侧边/顶部导航 rail（7 项可配位置） | 待验证（flavor 未检出） | 有 | — | 独有·Marco | Marco `HomeDock.java:8`（`labels:14`、`keys:15-23`）、`SettingsScreen.java:540` |
| 手机壳 5 Tab（首页/搜索/直播/我的/设置） | 待验证 | 有 | — | 独有·Marco | Marco `MobileShell.java:111`（`TAB_NAMES`）、`:1043`（`switchTab`） |
| 多端同仓（同一 repo 出多端产品） | — | 有 | 有 | 两家有 | Marco `lite/src/main/java/.../lite/LiteActivity.java:22-37`、`tvos/Package.swift`、`flutter/pubspec.yaml`；映匣 `Config/{iOS,macOS,tvOS}`（C 级） |
| 启动品牌动效（无解码器） | — | 有 | — | 独有·Marco | Marco `StartupIntro.java:10`、`:21`（`BrandView:104`） |
| 壁纸 / 主题色 / 动态取色 | 有 | 有 | — | 两家有 | FongMi `Setting.java:54-90`；Marco `SettingsScreen.java:577-604` |
| 私密空间（2.5s 内 5 连击解锁） | — | 有 | — | 独有·Marco | Marco `PrivacySpace.java:25-34`、`:12`（解锁态仅进程内存） |

### 2.2 分类 / 列表 / 筛选（6 条：三家 0 / 两家 3 / 独有 3）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 分类列表 + 分页 | 有 | 有 | — | 两家有 | FongMi `app/api/SiteApi.java:114-132`；Marco `CatalogScreen.java:75` |
| 站源自带筛选器（filters） | 有（filter=true 才取） | 有 | — | 两家有 | FongMi `app/api/SiteApi.java:83-111`、`Result.filters`；Marco `VideoFilterDialog.java:7`、`InlineFilters.java:14` |
| 筛选值编码（type4 `ext=base64url`、type1 `f=extend`） | 有 | — | — | 独有·FongMi | FongMi `app/api/SiteApi.java:114-132` |
| 分页翻页 + 条目聚焦预览 | 待验证 | 有 | — | 独有·Marco | Marco `CatalogScreen.java:75-330` |
| 分类与搜索共用网格（"EXPLORE THE LIBRARY"） | 待验证 | 有 | — | 独有·Marco | Marco `CatalogScreen.java:75` |
| 观看历史页（续播 / 删除 / 清空） | 有（数据层） | 有 | — | 两家有 | FongMi `app/bean/History.java:93-95`；Marco `CatalogScreen.java:332` |

### 2.3 搜索（含跨源聚合）（8 条：三家 1 / 两家 2 / 独有 5）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 跨源并发搜索 + 结果汇总 | 有 | 有 | 有 | 三家都有 | FongMi `app/api/SiteApi.java:301-321`；Marco `GlobalSearchScreen.java:16`；映匣 `Sources/TVCore/SearchModel.swift`（277 行，C 级） |
| 关键词按站点语言翻译 | 有 | — | — | 独有·FongMi | FongMi `app/api/SiteApi.java:301-321`（`Trans.convert(keyword, site.getLang())`） |
| 搜索线路筛选 + 搜索历史 | 待验证 | 有 | 有 | 两家有 | Marco `MobileShell.java:2502`、`:2621`、`:2693`；映匣 `Sources/TVCore/SearchSuggestions.swift`（C 级） |
| 手机扫码输入搜索词（局域网网页） | — | 有 | — | 独有·Marco | Marco `SearchInputServer.java:27-100`、`GlobalSearchScreen.java:1194` |
| 音乐 / 字幕 / TMDB 目录检索 | 仅字幕库（ASSRT） | — | 有 | 两家有 | FongMi `app/api/SubtitleApi.java:32-96`（在线字幕库）；映匣 `Sources/TVCore/MusicSearchModel.swift`、`SubtitleSearch.swift`、`TMDBCatalogSearch.swift`（C 级） |
| 搜索线程数 / 超时可配 | — | 有 | — | 独有·Marco | Marco `GlobalSearchScreen.java:774`（`SEARCH_THREADS=6`）、`:803`（`SEARCH_TIMEOUT=20`） |
| 单站失败跳过（聚合韧性） | 有 | — | — | 独有·FongMi | FongMi `app/api/SiteApi.java:301-321` |
| 车机 / 无 UI 搜索（BrowseSearch） | 有 | — | — | 独有·FongMi | FongMi `app/browse/VodBrowse.java:32-142`（116 行 `BrowseSearch`） |

> 备注：映匣搜索侧素材只到文件级（`SearchModel.swift` 277 行、`SearchSuggestions.swift`），无行号级证据；「单站失败跳过」的显式结论也只对 FongMi 成立。

### 2.4 详情 / 线路 / 选集（9 条：三家 1 / 两家 3 / 独有 5）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 详情页 + 多线路（flag） | 有 | 有 | 有（线路解析） | 三家都有 | FongMi `app/api/SiteApi.java:140-168`、`app/player/VodPlaybackController.java:255-286`；Marco `DetailScreen.java:31`、`SourcePicker.java:10`；映匣 `Sources/TVCore/PlaybackResolution.swift:7` |
| 选集网格 + 倒序 | 有 | 有 | — | 两家有 | FongMi `app/player/VodPlaybackController.java:255-286`；Marco `DetailScreen.java:649`（`EPISODES_DESCENDING`） |
| 换源保持同名剧集（seamless） | 有 | 有 | — | 两家有 | FongMi `app/player/VodPlaybackController.java:752-759`；Marco `SourcePicker.java:170-179` |
| 详情空 → 同名搜索兜底 | 有 | — | — | 独有·FongMi | FongMi `app/player/VodPlaybackController.java:586-603`（`VodFallbackPolicy.emptyDetail`） |
| 播放中返回显示迷你详情 | — | 有 | — | 独有·Marco | Marco `MiniDetails.java:28`、`PlaybackController.java:947` |
| 原源缺失自动全网搜索 | — | 有 | — | 独有·Marco | Marco `MobileShell.java:3686` |
| 详情页选集下载入口 | — | 有 | — | 独有·Marco | Marco `MobileDetailScreen.java:52`、`MobileDownloads.java:22`、`:50`、`:308` |
| 剧中剧链接协议 `[a=cr:{…}/]` | 有 | — | — | 独有·FongMi | FongMi `app/utils/Sniffer.java:26`、`cq/python/base/spider.py:103-108` |
| 磁力播放页（jlibtorrent） | 有（提取器） | 有 | — | 两家有 | Marco `PlaybackController.java:754`、`:756`；FongMi `app/player/extractor/Source.java:32-53` |

### 2.5 播放器核心（18 条：三家 1 / 两家 9 / 独有 8）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 双播放引擎可切换 | 有（EXO + mpv/JNI） | 有（`PLAYER_ENGINE`） | — | 两家有 | FongMi `app/player/engine/PlayerEngineFactory.java:42-60`、`app/player/mpv/MpvPlayerEngine.java:37-64`；Marco `PlaybackController.java:1153`、`:1204` |
| 定制 media3 + 自定义 RenderersFactory | 有 | — | — | 独有·FongMi | FongMi `app/player/exo/ExoUtil.java:85-133`、`app/player/PlayerManager.java:9-30` |
| 硬解 / 软解 / 解码模式 | 有 | 有 | — | 两家有 | FongMi `app/setting/DecodeSetting.java:27-33`；Marco `MoviePlayer.java:142`、`SettingsScreen.java:650` |
| 原生解码器包（ffmpeg / av1 / vp9） | — | 有 | — | 独有·Marco | Marco `android/decoder-dependencies.json`、`DecoderRenderersFactory.java:50` |
| 4K HDR 隧道模式 | 有 | 有 | — | 两家有 | FongMi `app/setting/PlayerSetting.java:98-101`；Marco `MoviePlayer.java:234`、`SettingsScreen.java:634` |
| 倍速（含长按临时倍速） | 有（0.1–5.0） | 有（0.5–2.0） | — | 两家有 | FongMi `app/setting/SpeedSetting.java:10-18`、`PlayerManager.java:522-548`；Marco `PlaybackControls.java:2863`、`:3003` |
| 音轨切换 | 有（Room Track 表） | 有 | — | 两家有 | FongMi `app/player/PlayerManager.java:562-591`、`db/Migrations.java:48-58`；Marco `PlaybackControls.java:1237` |
| 字幕（内嵌 / 外挂 / 样式 / 字体 / 在线搜索） | 有 | 有 | 有（搜索） | 三家都有 | FongMi `app/setting/SubtitleSetting.java:72-245`、`app/api/SubtitleApi.java:32-96`；Marco `SettingsScreen.java:700`、`:710`；映匣 `Sources/TVCore/SubtitleSearch.swift`（C 级） |
| 次字幕 + 主/次字幕独立毫秒偏移 | 有 | — | — | 独有·FongMi | FongMi `app/player/PlayerManager.java:506-591`、`:679-705` |
| 字幕全文 / 转写 | 有 | — | — | 独有·FongMi | FongMi `app/player/PlayerManager.java:486-504` |
| 画面比例 / 缩放 | 有 | 有 | — | 两家有 | FongMi `app/setting/PlayerSetting.java:12-17`、`:112`；Marco `PlaybackControls.java:1195`、`:3073` |
| 画质特效 / 音效（EQ、预设） | 有 | 有 | — | 两家有 | FongMi `app/setting/VideoSetting.java:53-115`、`AudioSetting.java:86-175`；Marco `PlaybackControls.java:1345`、`:1329` |
| 运动补偿 / 插帧 | 有（EXO + mpv 双路） | — | — | 独有·FongMi | FongMi `app/ui/dialog/MotionSettingPanel.java:36-110`、`app/player/exo/ExoUtil.java:90` |
| 蓝光原盘菜单（ISO / BD-J / 章节 / 版本） | 有 | — | — | 独有·FongMi | FongMi `app/ui/playback/PlaybackActivity.java:154-185`、`:210-214` |
| 弹幕显示（含设置项 30+） | 有 | 有（开关） | 仅数据层 | 两家有 | FongMi `app/setting/DanmakuSetting.java:42-303`；Marco `PlaybackControls.java:2924`、`:2949`；映匣 `Sources/TVCore/CatalogDanmaku.swift`（C 级，渲染未取证） |
| DRM（ClearKey 本地 + 远程 license） | 有 | 无（声明不绕过） | — | 独有·FongMi | FongMi `app/api/parser/LiveParser.java:295-381`；Marco `DISCLAIMER.md`（不绕过 DRM，反向证据） |
| 网页内播放回退 + Cloudflare 验证 | 有 | — | 有 | 两家有 | FongMi `app/ui/playback/PlaybackActivity.java:533-561`、`app/ui/custom/BrowserWebView.java:110-118`；映匣 `Sources/TVCore/WebPlayback.swift`（C 级） |
| TVBus P2P 直播源 | 有 | — | — | 独有·FongMi | FongMi `app/player/extractor/TVBus.java:65-69` |

### 2.6 播放周边（13 条：三家 2 / 两家 5 / 独有 6）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 播放记录 / 续播 | 有 | 有 | 有 | 三家都有 | FongMi `app/player/VodPlaybackController.java:473-478`；Marco `CatalogScreen.java:332`；映匣 `Sources/TVCore/PlaybackHistory.swift:74` |
| 记录随源地址迁移（换地址整体搬） | 有（按剧名跨 cid 合并） | — | 有（`moveOrigin`） | 两家有 | 映匣 `Sources/TVCore/PlaybackHistory.swift:45`、`:169`；FongMi `app/bean/History.java:117-129` |
| 自动下一集 | 有 | 有 | 有（`continuation`） | 三家都有 | FongMi `app/player/VodPlaybackController.java:389-391`、`:436-452`；Marco `PlaybackControls.java:2776`；映匣 `Sources/TVCore/PlaybackHistory.swift:82` |
| 预加载 / 无缝换集（含解码器预热） | 有（仅 EXO） | — | — | 独有·FongMi | FongMi `app/setting/PreloadSetting.java:16-79`、`app/player/PlayerManager.java:716-733`、`:1067-1082` |
| 播放错误重试 / 自动换源 / 换解析器 | 有 | — | 有 | 两家有 | FongMi `app/player/PlayerManager.java:1176-1193`、`:1139-1141`；映匣 `Sources/TVCore/PlaybackDropRecovery.swift`（C 级） |
| 画中画 / 后台播放（0/1/2 三态） | 有 | — | — | 独有·FongMi | FongMi `app/setting/PlayerSetting.java:124-141`、`app/player/PlaybackService.java:66`、`:126-139` |
| 投屏接收（DLNA DMR） | 有（接收侧） | 有 | — | 两家有 | FongMi `app/server/DLNAServiceConfiguration.java:27`、`:38-40`；Marco `CastService.java:43-63` |
| 投屏发送 + 扫码网页直投（`/cast/<token>`） | 待验证（未见 ControlPoint） | 有 | — | 独有·Marco | Marco `CastScreen.java:19`、`:28`、`CastService.java:50-51` |
| 锁屏 / 返回拦截（播放页） | — | 有 | — | 独有·Marco | Marco `PlayerChrome.java:1298`（`PadlockGlyph`）、`MainActivity.java:1197` |
| 片头片尾跳过（记忆 + 上限） | 有（时长阈值判定） | 有（500 条 / 600s） | — | 两家有 | FongMi `Constant.java:21-25`（`getOpEdLimit`）；Marco `VideoSkipStore.java:16-31`、`PlaybackControls.java`（`SKIP_INTRO/SKIP_OUTRO`） |
| 播放状态快照跨引擎迁移（mpv↔EXO 热切换） | 有 | — | — | 独有·FongMi | FongMi `app/player/PlayerManager.java:1084-1122`、`:752-760` |
| 触控手势（seek / 亮度 / 音量） | — | 有 | — | 独有·Marco | Marco `TouchPlayerGesture.java:27`、`SeekGesture.java:7` |
| 离线下载（Range 续传 + HLS 分片合成 + AES-128） | — | 有 | 有 | 两家有 | Marco `DownloadManager.java:49-72`、`:62-66`；映匣 `Sources/TVCore/DownloadTransfer.swift:107`、`:143`、`:467` |

### 2.7 直播（11 条：三家 0 / 两家 4 / 独有 7）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 直播源解析（JSON / M3U / TXT） | 有 | 有 | — | 两家有 | FongMi `app/api/parser/LiveParser.java:98-157`；Marco `LiveController.java:32`、`MobileShell.java:3118` |
| Kodi / VLC 兼容字段 + `#KODIPROP:inputstream.adaptive.*` | 有 | — | — | 独有·FongMi | FongMi `app/api/parser/LiveParser.java:182-206`、`:266-304` |
| 分组 / 收藏组置顶 | 有 | 有 | — | 两家有 | FongMi `app/api/LiveApi.java:25-31`、`app/setting/LiveConfig.java:200-206`；Marco `LiveController.java:78`、`:128` |
| 数字键换台（含频道号环绕） | 有 | 有 | — | 两家有 | FongMi `app/setting/LiveConfig.java:224-231`；Marco `LiveController.java`（`commitLiveNumber:1673`、`liveStep:1657`、`liveKey:1677`） |
| EPG 节目单（XMLTV / 6h 缓存 / gzip / 别名匹配） | 有 | — | 仅目录层 | 独有·FongMi | FongMi `app/api/parser/EpgParser.java:107-172`、`:295-303`；映匣 `Sources/TVCore/LiveCatalog.swift`（C 级，EPG 未取证） |
| 回看 / Catchup 模板引擎（PLTV 7 天预设） | 有 | — | — | 独有·FongMi | FongMi `app/bean/Catchup.java:31-135`、`app/api/LiveApi.java:53-62` |
| 时移（直播伪造成 1s 滑动窗口 + 重新取直链） | 有 | — | — | 独有·FongMi | FongMi `app/player/TimeshiftPlayback.java:97-197` |
| 直播弹幕实时订阅 | 有 | — | — | 独有·FongMi | FongMi `cv/crawler/Spider.java:141`、`app/player/LiveDanmaku.java:115-178` |
| 直播插件运行时（登录 jar / Cookie 注入 / 重定向） | 有（Spider 型源） | — | 有 | 两家有 | 映匣 `Sources/TVCore/LivePluginRuntime.swift:53`、`:688`、`:713`、`:767`；FongMi `app/api/parser/LiveParser.java:63` |
| 直播 Tab 内搜索 / 加载态 / 失败提示 | 待验证 | 有 | — | 独有·Marco | Marco `MobileShell.java:3015`、`:3041`、`:3165` |
| 播完自动下一节目 | 有 | — | — | 独有·FongMi | FongMi `app/player/LivePlaybackController.java:107`、`:215` |

### 2.8 订阅与站源导入（13 条：三家 1 / 两家 4 / 独有 8）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 订阅加载（Base64 / 加密 JSON / 2423 解密） | 有 | 有 | 有 | 三家都有 | FongMi `app/api/config/VodConfig.java:129-143`；Marco `SettingsScreen.java:757-801`；映匣 `Sources/TVCore/SubscriptionDocument.swift:5`、`:24-46` |
| 图片马（image envelope：`**` 标记 + 尾部 base64） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/SubscriptionDocument.swift:10-19`、`:65-72` |
| HTML 错误页识别（明确报错"返回网页不是配置"） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/SubscriptionDocument.swift:21-23` |
| BOM 剥离 / 控制字符转义 / normalize | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/SubscriptionDocument.swift:8`、`:48-63`、`:74` |
| 多仓 `urls` 目录递归 | 有 | — | 有 | 两家有 | FongMi `app/api/config/VodConfig.java:150-168`；映匣 `Sources/TVCore/SubscriptionMerge.swift:56`、`:97` |
| 站源去重 | 有（`distinct()` + 用户设置合并） | — | 有（`isImported`） | 两家有 | FongMi `app/api/config/VodConfig.java:207-214`；映匣 `Sources/TVCore/SingleSpider.swift:88` |
| 订阅身份指纹（origin + spider + 声明 md5） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/SubscriptionMerge.swift:23`、`:40` |
| 单文件站源（导入 / 读取 / 移除） | — | 有（本地包） | 有 | 两家有 | 映匣 `Sources/TVCore/SingleSpider.swift:27`、`:60`、`:105`、`:123`；Marco `LocalSourcePackage.java:13` |
| 订阅地址变更迁移（收藏/历史跟着搬） | 有（Keep.replace） | — | 有 | 两家有 | 映匣 `Sources/TVCore/PlaybackHistory.swift:169`；FongMi `app/bean/Keep.java:84-91` |
| 局域网配置投送（手机推配置给电视） | — | 有 | — | 独有·Marco | Marco `ConfigTransferServer.java:12`、`:96`、`:143-165`、`PhoneConfigDialog.java:14` |
| 自建地址识别（防自引用递归） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/ConfigCenter.swift:30`（`ownAddresses()`） |
| 剪贴板导入 / 文本导入 | — | 有 | — | 独有·Marco | Marco `MobileShell.java:506`、`:618` |
| 远程刷新触发（`/action?do=refresh`） | 有 | — | — | 独有·FongMi | FongMi `app/server/process/Action.java:91-108` |

### 2.9 站源运行时（12 条：三家 3 / 两家 2 / 独有 7）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| JAR / DEX 站源（`csp_*`） | 有（DexClassLoader） | 有（白名单适配，非真 JVM） | 有（JVM + 影子层） | 三家都有 | FongMi `app/api/loader/BaseLoader.java:132-145`、`JarLoader.java:192-205`；Marco `docs/COMPATIBILITY.md:14`；映匣 `Sources/TVCore/JarRuntime.swift:26` |
| JS / QuickJS 站源（`.js`） | 有 | 有（DRPY3） | 有 | 三家都有 | FongMi `app/api/loader/BaseLoader.java:47-61`；Marco `shared/catpaw/drpy-core.js`；映匣 `Sources/TVCore/ScriptRuntime.swift:8`、`:89`、`:174` |
| Python 站源（`.py`） | 有（chaquo） | 无（明确不支持） | — | 独有·FongMi | FongMi `cq/python/app.py:12-13`、`app/api/loader/PyLoader.java`；Marco `docs/COMPATIBILITY.md:21`（反向证据） |
| Node 站源（`node:` 前缀） | 有 | 有（DRPY3 Node） | — | 两家有 | FongMi `app/api/loader/NodeLoader.java`、`app/src/main/AndroidManifest.xml:142-146`；Marco `shared/catpaw/drpy-core.js` |
| 运行时插件化（同签名 APK + sha256 + ABI + DEX 头校验） | 有 | — | — | 独有·FongMi | FongMi `cv/utils/RuntimeModule.java:392-543`、`:668-674`、`app/utils/RuntimeInstaller.java:68-201` |
| 站源沙箱（sandbox profile 包裹外部进程） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/SpiderSandbox.swift:27`、`:40` |
| Apple 侧 JVM + Android API 影子层（223 java） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/JarRuntime.swift:26`（跑在影子层上的入口）；`Runtime/JavaHost/src/main/java/android/{widget,graphics,content,view,os,webkit}`、`HeadlessAndroidEmulator.java`、`PluginClassLoader.java`（C 级）、`patches/openjdk-apple-zero.patch` |
| 插件 Dialog 样式补偿层（反射改写第三方窗口） | — | 有 | — | 独有·Marco | Marco `PluginDialogStyler.java:43` |
| 数据型插件适配器矩阵（`csp_*` → `*-v1`） | — | 有 | — | 独有·Marco | Marco `GuardEngine.java:10-60`、`:23`、`:44` |
| 站源代理 / 反代（`proxy://`） | 有 | 有（仅回环） | — | 两家有 | FongMi `cv/crawler/Spider.java:54-78`、`app/api/loader/BaseLoader.java:163-183`；Marco `LocalProxy.java:10-33`、`:310`、`:312` |
| JS crypto 桥（AES / MD5 / SHA 供订阅与站源脚本） | — | — | 有 | 独有·映匣 | 映匣 `Sources/TVCore/ScriptCrypto.swift:17` |
| Spider SPI 统一接口（home/category/detail/search/player/live/proxy/action/danmaku） | 有 | 有 | 有 | 三家都有 | FongMi `cv/crawler/Spider.java:141`（`danmaku` 一项，其余同名 SPI 方法）；Marco `android/src/main/java/com/github/catvod/crawler/`（3 类，C 级）；映匣 `Tests/TVCoreTests/FongMiSpiderSDKTests.swift`（C 级） |

### 2.10 网盘与账号（8 条：三家 0 / 两家 5 / 独有 3）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 网盘 provider 覆盖（≥4 家） | 无（宿主 0 实现） | 有（四盘） | 有（六盘） | 两家有 | 映匣 `Sources/TVCore/CloudDriveQRLogin.swift:108`、`:248`、`:295`、`:318`、`:363`、`:385`、`:491`；Marco `AccountPanel.java:35` |
| 二维码登录统一抽象（start → poll → complete） | — | 有 | 有 | 两家有 | 映匣 `CloudDriveQRLogin.swift:35`、`:50`、`:89`；Marco `AccountPanel.java:478`（`LoginShow`）、`:320` |
| 凭据安全存储 | — | 有 | 有 | 两家有 | Marco `CloudSyncDialog.java:396`、`:401`、`:466`（`SecureStorage`）；映匣 `CloudDriveAccounts.swift:4`、`:111` + Keychain（C 级） |
| 云盘文件浏览（folder/video/audio/subtitle…） | — | — | 有 | 独有·映匣 | 映匣 `CloudFiles.swift:18`、`:49`、`:119`、`QuarkFiles.swift`、`BaiduFiles.swift` |
| 云盘流播放（包装成本地 HTTP / AVURLAsset + 传输跟踪 + 按需 remux） | — | — | 有 | 独有·映匣 | 映匣 `CloudStreams.swift:28-95`、`CloudBufferPlan.swift:6` |
| 本地重封装（mkv → mp4 / HLS） | — | — | 有 | 独有·映匣 | 映匣 `CloudStreams.swift:71`（`needsRemux`）、`:77`（`remuxSource`）、`Remux.swift`、`HLSRemux.swift`（C 级） |
| 直链 / Range / 反代取流 | 有（`proxy://` + 7 提取器） | 有（回环代理） | 有（`range(_:)`） | 两家有 | FongMi `app/player/extractor/Source.java:32-53`、`cv/crawler/Spider.java:54-78`；映匣 `DownloadTransfer.swift:23` |
| 账号 Cookie / Authorization 透传与复用 | 有 | 有 | 有（直播插件侧） | 两家有 | FongMi `cv/utils/Auth.java`（144 行）、`app/api/LiveApi.java:46-62`；映匣 `LivePluginLoginJars.swift:713`、`LivePluginAccounts.swift:767` |

> 说明：FongMi 宿主 App 对网盘 provider 的实现为 **0**（`app/src/main/java` 全量 grep `quark|aliyun|115|baidu|uc.cn|alist|refresh_token|oauth|drive` 仅 3 处无关命中，见素材 §④），能力应由外部 CatVod Spider 提供 → 该行 FongMi 记"无"，是**能力不在宿主层**而非产品不支持网盘。

### 2.11 数据（11 条：三家 2 / 两家 0 / 独有 9）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 播放历史（写入 / 读取 / 过期 / 清理） | 有（60 天过期） | 有 | 有 | 三家都有 | FongMi `app/bean/History.java:93-95`、`:117-129`；Marco `CatalogScreen.java:332`；映匣 `PlaybackHistory.swift:140`、`:180`、`:185` |
| 收藏（多类型条目） | 有（vod / live） | 有 | 有（video/episode/cloudFile） | 三家都有 | FongMi `app/bean/Keep.java:150-162`、`Migrations.java`；Marco `FavoritesScreen.java:15`；映匣 `Favorites.swift:4`、`:102`、`:148` |
| 备份（gzip `.tv` / 保留 7 份轮转） | 有 | — | — | 独有·FongMi | FongMi `app/utils/BackupManager.java:24-25`、`:71-73`、`:75-102` |
| 备份 schema 兼容（v0/v1 + JSON 注释剥离） | — | 有 | — | 独有·Marco | Marco `SettingsScreen.java:757`、`:770`、`:784`（备份/恢复/导入入口）、`Prefs.isBackupObject`、`Prefs.extractBackupConfigJson`（B 级） |
| 局域网同步（mode 0/1/2 + force 覆盖） | 有 | — | — | 独有·FongMi | FongMi `app/server/process/Action.java:139-151`、`:188-227` |
| WebDAV 云同步（含订阅同步） | — | 有 | — | 独有·Marco | Marco `CloudSyncDialog.java:96`、`:113`、`:262`、`:102`、`:1187` |
| 键级云同步（注册 + 3s 去抖 + 账号 adopt） | — | — | 有 | 独有·映匣 | 映匣 `CloudSync.swift:198`、`:207`、`:233`、`:245`、`:81`、`:122` |
| 删除 / 墓碑传播 | — | — | 待验证 | 独有·映匣 | 映匣 `PlaybackHistory.swift:158`（`adopt`）、`:180`（`remove`）、`:185`（`clear`） |
| 本地 DB 结构（Room 7 表 / version 36） | 有 | — | — | 独有·FongMi | FongMi `app/db/AppDatabase.java:25-48`、`Migrations.java:21` |
| 配置原子写（单线程 writer + PointerSnapshot） | — | 有 | — | 独有·Marco | Marco `ConfigStore.java:13-19`、`:21-31` |
| 数据导入 / 导出入口集（12 个 link 动作，含清空与恢复） | — | 有 | — | 独有·Marco | Marco `SettingsScreen.java:757`、`:764`、`:770`、`:778`、`:784`、`:790`、`:795`、`:801`、`:826`、`:837`、`:853`、`:973` |

### 2.12 设置与工具（13 条：三家 1 / 两家 3 / 独有 9）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 全局设置持久化 + 范围校验 | 有 | 有（`INT_RANGES`） | — | 两家有 | FongMi `Setting.java:22-132`；Marco `Prefs.java`（`KEYS[]` 38 项 + `INT_RANGES` 静态块） |
| 设置项规模与备份白名单分离（70 键） | 待验证 | 有 | — | 独有·Marco | Marco `SettingsScreen.java:495`（枚举档位 100/110/120）、`:534`（写值后 `recreate()`）、`:650`（缓冲 15-50）；`Prefs.java` 合计 38 + 运行时 13 + 同步 9 + 手机壳 10 = 70（B 级） |
| 诊断日志环形缓冲 | 有 | 有（CAPACITY=200） | 有 | 三家都有 | FongMi `app/player/PlaybackLog.java`；Marco `AppLog.java:13`、`:21-23`；映匣 `Diagnostics.swift:23`、`:202` |
| 远程日志（8 位 code + 游标增量分页） | 有 | — | — | 独有·FongMi | FongMi `app/server/LogSession.java:36-321` |
| 内置 HTTP 服务群（多处理器 + 端口自适应） | 有（12 个处理器，9978-9998） | 有（4 套独立服务） | — | 两家有 | FongMi `app/server/Nano.java:47-61`；Marco `LocalProxy.java:310`、`CastService.java:43-63`、`SearchInputServer.java:27-100`、`ConfigTransferServer.java:12` |
| 手机遥控（`/remote/key` + 实时进度） | 有 | — | — | 独有·FongMi | FongMi `app/server/process/Remote.java:83-95`、`:95` |
| 局域网扫码输入（token / TTL / CSRF 三重校验） | — | 有 | — | 独有·Marco | Marco `SearchInputServer.java:66-100`、`:215-240` |
| 更新系统（4 条 feed 回退 + APK 四重校验） | — | 有 | — | 独有·Marco | Marco `UpdatePolicy.java:9-70`、`UpdateManager.java:394-424`、`UpdateRelease.java:17-23` |
| 应用内更新 / 更新中心 | 有 | 有 | — | 两家有 | FongMi `app/utils/Updater.java`；Marco `UpdateScreen.java:26` |
| RFC 8484 DoH + 反 DNS 污染 | — | 有 | — | 独有·Marco | Marco `Cms.java:2193-2264`、`:2205` |
| 广告过滤（下沉到 WebView 请求层） | 有 | — | — | 独有·FongMi | FongMi `app/ui/custom/WebViewRules.java:25-28`、`RuleConfig.java:32-41` |
| 图片解码内存预算（像素上限 + targetWidth） | — | 有 | — | 独有·Marco | Marco `ImageDecodePolicy.java:5-23`、`:26-34` |
| 外置运行时模块管理页 | 有（旧解包 `ModuleActivity`） | — | — | 独有·FongMi | FongMi `app/utils/RuntimeInstaller.java:68-201`、旧 `ModuleActivity`(89)/`ModuleFragment`(104) 待验证 |

### 2.13 自动化与智能辅助（8 条：三家 0 / 两家 2 / 独有 6）

| 能力 | FongMi | MarcoMovie | 映匣 | 共识度 | 证据（项目 + 路径:行） |
|---|---|---|---|---|---|
| 解析器并发竞速（type 4，先成功者胜） | 有 | — | — | 独有·FongMi | FongMi `app/player/parse/ParseJob.java:149-168` |
| 播放失败自动换源 / 换解析器 | 有 | — | 有 | 两家有 | FongMi `app/player/VodFallbackPolicy.java`、`SourceUrl.java:655-670`；映匣 `PlaybackDropRecovery.swift`（C 级） |
| 解码器预热 / 预加载调度 | 有 | — | — | 独有·FongMi | FongMi `app/player/exo/ExoUtil.java:90`、`PreloadSetting.java:16-79` |
| 单文件站源类型自动识别（JS / Python） | — | — | 有 | 独有·映匣 | 映匣 `SingleSpider.swift:7`（`isJavaScriptSpider`）、`:15`（`pythonSpiderName`） |
| 插件自动适配迁移（未知插件保留原宿主） | — | 有 | — | 独有·Marco | Marco `GuardEngine.java:44`（`adapterFor`）、`:23`（`hasUnsupportedOriginOverride`） |
| 引擎降级链（mpv→EXO / DRM 失败回退） | 有 | — | — | 独有·FongMi | FongMi `app/player/engine/PlayerEngineFactory.java:42-60`、`PlayerManager.java:752-760` |
| 扫码导入（配置 / 站源 / 配对） | 待验证 | 有 | — | 两家有 | Marco `PhoneConfigDialog.java:14`；FongMi `app/utils/QRCode.java`、旧 `ScanActivity`(91) 待验证 |
| 码率 / 缓冲自适应（`keepsUp` + 缓冲计划） | — | — | 有 | 独有·映匣 | 映匣 `CloudStreams.swift:56`、`CloudBufferPlan.swift:6` |

## 3. 三家各自独有清单

### 3.1 FongMi 独有（23 条，素材 §3 原编号）

1. 同签名 APK 插件化运行时：六种引擎不打包进主 APK，按 catalog 下载并校验 signature+sha256+ABI+DEX 头后挂载 —— `cv/utils/RuntimeModule.java:392-543`、`app/utils/RuntimeInstaller.java:68-201`
2. 定制 media3 分支 + 自定义 RenderersFactory（弹幕层、蓝光导航、双字幕、ffmpeg 插帧、DV 输出策略、解码器预热）—— `app/player/PlayerManager.java:9-30`、`app/player/exo/ExoUtil.java:85-133`
3. 直播时移：把直播伪造成 1s 滑动可 seek 窗口，seek 时按时间模板重取直链 —— `app/player/TimeshiftPlayback.java:97-197`
4. Catchup 模板引擎（`${(b)…}/${(e)…}/${utc:}/${utcend:}` + `type=append|default` + PLTV 7 天预设）—— `app/bean/Catchup.java:31-135`
5. Kodi/VLC 级 M3U/TXT 兼容（`#EXTVLCOPT`、`#KODIPROP:inputstream.adaptive.*`、ClearKey 与远程 license 双路）—— `app/api/parser/LiveParser.java:182-304`
6. XMLTV EPG 全链路（6h 当天缓存、gzip、tvg-id/别名交叉匹配、`<icon src>` 补台标、缺 stop 补齐）—— `app/api/parser/EpgParser.java:107-172`、`:295-303`
7. 内置 HTTP 服务 12 个处理器（`/action`、`/remote`、`/upload`、`/spider-api`、`/log`、`/proxy`、`/media`、`/parse`、`/tvbus`、`/device`）—— `app/server/Nano.java:47-61`
8. 8 位 code 远程日志（三 buffer logcat + 游标增量 + gap 标记）—— `app/server/LogSession.java:36-321`
9. 局域网历史/收藏双向同步（`mode=0/1/2` + `force` 强制覆盖）—— `app/server/process/Action.java:139-227`
10. Android Auto / 车机媒体库（自建 `VE:/VP:/VS:/VD:` 节点 + 真实站源搜索）—— `app/browse/VodBrowse.java:32-142`
11. mpv 脚本按钮体系（导入脚本 → 可显示/隐藏/排序/重命名的按键）—— `app/ui/dialog/PlaybackButtonsPanel.java:295-520`
12. 运动补偿 / 插帧（EXO 与 mpv 双路，实时显示原/目标 fps）—— `app/ui/dialog/MotionSettingPanel.java:36-110`
13. WebView 播放器接管（控制网页 `<video>`、Cloudflare Turnstile 弹窗、blob 下载桥）—— `app/ui/custom/BrowserWebView.java:110-118`、`:589-805`
14. 剧中剧链接协议 `[a=cr:{json}/]label[/a]`（一层剧集里再嵌可点播放源）—— `app/utils/Sniffer.java:26`、`cq/python/base/spider.py:103-108`
15. 7 个内置直链提取器（magnet/thunder/ed2k/ftp、strm、tvbus、YouTube DASH、video://、webview://、push://）—— `app/player/extractor/Source.java:32-53`
16. 解析器并发竞速（type 4：所有 JSON 解析器 + WebView 嗅探并发跑，先成功者胜）—— `app/player/parse/ParseJob.java:149-168`
17. ASSRT 字幕库接入 + 字幕包 unzip + 请求代次防串 —— `app/api/SubtitleApi.java:32-190`
18. 广告过滤下沉到 WebView 请求层（按 host 直接返空响应，Cloudflare 资源豁免）—— `app/ui/custom/WebViewRules.java:25-28`
19. 站源弹幕实时订阅（`Spider.danmaku(id,emit)` 返回 AutoCloseable + JSON 流 + generation 令牌）—— `cv/crawler/Spider.java:141`、`app/player/LiveDanmaku.java:115-178`
20. 播放状态快照跨引擎迁移（位置/倍速/音量/音字幕偏移/ISO 版本全套 capture-restore）—— `app/player/PlayerManager.java:1084-1122`、`:752-760`
21. 包名 / PackageManager 伪装钩子 —— `app/App.java:132-140`、旧 `hook/Hook.java`（442 行）
22. 多仓订阅与 cid 隔离（历史/收藏/轨道按 cid 隔离，换源不串数据）—— `app/bean/Config.java:93-108`、`:283-287`
23. 播放器密钥 / DRM 双栈（ClearKey 本地 + 远程 license 含自定义 headers）—— `app/api/parser/LiveParser.java:295-381`

### 3.2 MarcoMovie 独有（20 条，素材 §6「既有 8 份文档未覆盖/覆盖不足」）

1. DLNA/UPnP 投屏接收（SSDP + device.xml/SCPD + GENA 订阅 + XXE 加固 SOAP）—— `CastService.java:43-63`、`CastScreen.java:19`
2. 扫码输入局域网 HTTP 服务（随机端口 + 32 hex token 路径 + 10 分钟 TTL）—— `SearchInputServer.java:27-100`、`GlobalSearchScreen.java:1194`
3. 配置投送 / 局域网同步服务（8MB 上限 + Host/Origin/peer 校验，peer 必须 site-local）—— `ConfigTransferServer.java:12`、`:96`、`:143`
4. RFC 8484 DoH 与反 DNS 污染（手构 DNS wire query、双响应、64KB 上限、拒 any-local/multicast）—— `Cms.java:2193-2264`
5. 更新通道与 APK 校验链（4 条 feed 回退 + 白名单 + size/SHA-256/包名/版本/EDITION/签名证书集合）—— `UpdatePolicy.java:9-70`、`UpdateManager.java:394-424`
6. GuardEngine 数据适配器迁移矩阵（`csp_*` → `*-v1`）—— `GuardEngine.java:10-60`
7. 离线下载引擎（Range 续传、HLS 分片合成、AES-128、5 态状态机）—— `DownloadManager.java:49-72`
8. 插件对话框样式劫持（反射改写第三方自建 Dialog 的窗口属性/字体/圆角）—— `PluginDialogStyler.java:43`
9. backup 文件 schema 兼容分支（`MarcoMovie-1` / `marco-movie-backup` v0/v1 + JSON 注释剥离）—— `Prefs.isBackupObject`、`Prefs.extractBackupConfigJson`
10. 电视扫码输入的 token/TTL/CSRF 设计（Host 严格等于本机、`Sec-Fetch-Site` 白名单、拒 `Transfer-Encoding`）—— `SearchInputServer.java:66-100`、`:215-240`
11. tvOS 端完整实现（SwiftUI + `MarcoTVCore` + 内嵌 QuickJS）—— `tvos/Package.swift`、`AppViewModel.swift:7-15`
12. lite 独立 Android App（第二包名 + SurfaceView 自绘播放器 + ZXing）—— `lite/src/main/java/.../LiteActivity.java:22-37`
13. Flutter / HarmonyOS NEXT 端工程与 UI 面（`media_kit 1.1.11`）—— `flutter/pubspec.yaml`、`flutter/ohos/`
14. 共享 DRPY / 一致性资产（`catpaw/` 42 + `conformance/` 60）—— `shared/catpaw/drpy-core.js`、`shared/conformance/case_01_bom/`
15. 无 Gradle 的自研构建流水线（全仓无 `*.gradle`，靠 Python 脚本）—— `scripts/build_android.py`、`sign_manifest.py`
16. 诊断日志 `AppLog` 容量与反射转发机制（CAPACITY=200，无 Android 依赖可在 JVM 跑）—— `AppLog.java:13`、`:21-23`
17. 图片解码内存预算（详情 2MB / 列表 800KB 像素上限，targetWidth 1080/480）—— `ImageDecodePolicy.java:5-34`
18. 片头片尾记录上限与隐私语义（500 条 / 600s，私密空间内仅内存、退出即清）—— `VideoSkipStore.java:16-31`
19. 首页行数/分区设置空转（声明在 `KEYS[]` 与 `INT_RANGES`，全仓无布局读取）—— `HomeScreen.java:341-354`
20. `WALLPAPER_ENABLED` 默认值分裂（同键多调用点不一致）—— `SettingsScreen.java:555` vs `:601`

### 3.3 映匣独有（15 条）

1. 图片马订阅（`**` 标记 + 尾部 base64）—— `SubscriptionDocument.swift:10-19`、`:65-72`
2. HTML 错误页明确报错 —— `SubscriptionDocument.swift:21-23`
3. BOM 剥离 / 控制字符转义 / normalize —— `SubscriptionDocument.swift:8`、`:48-63`、`:74`
4. 订阅身份指纹（origin + spider URL + 声明 md5）—— `SubscriptionMerge.swift:23`、`:40`
5. 自建地址识别（防自引用递归）—— `ConfigCenter.swift:30`
6. 站源沙箱（sandbox profile 包裹外部运行时进程）—— `SpiderSandbox.swift:27`、`:40`
7. Apple 侧 JVM + Android API 影子层（223 java 覆盖 widget/graphics/content/view/os/webkit）—— `Runtime/JavaHost/`
8. JS crypto 桥（AES/MD5/SHA，供订阅解密与站源脚本）—— `ScriptCrypto.swift:17`
9. 云盘文件浏览（folder/video/audio/image/subtitle 六类 + Quark/Baidu 实现）—— `CloudFiles.swift:18`、`:49`、`:119`
10. 云盘流播放（本地 HTTP/AVURLAsset 包装 + 传输进度 + 按需 remux + `keepsUp`）—— `CloudStreams.swift:28-95`
11. 本地重封装（mkv → mp4 / HLS）—— `Remux.swift`、`HLSRemux.swift`
12. 键级云同步（`register<Value>(_ key:delay:)` + 3s 去抖 + 账号 adopt）—— `CloudSync.swift:198`、`:207`、`:81`
13. 删除 / 墓碑传播语义（`adopt` / `remove` / `clear`）—— `PlaybackHistory.swift:158`、`:180`、`:185`（**待验证**）
14. 单文件站源类型自动识别（JS / Python）—— `SingleSpider.swift:7`、`:15`
15. 码率 / 缓冲自适应（`keepsUp` + `CloudBufferPlan`）—— `CloudStreams.swift:56`、`CloudBufferPlan.swift:6`

## 4. 数量核对

**按域统计**（合计 138 条）：

| 域 | 条数 | 三家都有 | 两家有 | 独有 | 其中 FongMi / Marco / 映匣 |
|---|---|---|---|---|---|
| 2.1 首页与导航 | 8 | 0 | 4 | 4 | 0 / 4 / 0 |
| 2.2 分类 / 列表 / 筛选 | 6 | 0 | 3 | 3 | 1 / 2 / 0 |
| 2.3 搜索（含跨源聚合） | 8 | 1 | 2 | 5 | 3 / 2 / 0 |
| 2.4 详情 / 线路 / 选集 | 9 | 1 | 3 | 5 | 2 / 3 / 0 |
| 2.5 播放器核心 | 18 | 1 | 9 | 8 | 7 / 1 / 0 |
| 2.6 播放周边 | 13 | 2 | 5 | 6 | 3 / 3 / 0 |
| 2.7 直播 | 11 | 0 | 4 | 7 | 6 / 1 / 0 |
| 2.8 订阅与站源导入 | 13 | 1 | 4 | 8 | 1 / 2 / 5 |
| 2.9 站源运行时 | 12 | 3 | 2 | 7 | 2 / 2 / 3 |
| 2.10 网盘与账号 | 8 | 0 | 5 | 3 | 0 / 0 / 3 |
| 2.11 数据 | 11 | 2 | 0 | 9 | 3 / 4 / 2 |
| 2.12 设置与工具 | 13 | 1 | 3 | 9 | 4 / 5 / 0 |
| 2.13 自动化与智能辅助 | 8 | 0 | 2 | 6 | 3 / 1 / 2 |
| **合计** | **138** | **12** | **46** | **80** | **35 / 30 / 15** |

**共识度分布**：三家都有 **12** 条（8.7%）、两家有 **46** 条（33.3%）、独有 **80** 条（58.0%）。

**与三家素材原始条目数的关系**（为什么是 138 而不是 63+118+?）：

- **不是三份相加**：FongMi 63 条功能 + 22 条页面、Marco 118 条操作 + 44 条页面 + 70 个设置键、映匣无条目化清单（只有模块级取证）。三份的"条目"粒度互不相同（FongMi 按功能域、Marco 按 UI 操作、映匣按 Swift 文件），相加没有意义。
- **去重口径**：一条能力只有在「同一功能域内、用户可观察到同一个结果」时才合并成一行。例如 FongMi 的「倍速面板 / 通知栏倍速键 / 长按临时倍速」三条 → 本表 1 行（2.5 倍速）；Marco 的「播放/暂停、快进快退、倍速、音轨、字幕轨、弹幕开关…」中 9 条操作 → 合并进 2.5 的 6 行 + 2.6 的 2 行。
- **反向拆分**：同一素材条目落在不同域时会分裂。映匣 `PlaybackHistory.swift` 一个文件被拆成 4 行（2.6 续播、2.6 自动下一集、2.11 播放历史、2.11 墓碑传播），因为它在产品上是四件不同的事。
- **页面条目不入总账**：FongMi 22 条页面 + Marco 44 条页面是**界面清单**，不是能力；其中"有独立页面"这个事实已经由对应能力行（如 2.1、2.4、2.12）承载。若把 66 条页面也计入，总账会变成 204 行而信息量不增。
- **设置键不入总账**：Marco 70 个键合并为 2 行（2.12 前两行，规模与校验机制），因为逐键罗列属于配置字典而非能力总账。
- **FongMi 23 条策展独有 → 本表 35 条 FongMi 独有行**：多出的部分是按"三家覆盖情况"判出来的、素材策展清单未列的常规能力（Python 站源、直播播完续播、备份 7 份轮转、Room schema、字幕全文转写、解析竞速等）；反向也有 3 条策展项在总账中降为「两家有」（内置 HTTP 服务、WebView 播放接管、站源代理），因为另两家有同类实现。
- **Marco 20 条补漏 → 本表 30 条 Marco 独有行**：其中 DLNA 接收、离线下载 2 条在总账里是「两家有」（FongMi / 映匣 各有对应形态），其余 18 条为独有；多出的 12 条来自素材正文但未进它自己的 20 条清单（手机壳、私密空间、配置原子写、图片解码预算、DoH、更新校验链等）。
- **映匣 15 条独有 = 本表 15 条独有行**：一一对应，因为映匣素材本身是核心层取证，没有 UI 操作条目需要折算；「音乐 / 字幕 / TMDB 检索」一条因 FongMi 有在线字幕库（`app/api/SubtitleApi.java:32-96`）而落为「两家有」。
- **为什么「独有」占比高达 58.0%**：三家产品定位不重叠（FongMi = 播放器深度 + 站源运行时；Marco = 五端工程 + 局域网/更新/账号工程化；映匣 = Apple 平台 + 订阅协议与云盘流）。真正的重合区集中在 2.5 播放器核心（9 条两家有）、2.10 网盘账号（5 条两家有）、2.11 数据（0 条两家有但 2 条三家都有）——**重合区窄是这个参照集的真实特征，不是取证不全**。

## 5. 待验证清单

三份素材里所有标 `待验证` 的条目（21 条），按项目归组；在差距矩阵中引用这些行时必须保留 `待验证` 标记。

**FongMi（10 条）**

1. media3 具体版本 —— `gradle/libs.versions.toml` 未随稀疏克隆检出，只有旧解包参考值 1.8.0（`app/player/PlayerManager.java:9-30` 的 import 可证"定制分支"，不能证版本）
2. flavor 页面清单（`HomeActivity` 558/316、`VodActivity` 249、`VideoActivity` 1740/1985、`LiveActivity` 1166/1244、`SearchActivity` 320/50、`KeepActivity`/`CollectActivity`/`HistoryActivity`/`SettingActivity` 等）—— `leanback`/`mobile` flavor 未检出
3. 网页遥控前端能力 —— `assets/index.html` 未检出，只有兜底路由 `app/server/Nano.java:147-155`
4. DLNA **发送端**（ControlPoint/RegistryListener 全局 grep 无命中，只确认接收侧 `SocketHttpStreamServer`）
5. 网盘 provider 是否真由外部 CatVod Spider 提供（宿主 0 实现的推断）
6. 全部布局/文案类结论（`res/` 未检出，`R.string.*`、`@style/Theme.App`、`@xml/*` 均无法佐证）
7. 包名 / PM 伪装钩子在 5.8.8 是否仍启用（`hook/Hook.java` 442 行来自旧解包，`app/App.java:132-140` 只证 hook 非空时改返回值）
8. `nodejs` 模块是否已被插件 APK 完全取代（`cv/utils/RuntimeModule.java:143-151` 只证入口类名）
9. 运行时 catalog 下载地址（meta-data `${runtimeCatalog}` `AndroidManifest.xml:140`，值未检出）
10. Android Auto 车机界面（`automotive_app_desc` meta-data `:136-138` 有 manifest 证据，界面未取证）

**MarcoMovie（7 条）**

11. `targetSdk 28` 对分发渠道的实际影响（外部规则，`AndroidManifest.xml` 只证版本号）
12. Emby 转码媒体的解码/跳转/字幕/多音轨 —— `docs/COMPATIBILITY.md:25` 明示「未用真实服务器验证」
13. 33 条 Guard/Android 插件跨平台移植 —— `CHANGELOG.md:555`、`:323`、`:542`
14. Appgz 加密协议的实际线路 —— `CHANGELOG.md:261`「暂不开放应用入口」
15. 16 KB 内存页设备兼容 —— `CHANGELOG.md:555`
16. tvOS / Flutter 端 UI 面（素材只到 `AppViewModel.swift:7-15` 与 `flutter/lib/ui/*.dart` 级证据）
17. `WALLPAPER_ENABLED` 默认值分裂的实际行为（同键 7 处 `false` vs 3 处 `true`，`SettingsScreen.java:555` vs `:601`）

**映匣（4 条）**

18. 弹幕渲染层（`CatalogDanmaku.swift` 只证数据目录，渲染未取证 → 总账按"仅数据层"记）
19. 删除 / 墓碑是否真的跨端传播（`PlaybackHistory.swift:158`/`:180`/`:185` 只证本地语义）
20. 直播 EPG（`LiveCatalog.swift` 只证目录层，节目单未取证）
21. 凭据落盘方式（素材 §0 提到 Keychain，但无 `路径:行` 级证据；总账按 C 级处理）
