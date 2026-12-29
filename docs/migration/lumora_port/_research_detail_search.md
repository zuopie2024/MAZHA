# Lumora → MAZHA 迁移研究详报：Details 与 Search

- 角色：证据研究（只读，未修改任何生产代码）。
- 日期：2026-12-29。
- 工作根：`D:\Programs\DeepSeek Harness\ANDMD3`。
- 上游：`_refs/Lumora`，commit `a1cc950b90f8d57620d7c3ead579abfd9a32d9d5`（GPL-3.0）。
- MAZHA：`M3CatVod`，研究时 HEAD `76284841aefe812a723a847158e9745dbc249e37`（GPL-3.0）。
- 路径约定：上游路径相对 `_refs/Lumora/`（源码根 `app/src/main/java/com/fahadali/lumora/`，TV flavor 在 `app/src/tv/java/com/fahadali/lumora/tv/`）；MAZHA 路径相对 `M3CatVod/`。行号来自实际文件读取/精确 grep，均为 1-based。

## 0. 摘要

Lumora 的 Details 是「Activity 持有状态机 + 纯 Compose 展示」：`DetailsUi`（可观察状态）→ `DetailsScreen`（行模型 `PageRow`）→ `DetailsActivity`（数据、动作、持久化、fold 就地处理）。关键体验点：Hero 的 Logo 裁剪与标题模式、滚动驱动的分割按钮与操作排（含溢出菜单）、按实际溢出测量的简介展开、单集进度/已看/剧集下载/提醒、剧集查找与季筛选、关联推荐四态、Quick Look 预览面板、以及演员 → 作品年表的人名面板。TV flavor 另有独立的焦点/横向行 Details。

Lumora 的 Search 是「单 Activity + Fragment 级关键词状态 + 搜索弹层」：输入在 `SearchPill`（250ms 防抖在 Fragment 侧，`SearchFragment.kt:577-579`），结果分 live 列表与海报网格两套 paging，过滤器只用「类型 chip + 年代 + 类型（genre）」，另有心情（mood）、人名、链接输入、最近频道与最近搜索（8 条，可单删）。`SearchScreen.kt:36-37` 明确说明折叠重排会重建两者，状态靠 saved state + `rememberSaveable` 恢复。

MAZHA 当前 Details（`lib/ui/detail/unified_detail_view.dart`，3179 行）与 Search（`lib/ui/search/search_view.dart`，1815 行）已有自研实现，但与上游是不同数据域：MAZHA 为 CatVod 聚合源 + TMDB 补全（含聚合会话/分组/token 失效判定），上游为 Stremio addon / IPTV。最值得补的能力：Details 的已看/进度体系、人名年表面板、Quick Look、真正的宽屏双栏与剧集查找；Search 的单条最近搜索删除、宽屏列数/骨架、人名结果与状态恢复。

## 1. 上游 Details 证据

### 1.1 文件与符号地图

| 文件（相对 `ui/details/`）| 关键符号（行） |
|---|---|
| `DetailsActivity.kt`（2545 行）| `class DetailsActivity` L102；`onCreate` L205；`onConfigurationChanged` L381；`onSaveInstanceState` L395；`load()` L645；`showLoadError` L691；`followRefresh` L755；`showStremioEpisodes` L775；`onToggleList` L1096；`onToggleWatched` L1105；`onTrailer` L1146；`onTrailerCard` L1151；`onShare` L1155；`onDownload` L1161；`onPlay` L1168；`onPlayLong` L1182（菜单 `choose_source`）；`onPickSource` L1187；`onNotify` L1770；`onPerson` L2132；`startRelated` L2189；`onRelatedRetry` L2211；`askRelated` L2216；`onPoster` L2336；`onPosterLong` L2345；`maybeApplyScroll` L2374 |
| `DetailsScreen.kt`（>2428 行）| `sealed interface PageRow` L209；`episodeRows` L247；`RowLabels` L261；`PageMetrics` L264（`wide` L266）；`DetailsScreen` L317；`pageRows` L657；`pageItems` L721；`TopBar` L769；`Hero` L1054；`rememberTrimmedLogo` L1242；`LogoTrim` L1264；`visibleBounds` L1288；`TitleBlock` L1369；`PlayBlock` L1494；`PlayFace` L1606；`longPressFirst` L1616；`Action` L1633；`ActionGroup` L1655；`ActionRow` L1733；`ActionButton` L1803；`ActionFace` L1847；`fitActions` L1877；`ActionWidths` L1917；`NotifyCard` L1963；`Synopsis` L1990；`LeadBlock` L2041；`LeadFacts` L2076；`ErrorBlock` L2115；`SectionHeader` L2136；`SeasonChips` L2266；`FindField` L2318；`SectionTitle` L2357；`AnchorMenu` L2380；`combinedClickableCompat` L2416；常量 `BAR_DP` L2419、`PLOT_LINES=3` L2420、`LIGHT_CORNER` L2421、`WIDE_ART_RAMP` L2424、`ART_FOOT_FADE` L2426、`ART_ALIGNMENT` L2428、`WIDE_PLOT_LINES=5` L2107 |
| `DetailsUi.kt`（294 行）| `@Stable class DetailsUi` L33：`list` L35、`snackbar` L36、`title` L42、`series` L43、`backdrop` L45、`posterCover` L50、`poster` L51、`titleMode` L52、`logo` L53、`metaLine` L56、`imdb` L58、`callout` L59、`playLabel` L62、`playShown` L64、`pickable` L66、`where` L67、`actionsShown` L72、`favorite` L73、`showWatched` L74、`watchedOn` L75、`trailer` L76、`playsOn` L78、`showDownload` L79、`download` L80、`showShare` L81、`showAny` L83、`notifyShown` L86、`notifyOn` L87、`plot` L90、`plotExpanded` L91、`loading` L92、`error` L93、`sections` L96、`section` L97、`seasons` L101、`seasonIndex` L102、`episodes` L104、`findShown` L105、`query` L106、`noMatch` L107、`progress` L108、`watchedKeys` L109、`downloads` L110、`hideSpoilers` L113、`playTarget` L115、`expandedPlots` L117、`cast` L120、`peopleTappable` L121、`crew` L122、`facts` L123、`genres` L124、`trailers` L125、`filmSeries` L132、`seriesParts` L135、`related` L138、`ticksVersion` L142；`TitleMode` L174；`DetailsSection` L176；`DownloadFace` L196；`RelatedView` L226-233（Loading/Shown/Empty/Failed(retry)）；`DetailsHost` L259-294（onPlay L260、onPlayLong、onPickSource、onToggleList、onToggleWatched、onTrailer、onDownload、onShare、onAnyEpisode、onNotify L273、onPoster L287、onPosterLong L288、onPerson L291、onRelatedRetry 等）|
| `DetailsContent.kt`（747 行）| `EpisodeRow` L117；`EpisodeCard` L136（watched `ui.watchedKeys` L139、progress L140、upcoming L141、spoiler L142、next=playTarget L145、bell L159、长按+触感 L175-183、animateContentSize L188、Still L192、EpisodeDownload L226、EpisodePlot L228-229）；`EpisodePlot` L235（`EPISODE_PLOT_LINES=3`）；`Still` L257（进度条/已看勾/发光线）；`EpisodeDownload` L363（DONE/QUEUED/PAUSED/RUNNING/FAILED）；`PosterGridRow` L401；`RelatedPoster` L422；`TitlePoster` L447；`RelatedNote` L486；`CastRow` L523；`FactItem` L607；`TrailerRowView` L633；`GenreChips` L705；`MoreFromRowView` L729；常量 L741-747（`POSTER_GAP_DP=10`、`CAST_PHOTO_DP=72`、`CAST_COLUMN_DP=92`、`MORE_FROM_TILE_DP=116`、`DEAD_W=120`、`DEAD_H=90`）|
| `EpisodeRows.kt` | `object EpisodeRows` L9；`needsFind` L16；`TWO_COLUMNS_DP=360` L23；`SIDE_PLOT_DP=560` L29；`columns` L36；`plotBelow` L39；`minutes` L62；`runtimeSecs` L81；`find` L93；`spoilerHidden` L114；`STATE_ORDER` L117；`byKey` L126；`season()` L139；`pillGenres` L157 |
| `PersonSheet.kt` | `enum PersonRole` L82（CAST/DIRECTOR/WRITER）；`object PersonSheet` L100；`show(activity, playlistId, name, role, photo, excludeKey)` L109；`PersonState` L119；`PersonContent` L127-305（`titlesWith(...)` L151；角色标题 Directed/Written/Starring；头像 96dp；Empty/Failed + Try again；`PersonRows.rows` 行提供器）|
| `QuickLookSheet.kt` | `object QuickLookSheet` L125；`show(activity: AppCompatActivity, playlistId: Long, preview: MetaPreview, from: View?)` L131（`ComposeSheet.show` L139 + `LocalLumoraGlow` L140）；`QuickLookContent` L148（`observeContinueWatchingAll` L171-187；`myList` L200-208；backdrops L212-215；logos L216-219；播放行 L326-383：`S1·E3`/Resume/Episodes/Play，`Navigator.resume`/`playTitle`/`open`；故事 L387-395；`Details & more ›` L397-407；`rememberFirstArt` L432；`episodeLabel` L413-418）|
| `RelatedSection.kt` | `object RelatedSection` L21；`Pick` L26；`LIMIT=12` L29；`MIN_ITEMS=3` L31；`stremioPicks(app, playlistId, meta, retry)` L42-56（缓存 ≥3 否则 `engine.forTitleResult(..., LIMIT, metered, retry)`，失败→null，take LIMIT）；`groupPicks` L59-64（IPTV 同组）；`line(m)` L71-75（"year · genre"）|
| `TrailerRow.kt` | `thumbUrl(id)` L26（`i.ytimg.com/vi/{id}/hqdefault.jpg`）；`TrailerTitles` L28（6s 超时、256 条 LRU、Semaphore(2)、oEmbed）；`TrailerLabels` L58-94（`parseOembed` L64、`clean` L80 去片名与分隔符）|
| `DownloadFaceRules.kt` | 供 `ActionFace`（`DetailsScreen.kt` 约 L1679-1700）与 `EpisodeDownload` 用的下载状态→图标/文案规则；`DetailsUi.DownloadFace` L196 |

