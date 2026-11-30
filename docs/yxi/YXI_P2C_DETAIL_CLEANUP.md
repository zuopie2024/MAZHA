# YXI-P2C 详情页视觉纠偏与追剧/观看记录整理

基线：`d133bf7`（追剧功能）+ `1383aea`（阶段二证据）
本轮只做「减重复、去多余按钮、调排列」，不改详情页整体方向，不改播放器/订阅源/网盘/收藏与历史数据。

## 一、顶部操作区

* **删除**「搜索片源」胶囊行（`DetailSearchSourceRow` 不再使用），同时移除详情页顶栏的搜索图标——详情页不再有两个搜索入口；底层搜索页 `SearchView` 未改动，仍可从「搜索」Dock 进入。
* **删除**顶部独立收藏按钮（`DetailFavoriteButton` 不再挂在顶栏）。站源收藏能力保留在「播放 / 收藏」快捷操作区里，收藏数据一条未动。
* **追剧胶囊替代原收藏位**：新增 `lib/ui/detail/detail_follow_capsule.dart` 的 `DetailFollowCapsule`（36 高、圆角 999、浅底+细边，压在海报上可读），状态「追剧 / 已追剧」，点击直接走现有 `WatchlistStore.toggle`，与阶段二同一套持久化。
* **电影不显示**：`canFollow` 为 false 时胶囊渲染 `SizedBox.shrink()`（真机验证：饥饿游戏电影页顶栏只有返回 + 分享）。
* 详情页下方的追剧按钮一并去掉：`DetailAirBar` 新增 `showFollowAction`，详情页传 `false`，横条只保留官方播出信息（`S1E26 · 2026-11-30` / 「暂无官方播出安排」），不再出现第二个关注入口。

## 二、评分位置

顺序改为 **Logo → 平台评分徽标 → 元信息胶囊 → 简介 → 播出信息**。

* 评分仍用 `RatingBadgeRow`（`RatingValue.tmdb(...)`、各源自有口径、单行、空间不足从尾部隐藏），`alignment: MainAxisAlignment.center` 使其在 Logo 正下方居中。
* 元信息胶囊（`_MetaCapsules`）去掉了原来重复的「TMDB x.x」一项，只留年份 / 片长 / 类型。
* 简介之后不再重复任何评分。

## 三、演员与人物

`_PeopleSection` 删除「导演 / 编剧 / 主演」三行文字标签，只保留头像横排 + 姓名 +（TMDB 有角色名时的）角色名：

* 人物数据未删：`tmdb.directors/writers/cast` 与站源 `vodDirector/vodActor` 仍完整读取，只是不再以大字标签堆叠。
* TMDB 无演员但有站源演员时，退化为一行小字演员名；两者都没有时整节隐藏。

## 四、类型

删除下方独立的「类型」胶囊区（`_ChipsSection(detail.genres)` 移除）。类型只出现在 Logo 下的元信息胶囊里，不再重复。

## 五、详细信息

* 删除「片长」（已在元信息胶囊）。
* 删除「站源年份」（已在元信息胶囊）。
* 保留真正额外的信息：状态 / 原始标题 / 原始语言 / 地区 / 上映日期 / 季数 / 集数 / 站源地区 / 站源备注。
* `rows` 为空时整段 `SizedBox.shrink()`，不留空白标题。

## 六、追剧与观看记录分离

| | 追剧 | 观看记录 |
| --- | --- | --- |
| 数据源 | `WatchlistStore`（`watchlist.v1`） | `watchHistoryProvider` / `visibleWatchHistoryProvider` |
| 含义 | 主动关注某部剧，看官方下一集 | 实际播放过的作品与进度 |
| 入口 | 我的 → 追剧（`WatchlistEntry`） | 我的 → 观看记录（新增 `HistoryEntry`） |
| 页面 | `WatchlistView` | `HistoryView`（既有页面，未改） |

新增 `lib/ui/history/history_entry.dart`（入口行：「观看记录 / 40 条 · 继续上次进度」），与追剧入口并列在「库」区，各自 push 各自页面；两套存储互不读写，**取消追剧不清历史**（真机验证：取消追剧后 40 条历史不变）。

## 七、真机证据（W25，SM-W9025 内屏 1856×2160 / 420dpi）

| 截图 | 内容 |
| --- | --- |
| `p2c_0_before_2163_detail_top.png` | 改前（2163）：搜索片源胶囊 + 收藏星 + 分享、评分在简介下方、下方还有追剧横条 |
| `p2c_1_after_2165_movie_no_follow_no_rating_dup.png` | 改后电影页：顶栏只有返回+分享（无追剧）、`TMDB 6.9` 居中在 Logo 下、胶囊 2015/136 分钟/动作/冒险/科幻、无播出横条 |
| `p2c_2_after_2165_tv_rating_capsules_synopsis_air.png` | 改后剧集页：评分居中 → 胶囊 → 小字简介 → `S1E26 · 2026-11-30 第 26 集`（只读，无追剧按钮） |
| `p2c_3_after_2165_people_no_labels_details_trimmed.png` | 演员只有头像/姓名/角色；制作公司；详细信息已无片长与站源年份；无类型区 |
| `p2c_4_after_2165_followed_capsule_toast.png` | 顶部胶囊点击后变「已追剧」+ SnackBar「已追剧，可在「追剧」里看官方播出」；该剧无下一集时横条显示「暂无官方播出安排」 |
| `p2c_5_mine_two_entries_1follow_40history.png` | 我的：追剧「已关注 1 部」+ 观看记录「40 条」两个独立入口 |
| `p2c_6_mine_two_entries_2follow_40history.png` | 关注第二部后：追剧 2 部、历史仍 40 条（两套数据互不影响） |
| `p2c_7_watchlist_two_rows_sorted.png` | 追剧列表：有官方日期的在前（S1E9 · 2026-11-30），无日期显示「暂无官方播出安排」 |

## 八、结论

| 项 | 结论 |
| --- | --- |
| 删除搜索片源按钮与占位、底层搜索能力保留 | PASS |
| 追剧胶囊替代收藏按钮、状态切换、调用 `WatchlistStore` | PASS |
| 下方重复追剧按钮去除（横条改为只读播出信息） | PASS |
| 电影不显示追剧入口 | PASS（饥饿游戏真机） |
| Logo → 评分 → 胶囊 → 简介 顺序与居中 | PASS |
| 评分单行、不换算、不重复 | PASS |
| 演员区去掉导演/编剧/主演标签、人物数据保留 | PASS |
| 类型重复区删除 | PASS |
| 详细信息去重（片长/站源年份）且空段隐藏 | PASS |
| 追剧 / 观看记录两个独立入口与两套数据 | PASS（关注 1→2→1，历史恒 40 条） |
| 无重复信息、删除模块无异常空白 | PASS（逐屏检查） |
| 外屏 / 半展开 / 横屏 | NOT TESTED（设备全程展开，未用改分辨率伪造） |
