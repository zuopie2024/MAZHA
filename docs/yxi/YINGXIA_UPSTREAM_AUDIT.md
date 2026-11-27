# YXI · 上游（tvbox-silicon）实际代码审计

审计时间：2026-11-27
上游仓库：https://github.com/jo32/tvbox-silicon
本地快照：`C:\pt\p0\yingxia`（`git clone --depth 50`，本次全部结论来自该快照的实际文件，不看 README、不看截图）

## 一、版本基准（可核验）

| 项 | 值 | 依据 |
|---|---|---|
| HEAD commit | `29e2f7d0c116992491cb37c4fb8079b69dd8bd2e` | `git log -1` |
| HEAD 时间 | 2026-11-27 02:39:11 +0800 | 同上 |
| HEAD 标题 | `Merge pull request #2497 from jo32/fix/tmdb-match-limiter-200` | 同上 |
| 近 30 天提交数（since 2026-10-28） | **471** | `git log --since=2026-10-28 --oneline \| wc` |
| 文件总数 | 1616 | clone 输出 |

近 15 条提交（`git log -15 --date=short`）：

```
29e2f7d 2026-11-27 Merge pull request #2497 from jo32/fix/tmdb-match-limiter-200
ceb3c28 2026-11-27 TestFlight: announce 1.7.7 (70)
98681d1 2026-11-27 Mac appcasts: 1.8.32
d2fa0ab 2026-11-27 Release 1.8.32 (70): Mac
667a023 2026-11-27 AltStore source: 1.8.32
66a32e7 2026-11-27 TMDB Worker: 200 lookups a minute per IP (was 20)
fa67ee2 2026-11-27 Release 1.8.32 (70): iPhone/iPad + Apple TV
ba7a202 2026-11-27 Merge pull request #2496 from jo32/fix/tmdb-no-daily-limit
7ca6121 2026-11-27 TMDB Worker: no daily cap on lookups
77a7c84 2026-11-27 Merge pull request #2495 from jo32/feat/mac-player-ios-controls
e2baf21 2026-11-27 Merge pull request #2494 from jo32/fix/scrub-preview-bandwidth
a75f155 2026-11-27 Mac player: the iPhone's controls instead of AVKit's
553f2a3 2026-11-27 Player title logo: show a match older than a week too
7fb4ac4 2026-11-27 iPhone seek bar: drive-file previews read only the frames they show
20caa94 2026-11-27 Merge pull request #2465 from lucaslus/fix/settings-search-jump-highlight
```

## 二、指定研究文件的真实体量

| 文件 | 字节 | 是否存在 |
|---|---|---|
| `App/DiscoverDetailView.swift` | 75,258 | 是 |
| `App/CloudQRLoginView.swift` | 8,656 | 是 |
| `App/CloudDriveView.swift` | 28,616 | 是 |
| `Sources/TVCore/CloudDriveQRLogin.swift` | 33,913 | 是 |
| `Sources/TVCore/TMDBMatch.swift` | 24,258 | 是 |

## 三、PR 依据核对（本轮用 `git log --all --grep="#N"`，只能证明「合并提交在本地历史里」）

| PR | 本地是否命中 | 命中的提交 |
|---|---|---|
| #606 | **未命中** | — |
| #1349 | **未命中** | — |
| #1475 | 命中 | `34abf7c Merge pull request #1475 from jo32/feature/2026-11-21-files-poster-wall` |
| #2496 | 命中 | `ba7a202 ... fix/tmdb-no-daily-limit`；内容提交 `7ca6121 TMDB Worker: no daily cap on lookups` |
| #2497 | 命中 | `29e2f7d ... fix/tmdb-match-limiter-200`；内容提交 `66a32e7 TMDB Worker: 200 lookups a minute per IP (was 20)` |
| #2516 | **未命中** | — |

结论：#606 / #1349 / #2516 在本次 `--depth 50` 快照的历史消息里查不到，**不能**凭印象描述其内容；要引用必须补 PR 元数据（GitHub API 或页面），本阶段不臆测。