TV / 大屏配套（`app/src/tv/java/com/fahadali/lumora/tv/`）：`TvDetailsSection.kt`（`TvDetailsSection` L37，横向焦点行、`Item` L50、`CardAdapter` L116-125）；`TvPeek.kt`（`object TvPeek` L27，`fill` L32-66，`readyLine` L69-89，`play` L95-108）；`TvDetailsActivity.kt`（`class TvDetailsActivity` L74，信息/演职员列 L216-232，`episodesSection` L235-285，焦点/吸附 L296-400，`load` L421，`setupSeasons` L573-625，`selectSeason` L629-642，`showButtons` L765，`dispatchKeyEvent` L970，`onSaveInstanceState` L985）。

### 1.2 各能力要点（上游）

- **Hero / backdrop / poster / title / meta**：`Hero`（`DetailsScreen.kt:1054`）内 backdrop 上叠 poster Cover、`Crossfade`、底部/侧向 scrim（L1182-1218）、随滚动视差（约 L1099-1102）；亮暗两套角落色 `heroFootPad`（L1322）与渐变。Logo 走 `rememberTrimmedLogo`（L1242-1320），从 bitmap 可见像素裁剪（`LogoTrim` L1264、`visibleBounds` L1288、`LOGO_ALPHA_MIN=16` L1319）避免黑边。`TitleBlock`（L1369-1489）有 `Crossfade` 的 `TitleMode` LOGO/TEXT/HELD（L1393-1444）、标题 `displaySmall` 最多 3 行、`metaLine`（L1449-1457）、IMDb 黄色徽章（L1458-1487）、`callout` 状态药丸（L1382-1391）。
- **Play / 选中行**：`PlayBlock`（L1494-1603）高 64dp；有源可选时 `SplitButton`（主播放 + 尾部选源，L1510-1549），长按触发 `onPlayLong`（`longPressFirst` L1616）；有续播进度时显示 `LinearWavyProgressIndicator` + "Start over" 文本按钮（L1572-1599）。`onPlay` L1168-1179；`onPickSource` L1187 → `ResumeChoice.chooseFromList`。
- **操作排（list/favorite/watched/trailer/download/share、Play-on）**：`ActionGroup`（L1655-1722）以 `Action` 列表动态组合：`list`、`watched`、`tv`（`playsOn`）、`trailer`（L1675）、`download`（`DownloadFaceRules` 状态）、`any`（无季选择时直接异步续播）、`share`；高度 68dp，`AnimatedVisibility(actionsShown)` L1718。`ActionRow`（L1733-1798）先按宽度测量（`ActionWidths` L1917：MIN_SP 10 / STEP_SP 0.5）能放下几个，其余按优先级（share/any/trailer/watched/list/download）收入 "more" 菜单。`ToggleButton`（L1803）带 `ActionFace`（L1847）图标/下载环。
- **Watch / 专注**：`NotifyCard`（L1963-1985）`SettingsSwitch` 行，点击 → `host.onNotify(!ui.notifyOn)`（L1980）；`showWatched`/`watchedOn` 在 `DetailsUi` L74-75；`onToggleWatched` L1105-1109（仅电影 `updateWatchedAction` L1091-1094）。单集已看/进度/下一集高亮/铃铛在 `EpisodeCard`（L136-232）与 `Still` L257-359；`hideSpoilers` 全局设置 `readSpoilerSetting`（`DetailsActivity` L263）。
- **简介展开**：`Synopsis`（L1990-2031）：先 `TextMeasurer` 实测是否溢出（L2004-2007）再决定是否显示 More/Less；`PLOT_LINES=3`（L2420）；点击文字本体或按钮切换（L2016-2027，`combinedClickableCompat` L2416）；`animateContentSize` L1997；`plotExpanded` 与 `expandedPlots`（按作品 key）在 `DetailsUi` L91/L117，并在 `onSaveInstanceState`（L397）持久化；宽屏 `LeadBlock` 里用 `WIDE_PLOT_LINES=5`（`DetailsScreen.kt:2065`）。
- **Cast / person 面板**：`CastRow`（`DetailsContent.kt:523-603`）横向 LazyRow，照片 72dp、列宽 92dp、名字 + character，只有 `peopleTappable` 才可点 → `onPerson`（`DetailsActivity.kt:2132`）→ `PersonSheet.show(...)`（`PersonSheet.kt:109`），面板按 `PersonRole` 展示 Directed/Written/Starring 的作品网格，可再点开海报（`PosterMenu` L306），并带 Empty/Failed + Try again；`FactItem`（L607-628）让导演/编剧事实行在有名字时可点，多名字给菜单（L2128-2129）。人物检索数据来自 `titlesWith`（L151，`PersonRows.rows`）。
- **Seasons / episodes**：`SectionHeader`（`DetailsScreen.kt:2136-2243`）呈现 `DetailsSection` 选项卡（EPISODES/DETAILS/MORE；单节时为普通标题），`SeasonChips`（L2266-2313，LazyRow，"Any episode" 首项，自动滚到当前季 L2273-2277，长按 `onSeasonLong`），`FindField`（L2318-2348，圆角输入框，前 Search 后 Close 清空，IME 搜索并清焦点）。`episodeRows`（L247）按 `EpisodeRows.columns`（360dp 两列）与 `plotBelow`（560dp 下文在卡片下方）切行；`EpisodeCard`（L136-232）内：已看/进度/未播/剧透遮挡/下一集、集标题、时长、「now」药丸、铃铛；`EpisodePlot`（L235）；`Still`（L257）；下载 `EpisodeDownload`（L363）。`DetailsActivity.showStremioEpisodes`（L775-802）排序（season 0 最后、按集）、`selectSeasonTab`、`showSeason`；`loadStremio` L705-752、`loadMovie` L500。
- **Related / 推荐**：`RelatedSection.stremioPicks`（`RelatedSection.kt:42-56`）同分组缓存 + `engine.forTitleResult`（`LIMIT=12`、失败返回 null），IPTV 走同组 `groupPicks`（L59-64）；`DetailsActivity.startRelated`（L2189-2204）用 `retry` 参数，`askRelated`（L2216-2229）设置 Loading / retry；`RelatedView`（`DetailsUi.kt:226-233`）四态 → `RelatedNote`（`DetailsContent.kt:486-512`：Loading/失败重试/空文本，最小高度 200）与 `PosterGridRow`（L401）；`RelatedPoster`（L422）点击 `quickLook=true` 时开 Quick Look，长按进 `RelatedPoster` 菜单。
- **Quick Look**：`DetailsActivity.onPoster`（L2336-2340）在 `quickLook && preview != null` 时 `QuickLookSheet.show(...)`；`QuickLookSheet`（L125-439）是 Compose 弹层：16:9 卡片、主 backdrop（L282）+ 模糊洗色（Android 12+ L279-281）+ `Crossfade`；logo（L296-310）、kind·year（L311-317）、IMDb 徽章（L318-324）；播放行（L326-383）根据续播状态显示 `S1·E3`/Resume/Episodes/Play；加列表（`FilledTonalIconToggleButton` L359-382）带 Undo snackbar；3 行故事（L387-395）；`Details & more ›` 入口（L397-407）→ `Navigator.open` + 关弹层。
- **Error / loading / empty**：`PageRow.Loading` / `PageRow.Error`（L209-240 枚举），`ErrorBlock`（L2115-2131）文案 + 重试 `FilledTonalButton`；`DetailsActivity.showLoadError`（L691）区分连接/提供方；`showEpisodesNote`（L695）剧集加载失败提示；`ui.snack()`（`DetailsUi.kt:156-167`）统一 snackbar；`RelatedNote` 有四态；`episodeStrip`/`episodeActions` 在无集时不渲染。
- **手势与滚动**：`LazyColumn` 使用 `ui.list`（`DetailsScreen.kt:517`）；顶栏 `TopBar`（L769）由滚动比例驱动 `fill/lift`（L355-365、L877）；`section` 落地与自动滚动机制 L389-490（`SectionLanding` L928）；保存 `STATE_LIST_INDEX` / `STATE_LIST_OFFSET`（L400-401），恢复于 `maybeApplyScroll`（L2374-2382，另有 L176/2374 注释）；`AnchorMenu`（L2380）锚定菜单；长按（`onSeasonLong` L1551、`onEpisodeLong` L1590）与 `onEpisodeDownload` L1625；`combinedClickableCompat`（L2416）。
- **动效**：Hero 入场 `rise` 动画（L1062-1068，一次性）；视差（约 L1099）；backdrop↔poster `Crossfade`（L1156-1178）；`AnimatedVisibility` 操作排（L1718）；简介 `animateContentSize`（L1997）；`EpisodeCard` `animateContentSize`（L188）；标题模式 `Crossfade`（L1393）；触感（`Haptics`，如 L175-183）。
- **自适应 / 折叠**：`PageMetrics`（L264-308）：`wide = widthDp >= CineSizes.UNFOLDED_MIN_DP`（L266；`app/src/main/java/com/fahadali/lumora/ui/cine/CineSizes.kt:26`，值 600）；`episodeColumns` L294、`plotBelow` L295、`gridSpec` L298；宽屏走 `LeadBlock`（L2041-2071：播放/操作/提醒列 + 简介，`LeadFacts` L2076），`WIDE_PLOT_LINES=5`。`DetailsActivity.onConfigurationChanged`（L381-393）就地处理折叠/旋转（不重建），`AndroidManifest.xml:107-109` 为 DetailsActivity 声明 `configChanges`，注释说明就地原因（保留滚动/Xtream 状态）。TV flavor 独立布局与焦点引擎（见 1.1 TV 段）。
- **状态持久化**：`onSaveInstanceState`（L395-404）存 `STATE_EXPANDED`、`STATE_SEASON`、`STATE_SECTION`、`STATE_LIST_INDEX`、`STATE_LIST_OFFSET`、`STATE_PLOT`；折后恢复（`DetailsActivity` L216-217 等）。

