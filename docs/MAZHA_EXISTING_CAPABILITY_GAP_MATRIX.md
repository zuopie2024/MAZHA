# MAZHA 能力缺口矩阵（138 条 · 逐项对照 MAZHA 真实实现）

> 索引源：`docs/MAZHA_THREE_REFERENCE_COMPLETE_INVENTORY.md`（提交 `227d699`，13 域 138 条，三家共识 12 / 两家 46 / 独有 80）。
> 本文件**不改动原总账**：能力编号、功能名、共识度、原项目源码证据全部沿用；只追加 MAZHA 侧映射与判定。
> 状态词表固定 8 个：`已完整实现` / `部分实现` / `只有UI` / `只有底层` / `尚未实现` / `存在缺陷` / `平台不适用` / `待验证`。
> 配套文档：**播放器相关条目的完整页面/交互审计见 `docs/MAZHA_PLAYER_UI_COMPLETE_AUDIT.md`**（本文所有标 `↔播放器` 的条目在该文档有对应的交互级结论，两份状态一致）。

## 0. 证据分级（五类不可互替）

| 级别 | 含义 | 本文如何标注 |
|---|---|---|
| L0 代码存在 | 有类/方法/模型，但没有任何生产调用方 | 状态最多 `只有底层` |
| L1 生产调用链 | 用户操作能真实走到该代码 | 才可能进 `已完整实现` / `部分实现` |
| L2 自动测试通过 | `test/**` 有覆盖并实际跑过 | 「单测」列写测试文件名 |
| L3 真机操作通过 | 在 W25（SM_W9025 / `RFCX61NMQQM`）实测并留证 | 「真机」列写证据文件或报告章节 |
| L4 真实外部服务 | 真实 CDN / 真实网盘授权 / 真实 WebDAV | 只有 2.10 部分条目触及，其余一律 `无` |

铁律：**L0≠完成，L1≠L2，L2≠L3，L3≠L4**。凡「单测有、真机无」，状态上限 `部分实现`；凡「页面有、后端无」→ `只有UI`；凡「后端有、入口无」→ `只有底层`；凡无法取证 → `待验证`。

## 1. 字段说明（任务书 15 字段 → 本表 13 列）

| 任务书字段 | 本表列 |
|---|---|
| 1 原始能力编号 / 2 功能名称 | `编号` / `能力` |
| 3 来源项目 / 4 原项目源码证据 | `共识度`（含来源项目）+ `原项目证据`（照抄总账 `路径:行`） |
| 5 MAZHA 代码路径 / 6 类名与方法 | `MAZHA 实现`（路径:行 · 类/方法） |
| 7 真实调用链 | `调用链` |
| 8 数据模型及持久化 | `数据/持久化` |
| 9 用户实际操作入口 | `用户入口` |
| 10 自动测试证据 / 11 真机验证证据 | `单测 / 真机` |
| 12 当前完成状态 | `状态` |
| 13 具体差距 | `差距` |
| 14 推荐融合方式 / 15 后续实施批次 | `融合方式` / `批次` |

## 2. 与阶段 0 初版的口径对照（旧版不丢）

`docs/MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md` 在 `227d699` 里是**阶段 0 的 5 列速览版**（`# | 能力 | 共识度 | MAZHA 状态 | 证据/说明`，195 行）。本版是它的**逐项展开版**，两者差异如下（旧版数字保留在此，便于追溯判断漂移的原因）：

| 口径 | 阶段 0 初版 | 本版 | 变化原因 |
|---|---|---|---|
| 状态词表 | 已实现 / 部分实现 / 只有UI / 只有底层 / 尚未实现 / 存在缺陷 / 疑化 / 不适用 | 已完整实现 / 部分实现 / 只有UI / 只有底层 / 尚未实现 / 存在缺陷 / 平台不适用 / 待验证 | 按任务书固定词表；「疑化」统一并入 `待验证` |
| 已实现 | 11 | 17 | 阶段 A–D 落地（订阅身份、收藏/墓碑、整包备份、WebDAV、代理 Range、线路排序、运行时矩阵）把一批「部分实现」推到完成；GAP-MATRIX-REVIEW-1 又按证据强度把 4 条降为 `待验证` |
| 部分实现 | 37 | 31 | 同上，双向流动；本轮把 8 条「实现链已完整、只缺真机/真实服务」的移到 `待验证` |
| 只有UI | 3 | 3 | 新增按「生产调用链」判定的降级 |
| 只有底层 | 1 | 6 | 同上 |
| 尚未实现 | 67 | 63 | 吸收阶段 A–D 的新实现 |
| 存在缺陷 | 5 | 1 | 逐条复核后部分降级为「部分实现」或升级为完成 |
| 疑化 / 待验证 | 3 | 12 | 词表合并；本轮按 m73024 标准正式启用（判据见 §7） |
| 平台不适用 | 11 | 5 | 逐条复核（多端同仓、车机、tvOS 等） |

## 3. 统计总表

> 由 §4 逐项矩阵自动汇总，合计必须 = **138**。每域小计见该域表末行。

| 域 | 条数 | 已完整实现 | 部分实现 | 只有UI | 只有底层 | 尚未实现 | 存在缺陷 | 平台不适用 | 待验证 |
|---|---|---|---|---|---|---|---|---|---|
| 4.1 首页与导航 | 8 | 1 | 4 | 0 | 0 | 2 | 0 | 1 | 0 |
| 4.2 分类 / 列表 / 筛选 | 6 | 1 | 2 | 0 | 1 | 1 | 0 | 0 | 1 |
| 4.3 搜索（含跨源聚合） | 8 | 2 | 3 | 0 | 0 | 2 | 0 | 1 | 0 |
| 4.4 详情 / 线路 / 选集 | 9 | 1 | 1 | 0 | 0 | 6 | 0 | 0 | 1 |
| 4.5 播放器核心 | 18 | 0 | 0 | 3 | 0 | 12 | 0 | 0 | 3 |
| 4.6 播放周边 | 13 | 2 | 2 | 0 | 0 | 6 | 0 | 1 | 2 |
| 4.7 直播 | 11 | 0 | 0 | 0 | 1 | 10 | 0 | 0 | 0 |
| 4.8 订阅与站源导入 | 13 | 5 | 1 | 0 | 0 | 6 | 0 | 0 | 1 |
| 4.9 站源运行时 | 12 | 2 | 3 | 0 | 0 | 6 | 0 | 1 | 0 |
| 4.10 网盘与账号 | 8 | 1 | 2 | 0 | 1 | 1 | 0 | 0 | 3 |
| 4.11 数据 | 11 | 0 | 8 | 0 | 1 | 1 | 0 | 0 | 1 |
| 4.12 设置与工具 | 13 | 1 | 3 | 0 | 2 | 6 | 1 | 0 | 0 |
| 4.13 自动化与智能辅助 | 8 | 1 | 2 | 0 | 0 | 4 | 0 | 1 | 0 |
| **合计** | **138** | **17** | **31** | **3** | **6** | **63** | **1** | **5** | **12** |

## 4. 逐项矩阵

### 4.1 首页与导航（8 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.1-1 | 首页 Hero 推荐位 | 两家有 | FongMi `app/api/SiteApi.java:83-111`；Marco `HomeScreen.java:1769` | `lib/ui/discover/immersive_hero.dart:40` `ImmersiveHero`；`lib/providers/tmdb_providers.dart:112` `TmdbHeroItem`；首页侧 `lib/ui/home/home_view.dart:104` `HomeView`（豆瓣热播条，非 Hero） | 首页/发现 → `tmdbHeroProvider` → `TmdbClient` → `ImmersiveHero`；站点 `homeVideoContent` **未取** | `TmdbHeroItem` 内存态，无持久化 | 首页顶部「豆瓣｜热播」、发现页 Hero 轮播 | `test/hero_idle_gate_test.dart`、`test/hero_palette_test.dart`；真机 2055 首页可见（`docs/evidence/source_p7_phase_d_verify/device_hub_entry.png` 同批截图） | 部分实现 | 只用 TMDB 趋势生成 Hero，站源 `type3` 的 `homeVideoContent` 完全没接入；无「推荐位由当前源决定」的路径 | 在 `CatVodRepository.home()` 解析 `homeVideoContent`，新增 `HomeHeroStrip` 复用 `ImmersiveHero` 的动效；TMDB 作兜底 | 阶段E |
| 2.1-2 | 首页分类书架 + 筛选条 | 两家有 | Marco `HomeScreen.java:19`、`InlineFilters.java:14`；FongMi `app/api/SiteApi.java:83-111` | `lib/ui/home/home_view.dart:817` `CategoryHomeView`、`:562` `CategoryCard`、`:312` `CategoryStrip`；筛选模型 `lib/catvod/catvod_models.dart:180` `FilterGroup` | 首页 → `categoryContent(tid,page)` → 网格；**筛选条无 UI** | `CategoryContent`（page/pageCount/filters）内存态 | 首页分类横条 → 分类页（无限滚动） | 单测 `test/tvbox_config_fields_test.dart` 覆盖 `filterable` 解析；真机分类页滚动见 `docs/MAZHA_PHASE_A_SUBSCRIPTION_BASE_REPORT.md` | 部分实现 | 站源 `filters` 只解析不使用（无 InlineFilters 条），用户改不了筛选值 | 在 `CategoryListView` 头部插入 `InlineFilterBar`（读 `CategoryContent.filters`，选中值回传 `categoryContent(filters:)`） | 阶段E |
| 2.1-3 | 侧边/顶部导航 rail（7 项可配位置） | 独有·Marco | Marco `HomeDock.java:8`（`labels:14`、`keys:15-23`）、`SettingsScreen.java:540` | `lib/ui/navigation_dock.dart:471` `NavigationDock`、`:1161` `FloatingNavigationBar`；`lib/ui/sidebar.dart:41` `NavigationSidebar`；`lib/app_frame.dart:12` 宽度断点 | `AppShell` → `NavigationDock`（手机底部）/`NavigationSidebar`（≥700dp）；样式来自 `AppearanceSettings` | `appearance_settings`（`NavigationBarStyle`、`ColorStyle`） | 底部液态 Dock / 宽屏侧栏 | `test/vertical_dock_geometry_test.dart`（**当前 16 条基线失败之一**）；真机 2056 首页/我的可见 Dock | 部分实现 | 只有 5 个固定目的地，没有「7 项 + 位置可配」；目的地集合不可编辑 | 把目的地表提成 `List<DockDestination>` 常量 + 设置页开关；位置配置复用 `appearance_settings.navigationStyle` | 后续 |
| 2.1-4 | 手机壳 5 Tab | 独有·Marco | Marco `MobileShell.java:111`（`TAB_NAMES`）、`:1043`（`switchTab`） | `lib/ui/shell/app_shell.dart:51` `AppShell`；`lib/ui/navigation_dock.dart:457` `NavigationDockDestination` | `AppShell` → 5 目的地（首页 / 点播源 / 发现 / 记录 / 我的）→ 各 `*View` | 无（当前 tab 在内存） | 底部 Dock 5 项 | 真机 2056：首页 → 我的 切换成功（`docs/evidence/source_p7_phase_d_repair1/device_2056_mine_page.png`） | 已完整实现 | — | — | — |
| 2.1-5 | 多端同仓（同一 repo 出多端产品） | 两家有 | Marco `lite/…/LiteActivity.java:22-37`、`tvos/Package.swift`、`flutter/pubspec.yaml`；映匣 `Config/{iOS,macOS,tvOS}` | 单 Flutter 工程按宽度/折叠姿态出形态：`lib/app_frame.dart:20` `AppFrame`、`lib/ui/player/player_window.dart:120` `PlayerWindowInfo` | 同一 APK 内手机/折叠/TV 布局切换 | 无 | 随窗口宽高自动切换 | `test/vertical_dock_geometry_test.dart`、`test/player_panel_layout_test.dart` | 平台不适用 | MAZHA 的产品定位是「单 Android APK 内自适应」，不出 lite/tvOS/HarmonyOS 第二产品线；该项不进入排期 | 不做（记录为产品决定） | 后续 |
| 2.1-6 | 启动品牌动效（无解码器） | 独有·Marco | Marco `StartupIntro.java:10`、`:21`（`BrandView:104`） | 无（`lib/**` 无 splash/品牌动效实现；`flutter_native_splash` 未接入） | — | — | 冷启动直接进首页 | 无 | 尚未实现 | 缺一次 600–900ms 的品牌入场（当前冷启是白底直进） | 新增 `lib/ui/brand_intro.dart`，用现有 `ExpressiveShapes` + `LiquidGlass` 做无解码器动效，`AppFrame` 首帧后淡出 | 后续 |
| 2.1-7 | 壁纸 / 主题色 / 动态取色 | 两家有 | FongMi `Setting.java:54-90`；Marco `SettingsScreen.java:577-604` | `lib/ui/theme/theme_center_view.dart:25` `ThemeCenterView`；`lib/theme/theme_style.dart:13` `ColorStyle`；`lib/common/poster_palette.dart:20` `PosterPalette`（海报取色）；`lib/config/tvbox_config.dart:30` `wallpaper` 仅解析 | 设置 → 主题中心 → `AppearanceNotifier` 写 `appearance_settings`；海报色经 `PosterPalette` 进 Hero/详情 | `appearance_settings` | 设置 → 外观 / 主题中心 | `test/theme_preview_test.dart`；真机主题预览见 `docs/SOURCE_P6_ITEM6_THEME_PREVIEW.md` | 部分实现 | 主题色与海报取色可用；**订阅里的 `wallpaper` 字段没有渲染路径**，也无全局壁纸/模糊背景设置 | 在 `AppFrame` 背景层读 `TvBoxConfig.wallpaper`（带缓存与失败回退），加 `wallpaperBlur` 设置项写 `appearance_settings` | 阶段E |
| 2.1-8 | 私密空间（2.5s 内 5 连击解锁） | 独有·Marco | Marco `PrivacySpace.java:25-34`、`:12` | 无 | — | — | 无 | 无 | 尚未实现 | 无隐藏区、无连击计数、无「解锁态仅内存」策略 | 复用 `lib/ui/pressable.dart` 的连击检测 + 一个 `PrivateGate` 包裹器；解锁态只放内存（不进 prefs） | 后续 |
| **小计** | | | | | | | | 已完整实现 1 / 部分实现 4 / 只有UI 0 / 只有底层 0 / 尚未实现 2 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | 已完整实现 1 / 部分实现 4 / 只有UI 0 / 只有底层 0 / 尚未实现 2 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | | | |

### 4.2 分类 / 列表 / 筛选（6 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.2-1 | 分类列表 + 分页 | 两家有 | FongMi `app/api/SiteApi.java:114-132`；Marco `CatalogScreen.java:75` | `lib/ui/home/home_view.dart:710` `CategoryListView`（`:335 _page`、`:394` 触底加载、`:404 categoryContent(page:)`）；模型 `lib/catvod/catvod_models.dart:296` `CategoryContent.hasMore` | 首页分类条 → `CategoryListView` → `CatVodRepository.category(tid,page,filters)` → 内核 `categoryContent` | 无（滚动即取，退出不缓存） | 首页分类横条 → 分类页网格 | 单测 `test/tvbox_config_fields_test.dart`；真机分页滚动无独立留证 | 待验证 | 无限滚动可用但**分页无真机证据**，且退出即丢、无页码记忆 | 补 W25 三次触底留证；把 `page` 记进 `ScrollPosition` 快照（复用 `KeepScope`） | 阶段E |
| 2.2-2 | 站源自带筛选器（filters） | 两家有 | FongMi `app/api/SiteApi.java:83-111`；Marco `VideoFilterDialog.java:7`、`InlineFilters.java:14` | 模型 `lib/catvod/catvod_models.dart:180` `FilterGroup`、`:217` `HomeContent.filters`；透传 `lib/catvod/catvod_repository.dart:738` `filters` 参数 | 模型 → repository 参数 → 内核；**没有任何 UI 读 `HomeContent.filters`** | 无 | 无 | 无 | 只有底层 | 数据与透传齐了，用户看不到也点不到筛选条 | 在分类页头部加 `InlineFilterBar`（分段 + 多选），选中即带 `filters` 重取第一页 | 阶段E |
| 2.2-3 | 筛选值编码（type4 `ext=base64url`、type1 `f=extend`） | 独有·FongMi | FongMi `app/api/SiteApi.java:114-132` | 无 | — | — | 无 | 无 | 尚未实现 | 两种编码规则都没实现，接上筛选条后不同源仍会筛不动 | 在 `CatVodRepository.category` 里按 `site.type` 编码 `ext`/`f`，加单测覆盖 type1/type4 | 阶段E |
| 2.2-4 | 分页翻页 + 条目聚焦预览 | 独有·Marco | Marco `CatalogScreen.java:75-330` | `lib/ui/home/home_view.dart:710` `CategoryListView`（滚动加载）；聚焦态在 `lib/ui/card.dart:102` `CommonCard`/`SkipTraversalFocusNode` | 滚动 → 加载；TV 遥控聚焦 → `CommonCard` 放大 | 无 | 分类页 + 遥控器方向键 | `test/vertical_dock_geometry_test.dart`（部分）；真机焦点走查无独立留证 | 部分实现 | 有滚动加载，**没有「翻页器」也没有条目聚焦预览区**（TV 端只放大卡片） | 遥控器路径加聚焦放大 + 长按预览（复用 `CommonPopupBox`） | 后续 |
| 2.2-5 | 分类与搜索共用网格（"EXPLORE THE LIBRARY"） | 独有·Marco | Marco `CatalogScreen.java:75` | 共用卡片：`lib/ui/home/home_view.dart:619` `VodPosterCard`；搜索页 `lib/ui/search/search_view.dart:35` `SearchView` | 分类页与搜索页都渲染 `VodPosterCard` 网格 | 无 | 分类页 / 搜索页 | `test/vod_ref_test.dart`；真机搜索结果网格见 2055 搜索留证 | 部分实现 | 卡片共用做到了；但两页的空态/加载态/标题体系不统一，没有统一的「EXPLORE」入口 | 抽 `VodGrid` 组件（卡片 + 空态 + 加载骨架）供两页复用 | 后续 |
| 2.2-6 | 观看历史页（续播 / 删除 / 清空） | 两家有 | FongMi `app/bean/History.java:93-95`；Marco `CatalogScreen.java:332` | `lib/ui/history/history_view.dart:13` `HistoryView`；`lib/ui/history/history_card.dart:20` `HistoryCard`；`lib/providers/history_providers.dart:136` `WatchHistoryNotifier` | 记录 tab → `HistoryView` → `watchHistoryProvider` → `watch_history`（JSON）→ 卡片点击 `PlayerView` 续播 | `watch_history`（`WatchRecord`：siteKey/vodId/positionMs/durationMs/…） | 记录 tab | `test/history_card_test.dart`、`test/history_identity_test.dart`；真机 2055 记录页可见（`docs/MAZHA_PHASE_D_VERIFY_REPORT.md` §真机） | 已完整实现 | 单条删除与清空都有；来源展示（`origin`）在阶段 A 补上 | — | — |
| **小计** | | | | | | | | 已完整实现 1 / 部分实现 2 / 只有UI 0 / 只有底层 1 / 尚未实现 1 / 存在缺陷 0 / 平台不适用 0 / 待验证 1 | 已完整实现 1 / 部分实现 3 / 只有UI 0 / 只有底层 1 / 尚未实现 1 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |

### 4.3 搜索（含跨源聚合）（8 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.3-1 | 跨源并发搜索 + 结果汇总 | 三家都有 | FongMi `app/api/SiteApi.java:301-321`；Marco `GlobalSearchScreen.java:16`；映匣 `Sources/TVCore/SearchModel.swift` | `lib/catvod/aggregate_search_coordinator.dart:348` `AggregateSearchCoordinator`（`:353` `concurrency = 6`）、`:57` `SourceSearchState`、`:217` `SourceDescriptor`；UI `lib/ui/search/search_view.dart:35` | 搜索 dock → `SearchView` → coordinator（队列 + 并发 6 + 动态预算）→ 每源 `search()` → 结果分组汇总 | 结果内存态；`AGG plan/summary` 日志与 30s 健康度 | 搜索 dock（底部放大镜） | 单测 `test/aggregate_search_coordinator_test.dart` 等 8 个；真机 2050 `AGG summary … hit=4 empty=40 timeout=7 fail=91 unknown=1 auth=4 accounted=147 ok=true`（`docs/MAZHA_PHASE_B_RUNTIME_AND_SCHEDULER_REPORT.md`） | 已完整实现 | — | — | — |
| 2.3-2 | 关键词按站点语言翻译 | 独有·FongMi | FongMi `app/api/SiteApi.java:301-321`（`Trans.convert`） | 无 | — | — | 无 | 无 | 尚未实现 | 没有按 `site.lang` 做关键词翻译，外语源只能原词命中 | 在 `SourceDescriptor` 带 `lang`，搜索前查一张本地词表（离线，不引翻译服务） | 后续 |
| 2.3-3 | 搜索线路筛选 + 搜索历史 | 两家有 | Marco `MobileShell.java:2502`、`:2621`、`:2693`；映匣 `Sources/TVCore/SearchSuggestions.swift` | 历史：`lib/providers/app_providers.dart:521` `SearchIntentNotifier`（最近关键词 chips）；结果分组见 `lib/catvod/aggregate_search_coordinator.dart:196` `SearchGroup` | 搜索页 → 最近词 chip → 直接搜；结果按源分组 | 最近关键词进 `appearance_settings` 邻域（进程内 + prefs） | 搜索页顶部 chips | `test/aggregate_search_coverage_test.dart`；真机 2056 搜索页有「solo」历史 chip | 部分实现 | 有搜索历史与结果分组，**没有「按线路/按源勾选参与搜索」的筛选** | 在搜索页加「参与搜索的源」多选（落 `site_disabled` 已有关键字），搜索前过滤 `SourceDescriptor` | 阶段E |
| 2.3-4 | 手机扫码输入搜索词（局域网网页） | 独有·Marco | Marco `SearchInputServer.java:27-100`、`GlobalSearchScreen.java:1194` | 无（`android/**` 只有代理与嗅探，无输入服务） | — | — | 无 | 无 | 尚未实现 | 没有局域网输入入口 | 复用 `ProxyRuntime` 的 ServerSocket 层加 `/search` 页；token + TTL 校验照 `SearchInputServer` 的思路自建 | 后续 |
| 2.3-5 | 音乐 / 字幕 / TMDB 目录检索 | 两家有 | FongMi `app/api/SubtitleApi.java:32-96`；映匣 `MusicSearchModel.swift`、`SubtitleSearch.swift`、`TMDBCatalogSearch.swift` | TMDB 侧：`lib/metadata/tmdb_client.dart:20` `TmdbClient`、`lib/ui/discover/discover_view.dart:69` `DiscoverView`、`lib/ui/search/search_view.dart:35`（TMDB 结果并入） | 搜索/发现 → `TmdbClient` → TMDB API → 卡片 | `tmdb_settings`（凭据/开关） | 发现页 / 搜索页 TMDB 段 | `test/tmdb_match_test.dart`、`test/tmdb_linkage_test.dart`；真机发现页见 2056 首页截图 | 部分实现 | TMDB 检索可用；**音乐与字幕库检索完全没有** | TMDB 段扩成 facet（电影/剧/人），字幕/音乐留到有真实数据源再评估 | 后续 |
| 2.3-6 | 搜索线程数 / 超时可配 | 独有·Marco | Marco `GlobalSearchScreen.java:774`（`SEARCH_THREADS=6`）、`:803`（`SEARCH_TIMEOUT=20`） | `lib/catvod/aggregate_search_coordinator.dart:353`（并发 6 硬编码）、动态预算 `per_src_ms`（`AGG plan` 输出） | 搜索 → coordinator 内部预算 → 每源 `.timeout(perSourceMs)` | 预算只在内存 | 无用户入口 | `test/aggregate_search_diagnostics_test.dart`（覆盖预算与计划行）；真机 `AGG plan … per_src_ms=… dyn=on` | 部分实现 | 并发与超时由代码自动决定（按源数量动态），**用户改不了**，也没有设置项 | 把 6 与预算档位提到 `PlaybackSettings` 邻域的新 `searchSettings`，设置页加三个档 | 后续 |
| 2.3-7 | 单站失败跳过（聚合韧性） | 独有·FongMi | FongMi `app/api/SiteApi.java:301-321` | `lib/catvod/spider_failure.dart:17` `SpiderFailureKind`、`:143` `SpiderFailure`、`:225` `SpiderFailureGroup`；coordinator 汇总 `kinds=…` | 每源失败 → 归类 → 不影响其它源 → `AGG summary kinds=` | 30s 健康度 `SourceHealthStore` | 无（自动） | `test/spider_failure_test.dart`、`test/aggregate_search_diagnostics_test.dart`；真机 2050 `kinds=spider-class-missing:70,spider-runtime-failed:21,timeout:7` | 已完整实现 | — | — | — |
| 2.3-8 | 车机 / 无 UI 搜索（BrowseSearch） | 独有·FongMi | FongMi `app/browse/VodBrowse.java:32-142` | 无 | — | — | 无 | 无 | 平台不适用 | MAZHA 不接 Android Auto / 车机媒体库，无 `BrowseSearch` 对应物 | 不做（记录为产品决定） | 后续 |
| **小计** | | | | | | | | 已完整实现 2 / 部分实现 3 / 只有UI 0 / 只有底层 0 / 尚未实现 2 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | 已完整实现 2 / 部分实现 3 / 只有UI 0 / 只有底层 0 / 尚未实现 2 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | | | |


### 4.4 详情 / 线路 / 选集（9 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.4-1 | 详情页 + 多线路（flag） | 三家都有 | FongMi `app/api/SiteApi.java:140-168`；Marco `DetailScreen.java:31`、`SourcePicker.java:10`；映匣 `PlaybackResolution.swift:7` | `lib/ui/detail/unified_detail_view.dart:35` `UnifiedDetailView`；模型 `lib/catvod/catvod_models.dart:155` `EpisodeGroup`、`:148` `Episode` | 搜索结果/首页卡片 → `UnifiedDetailView` → `CatVodRepository.detail()` → `detailContent` → 线路分组 → 选集 → `PlayerView` | 详情内存态；`VodRef` 走路由参数 | 卡片点击进详情 | `test/detail_section_order_test.dart`、`test/detail_view_l10n_test.dart`、`test/vod_ref_test.dart`；真机 2051 详情页选集 1/24 可见（`docs/MAZHA_PHASE_C_PLAYBACK_NETWORK_REPORT.md`） | 已完整实现 | — | — | — |
| 2.4-2 | 选集网格 + 倒序 | 两家有 | FongMi `app/player/VodPlaybackController.java:255-286`；Marco `DetailScreen.java:649`（`EPISODES_DESCENDING`） | 详情侧：`lib/ui/detail/unified_detail_view.dart`（分区渲染 `detail_section_order.dart:15 ResourceCenterState`）；播放内：`lib/ui/player/widgets/player_episode_grid.dart:11` `PlayerEpisodeGrid`；抽屉 `player_view.dart` 选集面板 | 详情 → 线路 → 选集网格；播放页 → 选集抽屉 | 无 | 详情页选集区 / 播放页选集抽屉 | `test/player_episode_logic_test.dart`、`test/player_panel_layout_test.dart` | 部分实现 | 网格有；**没有「倒序」开关**，长剧集仍从头排 | 选集面板加 `descending` 开关（落 `playback_settings`），排序在 `EpisodeGroup` 渲染层 | 阶段E |
| 2.4-3 | 换源保持同名剧集（seamless） | 两家有 | FongMi `app/player/VodPlaybackController.java:752-759`；Marco `SourcePicker.java:170-179` | `lib/ui/player/player_view.dart` `_switchToRanked(RankedLine)` + `_lineCandidates()`（按集名同序号匹配，匹配不到取第 1 集）；`lib/catvod/line_ranker.dart:89` `LineRanker` | 播放页换线路 → `LineRanker.pickNext` → `_switchToRanked` → 同名集匹配 → 重新解析 | 失败计数 `_lineFailures`（内存） | 播放页线路面板 / 自动换线 | `test/line_ranker_test.dart`；真机**未验证**（2053/2054 无两条可播线路） | 待验证 | 同集匹配逻辑在，但真机没有「两条都可播」的线路可用，换源是否真的续在同集未验证 | 等 W25 有可播源时按「线路 A 第 3 集 → 换线路 B 仍在第 3 集」留证 | 阶段E |
| 2.4-4 | 详情空 → 同名搜索兜底 | 独有·FongMi | FongMi `app/player/VodPlaybackController.java:586-603`（`VodFallbackPolicy.emptyDetail`） | 无 | — | — | 无 | 无 | 尚未实现 | 详情为空时只显示空态，不会自动拿片名去聚合搜索 | 在 `UnifiedDetailView` 空态加「全网找这部」按钮，直接带 `vodName` 进 `SearchView` 聚合搜索 | 阶段E |
| 2.4-5 | 播放中返回显示迷你详情 | 独有·Marco | Marco `MiniDetails.java:28`、`PlaybackController.java:947` | 无 | — | — | 无 | 无 | 尚未实现 | 播放中返回直接退出播放页，没有迷你详情条 | 用 `lib/ui/foot_bar.dart:12 FloatingFootBar` 做「返回继续看」条 | 后续 |
| 2.4-6 | 原源缺失自动全网搜索 | 独有·Marco | Marco `MobileShell.java:3686` | 部分：聚合搜索存在（`aggregate_search_coordinator.dart:348`），但详情源失效**不会**自动触发 | 无自动路径 | — | 无 | 无 | 尚未实现 | 源挂了只报错，要用户自己回搜索页重搜 | 详情/播放错误分支里接 `AggregateSearchCoordinator`（同片名 + 同集序号匹配） | 阶段E |
| 2.4-7 | 详情页选集下载入口 | 独有·Marco | Marco `MobileDetailScreen.java:52`、`MobileDownloads.java:22`、`:50`、`:308` | 无（`lib/**` 无下载模块） | — | — | 无 | 无 | 尚未实现 | 无下载能力，也没有入口 | 先做「下载任务模型 + Range 续传」（复用 `MediaStreamProxy` 的 Range 代码），再开入口 | 后续 |
| 2.4-8 | 剧中剧链接协议 `[a=cr:{…}/]` | 独有·FongMi | FongMi `app/utils/Sniffer.java:26`、`cq/python/base/spider.py:103-108` | 无 | — | — | 无 | 无 | 尚未实现 | 剧情文本里的内嵌链接不解析 | 在简介渲染层加 `[a=cr:…/]` 解析器（纯 Dart，正则 + 点击回调） | 后续 |
| 2.4-9 | 磁力播放页（jlibtorrent） | 两家有 | Marco `PlaybackController.java:754`、`:756`；FongMi `app/player/extractor/Source.java:32-53` | 无 | — | — | 无 | 无 | 尚未实现 | 磁力/ed2k/thunder 链接无提取器、无 BT 运行时 | 先做链接识别与提示，BT 运行时属大依赖，单独立项评估 | 后续 |
| **小计** | | | | | | | | 已完整实现 1 / 部分实现 1 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 0 / 待验证 1 | 已完整实现 1 / 部分实现 2 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |

### 4.5 播放器核心（18 条）↔ 播放器 UI 审计

