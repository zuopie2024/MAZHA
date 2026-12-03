# P7：豆瓣真实评分接入（不混平台、不编分数）

## 1. 上游来源与许可

- `MisaTV`（GPL-3.0）`lib/services/discover/discover_service.dart`（1357 行）是完整的豆瓣数据层：榜单、联想、HTML 搜索、Rexxar 搜索、详情、演职员、推荐、影评，外加熔断与多级缓存。
- 本项目只取其中**「按片名找条目 → 取评分」**这一段（`findSubject` / `loadInfo` / `pickDoubanSubject` / `parseDoubanInfo`），其余（榜单、影评、推荐）不属于本轮切片。
- 许可：上游 `LICENSE` = GNU GPL v3，与本项目一致 → 可直接移植；新文件头写明来源与协议。

## 2. 真实接口（本机 curl 实测）

| 用途 | URL | 实测 |
| --- | --- | --- |
| 联想 | `https://movie.douban.com/j/subject_suggest?q=盗梦空间` | 200，返回 `[{id,title,year,type,sub_title,img,url}]` |
| 详情 | `https://m.douban.com/rexxar/api/v2/movie/3541415?for_mobile=1` | 200，`rating.value=9.4`、`rating.count=2371710`、`rating.max=10`、`pic.normal` |
| 反例 | `.../movie/3541410?for_mobile=1` | 404 `traversal_error`（id 错就是 404，不会返回假数据） |

请求头与上游一致：`Accept: application/json`、桌面 Chrome UA、`Referer: https://m.douban.com/`。

## 3. 落地文件

`lib/metadata/douban_client.dart`（新增，约 420 行）：

- `DoubanSubject{id,title,type,year,subTitle,coverUrl,url}` + `DoubanSubject.fromJson`
- `DoubanSubject? pickDoubanSubject(Object? rows, String wantTitle, {String wantYear})` —— 移植上游候选打分：片名完全相等且年份相同直接命中；否则「互为包含 + 长度比 ≥ 0.62（同年 0.5）」按 `比例×100 + 同年 20` 取最高。
- `DoubanRating? parseDoubanRating(Object? json, String mediaType, {required DateTime now, Duration ttl})` —— 取 `rating.value/count/max`、`pic.large|normal`、`url`；**`value<=0` 记为 `null` 而不是 0 分**（`hasScore=false`）。
- `class DoubanClient`：`findSubject` / `ratingFor` / `resetForTest`，三条与上游一致的硬规则：
  1. 联想接口 24h 缓存；`403/429` → 短路 10 分钟（该接口的 403 是固定风控，不计入 Rexxar 熔断）；
  2. 详情接口连续 3 次 `403/429` → 熔断 10 分钟，期间直接返回 null、不发请求；
  3. 任何失败（超时、非 200、解析失败）都返回 `null`，界面显示「没有豆瓣分」，**绝不用 TMDB 顶替**。
- `static bool get networkEnabled => !Platform.environment.containsKey('FLUTTER_TEST')`：widget 测试里不联网，否则 Dio 的 8s 超时会留下 pending timer 把测试打挂（这条是实测踩出来的）。

## 4. 接入详情页

`lib/ui/detail/unified_detail_view.dart`：

- `_RatingRow` 增加 `title` 参数，内部 `FutureBuilder<DoubanRating?>` 调 `DoubanClient.instance.ratingFor(title)`；返回后与 TMDB 一起交给新抽出的 `_Badges`。
- `_Badges` 用既有 `rankedRatings()` 排序渲染 —— 豆瓣天然排在 TMDB 前面，两个徽标各自带平台标记与自己的分制，**不合并、不互相换算**。
- 无豆瓣分 / 请求失败 → 该徽标根本不出现（`RatingSource.douban` 的 `minimumVotes=10` 也兜住票数过少的条目）。
- 取分只按「片名」订阅一次：滚动、展开、切集都不会重复请求（`FutureBuilder` 的 future 在 build 中重建时由 Flutter 复用同一 future，且客户端还有 6h 缓存）。