## 2. 上游 Search 证据

### 2.1 文件与符号地图

| 文件 | 关键符号（行） |
|---|---|
| `ui/common/SearchPill.kt` | `class SearchPill` L77；文本状态 L125；`State` L130；`isOpen` L169；`setLift` L234；`setQuery` L244-247；`query` L250；`open` L273；`stand` L300；`peek` L311；`leave` L320；`gone` L329；`focus` L345；`rest` L350；`close` L357；`pass` L380-383；`lead` L386-392；`Bar` L394-529；`InputField` L492-526（`onSearch={hideKeyboard()}` L494，placeholder L502，leadingIcon back/search L503-509，trailing 清空 L511-520 + 麦克风 L522-524）；`voiceAvailable` L531；`speak` L536；`listen` L541；`hideKeyboard` L560 |
| `ui/search/SearchFragment.kt`（2943 行）| `kinds = [LIVE, MOVIE, SERIES]` L184-185；`findPerson` 使用点 L1290 / `personCardFor` L1305；`RecentChannels` 最近 live 频道 L1414；类型 tabs `applySourceTabs` L2068-2083；自动选 tab L2096-2141；`onPickType` L2411；`onSaveInstanceState` L480-497；`onCreateView` L503-522；恢复 L531-547、过滤面板 L558-560；防抖流 L577-579；引导查询流 L599-606；列表分页流 L609-625；海报分页流 L626-630；计数 L632-642；blocks L644-652；collect L654-735（清空 query 重置过滤器 L723-733）；`postersFor` L738-765；常量 L2833-2870：`DEBOUNCE_MS=250L` L2833、`RECENT_CHANNELS=12` L2848、`FACTS_MAX=2000` L2851、`GUIDE_WAIT_MS=600L` L2861、`KEY_FILTER_PID/Q/KIND` L2862-2864、`KEY_KIND` L2865、`KEY_QUERY` L2866、`KEY_USER_KIND` L2867、`KEY_GENRE` L2868、`KEY_DECADE` L2869、`KEY_MOOD` L2870 |
| `ui/search/SearchScreen.kt`（1296 行）| 折叠重建两者（注释）L36-37；`SearchMetrics` L158-168（`grid = posterGridSpec(widthDp, CineSizes.insetDp(widthDp))`；cover 3 列 / unfolded 5 列）；`SearchScreen` L190；`rememberSearchSeed` L208；`SearchPage` L275；`ReportOwnTitle` L451；`FilterRow` L464（type `DropChip` L479；`ChoiceSheet` L560，注释 L491 说明 open 状态用 `rememberSaveable` 跨折叠存活）；`Results` L642-660（`ui.listShown` → `LiveList` L648 / `PosterGrid` L651 / 骨架 L653）；`LiveList` L702；`ChannelItem` L723；`OnNowBlock` L759；`ProgrammeItem` L775；`PosterGrid` L803-830（`FittedPosterGridBox` L820、`GridCells.Fixed(grid.columns)` L824、人物项 `maxLineSpan` L833）；`Skeleton` L850；`MoodBlock` L865-884；`EmptyBlock` L892-907；`IdleColumn` L920-1000（recents 头 L952-966、`itemsIndexed(recents)` L964、最近频道 L983-986）；`RecentItem` L992-1010（尾部 close 单删 L1000）；`PopularRow` L1017 / `PopularTile` L1044；`GenreChips` L1075；`RecentChannels` L1095；`LinkBlock` L1121；`BackupDialog` L1147；`SectionHeader` L1169-1170；`TileMenuHost` L1206 |
| `ui/search/SearchUi.kt`（366 行）| `class SearchUi` L40：rows/posters/moodPosters L42-45；`listShown/gridShown` L48-49、`gridDim` L50、`skeleton` L97、`empty` L98、`idleShown` L99、`moodShown` L101、`link` L103、`person` L106、`onNow` L107、`progress` L88、`filtersShown` L83、`typeChip/genreChip/yearChip` L84-87；`PagedRows` L152-202（`AsyncPagingDataDiffer`：`get/peek/submitData/loadStateFlow/refresh`）；`ChipOption` L206、`ChipModel` L214、`EmptyModel` L230、`IdleModel` L247、`PersonCard` L284、`OnNow` L296、`LinkCard` L304；`SearchHost` L334-366 |
| `ui/search/SearchRules.kt` | `isQuery` L43（trim 长度 ≥2、fold 非空、非链接）；`guideQuery` L46（≥ `GUIDE_MIN` 非空格字符）；`findPerson` L126-163；`enum Mode { IDLE, MOOD, TYPING, LINK }` L174；`enum Show { LOADING, GRID, EMPTY, ERROR }` L177；`show(loading, failed, count)` L224-228；角色判定 L159-163 |
| `ui/search/SearchFilters.kt`（133 行）| `object SearchFilters` L22；`OLDER="older"` L25；`FIRST_DECADE=1990` L28；`Facts` L31；`Option` L34；`YEAR` 正则 L37；`yearOf` L43-47（4 位 1870..2199）；`decadeOf` L53-56（首年；早于 1990 → older）；`decadeStart` L59-60；`canonical` L67-71（GenreCatalogs 别名归一）；`genreOptions` L79-98（计数降序 + 名称；选中项即使 0 也在列）；`decadeOptions` L104-114（新→旧，older 最后，选中项保留 0 计数）；`apply` L121-128（genre/decade 未知条目不通过；无筛选全保留）；`matchesGenre` L131-132 |
| `ui/search/RecentSearches.kt` | `class RecentSearches` L10；prefs keys（stremio/iptv 分轨）L12；`list` L14-15；`add` L17-22（长度 ≥2、幂等大小写去重、最新在前）；`remove` L24-25；`clear` L27；`MAX=8` L30 |
| `ui/search/SearchParts.kt` | `SearchPoster` L83；`PersonCardView` L129-185（`host.onPerson` L145 / `onPersonFilter` L180）；`rememberBarHider` L302 |
| `ui/search/SearchLinks.kt` | 链接识别（addon/manifest 解析）L64 `addonOf` |
| `data/SearchText.kt` | 折叠/去音标等文本归一（`SearchText.fold` 在 `SearchRules.kt:43/46` 使用）|
| `ui/main/MainActivity.kt` | `searchQuery = MutableStateFlow("")` L121；`searchPill` 字段 L135；构造 L593-601（`onQuery { searchQuery.value = it }`、`onBack { searchQuery.value = "" }` L595-598）；恢复弹层与查询 L1169-1175；`onSaveInstanceState` L1207-1210（`STATE_SEARCH` / `STATE_QUERY=searchPill.query` / `STATE_TYPING`）；`onStop` rest L1237；离开搜索页关闭并清 query L1448-1453；`searchFor` L1990-1992；`startSearch` L1995-2013；`setHint` L2016；常量 `STATE_SEARCH="search_open"` L2127、`STATE_QUERY="search_query"` L2128 |
| TV flavor | `app/src/tv/java/com/fahadali/lumora/tv/TvSearchPage.kt`（TV 搜索页，577 行，未逐行展开）|