> 本节每条的交互层结论（哪个按钮、哪个面板、是否接线）在 `docs/MAZHA_PLAYER_UI_COMPLETE_AUDIT.md` 有对应小节，状态一致。

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.5-1 | 双播放引擎可切换 ↔播放器 | 两家有 | FongMi `app/player/engine/PlayerEngineFactory.java:42-60`；Marco `PlaybackController.java:1153` | 单引擎：`lib/ui/player/controller/player_facade.dart:74` `PlayerFacade` / `:103` `VideoPlayerFacade`（`video_player` 插件，Android 侧即 ExoPlayer） | `PlayerView` → `PlayerFacade.initialize` → `video_player` → ExoPlayer | 无 | 无（没有引擎选择项） | 无 | 尚未实现 | 只有一套引擎，无 mpv/IJK 备选，遇到 ExoPlayer 不吃的码流没有退路 | 抽象 `PlaybackEngine` 接口（`initialize/play/seek/setSpeed/tracks`）先落地，再评估接 mpv 的重量 | 后续 |
| 2.5-2 | 定制 media3 + 自定义 RenderersFactory | 独有·FongMi | FongMi `app/player/exo/ExoUtil.java:85-133`、`app/player/PlayerManager.java:9-30` | 无（用官方 `video_player`，未 fork media3） | — | — | 无 | 无 | 尚未实现 | 没有自定义 Renderers，无法做插帧/双字幕/蓝光导航 | 不 fork（维护成本不可控），相关能力走 2.5-12/2.5-14 的替代路线 | 后续 |
| 2.5-3 | 硬解 / 软解 / 解码模式 ↔播放器 | 两家有 | FongMi `app/setting/DecodeSetting.java:27-33`；Marco `MoviePlayer.java:142`、`SettingsScreen.java:650` | 只有界面：`lib/ui/player/panels/player_option_sheets.dart:280-300` `_CapabilityRow`（三态：未接入 / 未知 / 可用）；文案 `lib/l10n/player_option_strings.dart` | 更多面板 → `_CapabilityRow` → 显示「解码方式：未接入」 | 无 | 播放页 → 更多 → 解码方式 | `test/player_more_panel_test.dart`、`test/player_option_l10n_test.dart` | 只有UI | 选项行存在但明确标「未接入」，点了没有行为 | 保留禁用态（诚实）；若后续换引擎再接线，禁止先做成假开关 | 后续 |
| 2.5-4 | 原生解码器包（ffmpeg / av1 / vp9） | 独有·Marco | Marco `android/decoder-dependencies.json`、`DecoderRenderersFactory.java:50` | 无 | — | — | 无 | 无 | 尚未实现 | 没有解码器依赖包，AV1/部分 HEVC 依赖系统解码 | 仅在 2.5-1 引擎抽象落地后评估，先做「当前设备解码能力探测」提示 | 后续 |
| 2.5-5 | 4K HDR 隧道模式 ↔播放器 | 两家有 | FongMi `app/setting/PlayerSetting.java:98-101`；Marco `MoviePlayer.java:234`、`SettingsScreen.java:634` | 只有界面：`player_option_sheets.dart:280-300` `_CapabilityRow`（HDR 未接入，文案 `player.p40`） | 更多面板 → HDR 行 | 无 | 播放页 → 更多 → HDR | `test/player_more_panel_test.dart` | 只有UI | 明确标「无 HDR 能力接口」，无隧道/无 HDR 直通 | 保留禁用态；HDR 依赖引擎与 Surface 控制，随 2.5-1 一起评估 | 后续 |
| 2.5-6 | 倍速（含长按临时倍速）↔播放器 | 两家有 | FongMi `app/setting/SpeedSetting.java:10-18`、`PlayerManager.java:522-548`；Marco `PlaybackControls.java:2863` | `lib/ui/player/player_view.dart` 倍速档（0.5–3.0）+ 长按临时 2×（`lib/ui/player/widgets/player_stage.dart:593-613`）；接口 `player_facade.dart` `setPlaybackSpeed` | 更多面板/长按 → `setPlaybackSpeed` → `video_player.setPlaybackSpeed` | `playback_settings`（默认倍速） | 播放页更多面板 + 长按画面 2× | `test/player_more_panel_test.dart`；真机阶段 C 回放页可用（`docs/MAZHA_PHASE_C_PLAYBACK_NETWORK_REPORT.md`） | 待验证 | — | — | — |
| 2.5-7 | 音轨切换 ↔播放器 | 两家有 | FongMi `app/player/PlayerManager.java:562-591`；Marco `PlaybackControls.java:1237` | `lib/ui/player/controller/player_tracks.dart:6` `PlayerTrackOption`、`:41` `PlayerTracks`；面板 `lib/ui/player/panels/player_track_panel.dart:9` `PlayerTrackSheet` | 更多 → 音轨 → `PlayerTracks`（来自 `video_player` 轨道列表）→ 应用 | 无 | 播放页 → 音轨面板 | `test/player_tracks_test.dart`（**当前 16 条基线失败之一**）；真机切轨无独立留证 | 待验证 | 面板与数据模型在；**真机没有验证过切轨生效**，且 `player_tracks_test` 属基线失败，覆盖不可信 | 先修 `player_tracks_test`，再在 W25 用多音轨源留证 | 阶段E |
| 2.5-8 | 字幕（内嵌 / 外挂 / 样式 / 字体 / 在线搜索）↔播放器 | 三家都有 | FongMi `app/setting/SubtitleSetting.java:72-245`；Marco `SettingsScreen.java:700`；映匣 `SubtitleSearch.swift` | 只有界面：`player_option_sheets.dart:280-300` `_CapabilityRow`（字幕「未接入」）；注释 `player_facade.dart:73` 明示不伪造 | 更多 → 字幕 → 未接入 | 无 | 播放页 → 更多 → 字幕 | `test/player_option_l10n_test.dart` | 只有UI | `video_player` 2.10 无字幕轨 API，外挂/样式/在线搜索全无 | 优先做**外挂 SRT**：自绘字幕层（`PlayerVideoSurface` 上层叠加），时间轴跟随 `position`，不依赖插件 API | 阶段E |
| 2.5-9 | 次字幕 + 主/次字幕独立毫秒偏移 | 独有·FongMi | FongMi `app/player/PlayerManager.java:506-591`、`:679-705` | 无 | — | — | 无 | 无 | 尚未实现 | 副字幕概念与偏移都以 2.5-8 为前提 | 随 2.5-8 的字幕层一起做（双图层 + 各自 offset） | 后续 |
| 2.5-10 | 字幕全文 / 转写 | 独有·FongMi | FongMi `app/player/PlayerManager.java:486-504` | 无 | — | — | 无 | 无 | 尚未实现 | 无字幕就没有全文/转写 | 不做（依赖云端 ASR，超出本地能力） | 后续 |
| 2.5-11 | 画面比例 / 缩放 ↔播放器 | 两家有 | FongMi `app/setting/PlayerSetting.java:12-17`、`:112`；Marco `PlaybackControls.java:1195` | `lib/ui/player/controller/player_facade.dart:18` `PlayerAspectMode`（四档）；布局 `lib/ui/player/layouts/player_portrait_layout.dart:148-149`（`(width/aspect).clamp(0, height*0.52)`） | 更多 → 画面比例 → `PlayerAspectMode` → 视频容器 BoxFit | `playback_settings` | 播放页 → 更多 → 画面比例 | `test/player_panel_layout_test.dart`；真机 2054 播放页可切（`docs/evidence/source_p7_phase_c/device_2054_media_and_proxy.txt`） | 待验证 | 四档切换可用；竖屏高度上限 0.52 是产品选择，不算缺陷 | — | — |
| 2.5-12 | 画质特效 / 音效（EQ、预设） | 两家有 | FongMi `app/setting/VideoSetting.java:53-115`、`AudioSetting.java:86-175`；Marco `PlaybackControls.java:1345` | 无（`video_player` 无滤镜/EQ 接口） | — | — | 无 | 无 | 尚未实现 | 无画面滤镜、无 EQ | 仅做「亮度/对比度」级简单参数（若有引擎支持），EQ 不做 | 后续 |
| 2.5-13 | 运动补偿 / 插帧 | 独有·FongMi | FongMi `app/ui/dialog/MotionSettingPanel.java:36-110`、`app/player/exo/ExoUtil.java:90` | 无 | — | — | 无 | 无 | 尚未实现 | 依赖自定义 Renderers，MAZHA 没有 | 不做（明确记为不做项） | 后续 |
| 2.5-14 | 蓝光原盘菜单（ISO / BD-J / 章节 / 版本） | 独有·FongMi | FongMi `app/ui/playback/PlaybackActivity.java:154-185`、`:210-214` | 无 | — | — | 无 | 无 | 尚未实现 | 无 BD 导航 | 不做（明确记为不做项） | 后续 |
| 2.5-15 | 弹幕显示（含设置项 30+） ↔播放器 | 两家有 | FongMi `app/setting/DanmakuSetting.java:42-303`；Marco `PlaybackControls.java:2924` | 无（`lib/**` 无弹幕渲染；`lib/dev/player_proto/proto_sheets.dart:278` 只有一句「本阶段只做禁用态与说明」的原型文案） | — | — | 无 | 无 | 尚未实现 | 无弹幕数据源、无渲染层，连开关都没有 | 先做「弹幕数据契约（来源 + 时间轴）」再谈渲染；不要先做假开关 | 后续 |
| 2.5-16 | DRM（ClearKey 本地 + 远程 license） | 独有·FongMi | FongMi `app/api/parser/LiveParser.java:295-381` | 无 | — | — | 无 | 无 | 尚未实现 | 无 DRM 支持；`android/catvod/.../bean/Drm.java` 只是内核 bean 定义 | 不做（DRM 逆向属法务红线）；如遇受保护内容，明确报「不支持受保护流」 | 后续 |
| 2.5-17 | 网页内播放回退 + Cloudflare 验证 ↔播放器 | 两家有 | FongMi `app/ui/playback/PlaybackActivity.java:533-561`；映匣 `WebPlayback.swift` | 无（`lib/ui/pan/quark_web_host.dart:12` 只服务网盘登录 WebView，不用于播放回退） | — | — | 无 | 无 | 尚未实现 | 解析失败时没有 WebView 兜底路径 | 复用 `quark_web_host.dart` 的 WebView 容器，做一个 `WebFallbackPlayer`（受控、可退出） | 后续 |
| 2.5-18 | TVBus P2P 直播源 | 独有·FongMi | FongMi `app/player/extractor/TVBus.java:65-69` | 无 | — | — | 无 | 无 | 尚未实现 | 无 TVBus 协议实现 | 不做（协议与生态都不在本地） | 后续 |
| **小计** | | | | | | | | 已完整实现 0 / 部分实现 0 / 只有UI 3 / 只有底层 0 / 尚未实现 12 / 存在缺陷 0 / 平台不适用 0 / 待验证 3 | 已完整实现 2 / 部分实现 1 / 只有UI 3 / 只有底层 0 / 尚未实现 12 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |

### 4.6 播放周边（13 条）↔ 播放器 UI 审计

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.6-1 | 播放记录 / 续播 ↔播放器 | 三家都有 | FongMi `app/player/VodPlaybackController.java:473-478`；Marco `CatalogScreen.java:332`；映匣 `PlaybackHistory.swift:74` | `lib/providers/history_providers.dart:10` `WatchRecord`、`:136` `WatchHistoryNotifier`；卡片 `lib/ui/history/history_card.dart:20` | 播放进度 → `WatchHistoryNotifier.record()` → `watch_history`（JSON）→ 记录页 → 续播 seek | `watch_history`（含 positionMs / durationMs / routeTrack / sourceKey / origin） | 记录 tab → 卡片 | `test/history_card_test.dart`、`test/history_identity_test.dart`；真机 2055 记录页可见 | 待验证 | — | — | — |
| 2.6-2 | 记录随源地址迁移（换地址整体搬） | 两家有 | 映匣 `PlaybackHistory.swift:45`、`:169`；FongMi `app/bean/History.java:117-129` | `lib/data/watch_migration.dart:109` `WatchMigration.plan/apply`；`lib/data/subscription_ids.dart:107` `SubscriptionIdStore`；UI `lib/ui/data/data_hub_view.dart:29` 迁移卡 | 数据页 → 预览（`plan`）→ 应用（`apply` + 备份原 JSON + 写 `data_migration.v1`） | `watch_history` + `watch_history.migration_backup.v1` + `data_migration.v1` | 我的 → 数据与同步 → 观看记录来源迁移 | `test/watch_migration_and_qr_test.dart`（17 例，含十场景）、`test/phase_d_boundary_verify_test.dart`；真机 2055 预览 `共 6 条 … 未匹配 6`、应用幂等（`docs/MAZHA_PHASE_D_VERIFY_REPORT.md`） | 部分实现 | 迁移只对「已解析订阅」判定；真机那 6 条历史全部 `未匹配`（缺 `siteKey` 关联），没有一条真正搬成功 | 补「按 vodName + 时长 + 站点名」的**候选建议**（只建议不自动合并），并在历史卡片上给「认领来源」入口 | 阶段E |
| 2.6-3 | 自动下一集 ↔播放器 | 三家都有 | FongMi `app/player/VodPlaybackController.java:389-391`；Marco `PlaybackControls.java:2776`；映匣 `PlaybackHistory.swift:82` | `lib/ui/player/controller/playback_sequencer.dart:21` `PlaybackSequencer`、`:4` `PlayerEndBehavior`；接在 `player_state_mapper.dart:12` | 播放结束 → `PlayerEndBehavior` → 下一集 / 循环单集 / 停止 → `_switchTo` | `playback_settings`（结束行为 + 单集循环） | 播放页更多面板 → 播放结束行为 | `test/playback_sequencer_test.dart`、`test/playback_sequencer_order_test.dart`；真机换集见阶段 C（`_switchTo` 走通） | 待验证 | — | — | — |
| 2.6-4 | 预加载 / 无缝换集（含解码器预热） | 独有·FongMi | FongMi `app/setting/PreloadSetting.java:16-79`、`PlayerManager.java:716-733` | 无（`lib/**` 无 preload；`video_player` 单实例） | — | — | 无 | 无 | 尚未实现 | 换集要重建 player，黑屏 0.3–1s | 双 `PlayerFacade` 实例预热下一个 URL（内存换句柄），先在单集循环场景验证 | 后续 |
| 2.6-5 | 播放错误重试 / 自动换源 / 换解析器 ↔播放器 | 两家有 | FongMi `app/player/PlayerManager.java:1176-1193`；映匣 `PlaybackDropRecovery.swift` | `lib/catvod/playback_recovery.dart:275` `RecoveryPlanner`（十类分类 + 预算）、`:243` `RecoveryBudget`；`lib/catvod/line_ranker.dart:89` `LineRanker`；UI `player_view.dart` `_onPlaybackError`/`_switchToRanked`/`_retryPlayback`/`_reparse` | 播放错误 → `classifyPlaybackFailure` → `RecoveryPlanner.plan` → retrySame / refreshAuthorization / reResolveAddress / switchLine / askUser / stop | `RecoveryBudget` 内存（刷新 2 / 重解析 2 / 换线 2，20s 窗口） | 自动 + 错误页按钮「重试 / 重新解析 / 换线路」 | `test/playback_recovery_test.dart`（24 例）、`test/line_ranker_test.dart`（9 例）；真机 2053 只验证了「401 → 去扫码授权」一条（`docs/evidence/source_p7_phase_c/device_2053_pan_auth_required.png`） | 部分实现 | 分类与预算逻辑齐了；真机只走了 401 一条，**403/410/DNS/超时/解码器/取消六类恢复动作未验证**，C4 线路择优 NOT TESTED | 按阶段 C 遗留清单在 W25 逐类造错验证（403 改 hosts、DNS 改 DNS、超时用黑洞地址） | 阶段E |
| 2.6-6 | 画中画 / 后台播放（0/1/2 三态） ↔播放器 | 独有·FongMi | FongMi `app/setting/PlayerSetting.java:124-141`、`app/player/PlaybackService.java:66` | 无（无 `PlaybackService`、无 PiP 声明） | — | — | 无 | 无 | 尚未实现 | 退到后台即停；无 PiP 小窗 | 先加前台 `PlaybackService`（保活 + 通知控制），PiP 再评估 | 后续 |
| 2.6-7 | 投屏接收（DLNA DMR） | 两家有 | FongMi `app/server/DLNAServiceConfiguration.java:27`；Marco `CastService.java:43-63` | 无 | — | — | 无 | 无 | 尚未实现 | 不能被别家 App 投到本机 | 后续（需要 SSDP + SOAP + 本地 HTTP 服务，量级等于一个新子系统） | 后续 |
| 2.6-8 | 投屏发送 + 扫码网页直投（`/cast/<token>`） | 独有·Marco | Marco `CastScreen.java:19`、`CastService.java:50-51` | 无 | — | — | 无 | 无 | 尚未实现 | 不能投到电视/浏览器 | 后续 | 后续 |
| 2.6-9 | 锁屏 / 返回拦截（播放页）↔播放器 | 独有·Marco | Marco `PlayerChrome.java:1298`（`PadlockGlyph`）、`MainActivity.java:1197` | 锁定：`lib/ui/player/player_view.dart`（`_locked`，锁定态不排隐藏定时器）；返回拦截 `lib/ui/pop_scope.dart:7` `CommonPopScope` | 锁定键 → `_locked = true` → 手势层失效、控制层常驻；返回 → `CommonPopScope` 先解锁再退 | 无（仅内存） | 播放页控制条锁形按钮 / 系统返回 | `test/player_panel_layout_test.dart`；真机阶段 C 播放页锁定/解锁走查（`docs/MAZHA_PHASE_C_PLAYBACK_NETWORK_REPORT.md` §7） | 已完整实现 | — | — | — |
| 2.6-10 | 片头片尾跳过（记忆 + 上限） | 两家有 | FongMi `Constant.java:21-25`（`getOpEdLimit`）；Marco `VideoSkipStore.java:16-31` | 无（`android/catvod/.../bean/SkipSegment.java` 只是内核 bean，Dart 侧无消费） | — | — | 无 | 无 | 尚未实现 | 无片头片尾标记、无跳过按钮、无记忆 | 先做「手动打点」：播放页加「设为片头 / 片尾」，落 `video_skip` prefs；自动判定后置 | 后续 |
| 2.6-11 | 播放状态快照跨引擎迁移（mpv↔EXO） | 独有·FongMi | FongMi `app/player/PlayerManager.java:1084-1122`、`:752-760` | 无对应物：MAZHA 单引擎（`player_facade.dart:103` `VideoPlayerFacade`），跨引擎迁移前提不存在 | — | — | 无 | 无 | 平台不适用 | 没有第二引擎，就没有迁移需求；若 2.5-1 落地则本条自动转为待实现 | 随 2.5-1 一起排 | 后续 |
| 2.6-12 | 触控手势（seek / 亮度 / 音量） ↔播放器 | 独有·Marco | Marco `TouchPlayerGesture.java:27`、`SeekGesture.java:7` | `lib/ui/player/widgets/player_gesture_layer.dart:7` `PlayerGestureLayer`；seek `player_stage.dart:947-971`（`delta*400` ms/px）、亮度/音量 `:972-985`；亮度遮罩 `player_video_surface.dart:31-41` | 单击 → 控制层；双击 → 播放/暂停；左右拖 → 预览 seek；上下拖（左亮度/右音量）→ 遮罩变化 | 无（亮度/音量仅播放会话内） | 播放页画面手势 | `test/player_panel_layout_test.dart`；真机阶段 C 手势走查 | 已完整实现 | 亮度不回写系统、无 OSD 数值（产品选择），手势本身可用 | — | — |
| 2.6-13 | 离线下载（Range 续传 + HLS 分片合成 + AES-128） | 两家有 | Marco `DownloadManager.java:49-72`；映匣 `DownloadTransfer.swift:107`、`:143` | 无下载模块；Range 能力在代理侧（`android/catvod/src/main/java/com/m3catvod/proxy/MediaStreamProxy.java:28`，JVM 自检 87 断言） | 播放走代理 Range；**下载无入口** | — | 无 | 无 | 尚未实现 | 有 Range 基建但没下载任务/断点/合成 | 复用 `ProxyRuntime` 的 Range 传输做 `DownloadTask`（先单文件 mp4，再做 HLS 合成） | 后续 |
| **小计** | | | | | | | | 已完整实现 2 / 部分实现 2 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 1 / 待验证 2 | 已完整实现 4 / 部分实现 2 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | | | |


### 4.7 直播（11 条）

> MAZHA **没有直播页面**：`lib/ui/**` 无 live 视图，Dock 5 个目的地里没有直播。订阅里的 `lives[]` 只在解析层出现（`lib/config/tvbox_config.dart:270` `TvBoxLive`），没有渲染与播放链路。故本节除「源解析」外全部为 `尚未实现`——这不是取证不足，是产品尚未开工。

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.7-1 | 直播源解析（JSON / M3U / TXT） | 两家有 | FongMi `app/api/parser/LiveParser.java:98-157`；Marco `LiveController.java:32` | `lib/config/tvbox_config.dart:270` `TvBoxLive`（`lives[]` 模型与字段解析） | 订阅解析 → `TvBoxConfig.lives` → **到此为止**（无消费方） | 无（解析结果随配置内存态） | 无 | `test/tvbox_config_fields_test.dart`（字段级）；真机无 | 只有底层 | 只解析 `lives` 字段，M3U/TXT 两种文本格式完全没解析器，也没有播放列表 UI | 先做 `LivePlaylistParser`（M3U `#EXTINF` + TXT 分组），再接一个最小直播 Tab | 后续 |
| 2.7-2 | Kodi / VLC 兼容字段 + `#KODIPROP:inputstream.adaptive.*` | 独有·FongMi | FongMi `app/api/parser/LiveParser.java:182-206`、`:266-304` | 无 | — | — | 无 | 无 | 尚未实现 | 无 `#EXTVLCOPT` / `#KODIPROP` 解析，DRM/自适应流的直播源会被当成普通 URL | 随 2.7-1 解析器一起（先支持 `#EXTVLCOPT:http-user-agent`） | 后续 |
| 2.7-3 | 分组 / 收藏组置顶 | 两家有 | FongMi `app/api/LiveApi.java:25-31`；Marco `LiveController.java:78` | 无 | — | — | 无 | 无 | 尚未实现 | 无频道分组、无收藏组 | 依赖 2.7-1；分组落 `live_groups` prefs | 后续 |
| 2.7-4 | 数字键换台（含频道号环绕） | 两家有 | FongMi `app/setting/LiveConfig.java:224-231`；Marco `LiveController.java`（`commitLiveNumber:1673`） | 无 | — | — | 无 | 无 | 尚未实现 | 无遥控数字键处理 | 依赖直播页；用 `Shortcuts`/`RawKeyboardListener` 收数字键 + 300ms 提交 | 后续 |
| 2.7-5 | EPG 节目单（XMLTV / 6h 缓存 / gzip / 别名匹配） | 独有·FongMi | FongMi `app/api/parser/EpgParser.java:107-172`、`:295-303` | 无 | — | — | 无 | 无 | 尚未实现 | 无 EPG | 后续（依赖 2.7-1 与频道 id 体系） | 后续 |
| 2.7-6 | 回看 / Catchup 模板引擎（PLTV 7 天预设） | 独有·FongMi | FongMi `app/bean/Catchup.java:31-135` | 无 | — | — | 无 | 无 | 尚未实现 | 无 catchup 模板替换 | 后续 | 后续 |
| 2.7-7 | 时移（直播伪造成 1s 滑动窗口 + 重取直链） | 独有·FongMi | FongMi `app/player/TimeshiftPlayback.java:97-197` | 无 | — | — | 无 | 无 | 尚未实现 | 无时移 | 后续 | 后续 |
| 2.7-8 | 直播弹幕实时订阅 | 独有·FongMi | FongMi `cv/crawler/Spider.java:141`、`app/player/LiveDanmaku.java:115-178` | 无 | — | — | 无 | 无 | 尚未实现 | 无弹幕通道（连点播弹幕都没有） | 后续 | 后续 |
| 2.7-9 | 直播插件运行时（登录 jar / Cookie 注入 / 重定向） | 两家有 | 映匣 `LivePluginRuntime.swift:53`、`:688`；FongMi `app/api/parser/LiveParser.java:63` | 无（内核有 `csp_*` 加载能力，但没有直播侧的插件调用路径） | — | — | 无 | 无 | 尚未实现 | 直播源不走插件，只能播静态地址 | 依赖 2.7-1；插件直播源单独立项 | 后续 |
| 2.7-10 | 直播 Tab 内搜索 / 加载态 / 失败提示 | 独有·Marco | Marco `MobileShell.java:3015`、`:3041` | 无 | — | — | 无 | 无 | 尚未实现 | 无直播 Tab | 后续 | 后续 |
| 2.7-11 | 播完自动下一节目 | 独有·FongMi | FongMi `app/player/LivePlaybackController.java:107`、`:215` | 无 | — | — | 无 | 无 | 尚未实现 | 无直播播放态 | 后续 | 后续 |
| **小计** | | | | | | | | 已完整实现 0 / 部分实现 0 / 只有UI 0 / 只有底层 1 / 尚未实现 10 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | 已完整实现 0 / 部分实现 0 / 只有UI 0 / 只有底层 1 / 尚未实现 10 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |

### 4.8 订阅与站源导入（13 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.8-1 | 订阅加载（Base64 / 加密 JSON / 2423 解密） | 三家都有 | FongMi `app/api/config/VodConfig.java:129-143`；Marco `SettingsScreen.java:757-801`；映匣 `SubscriptionDocument.swift:5` | `lib/config/subscription_crawl.dart:152` `SubscriptionCrawler`、`:21` `SubscriptionFormat`；信封 `lib/config/subscription_envelope.dart:13` `SubscriptionEnvelope`；AES `lib/config/aes_cbc.dart:9` `AesCbc` | 订阅页加地址 → `SubscriptionCrawler`（base64 / 信封 / 2423 解密）→ `TvBoxConfig` → 内核 | `subscription_urls` / `subscription_active` / `subscription_health` | 我的 → 影视资料来源 | `test/subscription_crawl_test.dart`、`test/subscription_envelope_test.dart`、`test/subscription_test.dart`；真机 2050 多仓 234 站（`docs/MAZHA_PHASE_B_RUNTIME_AND_SCHEDULER_REPORT.md`） | 已完整实现 | — | — | — |
| 2.8-2 | 图片马（image envelope：`**` 标记 + 尾部 base64） | 独有·映匣 | 映匣 `SubscriptionDocument.swift:10-19`、`:65-72` | 无 | — | — | 无 | 无 | 尚未实现 | 图片马订阅源直接失败，报的是「不是 JSON」 | 在 `SubscriptionCrawler` 加 image-envelope 分支（`**` 后的 base64 段单独解码，先剥离图片头） | 后续 |
| 2.8-3 | HTML 错误页识别（明确报错"返回网页不是配置"） | 独有·映匣 | 映匣 `SubscriptionDocument.swift:21-23` | 无（错误统一落到「解析失败」文案） | 订阅拉取 → JSON 解析失败 → 通用错误 | 无 | 我的 → 影视资料来源（错误 toast） | 无 | 尚未实现 | 用户拿到的是「解析失败」，分不清是「源挂了返网页」还是「格式不对」 | 在 `SubscriptionCrawler` 判 `<!doctype`/`<html` 前缀，抛专门的 `SubscriptionHtmlError` 并给对应文案 | 阶段E |
| 2.8-4 | BOM 剥离 / 控制字符转义 / normalize | 独有·映匣 | 映匣 `SubscriptionDocument.swift:8`、`:48-63`、`:74` | 部分：`lib/config/subscription_crawl.dart` 在解码链路里处理 BOM 与非法字节（见 `catvod_repository.dart:441` 注释「先按 UTF-8 解码会把图片那段非法字节替换掉」） | 拉取 → 字节 → UTF-8/BOM 处理 → JSON | 无 | 无（自动） | `test/subscription_crawl_test.dart`（含编码用例） | 部分实现 | BOM 有处理；**控制字符 / 全角引号 / 尾逗号的 normalize 没有独立用例**，脏配置仍可能失败 | 抽 `SubscriptionNormalizer`（去控制字符、全角→半角、尾逗号）+ 单测 | 后续 |
| 2.8-5 | 多仓 `urls` 目录递归 | 两家有 | FongMi `app/api/config/VodConfig.java:150-168`；映匣 `SubscriptionMerge.swift:56` | `lib/config/subscription_crawl.dart:74` `SubscriptionCrawlResult`、`:42` `SubscriptionNode`（节点树，含 `skippedChildren`） | 订阅 → `nodes` 递归拉子仓 → 合并 `sites` | 无（结果进 `TvBoxConfig`） | 我的 → 影视资料来源（添加多仓地址） | `test/subscription_crawl_test.dart`、`test/subscription_index_node_test.dart`；真机 2050 `SOURCE_03_C nodes=1 fetched=1 sites=234` | 已完整实现 | — | — | — |
| 2.8-6 | 站源去重 | 两家有 | FongMi `app/api/config/VodConfig.java:207-214`；映匣 `SingleSpider.swift:88` | `lib/providers/catvod_providers.dart` `_withSingleFileSites`（同 key 单文件优先）；搜索侧去重 `lib/catvod/aggregate_search_coordinator.dart`（`seenKeys`/`dups=`） | 配置合并 → 按 `site.key` 去重 → 搜索队列去重 | `single_file_sources.v1` | 无（自动） | `test/aggregate_search_diagnostics_test.dart`（`src=2 dups=1` 用例）；真机 2050 `src=147 dups=3` | 已完整实现 | — | — | — |
| 2.8-7 | 订阅身份指纹（origin + spider + 声明 md5） | 独有·映匣 | 映匣 `SubscriptionMerge.swift:23`、`:40` | `lib/config/config_fingerprint.dart:47` `ConfigFingerprint`；订阅身份 `lib/data/subscription_ids.dart:24` `SubscriptionRecord`（`id` = `sub_<uuid4>`，URL 归一化 + 站点集） | 订阅加载 → 指纹 → 健康度/缓存键；身份 → `subscription_ids.v1` | `subscription_ids.v1`（id / url / firstSeen / siteKeys / retired） | 无（内部身份） | `test/config_fingerprint_test.dart`、`test/subscription_identity_stability_test.dart`（15 例） | 已完整实现 | — | — | — |
| 2.8-8 | 单文件站源（导入 / 读取 / 移除） | 两家有 | 映匣 `SingleSpider.swift:27`、`:60`；Marco `LocalSourcePackage.java:13` | `lib/providers/single_file_sources.dart:151` `SingleFileSourcesNotifier`、`:15` `SingleFileSource`、`:64` `SingleFileImportStatus`；UI `lib/ui/subscription/subscription_view.dart` 导入/移除 | 订阅页「导入单文件」→ 校验（大小/JS/Python/重复）→ `single_file_sources.v1` → 合并进 `parsedConfigProvider` | `single_file_sources.v1` | 我的 → 影视资料来源 → 单文件站源 | `test/single_file_source_test.dart`、`test/single_file_sources_test.dart`（14 例）；真机 2048 导入 axios js → `sites=50`（`docs/MAZHA_PHASE_A_SUBSCRIPTION_BASE_REPORT.md`） | 已完整实现 | — | — | — |
| 2.8-9 | 订阅地址变更迁移（收藏/历史跟着搬） | 两家有 | 映匣 `PlaybackHistory.swift:169`；FongMi `app/bean/Keep.java:84-91` | `lib/providers/subscription_providers.dart:305` `SubscriptionNotifier.replaceUrl`、`:8` `SubscriptionReplaceStatus`；`lib/providers/catvod_providers.dart:236` `rebindSource`；UI 行内「修改地址」(`subscription_view.dart` `_editUrl`/`_EditUrlDialog`) | 订阅页行 → 修改地址 → `rebindChecked`（冲突则拒）→ 改 urls/activeUrl/health → `rebindSource` 切换当前源 | `subscription_ids.v1`（id 不变）+ `subscription_urls` / `subscription_health` | 我的 → 影视资料来源 → 行内「修改地址」 | `test/subscription_identity_stability_test.dart`（改绑 id 不变、收藏身份不变、冲突拒绝）；**真机未验证**（D-REPAIR-3 不操作 W25） | 待验证 | 生产链路与单测齐了；真机改绑流程（含当前源跟随）尚未走过 | 用户解锁 W25 后按「改地址 → 收藏仍在 → 当前源已切」三步留证 | 阶段E |
| 2.8-10 | 局域网配置投送（手机推配置给电视） | 独有·Marco | Marco `ConfigTransferServer.java:12`、`:96`、`:143-165` | 无 | — | — | 无 | 无 | 尚未实现 | 没有局域网投送服务 | 复用代理的 ServerSocket 层加 `/config` 收包（8MB 上限 + peer 校验） | 后续 |
| 2.8-11 | 自建地址识别（防自引用递归） | 独有·映匣 | 映匣 `ConfigCenter.swift:30`（`ownAddresses()`） | 无 | — | — | 无 | 无 | 尚未实现 | 订阅里若指向本机地址，会一直递归拉自己 | 在 `SubscriptionCrawler` 维护 `ownAddresses`（本机 IP + 代理端口），命中即跳过 | 后续 |
| 2.8-12 | 剪贴板导入 / 文本导入 | 独有·Marco | Marco `MobileShell.java:506`、`:618` | 无（订阅页只接受 URL 输入；整包导入有粘贴框，但那是备份包不是订阅） | — | — | 无 | 无 | 尚未实现 | 拿到一段配置文本只能先存文件再托管 URL | 订阅页加「粘贴配置文本」，走同一个 `TvBoxParse`，落为单文件站源 | 阶段E |
| 2.8-13 | 远程刷新触发（`/action?do=refresh`） | 独有·FongMi | FongMi `app/server/process/Action.java:91-108` | 无 | — | — | 无 | 无 | 尚未实现 | 没有可远程触发的本地 HTTP 入口 | 后续（依赖局域网服务层） | 后续 |
| **小计** | | | | | | | | 已完整实现 5 / 部分实现 1 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 0 / 待验证 1 | 已完整实现 5 / 部分实现 2 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |


### 4.9 站源运行时（12 条）

> 真机基线（阶段 B，`docs/MAZHA_RUNTIME_CAPABILITY_MATRIX.md`）：单源 49 站 `java=46 js=3`、多仓 234 站 `java=165 js=51 py=3 cms=15 unknown=0 runnable=231 blocked=3 jar=yes why=no-python-runtime:3`；搜索侧 2050 汇总 `kinds=spider-class-missing:70,spider-runtime-failed:21,timeout:7`。**能加载 ≠ 能跑通业务**，本节的 `部分实现` 都带这条注释。

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.9-1 | JAR / DEX 站源（`csp_*`） | 三家都有 | FongMi `app/api/loader/BaseLoader.java:132-145`、`JarLoader.java:192-205`；Marco `docs/COMPATIBILITY.md:14`；映匣 `JarRuntime.swift:26` | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`（jar 加载 + `loadGuardLibs`）、`JsSpider.java:41`；能力矩阵 `lib/catvod/runtime_capability.dart:9` `SourceRuntime.javaJar` | 配置 → `CatVodBridge`(`android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt:19`) → `CatVodEngine` → DexClassLoader → `csp_*` → 调度器 | jar 缓存目录（内核侧） | 无直接入口（随订阅生效） | `test/runtime_capability_test.dart`；真机 2050：205 个 java 站可初始化，但搜索侧 `spider-class-missing:70` + `spider-runtime-failed:21` | 部分实现 | 加载与初始化可跑；**大量类缺失/运行失败**（70+21 条），说明 jar 版本与站点声明不匹配时没有降级策略 | 失败分类已有（`spider_failure.dart`）；补「按 jar 版本重下 + 站点黑名单」自动降级 | 阶段E |
| 2.9-2 | JS / QuickJS 站源（`.js`） | 三家都有 | FongMi `app/api/loader/BaseLoader.java:47-61`；Marco `shared/catpaw/drpy-core.js`；映匣 `ScriptRuntime.swift:8` | `android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:41`；`android/adapter/src/main/kotlin/com/m3catvod/adapter/QuickJsProbe.kt:13`；能力 `runtime_capability.dart` `SourceRuntime.javascript` | 配置 → `CatVodEngine` → QuickJS → JS 站点 SPI | 无 | 无直接入口 | `test/runtime_capability_test.dart`；真机 drpy 13 站：`instantiate` 38/38 PASS、`init` 38/38 PASS、`home` 38/38 PASS，但 `search` 全部 `hits=0`、`player` 无一 PASS（`docs/MAZHA_PHASE_B_RUNTIME_AND_SCHEDULER_REPORT.md` §A5） | 部分实现 | 运行时能跑、首页能出，但 **search/detail/player 三段未打通**（drpy 站返回空） | 按 A5 留证逐站排查：先确认是「参数形态不符」还是「站点自身失效」，不把 npm JS 当 drpy 兼容 | 阶段E |
| 2.9-3 | Python 站源（`.py`） | 独有·FongMi | FongMi `cq/python/app.py:12-13`；Marco `docs/COMPATIBILITY.md:21`（反向证据） | `lib/catvod/runtime_capability.dart` `SourceRuntime.pythonMissing`（识别 + 明确报「不支持 Python 站源运行」） | 配置 → 矩阵标 `pythonMissing` → UI 提示 | 无 | 订阅页导入 `.py` 时红字提示 | `test/runtime_capability_test.dart`；真机 2055 `.py` 导入 → 红字（`docs/MAZHA_PHASE_A_SUBSCRIPTION_BASE_REPORT.md`） | 尚未实现 | 无 Python 运行时（未接 Chaquopy）；只是**诚实提示**，不是支持 | 若要做，需引入 Chaquopy（APK +20MB 级），单独立项评估 | 后续 |
| 2.9-4 | Node 站源（`node:` 前缀） | 两家有 | FongMi `app/api/loader/NodeLoader.java`；Marco `shared/catpaw/drpy-core.js` | 无（`node:` 前缀未识别） | — | — | 无 | 无 | 尚未实现 | `node:` 站源会被当普通 JS 或未知形态 | 在 `capabilityOf` 加 `node` → 明确提示「不支持 Node 源」，不静默失败 | 阶段E |
| 2.9-5 | 运行时插件化（同签名 APK + sha256 + ABI + DEX 头校验） | 独有·FongMi | FongMi `cv/utils/RuntimeModule.java:392-543`、`app/utils/RuntimeInstaller.java:68-201` | 无 | — | — | 无 | 无 | 尚未实现 | 运行时（QuickJS/jar）打包在主 APK 内，不能按需下载/校验 | 不做主 APK 插件化；如需瘦身，先做「jar 按需下载 + md5 校验」 | 后续 |
| 2.9-6 | 站源沙箱（sandbox profile 包裹外部进程） | 独有·映匣 | 映匣 `SpiderSandbox.swift:27`、`:40` | 无（QuickJS 在主进程 isolate 内跑，jar 在同进程 DexClassLoader） | — | — | 无 | 无 | 尚未实现 | 站源脚本/字节码与主进程同权限，恶意源可读应用数据 | jar 侧加类白名单 + 反射拦截；JS 侧限制宿主对象暴露面 | 后续 |
| 2.9-7 | Apple 侧 JVM + Android API 影子层（223 java） | 独有·映匣 | 映匣 `Runtime/JavaHost/`、`patches/openjdk-apple-zero.patch` | 无 | — | — | 无 | 无 | 平台不适用 | MAZHA 只出 Android，不需要在非 Android 上跑 JVM | 不做（记录为产品决定） | 后续 |
| 2.9-8 | 插件 Dialog 样式补偿层（反射改写第三方窗口） | 独有·Marco | Marco `PluginDialogStyler.java:43` | 无 | — | — | 无 | 无 | 尚未实现 | 站源自建 Dialog 不受 MAZHA 主题控制（视觉断裂风险） | 记录为已知风险；不引入反射改写（维护成本高于收益） | 后续 |
| 2.9-9 | 数据型插件适配器矩阵（`csp_*` → `*-v1`） | 独有·Marco | Marco `GuardEngine.java:10-60`、`:23` | `android/adapter/src/main/kotlin/com/m3catvod/adapter/DualTrack.kt:48` `DefaultSiteRouter`、`:86` `LegacyBridge`、`:128` `DualTrackKernelFacade`；`SiteCompat.kt:16` `SiteCompat` | 站点 → `ProductionSiteRouter`（`RouteCore.kt:155`）判定 resolve 类型 → 双轨（新内核 / Legacy）→ 适配器 | `SiteRouteStore`（`kernel_route.dart:187`） | 无直接入口 | `test/kernel_config_json_test.dart`、`test/subscription_relative_paths_test.dart`；真机 2050 多仓 234 站混合路由可用 | 部分实现 | 双轨路由与 Legacy 桥在；**数据型插件适配器只覆盖已验过的形态**，未验的 `csp_*` 会落 Legacy 后失败 | 把失败站点按 `spider_failure` 分类回填适配器白名单，逐批扩 | 阶段E |
| 2.9-10 | 站源代理 / 反代（`proxy://`） | 两家有 | FongMi `cv/crawler/Spider.java:54-78`；Marco `LocalProxy.java:10-33` | `android/catvod/src/main/java/com/m3catvod/proxy/ProxyRuntime.java`、`MediaStreamProxy.java:28`、`ProxyUrls.java`（`encode/build/mediaUrl`）；Dart `lib/catvod/catvod_api.dart:189` `ProxyStatus`、`proxyMediaUrl` | 播放 → `MediaPlanBuilder`（`media_plan.dart:136`）判 `needsProxy` → `CatVodBridge.proxyMediaUrl` → `ProxyRuntime` → 目标站 | 无（代理会话内存） | 自动（更多面板无开关） | JVM 自检 **440 断言**（`docs/evidence/source_p7_phase_c/jvm_proxy_selftest.txt`）；真机 2053 `SOURCE_03_C proxy.on why=hls-rewrite via=127.0.0.1` | 已完整实现 | Range/206/416/头透传都有真实 socket 证据；**真实 CDN Range 与请求头未在真机验证**（阶段 C 遗留） | 阶段 E 按遗留清单补 W25 真机 | 阶段E |
| 2.9-11 | JS crypto 桥（AES / MD5 / SHA） | 独有·映匣 | 映匣 `ScriptCrypto.swift:17` | 无（QuickJS 侧未注入 crypto 宿主对象；订阅解密在 Dart 侧 `lib/config/aes_cbc.dart:9`） | — | — | 无 | 无 | 尚未实现 | 需要 crypto 的 JS 源（签名/解密）会失败 | 在 `JsSpider` 注入最小 crypto 宿主（AES-CBC/MD5/SHA1/SHA256），与 Dart 侧 `AesCbc` 行为对齐 | 后续 |
| 2.9-12 | Spider SPI 统一接口（home/category/detail/search/player/live/proxy/action/danmaku） | 三家都有 | FongMi `cv/crawler/Spider.java:141`；Marco `android/src/main/java/com/github/catvod/crawler/`；映匣 `FongMiSpiderSDKTests.swift` | `android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt:32`、`CatVodBridge.kt:19`、`android/catvod/.../CatVodEngine.java`；Dart `lib/catvod/catvod_api.dart:16` `CatVodApi` | Dart `CatVodApi` → MethodChannel → `CatVodBridge` → `CatVodEngine` → SPI（home/category/detail/search/player） | 无 | 全部页面共用 | `test/kernel_config_json_test.dart`；真机 235 站 `site.initialize sites=235`（阶段 B） | 已完整实现 | SPI 覆盖 home/category/detail/search/player；`live`/`danmaku` 两项在 MAZHA 无消费方（对应 2.7、2.5-15） | — | — |
| **小计** | | | | | | | | 已完整实现 2 / 部分实现 3 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | 已完整实现 2 / 部分实现 3 / 只有UI 0 / 只有底层 0 / 尚未实现 6 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | | | |

### 4.10 网盘与账号（8 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.10-1 | 网盘 provider 覆盖（≥4 家） | 两家有 | 映匣 `CloudDriveQRLogin.swift:108`、`:248`；Marco `AccountPanel.java:35` | 夸克 `lib/catvod/quark_pan.dart:33` `QuarkPan`、`quark_tv_api.dart:5` `QuarkTvApi`；阿里 `lib/catvod/aliyun_pan.dart:111` `AliyunPan`、`aliyun_auth.dart:41`；UC/百度 **0 实现** | 网盘账号页 → provider → API | 凭据 `quark_cookie` / `aliyun.session.v1` 等 | 我的 → 网盘账号 | `test/aliyun_pan_test.dart`、`test/aliyun_auth_test.dart`、`test/quark_*`；真机 2053 未登录提示（`device_2053_pan_auth_required.png`） | 部分实现 | 只有夸克 + 阿里两家；UC/百度未接（按任务书不得伪装「已支持」） | UC/百度各自按真实授权流程独立核验（E2），无真实授权就标 BLOCKED | 阶段E |
| 2.10-2 | 二维码登录统一抽象（start → poll → complete） | 两家有 | 映匣 `CloudDriveQRLogin.swift:35`、`:50`、`:89`；Marco `AccountPanel.java:478` | `lib/data/pan_qr_provider.dart:87` `PanQrProvider`、`:135` `QuarkQrProvider`、`:225` `AliyunQrProvider`、`:298` `PanQrRegistry`；能力语义 `:20` `PanQrCapability`、`:36` `PanQrEngine`；原生后端 `lib/data/native_quark_qr_backend.dart:55` `NativeQuarkQrBackend` | `PanQrRegistry.byId` → `request/poll/cancel` → 凭据落安全存储 | 凭据走 `SecureKeyValueStore` | **无 UI 入口**（`PanQrProvider` 零接线，UI 仍走 `quark_tv_login_view` 的 MethodChannel 旧路径） | `test/native_quark_qr_backend_test.dart`（16 例 MethodChannel mock）、`test/watch_migration_and_qr_test.dart`（QR 7 例） | 只有底层 | 统一抽象与原生适配层都在，但**没有任何页面用它**；真机扫码仍走旧路径 → 「统一」只是纸面 | 待人工批准后把 `PanQrLoginShell` 的落点切到 Provider（方案见 `docs/MAZHA_D_REPAIR_QR_WIRING_PLAN.md`） | 阶段E |
| 2.10-3 | 凭据安全存储 | 两家有 | Marco `CloudSyncDialog.java:396`、`:466`；映匣 `CloudDriveAccounts.swift:4`（Keychain） | `lib/catvod/secure_store.dart:15` `SecureKeyValueStore`、`:34` `KeystoreSecureStore`；夸克 `quark_pan.dart:430` `QuarkCredential`（`quark_cookie`）；阿里 `aliyun_token_store.dart:20` `AliyunTokenStore`（`aliyun.session.v1`/`aliyun.oauth.v1`） | 登录成功 → `save*` → Keystore 加密存储 → 播放时读取 | 安全存储（`resetOnError: false`）+ 少量 prefs | 自动 | `test/aliyun_oauth_store_test.dart`；真机 2053 读到「未登录」= 存储为空，行为正确 | 已完整实现 | — | — | — |
| 2.10-4 | 云盘文件浏览（folder/video/audio/subtitle…） | 独有·映匣 | 映匣 `CloudFiles.swift:18`、`:49`、`:119` | 夸克 `lib/ui/pan/quark_drive_view.dart:17` `QuarkDriveView`；阿里 `lib/ui/pan/aliyun_view.dart:27` `AliyunView`；接口 `quark_pan.dart`（list/`_sort`）、`aliyun_pan.dart`（list） | 网盘账号 → 选盘 → 目录列表 → 文件 → 播放 | 目录缓存内存态 | 我的 → 网盘账号 → 夸克/阿里 | `test/aliyun_pan_session_test.dart`；真机 2053 未登录不可浏览 | 部分实现 | 只有两家的目录浏览；**没有类型分类筛（视频/音频/字幕）**，也没有缩略图 | 在两个盘页共用 `CloudFileBrowser`（类型分段 + 后缀过滤） | 后续 |
| 2.10-5 | 云盘流播放（包装成本地 HTTP / 传输跟踪 + 按需 remux） | 独有·映匣 | 映匣 `CloudStreams.swift:28-95`、`CloudBufferPlan.swift:6` | 夸克 `lib/catvod/catvod_repository.dart` `_playQuark`/`_playQuarkOwn`（`quark://` / `quarkown://`）；阿里直链快路径 `_directMediaContent` + `_finalizePlayback`；传输计划 `lib/catvod/media_plan.dart:136` | 网盘文件 → 取直链（含转存）→ `MediaPlanBuilder` → 代理（带 token 头）→ 播放 | `MediaTransportPlan`（内存，含 expiresAt） | 网盘文件 → 播放 | `test/media_plan_test.dart`（9 例）；真机 2053 停在授权（**真实 CDN 播放未验证**） | 待验证 | 链路代码齐；**夸克/阿里真实 CDN 起播一次都没成功过**（阶段 C 遗留 C3） | 阶段 E：真实账号扫码 → 真实 CDN → 首帧 + Range 留证 | 阶段E |
| 2.10-6 | 本地重封装（mkv → mp4 / HLS） | 独有·映匣 | 映匣 `CloudStreams.swift:71`、`Remux.swift`、`HLSRemux.swift` | 无 | — | — | 无 | 无 | 尚未实现 | ExoPlayer 不吃的容器（部分 mkv/avi）无法重封装 | 后续（需要 ffmpeg-kit 级依赖，单独评估体积） | 后续 |
| 2.10-7 | 直链 / Range / 反代取流 | 两家有 | FongMi `app/player/extractor/Source.java:32-53`；映匣 `DownloadTransfer.swift:23` | `lib/catvod/media_plan.dart:46` `MediaTransportPlan`（`needsProxy`/`proxyReason`）、`:136` `MediaPlanBuilder.detectKind`；代理 `ProxyRuntime`/`MediaStreamProxy` | 直链 → 判 kind（hls/dash/file）→ 需要头/需重写 → 代理 URL；否则直连 | 计划对象内存 | 自动 | `test/media_plan_test.dart`；真机 2053 `media.plan kind=hls … proxy=on why=hls-rewrite` | 待验证 | 计划与代理选择可解释；真机只走到「源站 403 被拦」一步（`PLAY probe BLOCKED … 403`） | 阶段 E 换可用源复验 Range/206 与头透传 | 阶段E |
| 2.10-8 | 账号 Cookie / Authorization 透传与复用 | 两家有 | FongMi `cv/utils/Auth.java`；映匣 `LivePluginLoginJars.swift:713` | 夸克原生 `android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt:37`（`m3catvod/quark` 通道）+ `CookieBridge.kt:10`；阿里 `aliyun_token_store.dart` → 请求头 | 凭据 → 请求头/原生通道 → 站源或 CDN | `quark_cookie` / `aliyun.*` | 自动 | `test/aliyun_oauth_test.dart`；真机 2053 未登录链路可复现 | 待验证 | 透传机制在；**真实 CDN 需要 token 的场景未跑通**（与 2.10-5 同源阻塞） | 阶段 E 与 2.10-5 一并验证 | 阶段E |
| **小计** | | | | | | | | 已完整实现 1 / 部分实现 2 / 只有UI 0 / 只有底层 1 / 尚未实现 1 / 存在缺陷 0 / 平台不适用 0 / 待验证 3 | 已完整实现 1 / 部分实现 5 / 只有UI 0 / 只有底层 1 / 尚未实现 1 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |


### 4.11 数据（11 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.11-1 | 播放历史（写入 / 读取 / 过期 / 清理） | 三家都有 | FongMi `app/bean/History.java:93-95`；Marco `CatalogScreen.java:332`；映匣 `PlaybackHistory.swift:140` | `lib/providers/history_providers.dart:136` `WatchHistoryNotifier`（record/remove/clear/load）；`lib/ui/history/history_view.dart:13` | 播放 → record → `watch_history`（JSON）→ 记录页 | `watch_history` | 记录 tab | `test/history_identity_test.dart`、`test/history_card_test.dart`；真机 2055 记录页可读 | 部分实现 | **没有过期策略**（FongMi 60 天过期），历史会无限增长；无容量上限 | 加 `maxAgeDays` + `maxRecords`（默认 90 天 / 500 条），在 `load()` 时裁剪并留一条 `trimmed=` 日志 | 阶段E |
| 2.11-2 | 收藏（多类型条目） | 三家都有 | FongMi `app/bean/Keep.java:150-162`；Marco `FavoritesScreen.java:15`；映匣 `Favorites.swift:4` | `lib/data/favorites.dart:127` `FavoritesStore`（`toggle/remove/rebindOrigin/replaceAll`）、`:17` `Favorite`；身份 `lib/data/data_identity.dart:41` + `favoriteScoped`；UI 列表 `lib/ui/data/data_hub_view.dart:29` | 数据页读 `favorites.v1` → 列表/删除（写墓碑） | `favorites.v1`（含 subscriptionId/rev/origin） | 我的 → 数据与同步 → 收藏（**只能看和删，不能加**） | `test/favorite_scoped_identity_test.dart`（15 例）、`test/data_identity_favorites_backup_test.dart`（21 例）；真机 2055 收藏 0 条可见，**增删无入口 → BLOCKED** | 只有底层 | 存储/身份/墓碑/迁移都齐了，但**详情页没有「加入收藏」按钮**（详情页属保护文件，未接线），用户无法产生收藏 | 在详情页头部加一颗收藏按钮（`FavoritesStore.toggle` + `subscriptionId` 从当前源取）；先出文件级说明再改保护文件 | 阶段E |
| 2.11-3 | 备份（gzip `.tv` / 保留 7 份轮转） | 独有·FongMi | FongMi `app/utils/BackupManager.java:24-25`、`:71-102` | `lib/data/backup_package.dart:103` `BackupPackage`（`formatName='mazha.backup'`、`formatVersion=1`、`checksum`、`excluded`）；`lib/data/backup_service.dart:55` `BackupService.exportText/snapshot` | 数据页「导出到文件」→ `snapshot()` → JSON + sha256 → `getApplicationDocumentsDirectory()` | 导出文件 `mazha-backup-<ts>.json`；不导出凭据 | 我的 → 数据与同步 → 导出到文件 | `test/data_identity_favorites_backup_test.dart`（8 例导出/导入）；真机 2055 `已导出 9568 字符 …（格式 mazha.backup v1）`，但目录属应用私有、adb 读不到 → PARTIAL | 部分实现 | 导出可用但**没有压缩**（明文 JSON 体积大）、**没有多份轮转**（同名不覆盖但无上限清理），也没有「导出到分享/SAF」 | 加 gzip（`dart:io` GZipCodec）+ 保留最近 7 份；导出改走 `ShareBridge` 让用户能取出文件 | 阶段E |
| 2.11-4 | 备份 schema 兼容（v0/v1 + JSON 注释剥离） | 独有·Marco | Marco `SettingsScreen.java:757`、`:770`、`:784` | `lib/data/backup_package.dart:100` `ImportIssue`（notJson/wrongFormat/unsupportedVersion/checksumMismatch）、`:103` `decode` | 导入 → `decode` 校验 → 版本判定 → 合并 | 无 | 数据页「导入…」 | `test/data_identity_favorites_backup_test.dart`（格式/版本/校验和/非 JSON 各一例）；真机 2055 `导入被拒绝: notJson` | 部分实现 | 有 formatVersion=1 的严格校验；**没有 v0 兼容分支**，也不剥 JSON 注释（尾逗号/`//`） | 加 `_stripJsonComments` + `v0 → v1` 升级函数（只补缺省字段，不改用户数据） | 后续 |
| 2.11-5 | 局域网同步（mode 0/1/2 + force 覆盖） | 独有·FongMi | FongMi `app/server/process/Action.java:139-151`、`:188-227` | 无 | — | — | 无 | 无 | 尚未实现 | 没有局域网历史/收藏同步 | 与 2.12-5 的内置服务一并立项；冲突规则复用墓碑 | 后续 |
| 2.11-6 | WebDAV 云同步（含订阅同步） | 独有·Marco | Marco `CloudSyncDialog.java:96`、`:113`、`:262` | `lib/data/webdav_client.dart:127` `WebdavClient`（stat/download/upload/PROPFIND/MKCOL）、`:46` `WebdavCredentialStore`；`lib/data/sync_engine.dart:196` `SyncEngine`、`:47` `SyncPlanner` | 数据页填服务器/账号/目录 → 保存 → 测试连接 → 立即同步 → `SyncEngine.run`（stat → 下载 → decode → 合并 → upload ifMatch） | 密码进安全存储（`webdav.password`）；URL/用户/目录进 prefs | 我的 → 数据与同步 → WebDAV 同步 | `test/webdav_client_test.dart`（10 例）、`test/sync_engine_test.dart`（13 例）；**真机未连任何真实 WebDAV → 无 L3/L4 证据** | 待验证 | 协议层与冲突规划在；**没有真实服务验证**（无 L4），也没有「冲突详情」页面 | 阶段 E 用真实 WebDAV（本地 nginx dav 或坚果云）跑八步方案（`docs/MAZHA_PHASE_D_VERIFY_REPORT.md` §WebDAV） | 阶段E |
| 2.11-7 | 键级云同步（注册 + 3s 去抖 + 账号 adopt） | 独有·映匣 | 映匣 `CloudSync.swift:198`、`:207`、`:233` | `lib/data/sync_engine.dart:135` `SyncDebouncer`（window=3s、`schedule/flush/dispose`） | 变更 → debounce 3s → 单次同步 | 无 | 自动（无 UI） | `test/sync_engine_test.dart`（3 次变更只执行 1 次、dispose 后不执行） | 部分实现 | 去抖有了，但是**整包级**：一次同步要上传整个快照，不是键级增量；也没有 adopt（换账号认领）语义 | 先做「脏键集合 → 只合并不覆盖整包」，再把 adopt 规则写进墓碑合并 | 后续 |
| 2.11-8 | 删除 / 墓碑传播 | 独有·映匣 | 映匣 `PlaybackHistory.swift:158`、`:180`、`:185`（**待验证**） | `lib/data/tombstones.dart:122` `TombstoneStore`（`record/mergeRemote/markSynced/confirm/purgeConfirmed/applyToIds`）、`:16` `Tombstone`、`:115` `TombstoneMerge` | 删除 → 先写墓碑 → 再删视图；同步 → 合并墓碑（rev 大者 + 确认并集）；清理 → 需所有活跃设备确认且设备数 >1 | `tombstones.v1` + `sync_device_id.v1` | 无（自动） | `test/data_identity_favorites_backup_test.dart`（墓碑 3 例）、`test/favorite_scoped_identity_test.dart`（场景 10 墓碑跟随迁移）；真机 BLOCKED（收藏造不出来） | 部分实现 | 墓碑模型与「全设备确认才清理」规则在；**真机从未验证过跨设备防复活**（无第二设备） | 用两份独立 prefs 副本做等效双设备验证（阶段 D 已定方案），补一条端到端留证 | 阶段E |
| 2.11-9 | 本地 DB 结构（Room 7 表 / version 36） | 独有·FongMi | FongMi `app/db/AppDatabase.java:25-48`、`Migrations.java:21` | 无 Room：全部走 `SharedPreferences` 的 JSON（`watch_history`/`favorites.v1`/`tombstones.v1`/`subscription_ids.v1`…） | DAO 层不存在，读写都经各 `Notifier` | prefs JSON | 无 | 各数据层单测走 `SharedPreferences.setMockInitialValues` | 部分实现 | 没有关系型存储：历史/收藏上千条后每次 `load()` 全量反序列化，且无法跨表查询 | 数据量到阈值（历史 >2000）时再评估迁移到 `sqflite`/`drift`；现在先用增量写 + 分页读 | 后续 |
| 2.11-10 | 配置原子写（单线程 writer + PointerSnapshot） | 独有·Marco | Marco `ConfigStore.java:13-19`、`:21-31` | `lib/data/backup_service.dart:55` `BackupService.importPackage`（先写 `<key>.importing`，全部成功再换正式键，异常删临时键回滚） | 导入 → 临时键 → 校验 → 逐键替换 → 失败回滚 | `*.importing` 临时键 | 数据页导入 | `test/data_identity_favorites_backup_test.dart`（部分写入失败/回滚） | 部分实现 | **只有整包导入是原子的**；日常写（历史/收藏/设置）仍是「单键 `setString`」，跨键一致性无保障，也没有单线程 writer 串行化 | 抽 `AtomicPrefsWriter`（串行队列 + 临时键 + 提交阶段），让 `WatchHistoryNotifier`/`FavoritesStore` 共用 | 阶段E |
| 2.11-11 | 数据导入 / 导出入口集（12 个 link 动作，含清空与恢复） | 独有·Marco | Marco `SettingsScreen.java:757`、`:764`、`:770`、`:778`、`:784`、`:790`、`:795`、`:801`、`:826`、`:837`、`:853`、`:973` | `lib/ui/data/data_hub_view.dart:29`（导出 / 导入 / 迁移预览 / 应用 / 收藏身份迁移 / WebDAV 保存·测试·同步） | 数据页按钮 → 各 service | — | 我的 → 数据与同步（四个区块） | `test/data_hub_entry_test.dart`；真机 2055 四区块渲染 + 导出/导入/迁移走过（U2 状态归属已在 2056 修） | 部分实现 | 入口有四个区块，但**缺「清空历史 / 清空收藏 / 恢复上一次备份 / 导入预览明细」**这些操作 | 数据页加「危险操作」区（清空必须二次确认 + 写墓碑），恢复走 `watch_history.migration_backup.v1` | 阶段E |
| **小计** | | | | | | | | 已完整实现 0 / 部分实现 8 / 只有UI 0 / 只有底层 1 / 尚未实现 1 / 存在缺陷 0 / 平台不适用 0 / 待验证 1 | 已完整实现 0 / 部分实现 9 / 只有UI 0 / 只有底层 1 / 尚未实现 1 / 存在缺陷 0 / 平台不适用 0 / 待验证 0 | | | |

