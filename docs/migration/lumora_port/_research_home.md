# Lumora Home 迁移研究：Home / Settings / 自适应

- 任务：`MAZHA-LUMORA-FULL-PORT`，仅研究，不改生产代码。
- 上游：`_refs/Lumora`，commit `a1cc950b90f8d57620d7c3ead579abfd9a32d9d5`，GPL-3.0。
- 下游：`M3CatVod`（MAZHA，Flutter，GPL-3.0）。
- 证据口径：**VERIFIED** = 本轮读到源码/逐行核对；**VISUAL** = 本轮实际打开截图；**DOCUMENTED** = README 或注释说明；**NOT VERIFIED** = 未读到实现或未运行验证。截图为静态素材，不证明动画、状态恢复或真实数据行为。
- 路径缩写：上游文件路径相对 `_refs/Lumora/`；下游路径相对 `M3CatVod/`。行号均针对上述 commit/当前工作树。

## 1. 上游文件地图

| 领域 | 上游文件 | 负责内容 |
|---|---|---|
| Home 载体 | `app/src/main/java/com/fahadali/lumora/ui/home/HomeFragment.kt` | Fragment 生命周期、登录/源状态、行提交、mood 选择、状态保存、刷新 |
| Home 模型 | `app/src/main/java/com/fahadali/lumora/ui/home/HomeRowsModel.kt` | 按 source/kind 构建行、分页加载、行顺序/隐藏、mood 行 |
| Home UI | `app/src/main/java/com/fahadali/lumora/ui/home/HomeScreen.kt` | 单 LazyColumn、hero/item、mood chips、Tonight、行加载/空/错误 |
| 行配置 | `app/src/main/java/com/fahadali/lumora/ui/home/HomeRowPrefs.kt` | 行序、隐藏、海报下标题/评分；按 profile/playlist/page 保存 |
| Hero | `app/src/main/java/com/fahadali/lumora/ui/home/HeroShowcaseHost.kt` | 给 Compose hero 提供尺寸、状态、动作与 cover/pause 事件 |
| Hero UI | `app/src/main/java/com/fahadali/lumora/ui/m3e/components/HeroShowcase.kt` | Hero 卡片、peek 尺寸、自动轮播、宽屏 header |
| 氛围/规则 | `app/src/main/java/com/fahadali/lumora/ui/home/HomeLumenRules.kt` | Now/Tonight/Continue/Mood 区域编排规则 |
| Remote 行 | `app/src/main/java/com/fahadali/lumora/ui/home/HomeRemote.kt` | Tonight/mood-of-moment/Now 计划与文案（仅调用点核对） |
| Mood 数据 | `app/src/main/java/com/fahadali/lumora/data/moods/Mood.kt` | 6 种 mood、key、seed、图标、palette |
| Mood 引擎 | `app/src/main/java/com/fahadali/lumora/data/moods/MoodEngine.kt` | 按 mood 从片库取标题（未逐行审） |
| Mood 组件 | `app/src/main/java/com/fahadali/lumora/ui/m3e/components/MoodChips.kt` | MoodChipsState 与横向选择条 |
| 响应式尺寸 | `app/src/main/java/com/fahadali/lumora/ui/m3e/CineSizes.kt` | 宽度分层、hero 高度、卡片/海报/网格尺寸 |
| 折叠检测 | `app/src/main/java/com/fahadali/lumora/ui/lumen/DeskMetrics.kt` | `UNFOLDED_DP` / `MIN_DESK_DP` / rail 宽度 |
| 外观 prefs | `app/src/main/java/com/fahadali/lumora/ui/lumen/LumoraPrefs.kt` | Living art、glow、breathing、cover home、tab icons |
| Hero 装饰 | `app/src/main/java/com/fahadali/lumora/ui/m3e/components/HeroShowcase.kt` | 3D/peek、光晕、尺寸；与 `HomeScreen.kt` 的 hero alpha 配合 |
| 主壳 | `app/src/main/java/com/fahadali/lumora/ui/main/MainActivity.kt` | 底部 tab、Fragment 创建/恢复、页面切换、覆盖层联动 |
| 设置键 | `app/src/main/java/com/fahadali/lumora/ui/settings/SettingsKeys.kt` | 全部 key/default；`APPEARANCE` 分组 |
| 设置页 | `app/src/main/java/com/fahadali/lumora/ui/settings/SettingsScreen.kt` | 分页、窄/宽两栏、Appearance 控件 |
| 主题 prefs | `app/src/main/java/com/fahadali/lumora/data/ThemePrefs.kt` | SYSTEM/LIGHT/DARK、纯黑、进程级应用与系统 splash 同步 |
| 字体 | `app/src/main/java/com/fahadali/lumora/ui/cine/LumoraFonts.kt` | `lumora`(Roboto Flex) / `google` / `system` |
| 动效策略 | `app/src/main/java/com/fahadali/lumora/ui/lumen/moments/MomentPolicy.kt` | 省电、动画关闭、计量网络等阻断条件 |
| 氛围场 | `app/src/main/java/com/fahadali/lumora/ui/lumen/BreathingField.kt` | 呼吸背景、可见/省电/关闭动画/配置门控 |

## 2. 上游 Home 实际行为（VERIFIED）

### 2.1 行是怎样构建的

`HomeRowsModel` 的入口不是单一固定清单，而是按内容源分支：