`AndroidManifest.xml:40-48`：`MainActivity` 未声明 `configChanges`（折叠/旋转会重建 Activity，SearchFragment 用 saved state + `SearchScreen` 用 `rememberSaveable`/seed 恢复，`SearchScreen.kt:36-37`、`SearchFragment.kt:480-497/531-560`）。

### 2.2 输入 / 防抖 / 提交
- 输入框在 `SearchPill`：`setQuery`（L244-247）设文本，`onSearch` 隐藏键盘（L494），trailing 清空图标（L511-520）与可选语音（L521-524）；`lead`（L386-392）切换 back/search 图标。
- 关键词真源是 `MainActivity.searchQuery`（L121）；`SearchFragment` 在 view scope 做 `debounce(DEBOUNCE_MS).map { trim() }.distinctUntilChanged().stateIn(...)`（L577-579，`DEBOUNCE_MS=250L` L2833）。查询流由 `activePlaylist + typed + retry` 组合（L583-597）；`retry` 是 `MutableStateFlow`（L286-302）驱动重试。
- 提交：`MainActivity.startSearch(typing, fromUser)`（L1995-2013）、`searchFor`（L1990-1992）；`SearchPill` 的 `open/stand/peek/leave/gone` 控制弹层阶段（L273-329）。

### 2.3 建议 / 最近搜索管理
- 无输入联想的网络建议接口（`SearchFragment` 中无 suggest 标识）；空闲态（`ui.idleShown`）由 `IdleColumn`（`SearchScreen.kt:920-1000`）给出：最近搜索（`RecentItem` L992-1010，尾部 × 单删 L1000、标题头清空 L952-966）、热门/推荐（`PopularRow` L1017、`PopularTile` L1044）、`GenreChips` L1075、`RecentChannels` L1095（`RECENT_CHANNELS=12`，`SearchFragment.kt:1414`）、`LinkBlock` L1121。
- `RecentSearches`：每轨最多 8 条，`add`（L17-22）做长度门与大小写不敏感去重，`remove`（L24-25）、`clear`（L27）。

### 2.4 过滤器（年/年代/类型）
- 只有三类结果过滤器：**类型 chip**（Live/Movie/Series，`SearchFragment.kt:184-185`；`applySourceTabs` L2068-2083 会在源不支持 live 时隐藏 LIVE 并回退到其他 tab；`onPickType` L2411；`userPickedTab` L393）→ `SearchScreen.FilterRow` 的 `DropChip`（L479），选择面板 `ChoiceSheet`（L560）；**年代**（`SearchFilters.decadeOf` L53-56，选项 2020s/2010s/2000s/1990s/older，`decadeOptions` L104-114）；**类型/流派**（`genreOptions` L79-98，`canonical` 别名归一 L67-71；`apply` L121-128）。
- 过滤语义：可选 genre 或 decade 时，未知该属性的条目不出现（注释 L11-13、`apply` L124-127）；无筛选全保留。面板状态跨折叠通过 `rememberSaveable` 保留（注释 L491）。
- 另有 mood（心情）入口（`SearchUi.moods` L79、`MoodBlock` L865-884、`KEY_MOOD` L2870）与链接输入（`SearchLinks` + `LinkBlock`）。

### 2.5 排序
- 上游 Search **没有用户可选的排序**：`SearchFilters.kt` 只对选项排序（L93 计数降序、L113 年代降序）；`SearchFragment` 的 `sorted*` 类标识仅用于 paging/列表内部（L970/1461/1485），未见排序 UI 或状态。结果顺序由底层 addon/IP TV 搜索返回与过滤器保持顺序（`apply` 注释 L118 "Order is kept"）。

### 2.6 分页 / 结果布局
- 两套 paging：`rowsFlow → repo.pageChannels(...)`（L609-625，live 频道行列表，含当前正在播 `OnNowBlock` L759、`ProgrammeItem` L775）；`postersFlow → repo.searchRows(...)`（L626-630，海报）。`PagedRows`（`SearchUi.kt:152-202`）包装 `AsyncPagingDataDiffer`，`SearchScreen.Results`（L642-660）按 `ui.listShown/gridShown` 切换 `LiveList`（L702）或 `PosterGrid`（L803-830）。
- 网格列由 `posterGridSpec(widthDp, CineSizes.insetDp(widthDp))` 决定（`SearchMetrics` L158-168）：cover 3 列、unfolded 5 列；`PosterGrid` 用 `GridCells.Fixed(grid.columns)`（L824），人物卡占整行 `maxLineSpan`（L833）；骨架 `Skeleton` L850；空 `EmptyBlock` L892-907；心情网格 `MoodBlock` L865-884；`gridDim` 使网格在弹层出现时变暗（`SearchUi.kt:50`）。

### 2.7 人名结果
- `SearchRules.findPerson(query, urls, credits)`（L126-163）解析人名并按 addon credits 命中；`SearchFragment` L1290 `personOf` / L1305 `personCardFor` 装配 `PersonCard`（`SearchUi.kt:284`）与 `PersonCardView`（`SearchParts.kt:129-185`，可点进人物页或按人名过滤 L145/L180）。人名卡作为网格中的整行项（`PosterGrid.kt` L833 `maxLineSpan`）。

### 2.8 直播频道
- `Kind.LIVE` 属于唯一搜索 tab 集（L184-185），live 源可用性由 `applySourceTabs`（L2068-2083）与 `auto-pick tab`（L2096-2141）处理；live 结果是频道行（`ChannelItem` L723）与当前节目（`OnNowBlock` L759、`ProgrammeItem` L775）；最近频道（L1095 `RecentChannels` / 常量 L2848）；空闲态也展示最近频道（L983-986）。列表分页的引导等待 `GUIDE_WAIT_MS=600`（L2861、L620）。

### 2.9 状态恢复
- `SearchFragment.onSaveInstanceState`（L480-497）写：过滤面板 `KEY_FILTER_PID/Q/KIND`（L484-486）、当前查询 `KEY_QUERY`（来自 `MainActivity.searchQuery.value`，L490）、`KEY_KIND`（L491）、`KEY_USER_KIND`（L492）、`KEY_GENRE`（L493）、`KEY_DECADE`（L494）、`KEY_MOOD`（L496）。
- 恢复：查询取回（L543）、过滤器 `FilterState`（L544）、kind（L545）、userPickedTab（L546）、mood（L547）、面板 pid/q/k（L558-560）。
- `MainActivity`：查询恢复（L1169-1175）、保存（L1207-1210）、弹层离开清理（L1448-1453）；`rememberSearchSeed`（`SearchScreen.kt:208`）跨重建保留列表/种子。

