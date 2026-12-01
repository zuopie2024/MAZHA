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