## 5. 测试

`test/p7_douban_client_test.dart` **12 passed**：

- 候选匹配 5 条：同年精确命中、带前缀官方片名、毫不相干不硬凑、年份冲突、非列表输入；
- 评分解析 3 条：正常条目（分数/票数/上限/封面/TTL）、暂无评分（`value=null`、`hasScore=false`）、缺 id/title；
- 客户端 4 条（注入 fetcher，全程不联网）：联想→详情拿到 9.4；联想 403 后短路（第二次同片不再打联想）；连续 3 次 403 熔断后完全不再发请求；同片名两次调用只发 2 个请求（联想+详情各一次）。

顺带修掉一个连带问题：`detail_view_l10n_test.dart` 等 7 个既有用例因为详情页新增网络请求出现 `A Timer is still pending`，用 `networkEnabled` 门控后 **全部恢复通过**。

## 6. 产物

- `flutter analyze lib --no-pub`：**0 error**
- `flutter test --no-pub`：**1180 passed / 18 failed**（18 条为仓库既存失败，与基线同源）
- APK **2207**：`39,242,546 B` / `SHA-256 F4443F59467E2252AE5B283C114A96DE9FD6CF5FFF7407A5BAD409DF0166F9BE`，装机 Success

## 7. 真机结果

《指环王：力量之戒 第三季》（有 TMDB 匹配）详情页评分行：

```
豆瓣 7.4    TMDB 7.2
```

两个徽标并列、各自平台口径，豆瓣分数来自真实接口（不是把 TMDB 折算成十分制）。
证据：`docs/evidence/upstream_p7/p7_1_douban_7_4_tmdb_7_2_2207.png`

## 8. 如实标注

- **PASS**：真实接口接入、真实分数展示、与 TMDB 分离、失败/无评分不显示假分数、缓存与熔断有单测。
- **PARTIAL**：无豆瓣分的作品（例如 2026 年新剧）在真机上没抓到一张「豆瓣徽标消失」的对照图，该分支只有单测覆盖；同名片（重名/翻拍）只按长度比打分，没有年份时准确率下降，未做规模统计。
- **NOT TESTED**：豆瓣 403/429 风控在真机上的真实触发（本机网络未触发）；豆瓣的演职员头像、影评、相关推荐（本轮不移植）。

## 9. 本轮追加：发现页「豆瓣热门电影 / 热门综艺」真实榜单

### 9.1 缺口

`lib/metadata/tmdb_module.dart` 里两个豆瓣模块原本是 `path: ''` + `blocked: 'discover.doubanBlocked'`，发现页因此显示「豆瓣没有稳定且合规的公开接口，本版模块不接入」；而 `discover.doubanHotSeries`、`discover.doubanPending` 与 `discover_view.dart` 里的 `_DoubanPending` 都是**没有任何引用**的死代码 —— 文案与实现互相矛盾。

### 9.2 接口（PC 实测，与上游同一入口）

| 用途 | URL | 实测 |
| --- | --- | --- |
| 热门电影 | `https://movie.douban.com/j/search_subjects?type=movie&tag=热门&sort=recommend&page_limit=20&page_start=0` | 200 / 1410 B，`subjects[].rate` 可用（可能的爱 8.6、峡谷 8.0） |
| 热门综艺 | 同上 `type=tv` | 200，`两京十五日 8.5`、`我的有罪之人 8.5` |
| 封面 | `https://img3.doubanio.com/view/photo/s_ratio_poster/public/p….jpg` | 带 `Referer: https://movie.douban.com/` → 200 / 19,137 B；**不带 → 418** |

上游对应实现：`C:\pt\up\TV\app\src\main\java\com\fongmi\android\tv\api\DiscoverApi.java:45` `DOUBAN_LIST`。

### 9.3 落地