- `app/src/main/java/com/fahadali/lumora/ui/home/HomeRowsModel.kt:215` 定义模型；`304-328` 汇总行流：Stremio 走 `stremioRows`，普通 Home 走 `mixedRows`，影视 kind 页走 `kindRows`；统一经过 `HomeRowPrefs.apply`（行序）与 `visible`（隐藏）过滤，再清理空行。
- `HomeRowsModel.kt:415-460` 的 `mixedRows` 顺序：Continue watching (`ROW_RESUME`, WIDE) → For You → My List → More From → Recent (logo) → New Movies/Series → Top Movies/Series → Favorite Live (logo)。具体行是否加入取决于数据是否非空。
- `HomeRowsModel.kt:755-792` 的 `kindRows`：Continue → For You → New → Top → Favorite → 之后每个分类/站点行（`@categories` 延迟块）。
- `HomeRowsModel.kt:498-591` 的 `stremioRows`：Continue → My List → Favorite Live → Because 行 → For You（位于 Continue 后）→ Top 10 → 直播/catalog 行；不同块顺序包含 metadata。
- `HomeRowsModel.kt:969` 定义 `ROW_RESUME = "resume"`；`976` 定义 `ROW_MOOD = "lumora_mood"`。
- 行 UI 由 `HomeScreen.kt:590-604` 的 `itemsIndexed(lead)` + `items(rows.drop(1))` 渲染；首行后插入 `ServicesCard`（`597-600`）。`HomeScreen.kt:575-584` 在 strip 模式且非空时插入 MoodChips 与 Tonight。`HomeScreen.kt:717-724` 固定间距：`ROW_GAP=28`、`FIRST_ROW_GAP=16`、`LAST_ROW_GAP=40`、`FALLBACK_TOP=96`、`NO_HERO_TOP=64`。
- 行级缓存、分页与失败保护在 `HomeRowsModel.kt:826-879`：`ensureLoaded`、`collapsed`、`moodFailed`、`moodWait`。行失败不阻止整页；mood 行可独立退避/重试。

### 2.2 Hero、Continue、Mood、Tonight

**Hero showcase**

- `HomeScreen.kt:536-573`：hero 是 LazyColumn 第一项；`ui.heroShown` 为真时渲染 `HeroShowcase(ui.hero.state, ui.hero.actions)`，否则渲染 wordmark 与顶部留白。hero 随滚动在 `graphicsLayer.alpha` 渐隐（`538-548`），不进入单独 inset 层。
- `HeroShowcaseHost.kt:118` 用 `HeroShowcaseSizes.of(DeskMetrics.widthDp(ctx), screenHDp, NAV_GUESS_DP)` 计算尺寸；`211` 附近把 topInset、header、卡片高度、footer 合成总高度。
- `HeroShowcase.kt:338` 的 peek 是宽度的 6.25%，夹到 `20..64dp`；`340-359` 的 `of()` 用 `CineSizes.heroHeightDp`，宽屏有 `MAX_CARD_DP` 上限及 `headerScale`（宽度达到 `CineSizes.UNFOLDED_MIN_DP` 时）。
- `HeroShowcase.kt:499` `AUTO_MS=8_000L`；`520-521` 说明轮播推进；`702-709` 组合条件要求非 Moments、非 exploring、未 held、未滚动、未下拉等才自动前进，并在 `delay(AUTO_MS)` 后 `animateScrollToItem(currentItem+1, turnSpec)`。
- **VERIFIED 但范围有限**：本轮只逐行确认 HomeScreen 的 hero item/alpha 与 HeroShowcase 尺寸/自动轮播段；hero 的所有手势、3D 变形和完整动画曲线未运行验证（NOT VERIFIED）。

**Continue watching**

- `HomeRowsModel.kt:444 / 541 / 770` 都创建 `ROW_RESUME`，卡片类型为 `HomeCard.Resume(it)`，样式 `RowStyle.WIDE`。
- `HomeFragment.kt:566-573` 的 `classicRows` 保证 mood 行紧跟 Continue（没有 Continue 时置于首位），见 `568` 的 `indexOfFirst { it.key == HomeRowsModel.ROW_RESUME }`。
- Continue 的实际条目来自观看记录/进度（`HomeFragment` 的 resume 数据），不是合成占位；条目非空才构建行。
- MAZHA 已有独立实现可复用：`M3CatVod/lib/providers/history_providers.dart:10-37` 的 `WatchRecord` 包含 `siteKey/vodId/vodName/vodPic/flag/episodeName/episodeUrl/positionMs/durationMs/updatedAt`；`79-80` 的 `progress` 直接由 `positionMs/durationMs` 计算。`M3CatVod/lib/ui/discover/continue_watching_rail.dart:24-37` 直接读 `visibleWatchHistoryProvider`，经 `resumableRecords(...)` 过滤，空列表整块不渲染（`38-40`）。该 rail 目前只在 Discover（`discover_view.dart:585`）出现。

**Mood chips**

- `Mood.kt:13-21`：`TENSE("tense", 0xFF8E2430)`、`COSY("cosy", 0xFFC27C3A)`、`MIND_BENDING("mind", 0xFF3E8A55)`、`LAUGH("laugh", 0xFFD9A520)`、`EPIC("epic", 0xFF2E7D8C)`、`SHORT("short", 0xFFE0707A)`；`24-32` labels；`35-43` glyphs；`50` palette；`57` `Mood.of`。
- `MoodChips.kt:48` 定义 `MoodChipsState`（selected/inset/reveal）；`80-152` 渲染 `LazyRow`，`98-110` 可选 “Pick for me”，`112-150` 每个 mood 是 ToggleButton，选中使用 mood palette accent，contentDescription 为 `lumora_mood_a11y`，再次点击清除选择。
- `HomeRowsModel.kt:800-811` 的 `moodRow` 延迟加载；`814-818` 调 `MoodEngine(...).titles(mood, ...)`；`868-879` 处理失败与退避；`MAZHA` 当前没有 mood 元数据，不能在无数据情况下伪造 mood 内容。
- `HomeFragment.kt:891-907` 只在 Stremio active playlist 等条件下构建 mood 行；标题在 17:00 后可能替换为 Tonight 标题（`HomeLumenRules.kt:198-200`：`hour >= 17 || hour < NIGHT_ENDS_HOUR`）。`910-921` 保存 per-profile mood 并应用到 lumen；`924-927` 滚动到顶部并选取；`941-945` 从 saved state 恢复 mood。

**Tonight / responsive “remote” strip**