### 2.10 刷新 / 错误 / 空
- 重试：`retry` StateFlow（`SearchFragment.kt:286-302`）；错误与空在 `SearchUi` 的 `Show`（`SearchRules.kt:177`，`show(...)` L224-228）→ `EmptyBlock`（`SearchScreen.kt:892-907`）等；源不可用时的备份/切换走 `BackupDialog`（L1147）；查询为链接时 `LinkBlock`（L1121）；过滤后为空另给提示与清除入口（`EmptyBlock` 复用）。

### 2.11 自适应 / 折叠
- `SearchScreen.kt:36-37` 注释：折叠会重建，`SearchScreen` 与 `SearchUi` 两者都在 Activity 重建流程里；`SearchMetrics`（L158-168）按 `widthDp` 与 `insetDp` 生成网格规格（3/5 列）；`rememberBarHider`（`SearchParts.kt:302`）让搜索栏随滚动隐藏；`rememberSaveable` 保住类型筛选面板 open 状态（注释 L491）；`MainActivity` 无 `configChanges`，整套由 saved state 恢复；TV flavor 另有 `TvSearchPage.kt`（577 行，本次未逐行）。

## 3. MAZHA 现状基线（只读核对）

| 文件 | 关键符号（行） |
|---|---|
| `lib/ui/detail/unified_detail_view.dart`（3179 行）| `UnifiedDetailView` L101；`_UnifiedDetailViewState` L124；`_buildPending` L247（`DetailTopControls` L259、重试按钮）；`_ensureDetail` L606；`_toggleFollow` L651；`_playResume` L719；`_primaryAction` L733；`_searchSources` L749；`_toggleFavorite` L801；`build` L853；`_resolveAccent` L340；`resolveDetailLayout` L874；`DetailHero` L1023；`DetailVersionBar` L1050；`episodeActions` L1071；`primaryActions` L1222；`topControls` L1304；`_ExpandableText` L1814-1876；`_PeopleSection` L2075-2149；`_CollapsedSection` L2158；`_ResourceCenter` L2266；`_ProvidersSection` L2408；`_StillsSection` L2498；`_DetailInfoSection` L2564；`_RecommendSection` L2797-2864；`_RatingRow` L2937；`_shareWork` L1577；`_openEpisodePicker` L1589；`_openSourcePicker` L1625；`_openPerson` L1676；`_openRecommendation` L1718；单栏装配 L1489-1552（`ConstrainedBox key 'detail-content-max-width' maxWidth 720`）；顶栏随滚动淡出 L1557-1568 |
| `lib/ui/detail/detail_hero.dart`（321 行）| `heroBackdropSize` L18-22、`heroPosterSize` L24、`heroLogoSize` L26；`DetailHero` L35；视差 `(scrollOffset * 0.35).clamp(0, height * 0.5)` L95；backdrop 来源/fallback L101-115；玻璃带 L150-190；compact logo/title L191-236；非 compact L237-316 |
| `lib/ui/detail/detail_layout.dart`（117 行）| `DetailLayoutSpec` L16；`_kDetailPaneMinWidth=320` L53；`_kAutoTwoPaneWidth=840` L57；`_detailRequirement` L59-63；`resolveDetailLayout` L71-118（`twoPane = allowed>=2 && (expandAuxiliary || autoWide)` L95）|
| `lib/ui/detail/detail_actions.dart`（72 行）| `playSourceEpisode` L16-59（`RouteContext.fromRoute` + `MaterialPageRoute` → `PlayerView`）；`decodeEpisodeName` L62-76 |
| `lib/ui/detail/episode_selection.dart`（652 行）| `kEpisodePageSize=50` L32；`EpisodeSelection` L76；`keyOf` L83；`EpisodeMemoryStore` L139；`PrefsEpisodeMemory` L155；`EpisodeSelectionPanel` L200-530；`EpisodeSection` L505；`playSourceEpisode` 转发 L405；`_openAllEpisodes` L414（`DraggableScrollableSheet`）；`_EpisodeCell` L574 |
| `lib/ui/detail/detail_episode_media.dart`（929 行）| `EpisodeThumb` L25；`_EpisodePlaceholder` L93；`DetailAirEntry` L151；`_AirCalendarSheet` L276；`showEpisodePicker` L603 附近（`_EpisodePickerSheet` 约 L603-969）|
| `lib/ui/detail/detail_season_section.dart`（184 行）| `DetailSeasonSection` L24-170（`tmdbSeasonProvider` L45，季 chips、TMDB 季集行）|
| `lib/ui/detail/detail_shell.dart`（656 行）| `DetailTintBackground` L21-52；`DetailTopControls` L56-128（返回/收藏位/搜索/分享/更多）；`DetailSearchSourceRow` L131-209；`DetailEpisodeCard` L210-320；`DetailQuickActions` L395-497；`DetailCapsuleTabs` L526-564；`DetailEpisodeRow` L565-655；`DetailStudioLine` L658 |
| `lib/ui/detail/detail_trailer_card.dart`（156 行）| `DetailTrailerCard` L28-156：单卡，点击弹 `showExpressiveSheet` 提示"应用内暂不支持播放"+"复制链接"（约 L94/L129-141），无轮播/无 oEmbed 标题清洗 |
| `lib/ui/detail/detail_favorite_button.dart`（96 行）| 收藏开关（`favoritesProvider`）+ snackbar |
| `lib/ui/detail/unified_open.dart` / `pan_play.dart` / `detail_air_bar.dart` / `detail_version_bar.dart` / `detail_accent.dart` / `detail_dynamic_colors.dart` / `detail_section_order.dart` / `source_line_summary.dart` / `line_chips.dart` | 入口、站源线 chips、空气/更新时间、版本条等辅助 |
| `lib/ui/search/search_view.dart`（1815 行）| `_kSearchCompactHeight=480` L50；`SearchView` L58；prefs key 常量 L66-72；`_pageSize=24` L73；状态字段 L75-86；`_loadPrefs` L129-158；`_persistFilters` L160-183；`_setScope` L185；`_setYearFilter` L223；`_setGenreFilter` L233；`_setSort` L246；`_showMore` L256（仅本地 `visibleCount += 24`）；`_clearAllFilters` L263；`_remember` L276-286（最多 12 条、精确去重、无单删）；`_onInputChanged` L288-306（`Timer` 400ms L303）；`_search` L308-326（链接不记忆 L322）；`_openUnified` L331-359（`isHitStale` 防串源，`MaterialPageRoute`）；`_showHitActions` L363；`_submit` L422；`_exitSearch` L435；`_clearInput` L449；`build` L476-597（`LayoutBuilder` L491、compact L501-503、底部 `viewInsets` 内边距 L507、头 L511、`AnimatedSwitcher` L573）；`_scopeFilterBar` L599；`_resultFilterBar` L640-735（年 L663 / 流派 L683 / 排序 L703 / 清除 L724）；`_buildBody` L737-1140（热词 L754-767、链接 L770-780、错误重试 L782-793、加载 L795-797、空/部分提示 L798-860、排序筛选 L865-946、`load more` L1056-1067、compact `CustomScrollView` L1084-1108、网格 L1110-1139）；`_SearchInput` L1679-1764（高 56/48 L1705、`onSubmitted` L1721、清空 L1730-1758）；`_HotWords` L1581-1677；`_LinkResult` L1768-1814 |
| `lib/ui/search/search_filters.dart`（275 行）| `SearchScope` L9-41（all/movie/tv/anime/variety/other，用 `typeBucketOf` 归一）；`SearchYearFilter` L44-65（any/2020s/2010s/2000s/1990s/older）；注释 L43 注明"Lumora SearchFilters 的年代语义"；`SearchSort` L68-85（relevance/title/newest/sources，MAZHA 自增）；`SearchResultFilters` L96；`yearOf` L102-109；注释 L151 注明"与 Lumora SearchFilters 一致"（筛选启用时未知属性不通过）|
| `lib/providers/catvod_providers.dart` | `searchableSitesProvider` L598；`aggregateCoordinatorProvider` L832-857（`AggregateSearchCoordinator(search, searchTask, cancelSearch, health)`；源代际变化时取消会话 L848-855）；`searchSessionProvider` L860-884（`StreamProvider.autoDispose.family<SearchSession, String>` → `coordinator.run(...)`，内部无防抖/无缓存）|
| `lib/catvod/aggregate_models.dart`（32 行）| `AggregateHit` L15（`site/vod/configVersion`；`sourceKey/sourceName/vodId` getter；`identity='$sourceKey|$vodId'` L31）|
| `lib/catvod/aggregate_search_coordinator.dart`（1137+ 行）| `SourceSearchStatus` L16-52；`SourceSearchState` L56-88；`SearchSession` L92-190（`done`、`elapsedMs`、`ranked`、`settledCount`、`statusSummary`）；`SearchGroup` L195（`titleKey/title/year/hits/primary/sourceKeys/sourceCount`）；`normalizeTitleKey` L255；`typeBucketOf` L272；`groupAggregateHits` L300-323（标题+年份+bucket；年份为空按来源分开避免误并）；`isHitStale` L328；`AggregateSearchCoordinator` L356（`perSourceTimeout` 20s L362）；`run` L472（返回 `Stream<SearchSession>`，新会话取消旧会话）|
| `lib/providers/tmdb_providers.dart`（426 行）| `tmdbClientProvider` L48-75；`tmdbResolveProvider` L83-110；`tmdbInfoProvider` L113-121；`tmdbSeasonProvider` L126-132；`tmdbSearchFeedProvider` L160-169；`TmdbCandidatePageRequest` L172-213（`discover` year/genre 请求）；`tmdbCandidatePageProvider` L226-257；`tmdbTrendingProvider` L260；`tmdbSpotlightProvider` L271；`tmdbDetailProvider` L286-305；`tmdbHeroItemsProvider` L317-358；`tmdbFacetsProvider` L362-400。无 person credits 搜索、无独立 recommendations provider（在 `TmdbInfo` 内）、文本搜索流无 page 参数 |
| `lib/providers/app_providers.dart` | `searchIntentProvider` L891 |
| `pubspec.yaml` | 有 `shared_preferences` L36、`url_launcher` L41；无 `share_plus`、无语音搜索依赖 |

