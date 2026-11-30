# YXI-P2 · MAZHA × Yingxia 全局差距矩阵

- 上游：`https://github.com/jo32/tvbox-silicon`，同步后 **HEAD `13ce418`**（`Mac appcasts: 1.8.35`，2026-11-30 04:00:46 +0800），历史 2717 提交，近 30 天 1033 提交（`git fetch --unshallow` 后核验）。
- MAZHA 本轮基线：**`881c18c`**（详情页 14 段顺序）。
- 状态口径：PASS=已有且真实可用；PARTIAL=有部分能力；MISSING=没有；NOT TESTED=无证据；BLOCKED=外部条件缺失。

## 0. 指定提交核验

| 提交 | 上游标题 | 时间 |
| --- | --- | --- |
| `8160c1d` | Ratings as logo badges on one line, with Trakt's scores from the Worker | 2026-11-30 02:38 |
| `76d26af` | Discover: follow series and see when new episodes air (#1186) | 2026-11-17 03:54 |
| `3d7e779` | Following: toast, a floating air calendar, and a schedule list (#1186) | 2026-11-17 04:53 |
| `9c080e8` | Search sources for a Douban card's detail page by its Douban name (#2744) | 2026-11-28 12:06 |
| `0ae4533` | Try the next source when the chosen match's details fail to load (#2366) | 2026-11-28 01:23 |
| `4a2b936` | Discover: show seasons in a scrollable sheet … isolate source search progress (#2464) | 2026-11-28 05:23 |
| `f6f045b` | Offline Cache: saved episodes keep progress and show in Continue Watching (#960) | 2026-11-14 14:20 |
| `38dc217` | Re-evaluate orientation app-wide when iPhone Duo unfolds (#3094) | 2026-11-30 02:50 |
| `b24e1af` | Discover: full screen on start, and Continue Playing in place of Search Sources | 2026-11-26 13:24 |

## 1. 差距矩阵

| # | 模块 | 上游文件 / 提交 | 上游实际行为 | MAZHA 现状 | 功能差距 | 视觉差距 | 数据依赖 | 风险 | 实现方式 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 评分徽标 | `App/RatingBadges.swift`、`Sources/TVCore/{DoubanRating,ExternalRatings}.swift`、`Assets.xcassets/Ratings/*.svg`、`8160c1d` | 徽标=平台自有 Logo+该平台分数；顺序 豆瓣→IMDb→Trakt→RT→TMDB→MC→LB；单行放不下从尾部丢；豆瓣 <10 票不显示 | 详情页与发现卡片只显示 TMDB 数字（本轮改为徽标） | 多源评分未接入 | 本轮补齐徽标形态 | 外部评分需上游 Worker（Trakt/RT/MC/LB） | 素材为品牌资产+GPL 素材，不可拷贝 | 本轮新增 `lib/ui/widgets/rating_badges.dart`（自制文字标记+品牌色，`RankedRatings` 排序、单行裁剪、票数门槛） | 窄卡片只显示首项且数字完整；宽处全部显示；无分隐藏 | **PARTIAL**（TMDB PASS；IMDb/豆瓣/Trakt/RT/MC/LB **BLOCKED**：无数据源） |
| 2 | 追剧/关注 | `App/DiscoverFollowing.swift`、`Sources/TVCore/FollowedShows.swift`、`FollowedTitles.swift`、`76d26af` | 关注剧集、看到下一集播出 | 无 | 关注列表、状态持久化缺失 | 无 | TMDB 播出时间 | 需新存储与详情/发现联动 | 后续批次：本地关注表 + TMDB `next_episode_to_air` | 关注后能列出下一集；失败可回退 | **MISSING** |
| 3 | 播出日历 | `App/DiscoverCalendarView.swift`、`Sources/TVCore/TMDBCalendar.swift`、`3d7e779` | 浮动日历 + 排期列表 | 无（详情页 05 段按"无可靠数据"整块隐藏） | 日历、排期缺失 | 无 | TMDB 官方 air_date | 中：需区分站源更新时间 | 后续批次：仅在 TMDB `next_episode_to_air` 有值时才显示横条 | 有数据才出现；无数据零留白 | **MISSING**（隐藏态 PASS） |
| 4 | 豆瓣匹配与原名搜索 | `Sources/TVCore/DoubanRating.swift`、`9c080e8` | 用豆瓣名去搜索站源、豆瓣条目↔TMDB 对应 | MAZHA 无豆瓣模块（发现页明确"待接入"） | 豆瓣条目匹配缺失 | 无 | 豆瓣公开接口 | 高：接口稳定性/合规 | 不接入；保持"不用 TMDB 冒充豆瓣" | — | **BLOCKED** |
| 5 | 匹配失败继续下一个来源 | `0ae4533` | 选中来源详情失败自动试下一个 | 详情页需手动换源（站源按钮） | 自动回退缺失 | 无 | 无 | 低 | 后续批次：详情加载失败时按 hits 顺序尝试并提示 | 首个失败自动落到第二个并提示 | **MISSING** |
| 6 | 季选择与搜索进度隔离 | `4a2b936` | 季选择弹层；各来源搜索进度互不覆盖 | 资料季 `DetailSeasonSection`（仅 TMDB 资料，与站源选集隔离）；搜索无并发进度隔离 | 季弹层无；搜索并发隔离缺 | 资料季与参考图无冲突 | TMDB season | 中 | 季选择改为底部弹层（低风险）；搜索进度隔离另批 | 切季只换资料、选集不变 | **PARTIAL** |
| 7 | 离线缓存与续播 | `f6f045b` | 已下载集保留进度并进"继续观看" | 无离线缓存 | 离线播放缺失 | 无 | 本地存储 | 高（要下载器） | 后续批次（依赖下载能力） | — | **MISSING** |
| 8 | 展开后重评估方向 | `38dc217` | 设备展开时全局重算方向 | `LayoutDecision`/`FoldEnvironment` 已按窗口与铰链驱动 | 无（已达标） | 无 | 无 | 低 | 保持现有实现 | 同空间同结果 | **PASS** |
| 9 | 发现页全屏与继续观看 | `b24e1af` | 启动即全屏；Continue Playing 取代 Search Sources | 发现页有沉浸 Hero；无"继续观看"入口 | 继续观看缺失 | Hero 已沉浸 | 历史数据 | 低 | 详情/发现之外单独批次：历史首页入口 | 有历史时可继续播放 | **PARTIAL** |
| 10 | 发现页视觉与栅格 | `App/DiscoverView.swift`、`DiscoverArtwork.swift` | 大 Hero、横向架、评分徽标、按窗口调栅格 | `lib/ui/discover/discover_view.dart`（Hero+横向架+网格）；本轮接入评分徽标 | 专题/分类聚合较弱 | 徽标已统一 | TMDB | 低 | 本轮已完成徽标；栅格按 `LayoutDecision` 现有实现 | 窄/宽窗列数变化 | **PARTIAL** |
| 11 | 详情页 | `App/DiscoverDetailView.swift`、`DetailAurora.swift` | 参考图式 14 段 | `lib/ui/detail/unified_detail_view.dart` 已按 14 段落地 | 平台 Logo 评分、播出日历、剧照/预告片有数据态未验证 | 基本对齐 | TMDB + 站源 | 低 | 本轮完成顺序与字号；徽标替换星号 | 见 `881c18c` 报告 | **PARTIAL** |
| 12 | 全局搜索 | `App/DiscoverSearchView.swift`、`DiscoverSearchFilters.swift` | 搜索+筛选+来源状态 | `lib/ui/search/search_view.dart`（关键词+来源） | 筛选器、来源匹配状态弱 | 一般 | 站源 | 低 | 后续批次 | 能按来源过滤并显示状态 | **PARTIAL** |
| 13 | active subscription | 上游多处 | 启动只加载 active 订阅 | 已实现 active-source-scoped | 无 | 无 | 无 | — | 保持 | 切源取消旧任务 | **PASS** |
| 14 | 网盘 | `App/CloudDriveView.swift`、`CloudQRLoginView.swift` | 统一入口 + 真实授权 | `lib/ui/pan/*`，登录覆盖 2/8 | 覆盖不足 | 入口已统一 | 各盘授权 | 高 | 不统一协议、不伪造二维码 | 已登录盘可列文件 | **PARTIAL** |
| 15 | 直播/EPG | 上游 Live 相关 | 频道/收藏/节目单 | 直播有频道，无 EPG 数据 | EPG 缺失 | — | 真实 EPG 源 | 中 | 无数据不显示节目单 | 有 EPG 才出现 | **PARTIAL**（EPG MISSING） |
| 16 | 播放器 | 上游播放器 | 弹幕、跳过片头、轨道 | `lib/ui/player/**` 极简 HUD、轨道面板 | 弹幕/跳过缺失 | 已定极简风格 | — | 高 | 本轮不改 | 零差异 | **PARTIAL** |
| 17 | 设置/导航 | 上游 SettingsCatalog | 设置搜索、子页定位 | 设置页已有分组；无设置内搜索 | 设置搜索缺失 | — | 无 | 低 | 后续批次 | 能按关键词定位设置项 | **PARTIAL** |
| 18 | 设计系统 | `App/Glass*`、Motion/Typography | 玻璃、动效、字阶 | `ui/typography.dart`、`ui/motion.dart`、`liquid_glass.dart`、`rating_badges.dart` | 徽标与卡片体系待继续统一 | — | 无 | 低 | 本轮新增评分徽标组件 | 详情/发现同一组件 | **PARTIAL** |

## 2. 本轮实施（已完成）

1. **评分徽标组件** `lib/ui/widgets/rating_badges.dart`
   - `RatingSource`（tmdb/imdb/douban/trakt/rtCritics/rtAudience/metacritic/letterboxd）+ 品牌色 + 短名 + 素材槽位（`asset` 为 null 时画文字标记）。
   - `RatingValue`（来源+该平台口径分数+票数）、`rankedRatings()`（豆瓣→IMDb→Trakt→RT→TMDB→MC→LB，剔除无分/低票）。
   - `RatingBadgeRow`：`LayoutBuilder` 估算宽度，**单行、不换行、不截断数字**，放不下从尾部丢。
   - 不做任何跨平台换算。
2. **详情页评分行**改为徽标（`_RatingRow` 的星级图标被替换），年份/片长仍是图标+数值。
3. **发现页海报卡片**评分改为同一徽标（年份与评分分列）。
4. 详情页 06 段选集计数加 `ValueKey('detail-episode-count')`，测试不再依赖分隔符文案。

## 3. 明确 BLOCKED 的部分

- IMDb / 豆瓣 / Trakt / Rotten Tomatoes / Metacritic / Letterboxd 分数：**BLOCKED**。上游由 `Services/tmdb-match` Worker 聚合（`0006-trakt-ratings.sql`、`src/ratings.ts`），MAZHA 没有该服务、没有 Trakt client id、也没有豆瓣公开接口授权。不使用假数据填充。
- 品牌 Logo 矢量素材：上游打包在 `Assets.xcassets/Ratings/*.svg`，属各品牌商标且随 GPL-3.0 分发。本轮**不复制**，改用自制文字标记；如后续取得授权素材，填 `RatingSourceMeta.asset` 即可切换，调用方零改动。

## 4. 后续批次建议（按依赖）

1. 追剧/关注 + 仅 TMDB 官方数据的播出横条（依赖 TMDB `next_episode_to_air`）。
2. 详情加载失败自动尝试下一个站源（`0ae4533` 行为）。
3. 季选择弹层化 + 搜索并发进度隔离。
4. 历史页"继续观看"入口（复用现有历史数据）。
5. 设置内搜索。
6. 播放器弹幕/跳过片头（需专项）。