- `HomeFragment.kt:531-535`：`remoteWanted()` 仅在 `kind == null && LumoraPrefs.remoteHome(ctx) && pageDp < DeskMetrics.MIN_DESK_DP` 时成立，即窄屏且设置 `COVER_HOME=remote`。
- `HomeFragment.kt:537-538`：`stripWanted()` 为 `kind == null`；`HomeFragment.kt:493-497` 的 `submitShown` 在 remote 时选择 `remoteRows(base)`（Continue 重排、Tonight/Now 等），普通 strip 时选择 `classicRows(base)`。
- `HomeFragment.kt:622-653` 的 `refreshRemote` 负责计划 Tonight、mood of moment、Now 卡片；`HomeScreen.kt:575-583` 渲染 mood + Tonight strip。Tonight 数据算法在 `TonightPlanner`/`HomeRemote`，本轮未逐行审计（NOT VERIFIED）。
- `HomeLumenRules.kt:132-170` 定义 `NowFrom` 与区域取舍规则（Continue/Tonight/Hero/NONE）；区域 Part 顺序在 `147` 起。该规则用来避免 hero、Now、Tonight、Mood 行互相重复。

### 2.3 行序、隐藏和海报标题设置

`HomeRowPrefs.kt` 是 Home 专属持久化层：

- `HomeRowPrefs.kt:28-29`：`KEY_POSTER_TITLES = "home_poster_titles"`，默认 `false`（`43`：`posterTitles`）。设置为 true 时显示现有海报下标题/评分，属于外观呈现切换。
- `HomeRowPrefs.kt:31-35`：块标记 `@cats`（所有分类/catalog 行）、`@live`（Stremio 直播 catalog）；块整体排序/隐藏。
- `HomeRowPrefs.kt:40`：order key `row_order_${playlistId}_$page`；`46-58`：把 key 列表按 `\u001F` 拼接/拆分、去重；空列表删除 key。
- `HomeRowPrefs.kt:62-70`：reset 同时清 order 与 `Settings.hiddenRows`（hidden key 见 `data/Settings.kt:80`：`hidden_rows_${playlistId}_$page`）。
- `HomeRowPrefs.kt:98-116`：`apply` 是纯函数：排序只移动用户点名的槽，未点名的固定行保持默认相对位置；块 token 展开时块内顺序不变。`visible` 按行 key 或块 token 隐藏。
- `HomeRowPrefs.kt:123-148`：`mergeOrder`/`arrange` 保留当前未出现的行，避免某天 Continue 为空或源临时下线时丢失用户排序。
- **关键行为**：行配置是 per playlist/profile + per page 的，不是全应用单例；`HomeRowPrefs` 只属于 Home/Movies/Series 行系统，不能直接照搬成 MAZHA 单例。

### 2.4 设置键、默认值与外观

`SettingsKeys.kt:56-77` 是上游通过代码统一读写的 Appearance 集合（页面上写入默认值的行为由 `ensureDefaults` 解释，见 `SettingsKeys.kt:8-16`）。Home 相关项如下（**VERIFIED**）：

| Key | 默认 | 作用/备注 |
|---|---|---|
| `lumora_theme_mode` (`THEME`) | `"DARK"` | `SettingsKeys.kt:57`；`ThemePrefs.kt:13-17` 枚举 SYSTEM/LIGHT/DARK；实际读取见 `ThemePrefs.kt:42-45`，无值也回至 DARK |
| `lumora_pure_black` (`PURE_BLACK`) | `false` | `SettingsKeys.kt:62`；纯黑 OLED 表面，`ThemePrefs.kt:21-38` |
| `lumora_font` (`FONT`) | `"lumora"` | `SettingsKeys.kt:58`；`LumoraFonts.kt:22-37` 支持 `"lumora"`(Roboto Flex)/`"google"`(Google Sans)/`"system"` |
| `lumora_glow` (`GLOW`) | `true` | `SettingsKeys.kt:59`、`LumoraPrefs.kt:41` |
| `lumora_sounds` (`SOUNDS`) | `false` | `SettingsKeys.kt:60`（由 `SoftSounds.KEY` 间接定义） |
| `lumora_profile_follows` (`PROFILE_FOLLOWS`) | `true` | `SettingsKeys.kt:61`、`LumoraPrefs.kt:22` |
| `lumora_living_art` (`LIVING_ART`) | `true` | `SettingsKeys.kt:63`、`LumoraPrefs.kt:16/38` |
| `lumora_app_colour`（`APP_COLOUR`，由 `AppColour.KEY` 引用） | `"watching"` | `SettingsKeys.kt:64`；`AppColour.kt:20` 定义 `const val KEY = "lumora_app_colour"` |
| `lumora_breathing` (`BREATHING`) | `true` | `SettingsKeys.kt:65`、`LumoraPrefs.kt:17/50`；`BreathingField.kt:49` 注释说明省电/关闭动画/开关等门控 |
| `lumora_trailers` (`TRAILERS`) | `"wifi"` | `SettingsKeys.kt:66`；网络策略值，具体枚举由资源数组提供 |
| `lumora_cover_home` (`COVER_HOME`) | `"classic"` | `SettingsKeys.kt:67`；`LumoraPrefs.kt:26-28/56` 有 `"remote"`/`"classic"`，窄屏 `<600dp` 时 remote 才改变 Home strips |
| `lumora_tonight` (`TONIGHT`) | `true` | `SettingsKeys.kt:68`，`LumoraPrefs.kt:20` |
| `home_poster_titles` (`HOME_POSTER_TITLES`) | `false` | `SettingsKeys.kt:69`、`HomeRowPrefs.kt:28-43`，海报下标题/评分 |
| `lumora_tab_icons` (`TAB_ICONS`) | `"lumora"` | `SettingsKeys.kt:70`、`LumoraPrefs.kt:28` |
| `tab_bar_scroll` (`TAB_BAR_SCROLL`) | `"hide"` | `SettingsKeys.kt:71` |
| `profile_button_position` (`PROFILE_BUTTON`) | `"top"` | `SettingsKeys.kt:73-77`；top avatar 或 bottom FAB |