`lib/ui/search/` 仅 2 个文件（`search_view.dart`、`search_filters.dart`）；`lib/ui/detail/` 20 个文件；`lib/ui/` 下无 TV/leanback 页面目录。

## 4. 差距表（capability | 上游证据 | MAZHA 状态 | 建议 Flutter 改动）

### 4.1 Details

| 能力 | 上游证据 | MAZHA 现状 | 状态 | 建议改动 |
|---|---|---|---|---|
| 初始加载 / 分块渐进呈现 | `DetailsActivity.kt:645` `load()`；`:649-653` actions 延时出现；`:705-752` `loadStremio` | `unified_detail_view.dart:606` `_ensureDetail`；`:853` build | PASS | 保持；补「正在匹配 TMDB 资料」骨架化（见错误/加载行） |
| Hero（backdrop/poster/封面裁切）| `DetailsScreen.kt:1054` `Hero`；`:1242` `rememberTrimmedLogo`；`:1288` `visibleBounds` | `detail_hero.dart:35` `DetailHero`；backdrop fallback L101-115 | PARTIAL | 加 logo 透明边裁剪（`visibleBounds` 等价）；poster/backdrop `Crossfade` 切换 |
| 标题/元信息/评分徽章 | `DetailsScreen.kt:1369` `TitleBlock`；`:1449-1457` meta 行；`:1458-1487` IMDb 徽章；`:1382-1391` callout | `unified_detail_view.dart:889-897` `_TitleBlock`；`:1137-1145` meta；`:2937` `_RatingRow` | PARTIAL | 标题区加状态 callout（TMDB 失败/已下线）、IMDb 风格徽章与英雄区 meta 胶囊 |
| Play / 续播 / 选源 | `DetailsScreen.kt:1494` `PlayBlock`；`:1510-1549` SplitButton；`:1572-1599` 进度 + Start over；`DetailsActivity.kt:1168` `onPlay`；`:1182` `onPlayLong`；`:1187` `onPickSource` | `unified_detail_view.dart:719` `_playResume`；`:733` `_primaryAction`；`:1625` `_openSourcePicker` | PARTIAL | 加进度 + "从头播放" 入口；长按弹源选择/线路菜单 |
| 收藏 / 片单 | `DetailsScreen.kt:1655` `ActionGroup`；`DetailsActivity.kt:1096` `onToggleList` | `unified_detail_view.dart:801` `_toggleFavorite`；`detail_favorite_button.dart` | PASS | 保留；收藏/追更语义在 UI 文案中区分 |
| 已看 / 进度标记 | `DetailsUi.kt:74-75` `showWatched/watchedOn`；`DetailsActivity.kt:1105` `onToggleWatched`；`DetailsContent.kt:139-145` / `:257-359` | 无（`episode_selection.dart` grep watched/progress 无命中；无切换入口）| MISSING | 新增观看状态存储（已看/集进度/续播）；详情操作排加"已看"切换；单集卡片显示进度条与勾选 |
| 预告片 | `DetailsContent.kt:633-695` `TrailerRowView`；`TrailerRow.kt:58` `TrailerLabels`；`DetailsActivity.kt:1146` `onTrailer` | `detail_trailer_card.dart:28-156` 单卡 + 复制链接 | PARTIAL | 加横向预告片轮播、去标题清洗（oEmbed/名称规则）、点击用 `url_launcher` 或站内提示（无站内播放器时保持复制链接）|
| 下载 | `DetailsUi.kt:79-80` `showDownload`；`DetailsActivity.kt:1161` `onDownload`；`DetailsContent.kt:363-396` `EpisodeDownload`；`DownloadFaceRules.kt` | 无下载引擎/接口 | NOT_APPLICABLE | 不作为迁移项；报告中说明：CatVod 源无离线下载契约 |
| 追更提醒（Notify）| `DetailsScreen.kt:1963-1985` `NotifyCard`；`DetailsActivity.kt:1770` `onNotify` | `detail_episode_media.dart:151` `DetailAirEntry`、`:276` `_AirCalendarSheet`（播出日历/追更展示，无系统通知切换）| PARTIAL | 仅做 UI 级"上映日历/追更状态"对齐；系统通知开关在无通知基建前不迁 |
| 分享 | `DetailsActivity.kt:1155-1159`（IMDb 链接 `ACTION_SEND` 选择器）| `unified_detail_view.dart:1577-1585`（复制 "作品 (年) · 站源" 到剪贴板）| PARTIAL | 有 `url_launcher` 可打开 IMDb/站点；系统分享需新增依赖（`share_plus`）— 先保持剪贴板并清晰提示，或经平台通道实现 |
| 简介展开 | `DetailsScreen.kt:1990-2031`（实测溢出、3 行、More/Less、保存展开集 L397）；`WIDE_PLOT_LINES=5` L2107 | `unified_detail_view.dart:1814-1876`（`text.characters.length > 60` 启发式 L1837；4 行；AnimatedSize L1844）| PARTIAL | 改 `TextPainter` 测量溢出替代字数门；`expandedPlots` 持久化；宽屏 5 行；展开状态进 state restore |
| 演员 / 人物面板 | `DetailsContent.kt:523-603` `CastRow`；`PersonSheet.kt:100-305`；`DetailsActivity.kt:2132` `onPerson` | `unified_detail_view.dart:2075-2149` `_PeopleSection`；`:1676-1715` `_openPerson`（仅姓名/角色 AlertDialog，无作品年表）| PARTIAL | 做人名 Sheet：先用 TMDB person combined_credits（客户端若无此方法则先加接口）；无 TMDB 时对 CatVod 关键词搜索提供"搜索此人"入口 |
| 季 / 集 | `DetailsScreen.kt:2266` `SeasonChips`；`:2318` `FindField`；`DetailsContent.kt:136-232` `EpisodeCard`；`DetailsActivity.kt:775-802` `showStremioEpisodes` | `episode_selection.dart:505` `EpisodeSection`（站源线 chips、50 条分页）；`detail_season_section.dart:24-170`；`detail_episode_media.dart` 剧集选择器 | PARTIAL | 加集查找框（`FindField` 等价）；按宽度 1/2 列 + 560dp 以下情节移入卡片下方（`EpisodeRows` 规则）；季 chips + "全部剧集"已具备，补已看/进度 |
| 相关 / 推荐 | `RelatedSection.kt:42-64`；`DetailsContent.kt:486-512` `RelatedNote`；`DetailsActivity.kt:2189-2204` `startRelated` | `unified_detail_view.dart:2797-2864` `_RecommendSection`（仅非空时渲染）；`:1718-1760` `_openRecommendation` | PARTIAL | 加 Loading/失败重试/空态面板（`RelatedNote` 等价）；聚合失败时保留可重试状态并缓存 |
| Quick Look | `QuickLookSheet.kt:125-439`；`DetailsActivity.kt:2336-2340` | 缺失 | MISSING | 做 `showModalBottomSheet` 版 Quick Look：backdrop/logo/评分/续播行/加片单/简介 3 行/详情入口；入口=推荐海报长按或次级点击 |
| 错误 / 加载 / 空 | `DetailsScreen.kt:2115-2131` `ErrorBlock`；`PageRow` L209-240；`DetailsActivity.kt:691/695` | `_buildPending` L247；`_TmdbStatusRow` L1995；`_searchSources` L749 | PARTIAL | 加信息加载骨架与统一错误块（文案+重试）；TMDB 失败降级为"信息未匹配"提示（已有部分）|
| 手势 / 滚动 / 分区落地 | `DetailsScreen.kt:389-490` 分区落地；`:395-404` 保存滚动；`:2374-2382` `maybeApplyScroll`；`:2380` `AnchorMenu`；`:2416` `combinedClickableCompat` | `unified_detail_view.dart:1533-1573`（仅滚动淡出顶栏）；`:1540` `CustomScrollView`；无分区跳转/滚动持久化 | PARTIAL | 加滚动位置保存/恢复；加分区 chips（剧集/演职员/推荐）滚动定位；长按菜单（源/集）补齐 |
| 动效 | `DetailsScreen.kt:1062` rise；`:1099` 视差；`:1156` Crossfade；`:1718` `AnimatedVisibility`；`:1997` `animateContentSize` | `detail_hero.dart:95` 视差；`_ExpandableText` L1844 AnimatedSize | PARTIAL | 首屏入场（rise+fade）；封面/标题 Crossfade；操作排按数据可用性 AnimatedVisibility；遵守 `MAZHA_MOTION_LANGUAGE.md`|
| 自适应 / 折叠 | `DetailsScreen.kt:264-308` `PageMetrics`（wide≥600 L266）；`:2041-2071` `LeadBlock`；`:2107` 宽屏 5 行；`DetailsActivity.kt:381-393` 就地 fold；`AndroidManifest.xml:107-109` | `detail_layout.dart:71-118`（`_kAutoTwoPaneWidth=840`，twoPane 至多影响 hero 宽度 L1015-1017）；正文固定单列 720 居中 L1531-1552 | PARTIAL | 真做宽屏双栏：左列（hero 信息/播放/操作/简介）/右列（剧集/演职员/推荐），遵循 `MAZHA_ADAPTIVE_LAYOUT.md` 的窗口约束与文档 token；或明确单列决策并记录偏离 |
| 状态持久化 | `DetailsActivity.kt:395-404`（展开、季、section、滚动）| `unified_detail_view.dart` 有状态字段；未持久化滚动/展开 | PARTIAL | 用 `PageStorageKey`/本地存储保存：季、展开集、滚动、简介是否展开 |
| TV / 遥控 | `app/src/tv/.../TvDetailsActivity.kt`、`TvDetailsSection.kt`、`TvPeek.kt` | 无 TV 页面/焦点系统 | NOT_APPLICABLE | MAZHA 当前是手机/平板 Flutter App，无 leanback flavor；记录为范围外 |