### 4.12 设置与工具（13 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.12-1 | 全局设置持久化 + 范围校验 | 两家有 | FongMi `Setting.java:22-132`；Marco `Prefs.java`（`INT_RANGES`） | `lib/providers/app_providers.dart:294` `AppearanceNotifier`、`:36` `AppearanceSettings`；`lib/providers/playback_providers.dart:73` `PlaybackNotifier`、`:5` `PlaybackSettings` | 设置页 → Notifier → prefs | `appearance_settings` / `playback_settings` | 设置 → 外观 / 播放设置 | `test/theme_preview_test.dart`；真机 2056 设置页可进 | 存在缺陷 | 有持久化；**没有统一的范围校验**（无 `INT_RANGES` 等价物），脏值只在少数读取点 clamp | 抽 `SettingsSchema`（键 + 类型 + min/max + 默认），读写都过 schema | 阶段E |
| 2.12-2 | 设置项规模与备份白名单分离（70 键） | 独有·Marco | Marco `SettingsScreen.java:495`、`:534`、`Prefs.java`（38+13+9+10=70） | `lib/data/backup_service.dart:10` `BackupKeys`（12 个键的白名单）+ `lib/data/backup_package.dart:115` `excludedSections` | 导出 → 只取白名单 → 其余忽略 | 白名单常量 | 数据页导出 | `test/data_identity_favorites_backup_test.dart`（断言凭据不进 `data` 区） | 部分实现 | 白名单机制在；但设置项本身没有分组/档位体系，也没有「用户可改 vs 只读」的区分 | 给 `BackupKeys` 加分组注释；设置项加 `UserEditable` 标记 | 后续 |
| 2.12-3 | 诊断日志环形缓冲 | 三家都有 | FongMi `app/player/PlaybackLog.java`；Marco `AppLog.java:13`；映匣 `Diagnostics.swift:23` | `lib/diag/diag_log.dart:28` `_kMaxBytes = 2*1024*1024`（超限轮转 `.1` 只留一代）、`:69-72`；`lib/diag/diag_store.dart:16` `DiagFileStore`（1MB + `_rotateIfNeeded`）；`lib/diag/diag_view.dart:21` | 各层 `sourceLog/perf` → 文件 → 诊断页读取 | `source_03_b.log`（应用私有） | 设置 → 诊断 | `test/diag_manage_test.dart`、`test/log_safe_test.dart` | 已完整实现 | — | — | — |
| 2.12-4 | 远程日志（8 位 code + 游标增量分页） | 独有·FongMi | FongMi `app/server/LogSession.java:36-321` | 无 | — | — | 无 | 无 | 尚未实现 | 日志只能本机看，异地排障要靠人导出 | 后续（依赖内置 HTTP 服务层） | 后续 |
| 2.12-5 | 内置 HTTP 服务群（多处理器 + 端口自适应） | 两家有 | FongMi `app/server/Nano.java:47-61`；Marco `LocalProxy.java:310` | `android/catvod/src/main/java/com/m3catvod/proxy/ProxyRuntime.java`（`ServerSocket` + 端口自适应 `PREFERRED_PORT=9978`）、`ProxyServer.java` | 代理启动 → 绑定端口（失败换端口）→ 媒体/清单转发 | 无 | 自动（`proxyStatus` 可查） | JVM 自检 `ProxyRuntimeSelfTest` 89 断言；真机 2054 `proxy.state ready=true port=9978 caps=direct, hls_proxy, segment_proxy` | 部分实现 | 只有一组「媒体代理」服务；没有 `/action`、`/log`、`/upload`、`/remote` 这些控制面处理器 | 在 `ProxyServer` 上加路由表（`/action`、`/log`），鉴权用一次性 token | 后续 |
| 2.12-6 | 手机遥控（`/remote/key` + 实时进度） | 独有·FongMi | FongMi `app/server/process/Remote.java:83-95` | 无 | — | — | 无 | 无 | 尚未实现 | 无遥控通道 | 后续 | 后续 |
| 2.12-7 | 局域网扫码输入（token / TTL / CSRF 三重校验） | 独有·Marco | Marco `SearchInputServer.java:66-100`、`:215-240` | 无 | — | — | 无 | 无 | 尚未实现 | 无局域网输入服务 | 与 2.3-4 合并立项 | 后续 |
| 2.12-8 | 更新系统（4 条 feed + APK 四重校验） | 独有·Marco | Marco `UpdatePolicy.java:9-70`、`UpdateManager.java:394-424` | 无 | — | — | 无 | 无 | 尚未实现 | 无更新检查/下载/校验 | 先做「版本检查 + 打开下载页」（不自动安装），校验链后置 | 后续 |
| 2.12-9 | 应用内更新 / 更新中心 | 两家有 | FongMi `app/utils/Updater.java`；Marco `UpdateScreen.java:26` | 无 | — | — | 无 | 无 | 尚未实现 | 设置页无「检查更新」入口 | 随 2.12-8 | 后续 |
| 2.12-10 | RFC 8484 DoH + 反 DNS 污染 | 独有·Marco | Marco `Cms.java:2193-2264` | 只有透传：`lib/catvod/catvod_repository.dart:1364` 把配置里的 `doh` 下发给内核，应用自身 DNS 无自定义 | 配置 → 内核 DoH；Flutter 侧仍系统 DNS | 无 | 无 | 无 | 只有底层 | 应用自身的 HTTP（订阅拉取/TMDB/网盘）不走配置 DoH，被污染时仍失败 | 在 Dio 层接 `HttpClient.findProxy`/自定义 `Resolver`（`dart:io` 支持 `HttpClient` 的 `connectionFactory`） | 后续 |
| 2.12-11 | 广告过滤（下沉到 WebView 请求层） | 独有·FongMi | FongMi `app/ui/custom/WebViewRules.java:25-28` | 只有透传：配置 `ads` 字段解析（`lib/config/tvbox_config.dart:50`）后下发给内核；无 WebView 拦截层 | 配置 → 内核；WebView（网盘登录）无规则 | 无 | 无 | 无 | 只有底层 | 网页/嗅探路径没有广告规则拦截 | 在 `QuarkWebHost` 的 `shouldInterceptRequest` 上加规则表（按 host 返回空响应） | 后续 |
| 2.12-12 | 图片解码内存预算（像素上限 + targetWidth） | 独有·Marco | Marco `ImageDecodePolicy.java:5-23`、`:26-34` | `lib/ui/widgets/vod_image.dart:14` `VodImage`（`:83 memCacheWidth: 480`） | 列表/详情 → `VodImage` → 解码宽度固定 480 | 无 | 无 | 无 | 部分实现 | 只有一档 480 宽度，**没有按场景（详情大图/列表小图）分档，也没有像素上限** | 给 `VodImage` 加 `budget` 参数（列表 480 / 详情 1080 / Hero 1440），并统计峰值内存 | 后续 |
| 2.12-13 | 外置运行时模块管理页 | 独有·FongMi | FongMi `app/utils/RuntimeInstaller.java:68-201` | 无 | — | — | 无 | 无 | 尚未实现 | 运行时不可管理（不可见/不可重装） | 先做只读「运行时状态页」（QuickJS 版本 / jar 路径 / 校验和），管理动作后置 | 后续 |
| **小计** | | | | | | | | 已完整实现 1 / 部分实现 3 / 只有UI 0 / 只有底层 2 / 尚未实现 6 / 存在缺陷 1 / 平台不适用 0 / 待验证 0 | 已完整实现 1 / 部分实现 3 / 只有UI 0 / 只有底层 2 / 尚未实现 6 / 存在缺陷 1 / 平台不适用 0 / 待验证 0 | | | |

### 4.13 自动化与智能辅助（8 条）

| 编号 | 能力 | 共识度 | 原项目证据 | MAZHA 实现（路径:行 · 类/方法） | 调用链 | 数据/持久化 | 用户入口 | 单测 / 真机 | 状态 | 差距 | 融合方式 | 批次 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.13-1 | 解析器并发竞速（type 4，先成功者胜） | 独有·FongMi | FongMi `app/player/parse/ParseJob.java:149-168` | 无（`player()` 只走内核单次解析：`lib/catvod/catvod_repository.dart:900`） | 播放 → 内核 `playerContent` → 失败 | 无 | 无 | 无 | 尚未实现 | 只有单解析器，失败就报错，没有「多解析器同时跑、先成功者胜」 | 在 `_reparse` 里对 `parse=1` 的源并行跑 2–3 个解析 URL（`Future.any` + 取消其余），用 `RecoveryBudget` 限次 | 后续 |
| 2.13-2 | 播放失败自动换源 / 换解析器 ↔播放器 | 两家有 | FongMi `app/player/VodFallbackPolicy.java`；映匣 `PlaybackDropRecovery.swift` | 同 2.6-5：`lib/catvod/playback_recovery.dart:275` + `lib/catvod/line_ranker.dart:89` + `player_view._onPlaybackError` | 错误 → 分类 → 计划 → 自动换线（仅 `switchLine` 允许 auto） | `RecoveryBudget` 内存 | 自动 + 错误页按钮 | `test/playback_recovery_test.dart`、`test/line_ranker_test.dart`；真机只验 401 | 部分实现 | 逻辑完备但真机只走通 401；换线与换解析器没有真机证据 | 同 2.6-5 的阶段 E 验证计划 | 阶段E |
| 2.13-3 | 解码器预热 / 预加载调度 | 独有·FongMi | FongMi `app/player/exo/ExoUtil.java:90`、`PreloadSetting.java:16-79` | 无 | — | — | 无 | 无 | 尚未实现 | 无预热 | 随 2.6-4 预加载一起 | 后续 |
| 2.13-4 | 单文件站源类型自动识别（JS / Python） | 独有·映匣 | 映匣 `SingleSpider.swift:7`、`:15` | `lib/providers/single_file_sources.dart:64` `SingleFileImportStatus`（pythonUnsupported / notJavaScript / tooLarge / duplicate）；`lib/catvod/runtime_capability.dart:9` `SourceRuntime` | 导入文本 → 判形态 → 接受/拒绝并给理由 | `single_file_sources.v1` | 我的 → 影视资料来源 → 导入单文件 | `test/single_file_sources_test.dart`（14 例）；真机 2055 导入 axios js 成功、`.py` 被拒并提示 | 已完整实现 | — | — | — |
| 2.13-5 | 插件自动适配迁移（未知插件保留原宿主） | 独有·Marco | Marco `GuardEngine.java:44`（`adapterFor`）、`:23` | `android/adapter/src/main/kotlin/com/m3catvod/adapter/DualTrack.kt:48` `DefaultSiteRouter`、`:86` `LegacyBridge`、`RouteCore.kt:155` `ProductionSiteRouter` | 站点 → 路由判定 → 新内核 / Legacy → 未知保留 Legacy | `SiteRouteStore` | 无 | `test/kernel_config_json_test.dart`；真机 2050 混合路由（java+js+cms）可用 | 部分实现 | 有双轨与「未知保留」，但**没有按插件指纹自动挑适配器**（靠路由规则） | 把已验站点指纹（`SiteFingerprint`）与适配器映射落地，未知走 Legacy 并记录 | 阶段E |
| 2.13-6 | 引擎降级链（mpv→EXO / DRM 失败回退） | 独有·FongMi | FongMi `app/player/engine/PlayerEngineFactory.java:42-60` | 无（单引擎） | — | — | 无 | 无 | 平台不适用 | 无第二引擎可降级 | 随 2.5-1 | 后续 |
| 2.13-7 | 扫码导入（配置 / 站源 / 配对） | 两家有 | Marco `PhoneConfigDialog.java:14`；FongMi `app/utils/QRCode.java` | 无（现有扫码只用于**网盘登录**：`lib/ui/pan/quark_tv_login_view.dart:20`、`aliyun_qr_login_view.dart:35`） | — | — | 无 | 无 | 尚未实现 | 不能用手机扫码把订阅配置推给电视；扫码能力被网盘登录独占 | 复用 `QrCodeView`（`lib/ui/qr_code.dart:7`）做「显示配置二维码 / 扫码读配置」双通道 | 后续 |
| 2.13-8 | 码率 / 缓冲自适应（`keepsUp` + 缓冲计划） | 独有·映匣 | 映匣 `CloudStreams.swift:56`、`CloudBufferPlan.swift:6` | 无（`video_player` 默认缓冲；`lib/catvod/media_plan.dart` 只判类型不调码率） | — | — | 无 | 无 | 尚未实现 | 无缓冲计划、无降码率 | 先做「卡顿计数 → 提示换线路」，自适应后置 | 后续 |
| **小计** | | | | | | | | 已完整实现 1 / 部分实现 2 / 只有UI 0 / 只有底层 0 / 尚未实现 4 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | 已完整实现 1 / 部分实现 2 / 只有UI 0 / 只有底层 0 / 尚未实现 4 / 存在缺陷 0 / 平台不适用 1 / 待验证 0 | | | |


## 五、播放器能力编号索引（与《MAZHA 播放器 UI 完整审计》对照）

本节是两份文档的**唯一交叉引用表**：左侧编号与名称逐字取自 138 条总账，右侧章节号取自 `docs/MAZHA_PLAYER_UI_COMPLETE_AUDIT.md`。两处的**状态判定必须一致**（同一编号在两份文档中不得给出不同状态）。

| 编号 | 能力（与总账同名） | 本矩阵状态 | 播放器审计章节 | 审计侧标注 |
|---|---|---|---|---|
| 2.4-1 | 详情页 + 多线路（flag） | 已完整实现 | §1.1 进入播放器的上游 | 真正可用 |
| 2.4-2 | 选集网格 + 倒序 | 部分实现 | §1.4 选集面板 | 真正可用（无倒序开关） |
| 2.4-3 | 换源保持同名剧集（seamless） | 待验证 | §2.20 失败恢复 | 待真机验证 |
| 2.4-4 | 详情空 → 同名搜索兜底 | 尚未实现 | §1.9 错误态 | 未接线 |
| 2.4-5 | 播放中返回显示迷你详情 | 尚未实现 | §1.1 播放器主页结构 | 未接线 |
| 2.4-6 | 原源缺失自动全网搜索 | 尚未实现 | §1.9 错误态 | 未接线 |
| 2.4-7 | 详情页选集下载入口 | 尚未实现 | §2.19 下载 | 未接线 |
| 2.4-8 | 剧中剧链接协议 `[a=cr:{…}/]` | 尚未实现 | — | 不在播放器内 |
| 2.4-9 | 磁力播放页（jlibtorrent） | 尚未实现 | — | 不在播放器内 |
| 2.5-1 | 双播放引擎可切换 ↔播放器 | 尚未实现 | §3.1 引擎 | 未接线（单引擎 mpv/video_player  facade） |
| 2.5-2 | 定制 media3 + 自定义 RenderersFactory | 尚未实现 | §3.1 引擎 | 未接线 |
| 2.5-3 | 硬解 / 软解 / 解码模式 ↔播放器 | 只有UI | §2.14 解码器 / §3.4 解码与 HDR | **只有UI**（`_CapabilityRow` 三态「未接入」） |
| 2.5-4 | 原生解码器包（ffmpeg / av1 / vp9） | 尚未实现 | §3.4 解码与 HDR | 未接线 |
| 2.5-5 | 4K HDR 隧道模式 ↔播放器 | 只有UI | §2.15 HDR / §3.4 | **只有UI**（标「无 HDR 能力接口」） |
| 2.5-6 | 倍速（含长按临时倍速）↔播放器 | 待验证 | §2.11 倍速 / §2.5 手势 | 待真机验证 |
| 2.5-7 | 音轨切换 ↔播放器 | 待验证 | §2.13 音轨 / §3.3 轨道 | 待真机验证 |
| 2.5-8 | 字幕（内嵌/外挂/样式/字体/在线搜索）↔播放器 | 只有UI | §2.12 字幕 / §3.3 | **只有UI**（`video_player` 无轨 API） |
| 2.5-9 | 次字幕 + 主/次字幕独立毫秒偏移 | 尚未实现 | §2.12 字幕 | 未接线 |
| 2.5-10 | 字幕全文 / 转写 | 尚未实现 | §2.12 字幕 | 未接线 |
| 2.5-11 | 画面比例 / 缩放 ↔播放器 | 待验证 | §2.7 方向切换 / §3.2 画面 | 待真机验证（4 档已实现） |
| 2.5-12 | 画质特效 / 音效（EQ、预设） | 尚未实现 | §1.6 更多设置面板 | 未接线 |
| 2.5-13 | 运动补偿 / 插帧 | 尚未实现 | §3.1 引擎 | 未接线 |
| 2.5-14 | 蓝光原盘菜单（ISO / BD-J / 章节 / 版本） | 尚未实现 | §1.6 更多设置面板 | 未接线 |
| 2.5-15 | 弹幕显示（含设置项 30+）↔播放器 | 尚未实现 | §2.16 弹幕 | 未接线 |
| 2.5-16 | DRM（ClearKey 本地 + 远程 license） | 尚未实现 | §3.5 请求头与 DRM | 未接线 |
| 2.5-17 | 网页内播放回退 + Cloudflare 验证 ↔播放器 | 尚未实现 | §1.9 错误态 | 未接线 |
| 2.5-18 | TVBus P2P 直播源 | 尚未实现 | §3.6 直播相关 | 未接线 |
| 2.6-1 | 播放记录 / 续播 ↔播放器 | 待验证 | §2.1 播放暂停与首帧 / §3.7 续播 | 待真机验证（`initialPosition` → `seekTo` 链在） |
| 2.6-2 | 记录随源地址迁移（换地址整体搬） | 部分实现 | §3.7 续播 | 待真机验证（历史 6 条全 `未匹配`） |
| 2.6-3 | 自动下一集 ↔播放器 | 待验证 | §2.9 自动下一集 | 待真机验证 |
| 2.6-4 | 预加载 / 无缝换集（含解码器预热） | 尚未实现 | §2.9 自动下一集 | 未接线（换集重建 player，黑屏 0.3–1 s） |
| 2.6-5 | 播放错误重试 / 自动换源 / 换解析器 ↔播放器 | 部分实现 | §2.20 失败恢复 | 存在缺陷（逻辑在，真机只验 401） |
| 2.6-6 | 画中画 / 后台播放（0/1/2 三态）↔播放器 | 尚未实现 | §2.17 画中画 | 未接线 |
| 2.6-7 | 投屏接收（DLNA DMR） | 尚未实现 | §2.16 投屏 | 未接线 |
| 2.6-8 | 投屏发送 + 扫码网页直投 | 尚未实现 | §2.16 投屏 | 未接线 |
| 2.6-9 | 锁屏 / 返回拦截（播放页）↔播放器 | 已完整实现 | §1.8 沉浸式 / §2.6 锁定 | 真正可用 |
| 2.6-10 | 片头片尾跳过（记忆 + 上限） | 尚未实现 | §2.18 睡眠定时区 | 未接线 |
| 2.6-11 | 播放状态快照跨引擎迁移（mpv↔EXO） | 平台不适用 | §3.1 引擎 | 未接线（无第二引擎） |
| 2.6-12 | 触控手势（seek / 亮度 / 音量）↔播放器 | 已完整实现 | §2.5 手势 / §2.3 音量 / §2.4 亮度 | 真正可用（亮度只叠遮罩不写系统） |
| 2.6-13 | 离线下载（Range 续传 + HLS 合成 + AES-128） | 尚未实现 | §2.19 下载 | 未接线 |
| 2.10-7 | 播放链路本地代理与 Range | 待验证 | §3.5 请求头与代理 | 待真机验证（本地代理有 440 断言 + 回环证据；真实 CDN 未验） |
| 2.12-1 | 全局设置持久化 + 范围校验 | 存在缺陷 | §3.6 播放设置持久化 | 存在缺陷（`playback_settings` 无范围校验） |