- `SettingsKeys.kt:57` 用 `ThemePrefs.KEY_MODE` 的 key `"lumora_theme_mode"`，但资源默认是 `"DARK"`；`ThemePrefs.get` 对缺失值也回 DARK（`ThemePrefs.kt:42-45`）。这与 MAZHA 默认 `ThemeMode.system` 不同。
- `ThemePrefs.apply`（`ThemePrefs.kt:57-61`）把纯黑、AppColour、`AppCompatDelegate` 一次应用；`syncSystem`（`63-87`）同步 Android 12+ 的启动 splash 设置。首屏主题的一致性由进程启动时应用保证。
- `SettingsScreen.kt:406-457` 是 Appearance 页实际控件；`SettingsScreen.kt:59-67` 由 `LocalConfiguration.current.screenWidthDp >= DeskMetrics.UNFOLDED_DP` 在 `SettingsTwoPane` 和 `SettingsInPlace` 间选择；`SettingsScreen.kt:61` 是直接宽度判断，`DeskMetrics.UNFOLDED_DP=600`（`DeskMetrics.kt:13`）。这是上游行为，**不是 MAZHA 必须照抄的断点**。
- **未找到**（在本轮读过的 `SettingsKeys.APPEARANCE` 与 `SettingsScreen` 附近）：上游没有 app 级“字体缩放/布局密度”键；字体替换由 `lumora_font` 提供，系统字体缩放由 Android 平台处理。任何关于上游密度的额外结论标记 **NOT VERIFIED**。
- 动效门控：`MomentPolicy.kt:14` 注释明确“非计量网络、省电模式、动画关闭”等条件；`MomentPolicy.kt:78` 列出 `NO_MOTION` 等阻断原因；`BreathingField.kt:49` 注释列省电/关闭动画/呼吸开关/60s 逻辑。Home hero 自动轮播的完整 reduce-motion 检查未在 `HeroShowcase.kt` 本次读取段中确认（**NOT VERIFIED**），不能把 Moments 的政策直接当作 hero 已实现的证明。

### 2.5 状态恢复与导航

- 选中主 tab 保存在 Activity bundle：`MainActivity.kt:1198-1200` `onSaveInstanceState` 写入 `STATE_SECTION`，恢复在 `671`、`684` 的 `restorable(savedSection)` / `select(...)`；`current` 初始 `R.id.nav_home`（`123`）。
- 页面创建：`MainActivity.kt:1730-1740` 根据 nav id 创建 `HomeFragment.newInstance(null|Kind.MOVIE|Kind.SERIES)` 或 Browse/Library/Search 等；`select` 定义在 `1416` 起。Home 是主 tab 的 Fragment，Movies/Series 也复用 HomeFragment。
- 覆盖层联动：`MainActivity.kt:244-245` 把覆盖状态传给 `HomeFragment.setCovered`；Home 的 `covered`/`isHidden` 决定 UI 是否显示、是否暂停 hero/field。相关方法在 `HomeFragment.kt:210-249`、`315-321`。
- Home 自身保存状态：`HomeFragment.kt:2019-2026` 写 hero 当前显示项 URL 和 mood selection（profile + mood key），常量在 `2537-2539`；进入时恢复 hero 与 mood 分别在 `332`、`313`/`941-945`。
- Compose 列表自身使用 `rememberLazyListState()`（`HomeScreen.kt:427`），因此列表滚动状态由 Compose 的 saveable 机制管理；FragmentManager 保留同 tab 实例。MAZHA 使用 `IndexedStack`（见下）来达到类似“切 tab 不重建”的效果。
- Settings 是独立 Activity/page，不是叠在 Home 的弹出层；`SettingsActivity.Page` 与 `SettingsScreen` 由 `SettingsScreen.kt:59` 及 `SettingsKeys` 页分组驱动。Settings 的 `rememberSaveable` 状态在 `SettingsScreen.kt:63/96` 附近（本轮读到方法签名与保存位置，完整 Activity 转场未逐行验证）。

### 2.6 上游加载、空态、错误态

- 加载：`HomeScreen.kt:628-632` 仅在 `!loaded && empty == null && !heroShown && visible && rows.isEmpty()` 时居中显示 `LumoraLoading()`；有行/占位后不再悬浮一个 spinner。
- 空页：`HomeScreen.kt:506-507` 当 `ui.empty != null` 时 `shownRows` 直接为空，不显示永填不满的 skeleton；`633-642` 在整页中央显示 `HomeEmptyState`（icon/title/body/action）。
- 空页原因：`HomeFragment.kt:1560-1570` 处理“没有 playlist”；`1575-1596` 只有本 playlist 行已确定、非仅 mood 行、hero 空且 rows 空时才置 `u.empty`；`1599-1619` 依次给出“最近刷新失败（Retry）”“Stremio 没有 catalog addon（Add addons）”“仅有直播（Open live）”等 action。
- 行全空 fallback：`HomeScreen.kt:605-618` 在 `fallback != null && empty == null && loaded && !heroShown && rows.isEmpty()` 时显示 `HomeEmptyState`；按钮调用 `host.emptyAction`。`HomeFragment.kt:1587-1595` 提前准备该 fallback。
- 刷新/局部错误：`HomeFragment.kt:1779-1780` 刷新出现新 `lastError` 时用 `Hud.show(... retry)` 提示，不清空现有 Home；`HomeRowsModel.kt:826-879` 的行级失败继续保留其他行和 fallback 可能性。
- **结论**：上游把“空页（无任何内容）”“某行暂时为空/失败”“刷新失败”“无源/无 addon/仅直播”分成不同 UI 层；不是统一一个全局错误页。

## 3. MAZHA 当前源码对照（VERIFIED）

### 3.1 Home / Discover / 数据层