### 4.2 Search

| 能力 | 上游证据 | MAZHA 现状 | 状态 | 建议改动 |
|---|---|---|---|---|
| 输入 / 清空 / 提交 | `SearchPill.kt:394-529`（onSearch L494、clear L511-520）；`MainActivity.kt:121` `searchQuery`；`:1995-2013` `startSearch` | `search_view.dart:1679-1764` `_SearchInput`；`:422` `_submit`；`:449` `_clearInput` | PASS | 保留；可加搜索键收起键盘一致性（已有 onSubmitted L1721）|
| 防抖 | `SearchFragment.kt:577-579`；`DEBOUNCE_MS=250` L2833 | `search_view.dart:288-306`（400ms L303） | PASS | 调到 250ms 与上游一致（行为参考）|
| 语音搜索 | `SearchPill.kt:521-524`、`:531-541` | 无（无语音依赖） | NOT_APPLICABLE | 无 `speech_to_text` 依赖，记录为可选增强（不纳入本轮）|
| 最近搜索管理 | `RecentSearches.kt:10-30`（MAX=8、单删/清空）；`SearchScreen.kt:992-1010`（单条 × L1000）| `search_view.dart:276-286`（最多 12、精确去重、无单删）；`_HotWords` L1581-1677 仅清空全部 | PARTIAL | 最近搜索加单条删除；上限对齐 8 或记录差异；摘要/幂等去重用 `normalizeTitleKey` 等（保持本地语义）|
| 网络联想/建议 | 上游无网络建议（仅最近 + 热门 + 链接）| 无 | NOT_APPLICABLE | 不新增 |
| 类型筛选（live/movie/series）| `SearchFragment.kt:184-185`、`:2068-2083` `applySourceTabs`；`SearchScreen.kt:464-560` `FilterRow` | `search_view.dart:599-636` `_scopeFilterBar`（all/movie/tv/anime/variety/other）| PARTIAL | 语义映射：MAZHA 多出 anime/variety/other，live 不存在；补「类型内再选」的清晰标签与 option 计数一致性 |
| 年代筛选 | `SearchFilters.kt:53-56`、`:104-114` | `search_filters.dart:44-65`（same 桶）；`search_view.dart:663` 年菜单 | PASS | 已对齐；保持注释中的行为出处说明（L43/L151）|
| 流派筛选 | `SearchFilters.kt:67-132`（别名归一 + 计数 + 未知不通过）| `search_filters.dart`（别名表、计数、`apply` 未知不通过 L151）| PASS | 保留；别名表与 TMDB/CatVod 标签差异在文档登记 |
| 心情（mood）筛选 | `SearchFragment.kt:547/2870`；`SearchScreen.kt:865-884` | 无 | NOT_APPLICABLE（数据域依赖 Stremio catalogs）| 不迁；如需"氛围"分类另行设计 |
| 排序 | 上游无用户排序（`SearchFilters.kt` 只对选项排序 L93/L113）| `search_filters.dart:68-85` + `search_view.dart:703`（relevance/title/newest/sources）| PASS（MAZHA 超出上游）| 保留为 MAZHA 增强；文档说明上游无对应 |
| 分页 / 结果布局 | `SearchFragment.kt:609-630`（rowsFlow/postersFlow）；`SearchScreen.kt:642-660`、`:702`、`:803-830`、`:850`；`SearchUi.kt:152-202` | `search_view.dart:1049-1067`（`maxCrossAxisExtent=132` 网格 + 本地 `_showMore` L256）；`:795-860` 空/部分提示；无 live 行列表 | PARTIAL | 网格已具备；用 `session.done`/`settledCount` 驱动"加载中/已全部"文案；宽屏按宽度切换 3/5 列；加加载骨架 |
| 人名结果 | `SearchRules.kt:126-163`；`SearchFragment.kt:1290/1305`；`SearchParts.kt:129-185`；`SearchScreen.kt:833` | 无（只走聚合片名搜索）| MISSING | 需要 TMDB person 搜索 API + 人物卡（姓名/头像/已知作品）→ 点击进入人物页（依赖详情-演员面板）|
| 直播频道 | `SearchFragment.kt:184-185`、`:2068-2083`、`:1414`；`SearchScreen.kt:702-775`、`:1095` | 无（CatVod 源为点播）| NOT_APPLICABLE | 不迁；CatVod 无 EPG/直播模型 |
| 链接输入 | `SearchRules.kt:43`；`SearchLinks.kt`；`SearchScreen.kt:1121` `LinkBlock` | `search_view.dart:308-326`（跳过链接入史）+ `:1768-1814` `_LinkResult` | PASS | 保留 |
| 状态恢复 | `SearchFragment.kt:480-497`、`:531-560`；`MainActivity.kt:1169-1175/1207-1210`；`SearchScreen.kt:208`（seed）、注释 L491 | `search_view.dart:129-158` `_loadPrefs`、`:160-183` `_persistFilters`、`:66-72` 持久化键；仅查询+筛选+源+排序 | PARTIAL | 补：结果滚动位置、筛选面板/底部弹层 open 状态、展开分组；宽屏 compact↔wide 切换时保持筛选面板 |
| 刷新 / 错误 / 空 | `SearchFragment.kt:286-302` retry；`SearchRules.kt:177` `Show`；`SearchScreen.kt:892-907` `EmptyBlock`、`:1147` `BackupDialog` | `search_view.dart:782-793` 错误+重试；`:798-860` 空/部分提示；`:877-915` 过滤空；`:1227` `_SearchProgress` | PASS | 保留；补 per-source 失败摘要（`session.statusSummary` 已有 L1031-1045，可展开详情）|
| 自适应 / 折叠 | `SearchScreen.kt:36-37`、`:158-168` `SearchMetrics`；`MainActivity.kt` 无 configChanges（靠恢复）；`SearchParts.kt:302` `rememberBarHider` | `search_view.dart:491-507` `LayoutBuilder` + compact（`_kSearchCompactHeight=480` L50）| PARTIAL | 用可用宽度生成网格列数（3/5 列）与卡片尺寸；宽屏加右侧/顶部过滤器行；弹层 open 状态用 `rememberSaveable` 等价方式跨重建保留 |
| 聚合会话（MAZHA 特有）| 上游无对应（单 shell + addon/IPTV paging）| `aggregate_search_coordinator.dart:356-472`；`catvod_providers.dart:860-884` | PASS（MAZHA 独有）| 保留；分页/重试/取消逻辑与 UI 解耦（已具备）|