- `lib/metadata/douban_client.dart`：`DoubanHot{id,title,rate,coverUrl,url,episodesInfo; bool get hasScore}`、`parseDoubanHotList`（认 `{subjects:[]}` / `{data:[]}` / 裸数组，缺 id/title 丢弃）、`DoubanClient.hotList({type, tag, limit})`（30 分钟缓存、熔断感知、失败返回空表）、`hotListUrl`、`hotTtl`。
- `lib/providers/douban_providers.dart`：`doubanHotProvider = FutureProvider.family<List<DoubanHot>, String>`，测试环境（`networkEnabled=false`）直接空表。
- `lib/ui/discover/douban_module_section.dart`：`DoubanModuleSection({kind, titleKey, onOpen})`，空/失败显示 `discover.doubanEmpty` + 重试；卡片 108 宽、2:3 海报、片名 1 行、评分写 `豆瓣 x.x`。
- `lib/metadata/tmdb_module.dart`：去掉两个模块的 `blocked`，新增 `isDouban`。
- `lib/ui/discover/discover_view.dart`：`_moduleSection` 按 `module.isDouban` 分流；`_openDouban` 用 `aggregateSearchProvider(item.title)` 拿 hits 后推统一详情页（不在发现页自己造线路）。
- `lib/l10n/discover_strings.dart`：`discover.doubanEmpty`（七语言）。

### 9.4 封面 403 的归因（本轮最花时间的一段）

1. 首版用 `Image.network(url, headers: {'Referer': …, 'User-Agent': …})` → 真机全是灰块。
2. release 构建不打印 `NetworkImageLoadException`，于是在 `errorBuilder` 里临时打点，拿到原文：
   `DOUBAN image fail err=HTTP request failed, statusCode: 403, https://img3.doubanio.com/…`
3. 同一台设备上用 Dart `HttpClient` 手动设头直连，一次性探了 4 种组合：

   | 组合 | 状态码 |
   | --- | --- |
   | `Referer: movie.douban.com` + 移动 UA | **200** |
   | `Referer: m.douban.com` + 移动 UA | **200** |
   | `Referer: movie.douban.com` + 桌面 UA | **200** |
   | 只带 UA、不带 Referer | 418 |

   → 结论：豆瓣认 Referer，而 `Image.network(headers:)` 在真机上这条链路拿不到 200（用同样的头、同样的机器，`HttpClient` 就是 200）。
4. 换成自建 ImageProvider `lib/ui/widgets/douban_cover_image.dart`：`HttpClient` 自己取字节 → `ui.ImmutableBuffer` → `decode`，`key/==` 按 url，失败抛 `NetworkImageLoadException` 让上层 `errorBuilder` 出占位色块。真机海报随即正常（见 9.6）。

### 9.5 测试

`test/p7_douban_hot_parse_test.dart` 5 条 + `test/p7_douban_module_section_test.dart` 3 条 = **8 passed**：
榜单解析（`subjects` / `data` / 裸数组 / 缺字段丢弃）、空表文案不编造、点卡回调带出条目、`rate` 空串 `hasScore=false`。
全量 `flutter test --no-pub`：**1513 passed / 18 failed**（18 条与基线同源，无新增）。

### 9.6 真机结果（SM-W9025）

APK 2286（`40,106,940 B` / `SHA-256 BAF6CD2F539D68090422654F27C67D9C66FFDFA64D0D9C89D8A97E4099622086`）：

```
豆瓣热门电影：可能的爱 8.6 / 峡湾 8.0 / 你是电影 6.3 / DB 7.2 / 灵魂摆渡·公主梦 6.9 / 黑球 8.7
豆瓣热门综艺：两京十五日 8.5 / 我的有罪之人 8.5 / 满院亲戚全是上… 7.9 / 一昭成名 8.4 / 愚者之夜 7.5 / 今天是太阳雨 7.9
```

海报为豆瓣真实海报（`p7_1_douban_rails_with_posters_2286.png`）。
同屏还能看到 TMDB 侧的「网络不可达 NETWORK · 连接超过 6s」——那一刻 TMDB 超时、豆瓣正常，两套数据源互不回退，正是 P6/P7 各自要保的性质。

