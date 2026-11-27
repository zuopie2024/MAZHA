# MAZHA TMDB 详情页审计（YXI 第一阶段）

审计时间：2026-11-27
对照对象：上游 `App/DiscoverDetailView.swift`（HEAD `29e2f7d`，文件 75,258 B）
被审对象：`lib/ui/detail/unified_detail_view.dart`（B1 后的新详情页）+ `lib/metadata/**`
只读审计，未改动 `lib/**`

## 一、当前 MAZHA 详情的真实骨架（行号为实测）

| 行 | 组件 | 作用 |
|---|---|---|
| 109-116 | `_Hero(title, posterUrl, backdropUrl)` | 背景 + 海报 |
| 122-134 | `_TitleBlock(title, originalTitle, year, genres, area, rating, runtimeMinutes)` | 标题块（含 TMDB 评分 `:132`、片长 `:133`） |
| 135-150 | 三态提示 | 匹配中 / 未配置 / 未匹配（`detail.matchingTmdb` / `tmdbNotConfigured` / `tmdbUnmatched`） |
| 152-162 | `_Section(detail.synopsis)` + `_ExpandableText` | 简介默认 4 行，可展开（`:155`） |
| 165-169 | `_PeopleSection(tmdb, primary, onOpenPerson)` | 演员及人物 |
| 170-179 | `_Section(detail.linesAndEpisodes)` + `EpisodeSection` | 线路与选集（正倒序 / 50 集分组 / 全部剧集 / 换线对应） |
| 180-183 | `_ChipsSection(detail.genres)` | 类型 |
| 184-190 | `_ChipsSection(detail.companies)` | 制作公司 + 播出平台**合并**成一个 chips 区（`:186-189`） |
| 191-194 | `_RecommendSection(tmdb.recommendations)` | 猜你喜欢 |
| 195-203 | `_CollapsedSection(detail.resources)` + `_ResourceCenter` | 资源中心（多源命中） |
| 之后 | `_StillsSection` / `_DetailInfoSection` | 剧照 / 详细信息（含季数 `:1109`） |

分区顺序由 `lib/ui/detail/detail_section_order.dart` 固定（`:163-164` 注释），与上游 `DiscoverDetailView` 的排布不同，但顺序本身不是缺陷。

## 二、逐项对照（结论都带证据）