## 四、`DiscoverDetailView.swift` 的真实结构（行号为实测）

| 行 | 符号 | 说明 |
|---|---|---|
| 7 | `struct DiscoverDetailView: View` | 主视图 |
| 32 | `details: TMDBMatch.Details?` | 元数据来源 |
| 33 | `dark: Bool` | 取色的明暗判定 |
| 34-35 | `seasons` / `catalogSeason` | 季筛选与当前目录季 |
| 183 | `identity(width:)` | Hero 身份块（背景 + Logo + 标题复合） |
| 230 | `metadata` | 国家/年份/时长等的拼接文案 |
| 242 | `resumeEntry: PlaybackHistoryEntry?` | 续播来源 |
| 265 | `continueButton(_:)` | 续播按钮 |
| 282 | `searchButton` | 站源搜索入口 |
| 298 / 311 | `startSources()` / `stopSources()` | 真实站源搜索的启停（不是假按钮） |
| 375 | `episodes(showsSeasonControl:)` | 选集区（含是否显示季控件） |
| 402 / 418 | `people(_:)` / `personCard(_:)` | 演员与主创 |
| 428 / 444 | `studioRail(_:)` / `studioCard(_:)` | 制作公司 |
| 453 / 470 | `genreRail(_:)` / `genreChip(_:)` | 类型轨 |
| 475 | `stillRail(_:)` | 剧照 |
| 490 | `trailerCard` | 预告片卡片 |
| 501 / 513 | `facts(_:)` / `fact(_:_:)` | 事实表 |
| 519 | `related(_:)` | 推荐 |
| 531 | `heading(_:)` | 分区标题 |
| 534 | `countries(_:)` | 国家名拼装 |
| 539 | `followItem: TMDBCatalog.Item` | 关注项 |
| 549 / 562 | `loadAiring()` / `loadSeason()` | 追剧/季加载 |
| 579 | `load(_:)` | 详情装载 |
| 754 | `DiscoverSourceEpisodes` | 站源剧集包装 |
| 764 | `currentMatch: SourceTitleMatch.Candidate?` | 当前匹配的站源候选 |
| 827 | `picker` | 换源选择器 |
| 873 | `DiscoverSourcePicker` | 换源列表 |
| 947 | `DiscoverDetailBackground` | 背景层 |
| 968 / 995 | `DiscoverTrailerScreen` / `DiscoverMobileTrailerScreen` | 预告片全屏（TV / 手机两套） |
| 1136 | `tvHero` | TV 版 Hero |
| 1201 | `tvOverviewScreen` | TV 版简介页 |
| 1220 | `tvFindSources()` | TV 版找源 |
| 1225 / 1257 | `tvEpisodeScreen(_:)` / `tvEpisodes(showsSeasonControl:)` | TV 版选集 |

关键词定位（`Select-String` 首次命中行）：`hero`→5/586/953、`logo`→187/188/435、`trailer`→19/105/106、`cast`→140/1100、`crew`→141/509/1101、`network`→430/435、`still`→21/78/86、`recommend`→147/689/1104、`rating`→214/217/545、`overview`→18/30/63、`runtime`→234/389/1267、`resume`→242/258/267、`site`→200/689/697。

**可确认的能力（有函数体支撑）**：Hero + Logo、国家/年份/时长元数据、TMDB 评分、简介、预告片（独立屏）、演员与主创、制作公司、类型、剧照、推荐、真实站源搜索（start/stop 生命周期）、换源候选列表、季/集切换、续播按钮（读播放历史）。

## 五、`CloudDriveQRLogin.swift` 的真实协议面（这是本轮最关键的结构证据）