- `lib/ui/home/home_view.dart:174-267`：`HomeView` 的 `build` 监听 `subscriptionProvider`、`selectedSiteProvider`、`homeContentProvider`。加载/错误/空通过 `_HomeStatePage`（`270-302`）显示同一沉浸式 header + `ExpressivePageLoading` / `ExpressiveErrorState` / `_NoSubscription` / `NullStatus`。
- `home_view.dart:230-264`：`HomeContent` 的来源是 `homeContentProvider(siteKey)`；出错后通过错误回调微任务尝试 fallback（`239-257`），并将 `expiry`/错误提示、Retry 绑定到重新拉取；没有“行”概念。
- `home_view.dart:304-435`：`_HomeBody` 只有一个 `CustomScrollView`：`VodExploreHeaderSliver` 使用 `fanVodPosters(widget.home.list)`（`328-346`）作为真实推荐海报扇；分类网格按 `crossAxisExtent/272` 算列（`351-363`），每格 `VodExploreCategoryTile`，点击进 `CategoryListView`，传入分类已有 filter（`364-407`）；`categories.isEmpty && list.isEmpty` 时给文本兜底（`415-427`）。
- 由此可知：MAZHA Home 当前是 **站点内容浏览页**（header + 真实分类网格），没有上游意义上的 Home rows、hero 多卡轮播、Continue/Mood/Tonight sections。截图中的海报来自真实 `home.list`，不能把空数组替换成演示数据。
- `lib/catvod/catvod_models.dart:372-381` 的 `HomeContent` 只有 `categories`、`list`、`filters`；`lib/providers/catvod_providers.dart:607-612` 的 `homeContentProvider` 调 repository `home(siteKey)`，20s timeout。没有 mood/tonight/row-state 数据。
- `lib/ui/home/home_view.dart:319-347` 的 “VodExploreHeader” 是当前 hero 的替代物；已有真实数据可支撑后续 hero 的 title/poster/点击，但没有上游的 show/playback-aware hero 数据契约。
- `lib/ui/discover/discover_view.dart:551-585` 的 sections：`_HeroSection`（`554-562`）、scope/filter bars（`566-581`）、`ContinueWatchingRail`（`585`）、metadata-only notice（`586-589`）、candidates（`589-599`）、布局设置入口（`600-617`）。Discover 已有 hero + continue rail，但 Home 没有。
- `lib/ui/discover/` 还包含 `discover_modules.dart`（`18` 的 `DiscoverModuleSection`）、`immersive_hero.dart`、`hero_palette.dart`、`discover_candidates.dart` 等；本轮只审计到 DiscoverView 的 section 组合与 ContinueWatchingRail，Discover 内部各 module/hero 的完整状态机 **NOT VERIFIED**。可复用的是现有真实 provider、rail 与 palette，而不是复制整个 Discover 页面。
- Continue 数据闭环：`lib/ui/discover/continue_watching_rail.dart:24-40` 直接读 `visibleWatchHistoryProvider`，`resumableRecords(limit: maxItems)`；空时不渲染。`lib/providers/history_scope.dart:14-35` 按当前 source 归属，缺省 source 不显示记录以防串源；`history_providers.dart:10-37` 的 `WatchRecord` 是可复用的真实数据模型；`history_providers.dart:79-80` 提供 `progress`。
- 当前 Home 的 loading/error 也采用统一页：`home_view.dart:185-211`（订阅加载/解析失败）、`230-258`（Home 内容加载/错误）、`272-302`（统一 header + 居中状态）；`_HomeBody` 只对双空内容给轻量兜底（`415-427`）。缺失的是上游那种“行级 delay/failure/fallback after settled”分层；若以后加 rows，需要保留现有订阅级错误页，不要用假数据填充。

### 3.2 主题、外观、设置

- `lib/ui/settings/settings_view.dart:6-10`：`SettingsRoute` 直接返回 `const ThemeCenterView()`。MAZHA 当前没有上游的 Settings → Appearance 多页面结构，也没有 Settings 专用 `Page` 路由；设置入口就是“工具·主题”页。
- `lib/ui/theme/theme_center_view.dart:31-37`：`ThemeCenterView` 读 `appearanceProvider`；`35` 起 build；`40-68` 顶部返回/重置；`70` 起 ListView。实际区块：
  - `73` `ThemeLivePreview`；
  - `77-84` 液态玻璃；
  - `87-116` 导航样式与内屏方向；
  - `131-132` 可访问性（色盲模拟/反色）；
  - `136-153` 图标形状；
  - `156-158` 边框/阴影/主屏标题/主题库；
  - `160-172` 切换动画；
  - `176-213` 导航栏排序/显示隐藏；
  - `216-247` 字体选择（`ChoiceMenuTile`）；
  - `250-262` 字体大小 `AppSlider(min: 0.8, max: 1.5, divisions: 14)`；
  - `265-266` 播放诊断。
- `lib/providers/app_providers.dart:37-81` 的 `AppearanceSettings` 默认值：`themeMode = ThemeMode.system`（与上游默认 DARK 不同）、`primaryColor` 可空、`pureBlack=false`、`liquidGlassMode=standard`、`navigationBarStyle=floating`、`tabAnimation=slide`、`textScale=1.0`、`fontFamily=null`、`navMode='vertical'`、`floatNavHorizontal/Vertical=true`、`navOrder=kNavItemIds`、`navHidden=[]`、`discoverOrder=kDiscoverModuleIds`、`discoverHidden=[]`。**没有** Home 行序/隐藏、mood、Tonight、cover-home、海报下标题、海报标题显示等字段。
- `app_providers.dart:529-530` 的 `AppearanceNotifier` 持久化 key 是 `appearance_settings`（不是上游逐 key 的 SharedPreferences 结构）；`734` `setTextScale`，`737` `setFontFamily`，`796` `reset`。这些是目前可复用的外观通知器，但不应直接把 Home prefs 塞进一个不可迁移的大 JSON 之外的地方而不设计 schema/默认值。
- `theme_center_view.dart` 没有 `Home`、`Rows`、`Night/Tonight`、`Cover`、`Art`、`Breathing` 的设置项；`ThemeLivePreview` 是主题预览，不是 Home 的 mood/hero 实时预览（具体内部未逐行读完，**NOT VERIFIED** 细节）。

### 3.3 导航、恢复、响应式/密度