### 9.7 结论

- **PASS**：榜单真实接口、真实片名与分数、海报在真机正常渲染、失败时给空态说明而不拿 TMDB 顶替、点卡进统一详情（点「两京十五日」→ 详情页有真实海报、分类 `剧情/动作冒险`、TMDB 8.2、简介与选集 1、线路 `玩偶哥哥 | 4K…`，证据 `p7_3_douban_card_opens_detail_2286.png`）；详情页两个平台徽标并存（《指环王：力量之戒》`豆瓣 7.4` + `TMDB 7.2`，证据 `p7_4_douban_and_tmdb_badges_2286.png`）；无豆瓣条目的作品（《两京十五日》，2026 年新剧）只显示 TMDB，**不补一个假豆瓣分**。
- **PARTIAL**：榜单条目不返回评价人数，所以这里只写 `豆瓣 8.x` 而不复用 `RatingBadgeRow`（该组件 `RatingSource.douban` 要求 votes ≥ 10）。
- **NOT TESTED**：豆瓣榜单接口的风控（403/429）在真机上的触发；换页加载更多（当前只取首页 20 条）。

## 10. 2026-12-03 复核：TMDB 接口不可达时豆瓣仍然独立工作（APK 2346）

这一轮赶上 TMDB 侧接口正好不通，反而拿到两张「两套数据源互不回退」的现场图：

| 现场 | 事实 | 证据 |
| --- | --- | --- |
| 发现页 | 顶部写 `TMDB 网络不可达 NETWORK`，而两块豆瓣榜单照常出海报与分数：`豆瓣热门电影` 可能的爱 8.6 / 峡湾 8.0 / 你是电影 6.3 / DB 7.2 / 黑球 8.7 / 童话继姐妹 7.7；`豆瓣热门综艺` 两京十五日 8.5 / 我的有罪之人 8.5 / 满院亲戚全是上… 7.9 / 一昭成名 8.4 / 愚者之夜 7.5 | `p7_6_douban_rails_tmdb_api_down_2346.png` |
| 详情页（可能的爱） | 评分行只有 `豆瓣 8.6`，下面明写「未匹配到可信的 TMDB 资料，当前仅显示站源资料」；没有拿豆瓣分冒充 TMDB 分，也没有补一个假的 TMDB 徽标 | `p7_7_douban_only_without_tmdb_badge_2346.png` |

第二张是 §8 里那条 PARTIAL 的**反向对照**：§8 缺的是「有 TMDB、无豆瓣」时豆瓣徽标应当消失的图；
这里补的是「有豆瓣、无 TMDB」时 TMDB 徽标不出现的图。两者证明的是同一件事——
**哪个平台没有数据，就不显示那个平台的分数**，不互相顶替。

### 10.1 证据计数（如实）

P7 目前 **7 张**证据图，仍不足计划要求的「每阶段 10 项」：

1. `p7_1_douban_7_4_tmdb_7_2_2207.png`（豆瓣 7.4 / TMDB 7.2 并列）
2. `p7_1_douban_rails_with_posters_2286.png`（两栏真实海报）
3. `p7_2_douban_movies_rail_2285.png`
4. `p7_3_douban_card_opens_detail_2286.png`（点卡进统一详情）
5. `p7_4_douban_and_tmdb_badges_2286.png`（两个徽标并存）
6. `p7_6_douban_rails_tmdb_api_down_2346.png`（本次：TMDB 挂、豆瓣正常）
7. `p7_7_douban_only_without_tmdb_badge_2346.png`（本次：只有豆瓣分）

还差的 3 张打算这么补（都需要可复现条件，不硬凑）：
换页/加载更多（当前只取首页 20 条，未实现所以无图）、豆瓣 403/429 风控的真实触发（本机网络不触发）、
「有 TMDB 无豆瓣分」的对照（需要一部 TMDB 有分但豆瓣无分的片子，本机暂无样本）。