---

## 六、最严重十项差距（按「用户可感知 × 阻断程度」排序）

| # | 差距 | 涉及条目 | 为什么最严重 | 证据 | 建议批次 |
|---|---|---|---|---|---|
| 1 | **收藏只能看不能加** | 2.11-2 | 收藏是最基础的留存能力，现在用户无法产生任何收藏，整条数据链（墓碑/备份/迁移）都没有真实数据入口 | `lib/ui/data/data_hub_view.dart:29` 只有列表 + 删除；详情页（保护文件）无收藏按钮 | 阶段E |
| 2 | **解码模式 / HDR / 字幕 三处「UI 已摆好、底层没有」** | 2.5-3、2.5-5、2.5-8、2.5-9 | 用户点开「更多」看到选项，点进去是「未接入」，观感是「功能坏了」而不是「没做」 | `lib/ui/player/panels/player_option_sheets.dart:280-300` `_CapabilityRow`；`player_facade.dart:73` 注释明示不伪造 | 阶段E |
| 3 | **直播整块空白（11 条里 10 条尚未实现）** | 2.7-1…2.7-11 | 央视/卫视/EPG 是电视端核心场景，目前只有配置解析 | `lib/config/tvbox_config.dart:270 TvBoxLive` 解析，无 live 视图/EPG | 后续 |
| 4 | **真实 CDN 链路零 L4 证据（含网盘起播）** | 2.10-5、2.10-7、2.10-8、2.6-5 | 需要请求头/token 的源在真机上从未起播成功，403 被当成「源坏了」 | 阶段 C 报告：真机只到 `PLAY probe … status=403` 阻断 | 阶段E |
| 5 | **WebDAV / 云同步无真实服务验证** | 2.11-6、2.11-7 | 代码齐全但零 L4，用户一填真地址就可能全挂 | `test/webdav_client_test.dart` 只有假 adapter | 阶段E |
| 6 | **搜索聚合只到「结果合并」，无跨源去重** | 2.3-3、2.3-6 | 同一部剧 N 个站源各一条，用户要自己挑 | `lib/catvod/aggregate_search_coordinator.dart:196 SearchGroup` | 阶段E |
| 7 | **横屏缺全屏键、未锁定时缺锁定键** | 2.5-11、2.6-9 | 横屏是主场景，缺键只能靠手势猜 | `lib/ui/player/layouts/player_landscape_layout.dart:113、222-250` | 阶段E |
| 8 | **历史无过期 / 无上限** | 2.11-1 | 长期使用后 `watch_history` 无限增长，`load()` 越来越慢 | `lib/providers/history_providers.dart:136` | 阶段E |
| 9 | **订阅无定时刷新** | 2.8-6 相关 | 源地址天天变，用户必须手动点刷新 | `lib/providers/subscription_providers.dart` 无定时器 | 后续 |
| 10 | **失败兜底缺「同名搜索 / 自动换源」** | 2.4-4、2.4-6、2.6-5 | 源挂了只报错，用户得自己回搜索页重搜 | `unified_detail_view.dart` 空态仅文案 | 阶段E |

---

## 七、`待验证` 的判据与用法（GAP-MATRIX-REVIEW-1 校准）

上一版这份矩阵 `待验证 = 0`，理由是「每条都能定性」。该口径被判定过松：`部分实现` 被同时用来表达「缺必要环节」和「只缺真机证据」两种完全不同的处境。本版按 m73024 的标准分开：

| 状态 | 判据（本轮采用） |
|---|---|
| 已完整实现 | 必要实现层完整 **且** 关键行为有充分验证（真机或强协议级证据） |
| 部分实现 | **存在明确未实现的必要环节**（缺代码、缺接线、缺入口） |
| 待验证 | 必要实现层与生产调用链看起来已完整，**只缺真机 / 真实服务 / 真实外部数据证据** |

`待验证` 只在第二位条件（证据）缺、第一位条件（实现）成立时使用；**不把「缺真机证据」无差别套到所有条目上** —— 本轮只动了 12 条，其余 126 条保持原判。

### 7.1 本轮 12 条调整的共同背景

- 阶段 C 的「真机播放页走查」发生在**没有一次成功起播**的会话里（播放器页面只渲染到错误态），因此凡是「效果只能在真实播放中观察」的条目，其原真机证据不成立。
- 阶段 D 的 WebDAV / 网盘 / 二维码三条链都只有 L2（单测）与 L1（代码存在），没有 L4。
- 反过来，`2.9-10 站源代理`（JVM 6 套 440 断言 + 真机 `proxy.state`）、`2.9-12`、`2.8-1/5/6`、`2.3-1/2.3-7`、`2.4-1`、`2.2-6`、`2.1-4`、`2.12-3`、`2.13-4`、`2.10-3`、`2.8-8` 有真机或协议级证据，**保持 `已完整实现`**。

### 7.2 明确「不升级」的条目（复核后仍按缺环节处理）

| 编号 | 现状 | 为什么不给 `待验证` |
|---|---|---|
| 2.10-2 二维码登录 | `只有底层` | `NativeQuarkQrBackend` 有 16 例 MethodChannel 单测，但**全仓 UI 零引用**（`lib/ui/**` 搜不到 `PanQrProvider`），生产链未接通 → 缺的是接线，不是证据 |
| 2.11-2 收藏 | `只有底层` | `favoritesProvider` 只在数据页被读来列表/删除，`toggle()` **无生产调用方** → 缺「加入收藏」入口 |
| 2.11-8 墓碑传播 | `部分实现` | `purgeConfirmed()` / `markSynced()` **无生产调用方**（清理规则写了但没接线），且 `activeDevices` 无处来 → 缺环节 |
| 2.6-2 记录随源迁移 | `部分实现` | 只对「已解析订阅」生效，真机 6 条全 `未匹配`，且 `ambiguous/unmatched` 无逐行确认 UI |
| 2.6-5 / 2.13-2 失败恢复 | `部分实现` | 十类分类 + 预算在，但「换解析器」未实现（只有换线路） |
| 2.11-3 / 2.11-4 / 2.11-9 / 2.11-10 / 2.11-11 | `部分实现` | 分别缺 gzip/轮转/SAF、schema v0、真实库、跨文件原子写、入口集 |

### 7.3 跨条目共性缺口（未变）

1. **L4 整体缺失**：真实 WebDAV（2.11-6）、夸克/阿里真实 CDN（2.10-5、2.10-8）、真实 CDN 的 Range/请求头（2.10-7、2.6-5）、真实扫码（2.10-2）。
2. **L3 整体缺失**：直播（无实现）、收藏增删（无入口）、墓碑跨设备（无第二设备）、字幕/解码/HDR（无底层 API）、弹幕/投屏/PiP（无实现）、改绑与迁移流程（单测过、真机未走）。
3. **D-REPAIR-3 特别声明**：`NativeQuarkQrBackend` 的 16 条单测只证明适配层对 MethodChannel 契约映射正确（L2），**不证明真实二维码登录可用**（L4），且**未接入 UI**。

---

## 八、统计

| 4.1 首页与导航 | 8 | 1 | 4 | 0 | 0 | 2 | 0 | 1 | 0 |
| 4.2 分类 / 列表 / 筛选 | 6 | 1 | 2 | 0 | 1 | 1 | 0 | 0 | 1 |
| 4.3 搜索（含跨源聚合） | 8 | 2 | 3 | 0 | 0 | 2 | 0 | 1 | 0 |
| 4.4 详情 / 线路 / 选集 | 9 | 1 | 1 | 0 | 0 | 6 | 0 | 0 | 1 |
| 4.5 播放器核心 | 18 | 0 | 0 | 3 | 0 | 12 | 0 | 0 | 3 |
| 4.6 播放周边 | 13 | 2 | 2 | 0 | 0 | 6 | 0 | 1 | 2 |
| 4.7 直播 | 11 | 0 | 0 | 0 | 1 | 10 | 0 | 0 | 0 |
| 4.8 订阅与站源导入 | 13 | 5 | 1 | 0 | 0 | 6 | 0 | 0 | 1 |
| 4.9 站源运行时 | 12 | 2 | 3 | 0 | 0 | 6 | 0 | 1 | 0 |
| 4.10 网盘与账号 | 8 | 1 | 2 | 0 | 1 | 1 | 0 | 0 | 3 |
| 4.11 数据 | 11 | 0 | 8 | 0 | 1 | 1 | 0 | 0 | 1 |
| 4.12 设置与工具 | 13 | 1 | 3 | 0 | 2 | 6 | 1 | 0 | 0 |
| 4.13 自动化与智能辅助 | 8 | 1 | 2 | 0 | 0 | 4 | 0 | 1 | 0 |
| **合计** | **138** | **17** | **31** | **3** | **6** | **63** | **1** | **5** | **12** |

---

## 九、自检清单（交付前逐项核对）

| # | 检查项 | 结果 |
|---|---|---|
| 1 | 两份文档完整性（矩阵 13 域 + 播放器审计 6 节） | 见汇报 |
| 2 | 138 条全覆盖（无跳条、无合并、无新增编号） | 见汇报 |
| 3 | 8 状态合计 = 138（校准后：已完整实现 17 / 部分实现 31 / 只有UI 3 / 只有底层 6 / 尚未实现 63 / 存在缺陷 1 / 平台不适用 5 / 待验证 12） | 见 §八 与校准记录 §十 |
| 4 | 两份文档交叉引用一致（42 行；本轮改动 4 行播放器条目的两侧标注） | 见汇报 |
| 5 | `git status` 只剩两份目标文档 | 见汇报 |
| 6 | 原有研究文档未被覆盖（`git diff` 只增两文件） | 见汇报 |
| 7 | 工作区与开工前一致（HEAD `b7e7342`、无业务代码改动） | 见汇报 |


## 十、GAP-MATRIX-REVIEW-1 校准记录（12 条，逐条留痕）

校准标准见 §7。下表每条都给：原状态 → 新状态、实现证据（路径:行）、已有测试、**缺失的那类证据**。没有充分证据的条目一律不升级。

| 编号 | 能力 | 原状态 | 新状态 | 实现证据（代码路径:行） | 已有测试 | 缺失证据 |
|---|---|---|---|---|---|---|
| 2.2-1 | 分类列表 + 分页 | 部分实现 | 待验证 | `_page/_pageCount/_loadMore` 分页链在（`lib/ui/home/home_view.dart:331`、`:335`、`:393-412`、列表 `:710`） | 无分页单测 | L3：真机滑到底触发 `categoryContent(page:2)` 的截图/日志（阶段 A–D 未留证） |
| 2.4-3 | 换源保持同名剧集 | 部分实现 | 待验证 | `LineRanker.pickNext` + `_switchToRanked` 按集名对齐（`lib/ui/player/player_view.dart:364-410`；`lib/catvod/line_ranker.dart:89`） | `test/line_ranker_test.dart` 9 例 | L3/L4：两条**可播**线路切换后集号不变（当前订阅无两条可播线路） |
| 2.5-6 | 倍速（含长按 2×） | 已完整实现 | 待验证 | `player_stage.dart:593-613` 长按；`player_facade.dart` `setPlaybackSpeed` | `test/player_more_panel_test.dart` | L3：真实播放中切 2× 后速率变化（原文引阶段 C 真机不成立：阶段 C 无成功起播） |
| 2.5-7 | 音轨切换 | 部分实现 | 待验证 | `player_tracks.dart:6/41`、`player_track_panel.dart:9` | `test/player_tracks_test.dart` | L3/L4：多音轨媒体切轨后音轨号变化 |
| 2.5-11 | 画面比例 / 缩放 | 已完整实现 | 待验证 | `player_facade.dart:18` `PlayerAspectMode` 四档 + surface 变换 | `test/player_panel_layout_test.dart` | L3：真实画面下四档观感 |
| 2.6-1 | 播放记录 / 续播 | 已完整实现 | 待验证 | `player_view.dart:520-527` `initialPosition` → `player_stage.dart:303-304` `seekTo` → `:637` 回写 | `test/player_episode_logic_test.dart` 等 | L3：从记录页进入播放器并断点续播（真机只验了「记录页可读」） |
| 2.6-3 | 自动下一集 | 已完整实现 | 待验证 | `playback_sequencer.dart:4/21` | `test/player_episode_logic_test.dart` | L3：一集播完自动进下一集（真机从未跑到片尾） |
| 2.8-9 | 订阅地址变更迁移 | 部分实现 | 待验证 | `subscription_providers.dart:305` → `catvod_providers.dart:236` → `subscription_ids.dart` `rebindChecked` | `test/subscription_identity_stability_test.dart` 15 例 | L3：真机走改绑对话框后收藏/历史仍指向同一订阅 |
| 2.10-5 | 云盘流播放 | 部分实现 | 待验证 | `catvod_repository.dart:915`（http 直链快路径）、`:972` `_directMediaContent`、`:986` `_finalizePlayback` | `test/pan_identity_test.dart`、`test/aliyun_pan_test.dart` | L4：夸克扫码后真实 CDN 起播（真机只到 `需要一次夸克网盘授权`） |
| 2.10-7 | 直链 / Range / 反代取流 | 部分实现 | 待验证 | `catvod_repository.dart:986-1030` `_finalizePlayback/_probeMedia`；`media_plan.dart:46/136` | JVM 6 套自检 440 断言（非 flutter test） | L4：真实 CDN 经代理的 206/Content-Range（真机只到 `PLAY probe … 403`） |
| 2.10-8 | Cookie / Authorization 透传 | 部分实现 | 待验证 | `ProxyUrls.mediaUrl(runtime,target,headers)` + `ProxySecurity.ALLOWED_HEADERS` | `test/media_plan_test.dart` | L4：需要 token 的真实源起播成功 |
| 2.11-6 | WebDAV 云同步 | 部分实现 | 待验证 | `webdav_client.dart:127-352`（七方法）、`sync_engine.dart:47-295`（Planner/Retrier/Debouncer/Engine，`ifMatch` 在 `:292-295`） | `test/webdav_client_test.dart` 10 例、`test/sync_engine_test.dart` 13 例（全部假 adapter） | L4：真实 WebDAV 服务八步（无服务，不得写 PASS） |

### 10.1 连带修改

1. 本文件 §3 与 §八 两张统计表、13 条域小计、§2 旧口径对照的「本版」列，全部按新状态重算（合计仍为 **138**）。
2. §五 交叉引用表中 **2.4-3、2.5-6、2.5-7、2.5-11、2.6-1、2.6-3、2.10-7** 的「本矩阵状态」列同步改为 `待验证`（审计侧标注同步）。
3. `docs/MAZHA_PLAYER_UI_COMPLETE_AUDIT.md` 只做最小改动：2.5-6、2.5-11、2.6-1、2.6-3（由「真正可用」→「待真机验证」），2.5-7 与 2.10-7 的措辞同步（2.5-7 原本已标 `待真机验证`，这里只统一文案），以及 §0 速览、§2 表、§3 设置映射、§4 汇总计数与一致性说明；其余章节未改。

### 10.2 最终统计（校准后）

| 状态 | 数量 |
|---|---|
| 已完整实现 | 17 |
| 部分实现 | 31 |
| 只有UI | 3 |
| 只有底层 | 6 |
| 尚未实现 | 63 |
| 存在缺陷 | 1 |
| 平台不适用 | 5 |
| 待验证 | 12 |
| **合计** | **138** |

### 10.3 工作区

- 只改两份 Markdown；`lib/**`、`android/**`、`test/**`、`pubspec.yaml` diff 均为 0。
- 未执行 `git commit`。