- `lib/ui/shell/app_shell.dart:50-56` tabs = 点播源/发现/记录/搜索/我的；`67-73` 的 `_pages` 是 HomeView/DiscoverView/HistoryView/SearchView/MineView，`IndexedStack` 保活（切换不重建，滚动/选择状态保留）。这与上游 Home/Movies/Series/Library/Search 的 5 个主 tab 不是同一信息架构：MAZHA 的“发现”承接了推荐/continue，`记录` 承接历史，`点播源` 承接 Home。
- `app_shell.dart:75-85` 用 `MethodChannel('m3catvod/fold_probe')` 与 fold probe 事件判断内屏；`91-97` 明确 `IndexedStack` 保活、220ms 页面进入动效；`115-144` 在 metrics/lifecycle 变化时 120ms 防抖刷新折叠快照。`app_shell.dart` 后续 dock/导航适配见 `357-399`（P3/P4 相关，摘要已核对，但本节不将全部行当作 Home 证据）。
- `lib/ui/expressive/expressive_tokens.dart:107-111`：宽度 `>=1000` comfortable、`<400` compact；`134` 起枚举密度；`166-179` reduce motion 的系统/局部 helper。MAZHA 已用内容宽度/窗口约束，不是上游 `CineSizes` 设备阈值复制。
- `docs/design-system/MAZHA_ADAPTIVE_LAYOUT.md:36-38`：结构断点 `<600 bSingle`、`600..999 bTwoPane`、`>=1000 bMultiPane`；`:57` 要求折叠/展开是窗口尺寸变化、不能重建页面状态；`:47` 明确宽+矮不能仅按宽度分级。Home 后续要做 rows/hero 的响应式布局，应以这些规则和 `LayoutBuilder` 实际约束为准，不能照搬上游 `CineSizes` 的 600/839/840 常量或 Fold6 分辨率。
- `docs/design-system/MAZHA_DESIGN_TOKENS.md:3-4` 要求页面禁止未登记裸值；`:106-125` 动效 token 区；`:165-167` CTA/圆角等 token 锚点；`:182-185` 说明 reduced-motion 必须在常驻动画中停帧、字号放大不溢出等。后续任何 Home card/hero 尺寸应先取 token 或登记新增 token。
- 现状的 `Home` 网格列数用 `(width / 272).ceil()`（`home_view.dart:357-360`），是内容驱动但尚未与 MAZHA 文档的结构断点显式对齐；这不是直接上游 comparator 的等价物，属于 MAZHA 现有实现选择。

## 4. 差距矩阵与 Flutter 迁移可行性

| 维度 | 上游 | MAZHA 现状 | 差距 / 可行迁移 |
|---|---|---|---|
| Home 页面骨架 | 单 LazyColumn；hero→strip(mood/tonight)→rows→fallback | 单 CustomScrollView；VodExploreHeader→站源分类网格 | 保留 MAZHA header 与真实数据；把 rows 作为新的 section 容器加入，先插 Continue 行，再接入 editable rows；不能把 Vod 当 show 假模型 |
| Continue | `HomeRowsModel` 的 `ROW_RESUME` + `HomeFragment.classicRows`，真实记录 | Discover 已有 `ContinueWatchingRail`，Home 无 | **最高性价比复用**：把同一个 rail/`resumableRecords` 插到 Home 真实 `home.list` header 之后；空列表绝不渲染；不需要新 store。可抽 `HomeResumeRail` adapter，直接用 `WatchRecord.positionMs/durationMs/vodPic` |
| Hero | 多卡 showcase、8s 自动轮播、peek、gesture/3D、显式 saved URL | `VodExploreHeaderSliver` 的真实海报扇，单 header | 先做数据真实的多卡/单卡 hero，不复制 3D/自动轮播；真实输入可用 `HomeContent.list`（Vod）和 `WatchRecord`（有播放进度）。无足够真实数据时保留 fan header；`HomeContent` 目前没有“hero show”序列 |
| Mood | 6 个 mood + `MoodEngine` + chips + per-profile selected | 无 mood 模型/数据；Discover 有 TMDB/candidates | 需先设计真实、可解释的 mood 映射（如 genre/keyword 来自 TMDB/本地数据），否则不做假推荐；第一阶段只可做“无数据不显示”的 chips 搜索入口（不能伪造 mood 命中） |
| Tonight/Now | `TonightPlanner` + `HomeRemote`，17:00 后文案，计划卡片 | 无 Tonight 数据源 | 依赖真实继续观看/时长/剧集计划，成本高于 Continue；先标为待设计，不能硬编码“47m left”等假值 |
| 行配置 | per playlist/page 的行序、隐藏、块 token、reset | 无 Home row prefs | 迁移语义而非 Kotlin：新增 Flutter `HomePrefs`/provider keyed by `siteKey`（MAZHA 源身份）或现有 selected-site config 生命周期；需定义默认顺序、空行保留位置、reset |
| 海报标题 | `home_poster_titles` 默认 false，控制海报下标题/评分 | 无 Home poster 设置 | 在新增 Home settings 段暴露开关；仅当真实卡片元数据存在时渲染标题，不编评分 |
| 夜间/外观 | `lumora_glow/living_art/breathing/trailers` 等 | 有主题/液态玻璃/导航/动画/字体/字号等丰富外观；缺 Home 语义开关 | 不复制上游所有键；优先补与可见 Home 行为直接相关项（海报标题、Continue、hero 动效）。Mood/Tonight 开关随后按数据能力补 |
| 主题默认 | Dark（`lumora_theme_mode` 缺省 DARK） | ThemeMode.system | 是否对齐默认值属于产品决策；不能静默破坏用户 SYSTEM 设置；建议保留现有默认并在 Home 预览中跟随实际主题 |
| 字体/密度 | `lumora_font` 3 选、系统缩放；未发现 app 级密度 key | 已有 `fontFamily` + `textScale 0.8–1.5`，`textScale` 为全站偏好 | 不增加重复字体设置；Home 新增文本必须使用已登记 token 并响应 `textScale`。上游字体枚举仅作语义参考，不复制资源/家族名 |
| 自适应 | `CineSizes` 三档 + settings `600dp` 两栏 + cover-remote | Shell 已有 fold probe；Home 网格 272dp 动态列；docs 要求 600/1000 结构断点与高度判断 | 用 `LayoutBuilder`/现有折叠探针决定 Home rows 列数、是否显示大 hero；不要根据 displayId/机型/固定外屏尺寸。Settings 若做两栏，按 MAZHA bTwoPane 内容断点验证，不机械抄 upstream 的 width>=600 布尔 |
| 状态恢复 | Activity saved tab + Home saved hero URL/mood + Compose list state | AppShell IndexedStack 保活页面与滚动；ThemeCenter 直接路由；Home 只重建 provider 数据 | 新增 Home rows/hero 的选择、滚动位置和数据缓存要随 site/source 切换保持一致；避免重复上游的 Bundle 生命周期实现，而是用 Riverpod 稳定 provider + PageStorage/ScrollController；源切换时清理错误状态 |
| Loading/empty/error | 页级 empty / 行级 fallback / refresh Hud / 行占位 | 订阅级加载/错误/空页 + 内容级错误 + 空内容文案；无行级状态 | 保留现有订阅/错误页；新增行时分开：加载骨架只在未 settled 且无 error 时显示；行失败保留其他内容；所有行都空且 settled 时显示 fallback；不可把空真实数据替换为 demo |
| Art/ambient | Living art/breathing/glow/hero palette | 已有 Discover `hero_palette.dart`、ThemeLivePreview；Home 可用 fan header | 如做 Home hero，优先复用现有 `HeroPalette`/主题 token 而不是复制 Lumen 渲染；对无 poster 的 Vod 使用中性占位 |