| 行 | 事实 |
|---|---|
| 4-8 | 文件头注释逐条列出各网盘的授权差异（夸克/UC 用 ticket 换 cookie；百度二维码设 BDUSS/STOKEN/PTOKEN；阿里云盘给 refresh token；115 给 UID/CID/SEID/KID；天翼给 access token；123pan 给 Bearer；光雅 OAuth2） |
| 10 | `public enum Drive: String { case quark, uc, baidu, aliyun, pan115, tianyi, pan123, guangya }` —— **8 个网盘** |
| 11-17 | `Credentials { cookie, refreshToken?, accessToken?, serviceTicket? … }` —— 凭据形状按盘不同 |
| 19 | `Status { waiting, expired, signedIn(Credentials) }` |
| 22 | 注释：二维码文本为空表示该盘以图片形式下发 |
| 31 | `private init(drive:code:image:token:state:session:)` —— 有的盘要保留跨请求 session/cookie |
| 35-43 | `static start(_:)` 按盘分发：`startBaidu/startAliyun/start115/startTianyi/start123/startGuangya`；`quark/uc` 走下面通用分支 |
| 45-47 | 夸克/UC：`getTokenForQrcodeLogin` 取 `token`，二维码内容为 `drive.page(token)` |
| 50-68 | `poll()` 分发；夸克/UC 用 `getServiceTicketByQrcodeToken`：`2_000_000` = 成功带 `service_ticket`，`50_004_001` = 等待，其它 = 过期 |
| 88-103 | `complete(_:ticket:session:)`：访问账号页让站点下发 cookie，只保留目标域（含子域）的 cookie，并按 key 排序拼成 `k=v; k=v`；注释明确「FTY 播放器要求 cookie 与手机 ticket 同时存在」 |
| 108-131 | `quarkMobileTicket(_:)`：`https://pan.quark.cn/account/mobileinfo?pr=ucpro&fr=<client>&st=<ticket>` 拿手机 ticket |
| 131-146 | `startBaidu()`：`https://passport.baidu.com/v2/api/getqrcode`（`lp=pc`、`qrloginfrom=pc`、`gid`、`apiver=v3`…），二维码可能是图片 URL |
| 149-164 | `pollBaidu()`：`https://passport.baidu.com/channel/unicast`，`case 1` 已扫描未确认，`case 0` 取临时凭证继续 |

结论：上游是**每盘一套授权适配器**（不同端点、不同轮询码、不同凭据形状），并没有把协议「合并」成一套。这与 MAZHA 的 `PanQrProvider` 抽象方向一致，但上游覆盖 8 个盘，MAZHA 目前只有 2 个（见 `MAZHA_CLOUD_LOGIN_AUDIT.md`）。

## 六、TMDB 侧（`TMDBMatch.swift` 与 Worker 限流）

- `Sources/TVCore/TMDBMatch.swift`（24,258 B）承担「标题 → TMDB 条目」的匹配、季集信息与详情模型（`TMDBMatch.Details` / `SeasonSummary` / `EpisodeInfo` / `Person` / `Studio` / `Candidate`，被 `DiscoverDetailView` 直接使用：`:32`、`:34`、`:402`、`:428`、`:519`、`:966`）。
- Worker 限流有两次相邻改动，可直接引用提交而不是猜：
  - `7ca6121 TMDB Worker: no daily cap on lookups`（PR #2496）；
  - `66a32e7 TMDB Worker: 200 lookups a minute per IP (was 20)`（PR #2497，HEAD 合并）。
- 因此「限流 = 每 IP 每分钟 200 次、无每日上限」是**当前 HEAD 的事实**，而不是旧版本行为。

## 七、本轮未取证（不影响结论，但必须标注）

1. #606 / #1349 / #2516 的 PR 正文与 diff：本地 `--depth 50` 历史未包含，需补 PR 元数据。
2. Worker 的源码本身不在本仓库可见范围内（仓库里只见客户端与提交信息），限流只按提交信息登记。
3. 上游图片加载的具体实现文件未在本次指定清单内，未逐行核对（仅确认 `DiscoverDetailView` 使用 `[URL]` 与 `DiscoverStill`，见 `:475`、`:965`）。