## 5. GPL 注意事项

1. Lumora 为 GPL-3.0（`_refs/Lumora/LICENSE`），MAZHA 同许可；迁移**只做行为级参考**：观察交互、流程、状态机、数据依赖，用 Flutter/Dart 自行实现，不复制 Kotlin 源码、不复制资源（字符串、颜色表、drawable、Compose 预览、oEmbed 文本模板等）。报告中的行号仅作证据定位，不是代码搬运许可。
2. 不要复制上游 `R.string.*` 文案、`SearchPill`/`SearchFilters` 等类的逐行逻辑或常量表；MAZHA 已有 `search_filters.dart`（注释 L43/L151 已自行标注借鉴 Lumora 语义），这是行为级重写，后续改动仍以"重写"方式处理，并保留出处说明；若未来发现任何实质代码复制，必须补文件级 GPL 头与来源说明。
3. 上游依赖（Stremio addon SDK、GenreCatalogs、PersonRows、Lumen/Compose 风格）不随迁移引入。TV flavor 代码（`app/src/tv`）在独立 source set，仅作大屏交互参考。
4. 不复制 Lumora 的 logo/海报/字体/图标资源；不复制 `docs/` 中的受版权保护文本（如许可不明）。
5. 产出物（本报告及后续设计文档）注明"基于行为观察"，如引用代码片段应限于短句且标注出处与许可。

## 6. 实施 Backlog（按提交拆分）

优先级：P0 = 直接影响核心体验/信息完整性；P1 = 细节对齐；P2 = 增强/范围外登记。

### Details（建议 4~5 个 commit）

- **D-1（P0）观看状态与剧集进度**
  - 新增观看/进度存储（站点源 key + vodId + 季/集），提供 `watched` / `lastPosition` / `nextEpisode`。
  - `UnifiedDetailView` 动作排加"已看"切换；单集卡（`episode_selection.dart`）加进度条/已看勾、下一集高亮；视频播放器回报进度。
  - 证据对照：`DetailsUi.kt:74-75`、`DetailsActivity.kt:1105`、`DetailsContent.kt:139-145`、`:257-359`。
- **D-2（P0）宽屏自适应与季/集查找**
  - `detail_layout.dart` 真正驱动双栏（左列信息/操作/简介，右列剧集/演职员/推荐），遵循 `MAZHA_ADAPTIVE_LAYOUT.md`、token 文档；`EpisodeSection` 按宽度 1/2 列且 <560dp 时情节移到卡片下方。
  - 加 `FindField` 等价：集名/集号过滤（`EpisodeRows.find` 行为）；`SeasonChips` 对齐（"Any episode" 首项）。
  - 证据：`DetailsScreen.kt:264-308`、`:2107`、`:2266-2348`；`EpisodeRows.kt:23/29/36/39/93`。
- **D-3（P1）简介展开/人名面板/推荐四态**
  - 简介实测溢出 + 持久化展开集 + 宽屏 5 行（`DetailsScreen.kt:1990-2031`、`:2107`、`:397`）。
  - 人名面板：TMDB `person` + `combined_credits`（客户端扩展）→ Sheet；无 TMDB 时提供"搜索此人"跳搜索（`PersonSheet.kt:100-305`、`DetailsActivity.kt:2132`）。
  - 推荐区加 Loading/失败重试/空态（`RelatedNote` 行为、`DetailsActivity.kt:2189-2229`）。
- **D-4（P1）Quick Look + 预告片轮播 + 操作排收拢**
  - `showModalBottomSheet` Quick Look（`QuickLookSheet.kt:125-439`）；入口：推荐/相关海报长按（上游 `quickLook` 语义），续播行 + 收藏 + 详情入口。
  - `DetailTrailerCard` → 横向轮播（thumb/标题清洗），点击 `url_launcher` 打开或保持复制链接（`DetailsContent.kt:633-695`、`TrailerRow.kt:58`）。
  - 操作排溢出菜单（优先级对齐 ActionRow）、长按源选择（`ActionRow:1733`、`onPlayLong:1182`）。
- **D-5（P2）动效/状态持久化/分享/加载骨架**
  - 首屏入场、封面/标题 Crossfade、动作排显隐（`DetailsScreen.kt:1062/1156/1718`，遵守 `MAZHA_MOTION_LANGUAGE.md`）。
  - 持久化：季、简介展开、滚动位置（`DetailsActivity.kt:395-404`）。
  - 统一加载骨架与错误块（`ErrorBlock:2115`）；分享保持剪贴板并在文案中明确（系统分享另评估依赖）。
  - 在 `docs/migration/lumora_port/` 登记 NOT_APPLICABLE：download、系统追更通知、TV/遥控、IPTV/Stremio 特定项。

### Search（建议 3~4 个 commit）

- **S-1（P0）最近搜索完整行为 + 防抖对齐**
  - `_HotWords`/历史加单条删除（`RecentSearches.kt:24-25`、`SearchScreen.kt:1000`），历史上限对齐或登记差异（8 vs 12），去重规则用规范化标题键；防抖 250ms（`SearchFragment.kt:2833`，现 `search_view.dart:303` 400ms）。
- **S-2（P0）结果布局与自适应**
  - 网格列按可用宽度（3/5 列等），紧凑/宽屏两套 Header 行为对齐（`SearchScreen.kt:158-168`、`:642-660`）；骨架/空态/部分提示统一（`Skeleton:850`、`EmptyBlock:892-907`）；`load more` 文案由 `SearchSession.done/settledCount` 驱动。
  - 保留 MAZHA 独有排序与 scope（anime/variety/other），在文档登记映射（live 不适用）。
- **S-3（P1）状态恢复 + 过滤器面板状态**
  - 结果滚动位置、过滤器区展开/弹层 open 状态、选中组展开状态跨重建保留（`SearchFragment.kt:480-497/531-560`、注释 `SearchScreen.kt:491`、`MainActivity.kt:1207-1210`）。
  - 补充 per-source 失败摘要可展开（基于 `SearchSession.statusSummary`，`aggregate_search_coordinator.dart:148-190`）。
- **S-4（P2）人名结果（依赖 TMDB person API）**
  - TMDB 人物搜索 + `PersonCard` 结果项（姓名/头像/代表作），点击进详情-人物面板；无结果时保持关键词聚合。
  - 证据：`SearchRules.kt:126-163`、`SearchParts.kt:129-185`、`SearchScreen.kt:833`。
  - 记录 NOT_APPLICABLE：live 频道/EPG/最近频道、mood、语音搜索（无依赖）。

### 验证与文档要求（每个 commit 适用）

- 遵循 `M3CatVod/AGENTS.md`：仅用窗口尺寸/宽高比/折叠决定布局；Token 来自 `MAZHA_DESIGN_TOKENS.md`；图标按钮补 `Semantics`；不引入 Compose API 名称；多尺寸自检（`MAZHA_VIEWPORT_HARNESS.md`）+ widget 测试；真机证据注明 dp/方向/折叠态/insets。
- 本研究未修改生产代码；本文件为唯一新增文档。

## 7. 证据局限与未覆盖

- 上游未逐行展开：Widget 自定义组件（`ui/*`）、`DetailsActivity.kt` 全量（仅关键区间读）、`TvSearchPage.kt`、`SearchParts.kt` 全文、`PersonRows` 数据层、TV flavor 焦点引擎、下载引擎与通知实现；需要时可补读。
- 上游行号基于 commit `a1cc950b...`；若上游更新需重跑证据提取。
- MAZHA 现状基于本次只读核对（HEAD `76284841...` + 工作区已有 P9 相关未提交改动，未触碰）；行号在后续实现提交后会漂移。