### 最小可行性判断（不写代码）

1. **Continue on Home**：数据链路已完整（WatchRecord + visibleWatchHistoryProvider + resumableRecords），只需 Home 读取并在真实 `home.list` header 后插入，可为空；这是最小且不造假数据的迁移单元。
2. **Home settings 的 poster titles / rows visibility**：只加必要偏好字段与默认值，先只有 Continue 行时也可隐藏/显示；之后逐行扩展。不要先复制 row 排序完整模型。
3. **Hero 多卡**：优先基于真实 `HomeContent.list` 做轮播/卡片，但若点击行为需要详情已有 `openVodDetail`；播放进度/继续观看 hero 只来自真实 WatchRecord。
4. **Mood/Tonight**：数据能力缺口最大，先做研究/接口契约，不在 Home UI 展示假内容。

## 5. 许可与 clean-room 建议

- 上游 `_refs/Lumora` 与 MAZHA 均为 GPL-3.0（任务上下文；文件为本轮证据）。GPL 允许研究、修改和分发，但直接改编/复制受版权保护代码会触发相应源码/许可/署名义务，且必须保留许可证信息。
- 本报告是行为证据与接口比较，不是代码移植。建议 **clean-room 行为重实现**：
  1. 研究阶段只记录行为、数据契约、阈值和 UX 状态（本文件）；
  2. Flutter 实现由 MAZHA 现有 `lib/ui`、`lib/theme`、providers 独立编写，不逐行翻译 Kotlin/Compose，不复制上游 `drawable`、字体文件、字符串/配色常量或动画曲线；
  3. 若未来确实需要复用某个上游工具函数/算法（如 mood 分类），单独列出文件、版权头、GPL 义务和改动，不以“行为参考”掩盖直接复制；
  4. MAZHA 已有 theme、expressive tokens、fold probe 与真实数据链路，优先适配这些基础设施，避免输入 Lumora 品牌名/组件 API。
- 截图仅作为视觉研究，不进入产品资产；任何从截图复刻的布局/配色也要经 MAZHA 设计 token 重新校准。

## 6. 截图证据清单

`_refs/Lumora/docs/screenshots/` 共 10 个文件；README 对应引用见 `_refs/Lumora/README.md:2,19-27,69-70`。本轮实际打开并视觉确认的是 `phone-home.jpg`、`fold-home.jpg`、`phone-movie.jpg`（VISUAL）；其余只记录 README 标注，**视觉未逐一验证（NOT VERIFIED）**。

| 文件 | README 标注 | 能说明什么 | 证据状态 |
|---|---|---|---|
| `header.jpg` | Lumora banner (`README.md:2`) | 品牌字标/主视觉 | DOCUMENTED；未打开 |
| `phone-home.jpg` | Home (`README.md:19`) | 手机 Home：LUMORA 字标+头像、中央大圆角 hero 与两侧 peek、Continue watching 大卡（Resume/勾选/信息）、点指示器、Tense/Cosy/Mind-bending mood chips、Continue watching 横向卡、底部 Home/Movies/Series/Library/Search | **VISUAL**：实际看到并确认上述元素；不能证明自动轮播或动态数据刷新，属于静态截图 |
| `phone-movie.jpg` | Movie page (`README.md:20`) | 影片详情页的沉浸式背板、标题/元信息/Play、动作栏、简介，说明 Home hero 之外还有详情页层级 | **VISUAL**；不是 Home 页面证据 |
| `phone-series.jpg` | Series page (`README.md:21`) | 剧集详情页布局（README 标注） | DOCUMENTED；未打开 |
| `phone-movies.jpg` | Movies (`README.md:22`) | 电影浏览页/分类体验（README 标注） | DOCUMENTED；未打开 |
| `phone-more-like-this.jpg` | More like this (`README.md:25`) | 相似推荐区块的视觉呈现（README 标注） | DOCUMENTED；未打开 |
| `phone-library.jpg` | Library and downloads (`README.md:26`) | Library/下载中心界面（README 标注） | DOCUMENTED；未打开 |
| `phone-addons.jpg` | Stremio addons (`README.md:27`) | addon/catalog 来源管理界面（README 标注） | DOCUMENTED；未打开 |
| `fold-home.jpg` | Home on unfolded Fold (`README.md:69`) | 展开态 Home：左侧竖向导航、宽屏 hero（左侧文字/右侧画面）、两侧 peek、6 个 mood chips、Continue watching 两列卡片；证明 Home 有宽屏重排 | **VISUAL**：实际看到并确认；不证明是 Fold6 真机当前实现，README 只称 unfolded Fold |
| `fold-series.jpg` | Series page on unfolded Fold (`README.md:70`) | 展开态剧集页重排（README 标注） | DOCUMENTED；未打开 |

截图与代码的边界：截图只能证明 README 展示时的视觉快照。上游动态行为以第 2 节源码为据；未运行 App 的动画、真实账号数据或动态布局均不得从截图推断为已验证。

## 7. 优先级 backlog（Home + settings，按最小连贯提交）

### P0 — 数据一致的最小 Home 改造