| 项目 | 上游证据 | MAZHA 现状 | 判定 |
|---|---|---|---|
| Hero 背景 | `DiscoverDetailView.swift:183 identity(width:)`、`:1136 tvHero`、`:947 DiscoverDetailBackground` | `unified_detail_view.dart:109-116`（`_Hero` + `backdropUrl`），背景图来自 `tmdb.backdropUrl` | **已有** |
| **影片 Logo** | `:187-188`（logo）、`:435` | 全仓 `logoUrl`/`logoPath` 只服务「播出平台 chips 图标」（`unified_detail_view.dart:971-974` 是 `provider.logoUrl`）；`TmdbRef.hasLogo`（`tmdb_models.dart:108`）**无 UI 消费者** | **未实现** |
| 海报与标题 | `:183`、`:230` | `_Hero.posterUrl` 回落 `vodPic`（`:111-113`）、`_TitleBlock`（`:122-134`） | **已有** |
| 国家/年份/类型 | `:230 metadata`、`:534 countries` | `year`（`:125-129`）、`genres`（`:130`）、`area`（`:131`）、类型 chips（`:180-183`） | **部分**（缺「剧集 vs 电影」等更细元数据，缺多国并列的写法） |
| 片长 | `:234`、`:389`、`:1267` | `runtimeMinutes`（`:133`），在 `_TitleBlock` 里拼进副标题 | **已有** |
| TMDB 评分 | `:214-217`、`:545` | `voteAverage`（`:132`） | **已有** |
| 简介展开 | `:18`、`:30`、`:63` | `_ExpandableText`（`:152-162`） | **已有** |
| **预告片** | `:490 trailerCard`、`:968 DiscoverTrailerScreen`、`:995 DiscoverMobileTrailerScreen` | 模型有 `videos` 与 `bestTrailer(language)`（`tmdb_models.dart:248`、`:251`），**详情页零使用**（`Select-String "trailer"` 在详情页 0 命中） | **未实现**（数据已具备，只差 UI 与播放器接线） |
| 演员与幕后 | `:402 people`、`:418 personCard` | `_PeopleSection`（`:165-169`），导演/编剧/演员/制作公司/播出平台行 `:584-596` | **已有** |
| 制作公司与播出平台 | `:428 studioRail`、`:444 studioCard`（公司独立轨）、`:430/:435`（network） | 合并为一个 chips 区（`:184-190`） | **部分**（缺独立公司卡轨与公司详情入口；`company_detail_view.dart` 存在但详情页未链接） |
| **影片剧照** | `:475 stillRail`、`:965 DiscoverStill` | `_StillsSection`（`:1028` 定义，`:792` 使用） | **已有**（位置在资源中心之后，与上游不同） |
| 推荐影片 | `:519 related` | `_RecommendSection`（`:191-194`） | **已有** |
| 真实站源搜索 | `:282 searchButton`、`:298 startSources`、`:311 stopSources`、`:873 DiscoverSourcePicker` | 详情页由入口携带 `hits`（`_ResourceCenter`），搜索结果来自搜索页；**详情页内没有「重新搜索站源」按钮** | **部分** |
| 换源 | `:764 currentMatch`、`:827 picker` | 资源中心列出多源 `hits`（`_ResourceCenter`），可切源 | **已有**（交互形态不同：列表 vs 选择器） |
| **选季** | `:34-35 seasons/catalogSeason`、`:375 episodes(showsSeasonControl:)`、`:562 loadSeason` | 只显示季数（`_DetailInfoSection:1109`），没有季切换控件 | **未实现** |
| 选集 | `:375`、`:1257 tvEpisodes` | `EpisodeSection`（`:174-178`，B1 已交付） | **已有**（正倒序/50 集分组/记忆上次集） |
| **续播 / 播放状态** | `:242 resumeEntry`、`:265 continueButton` | 详情页不读观看历史（`unified_detail_view.dart` 对 `watchHistoryProvider` 0 命中；历史只在 `history_view.dart:26`、`history_scope.dart:14` 用） | **未实现** |
| 关注 / 收藏 | `:539 followItem` | `detail_favorite_button.dart`（独立组件） | **已有**（与上游「follow」语义不完全一致，需产品确认） |

统计：已有 11 项、部分 4 项、未实现 4 项（Logo、预告片、选季、续播）。

## 三、缺陷级发现（不是「没有」，而是「有但有坑」）

1. **Logo 能力建到模型层就断了**：`TmdbRef.hasLogo`（`tmdb_models.dart:108`）存在，但没有一个 Widget 读它；上游把它放在 Hero 上（`:187-188`、`:435`），这是最直观的「像不像影匣」的差别。
2. **预告片数据是现成的**：`TmdbVideo.playable` 只认 `site == "YouTube" && key.isNotEmpty`（`tmdb_models.dart:59`），`bestTrailer(language)`（`:251`）还做了官方/同语言排序——但详情页没有入口。也就是说这一项**不需要新增网络请求**，只差 UI + 播放（YouTube key 在国内容器内无法直接播，需走**站外打开或代理播放**，这一点必须在方案里写清，否则会变成「点了没反应」）。
3. **公司/平台被合并**：`:186-189` 把 `companies` 与 `networks` 拼进同一个 chips 列表，用户无法区分「制作公司」和「播出平台」，也不能点进公司页（`ui/company/company_detail_view.dart` 已有页面但未链接）。
4. **季与集没有打通**：模型有 `seasonCount` 且上游按季过滤集（`:34-35`），MAZHA 的 `EpisodeSection` 只用单条线路的集列表，多季剧集会混在一起。
5. **详情页与观看历史解耦**：`watchHistoryProvider` 已有，但详情页没有「继续观看」入口，用户必须重新选集。

## 四、给下一阶段的输入（不在本阶段实施）

- P-A：Hero 上加 TMDB `logo`（优先 `zh` / 回退 `en` / 再回退文本标题），失败自动退回现在的 `_TitleBlock`。
- P-B：预告片入口（数据零新增），先做「有预告片就显示按钮 + 全屏播放/站外打开」两种落地，国内容器默认站外。
- P-C：公司/平台拆成两个区，公司 chips 可点进 `company_detail_view.dart`。
- P-D：季切换（`seasonCount > 1` 才显示），与选集的分组联动。
- P-E：详情页接观看历史，出「继续观看 · 第 N 集 xx:xx」。