1. **Home Continue rail（独立 commit）**
   - 目标：把现有真实 Continue 数据展示在 Home，不改 Discover；空列表不渲染。
   - 输入：`WatchRecord` + `visibleWatchHistoryProvider` + `resumableRecords`。
   - 输出：Home header 后一个 `HomeContinueSection`，点击走现有播放入口；支持 `maxItems`；复用/抽取当前 rail 卡片，避免复制数据逻辑。
   - 验收：无历史时不出现空壳；源切换后 provider 过滤正确；进度变化自动刷新；滚动/返回不重建；真实数据截图。
2. **Home section 基础设施 + 状态模型（独立 commit）**
   - 目标：为 Home rows 提供可扩展的 section 列表/顺序/可见性，但首期只接 Continue 与真实 `home.list` 派生项。
   - 内容：`HomeSectionSpec`（key、真实数据源、可选、empty 策略）；`HomeFeedState`（settled/loading/failed/empty）；不引入假数据；保留当前 `VodExploreHeaderSliver` 与分类网格回退。
   - 验收：HomeContent 双空/单空/错误/重试行为不回归；Home 原有订阅页错误仍由 `_HomeStatePage` 处理；analyze + widget tests。

### P1 — Home 视觉层与设置语义

3. **Home 行可见性 + 海报标题偏好（独立 commit）**
   - 对齐上游语义但使用 MAZHA 数据：设置项 `homeShowPosterTitles`（默认 false，仅影响真实卡片标题/元数据）；先用 `New/Continue` 等真实 section，不承诺不存在的行。
   - 持久化：设计 per selected source/site 的 schema，明确默认值与 reset；沿用 `appearance_provider` 的 store 或新建 Home provider，但不要把用户全站主题与 Home 行配置混在一个无版本字段。
   - 验收：开关切换即时；无元数据不渲染假标题；设置可在 `ThemeCenterView` 或新的 Home 设置区被找到；状态恢复/源切换正确。
4. **Home 多卡 hero（数据真实优先，独立 commit）**
   - 只从 `HomeContent.list` 的真实 Vod（以及可选真实 Continue 记录）组卡；无足够数据时不启用；保留现有 fan header 作为空/少数据 fallback。
   - 第一阶段不做 8s 自动轮播或复杂 3D；先验证卡片尺寸、peek、点击详情、标题/按钮可读性、reduce-motion 静态降级。
   - 明确不与 Continue 重复展示同一部作品（需要基于 vodId/siteKey 去重规则）；不要在用户没有观看记录时显示“Resume/47m left”等假字段。
5. **Home 自适应布局（独立 commit）**
   - 使用 `LayoutBuilder` + 当前窗口/折叠状态：单列/双列/宽屏布局；遵守 `MAZHA_ADAPTIVE_LAYOUT.md:36-38,57`，不写死 Fold6 尺寸。
   - 验证三组宽度 + 宽矮场景；测试 `textScale` 80%–150% 不溢出；确保 IndexedStack 保活与源切换状态重置边界。

### P2 — 由数据能力决定的后续

6. **Home row prefs 完整化（行序/隐藏）**：在真实 section 清单稳定后再做 per-site/page 的排序、隐藏、块 token、merge 语义；最小先支持隐藏与 reset，排序后置。
7. **Mood 语义层**：先定义可解释的真实映射（TMDB genres/keywords 或已有数据字段），做空态安全的 chips；未验证的引擎分类不直接搬。若没有可靠数据，保持不显示。
8. **Tonight/Now**：需要真实 WatchRecord/剧集/时长计划和小屏 remote 行为；等 Continue/Hero 稳定后单独设计，不把截图中的静态时长/标题硬编码。
9. **Settings 信息架构（宽屏两栏/独立页）**：当前 `ThemeCenterView` 是单页，先加 Home 区；只有在内容增长到需要时才按 MAZHA bTwoPane 600dp 设计两栏，并优先保留当前 back/reset/实时预览行为。
10. **视觉收尾与动效**：仅在新 Home sections 上使用已登记的 `MAZHA_DESIGN_TOKENS.md` 动效 token；任何 automatic carousel/breathing/art 都必须遵守 reduce-motion、必要时网络/省电策略；逐项真机验证后单独提交。

## 8. 未验证事项（显式清单）

- `HomeRemote.kt`、`TonightPlanner`、`MoodEngine` 的算法细节和完整数据来源：未逐行读完；仅依据调用点和既有注释，相关分类不可作为实现规格。
- `HeroShowcaseHost` 的完整生命周期、全部 peek/手势/3D 变换、reduce-motion 与 power-saver 行为：未运行验证；8s 自动轮播仅局部 VERIFIED。
- `HomeUi`（在 `HomeScreen.kt:202` 定义，不是独立文件）全部字段及加载状态机：未逐行审计；空/加载分支依据 `HomeScreen.kt` 与 `HomeFragment.kt` 可见代码。
- 上游 Settings Activity 的完整转场、所有页面的控件默认值与持久化副作用：仅核对 `SettingsKeys` 与 `SettingsScreen` 相关段；未全部逐页验证。
- 上游没有 app 级“密度/字体缩放”设置：基于 `SettingsKeys.APPEARANCE` 与 `SettingsScreen` 读取范围的结论，不排除其他页面/外部平台 API 行为。
- 除 `phone-home.jpg`、`fold-home.jpg`、`phone-movie.jpg` 外的截图：只有 README 标注，未视觉打开。
- MAZHA `ThemeLivePreview`、Discover hero 全部数据来源、完整 AppShell dock 适配：本轮未全部逐行验证；不要据此直接改生产代码。

## 9. 研究结论

上游 Home 的核心价值不在一组静态卡片，而在“**真实数据驱动的可组合 row 模型 + 行级加载状态 + 显式保存/恢复 + 宽窄屏重排**”。MAZHA 已有更好的当前主题/设置基础（tokens、ThemeCenter、fold probe、真实观看历史与 Discover continue rail），所以最小可靠路径是把已有真实 Continue 数据先接入 Home，再建立真实的 Home section/偏好模型；Mood、Tonight、多卡自动 Hero 在没有可靠数据或动效验收前不应堆叠成假界面。任何后续代码都应独立写 Flutter，不复制上游 Kotlin 实现，且新增 Home UI 必须同步遵守 MAZHA 设计 token、自适应断点与 reduce-motion 规则。
