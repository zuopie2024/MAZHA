# P10 第四片：收藏页 + 我的入口 + 详情页收藏开关

## 1. 这一片解决的问题

P10 前三片把「接着看」补成了闭环（详情页续播按钮、95% 已看完判定、我的「继续观看」卡），
但**收藏**这一路是断的：

| 环节 | 改前状态 |
| --- | --- |
| 存储 | `favorites.v1` 一直在写（`lib/data/favorites.dart`，含墓碑、身份迁移、备份/WebDAV） |
| 详情页入口 | **P2G-C3 把顶栏收藏整体下架**，横条注释原文「收藏功能整体下架，顶栏不再提供收藏入口」；`favoritedUnused` 变量留着但没人用 |
| 列表页 | **没有** `FavoritesView`（全仓零命中），只在 `data_hub_view.dart` 里列成一小段 |
| 我的页入口 | 只有「数据」hub 一个抽屉入口，用户得先猜到它在哪里 |

结论：数据层齐全，**缺的是入口与列表页**。这一片只补这两处 + 把收藏写回详情页，
不动存储格式、不动墓碑与同步协议。

## 2. 改动

### 2.1 收藏列表页（新文件）

`lib/ui/favorites/favorites_view.dart`

- `class FavoritesView extends ConsumerStatefulWidget`，`initState` 里 `unawaited(_load())`，
  `_load()` 走 `ref.read(favoritesProvider.notifier).load()`（真实磁盘 → 内存）。
- 列表按 `updatedAt` 降序（最近收藏在前），标题 `收藏 · N`，N 是 store 里的真实条数。
- 逐行 `_FavoriteRow`：`VodImage(url: favorite.vodPic)` 62×86 海报 +
  作品名（最多两行）+ `siteKey` + `收藏于 yyyy-MM-dd` + 右侧「取消收藏」心形按钮。
- 点击行 → `openUnifiedDetail(context, siteKey:, vodId:, vodName:)`（与搜索结果同一条详情链路）。
- 取消收藏 → `ref.read(favoritesProvider.notifier).remove(favorite.identity)`（走 store，写墓碑），
  并把站源与日期一起从列表移除。
- 空态：`还没有收藏` + `在作品详情页点「收藏」，这里就会出现` + 返回。
- `_formatDay(int millis)`：`<= 0` 返回「时间未知」，不编日期。

### 2.2 我的页入口（新文件）

`lib/ui/favorites/favorites_entry.dart`

- `class FavoritesEntry extends ConsumerWidget`，样式与既有 `WatchlistEntry` 一致
  （`Material` + `InkWell` + 图标 + 标题 + 副标题 + chevron），
  副标题按真实条数切换：`已收藏 N 部 · 点开回看` / `在详情页收藏后在这里统一回看`。
- 单独成文件的原因同 `data_hub_entry.dart`：`mine_view.dart` 有「源码不得残留中文字面量」的守卫。

`lib/ui/mine/mine_view.dart`：在 `const DataHubEntry(),` 之后插入
`const FavoritesEntry(),` 与 `const WatchlistEntry(),`（追剧的入口组件早就存在，只是一直没被挂上）。

### 2.3 详情页收藏开关（恢复写入路径）

`lib/ui/detail/unified_detail_view.dart`

- 新增 `Future<void> _toggleFavorite()`：按 `resolveFavoriteScope(siteKey:…, records:…, activeUrl:…)`
  算出订阅作用域，然后 `favoritesProvider.notifier.toggle(siteKey:, vodId:, vodName:, vodPic:, subscriptionId:, origin:)`；
  成功后 `AppFeedback.show`（`已收藏，可在「收藏」里回看` / `已取消收藏`），并写日志
  `DETAIL favorite result=… site=… vod=… scope=sub|none`。
- 主操作组（`ConnectedButtonGroup`）在「追剧」与「播出日历」之间插入一个**图标位**：
  `favorited ? Icons.favorite_rounded : Icons.favorite_border_rounded`，`selected: favorited`，
  `tooltip` 切换「收藏 / 取消收藏」。不占主按钮宽度（`flex` 默认 1），窄屏靠 P11 的 `shrinkToFit` 兜住。
- `favoritedUnused` 改名为 `favorited`（它本来就在算同一个身份，只是没人消费）。

## 3. 测试

`test/p10_favorites_view_test.dart` **4 passed**：

1. 空收藏 → 显示「还没有收藏」，不显示「已收藏」，标题 `收藏 · 0`；
2. 两条记录 → 标题 `收藏 · 2`、站点与日期可见、**按 `updatedAt` 降序**（比较两行的 `dy`）；
3. 点「取消收藏」→ 该行消失、标题回到 `收藏 · 0`、`container.read(favoritesProvider)` 为空；
4. `FavoritesEntry` 在 2 条收藏时显示 `已收藏 2 部 · 点开回看`。

数据直接预置进 `SharedPreferences`（`favorites.v1`）再 `load()`：`toggle` 的 `updatedAt` 只能取当前时间，
widget 测试的 fake async 里用 `Future.delayed` 拉开时间差会**永久挂起**（第一版就这么挂过一次，
命令被移到后台），所以改成写盘 → `load()` 的真实路径。

踩坑两条：

- 测试必须 `import 'package:material_ui/material_ui.dart'` 用它的 `MaterialApp`，
  用 `package:flutter/material.dart` 会 `No MaterialLocalizations found`（`AppBar` 依赖）；
- `FavoritesStore.toggle` **没有** `at` 参数，别照 `history` 的写法猜。

## 4. 验证

- `flutter analyze lib --no-pub`：**0 error / 308 issues**（与基线同集）；
- 全量 `flutter test --no-pub`：**1387 passed / 18 failed**（18 条为仓库既存失败，与基线 `C:\pt\p0\base_fail.txt` 同集）；
- APK **2242**：`39,506,254 B` / `SHA256 66CE3AA94BEA9C5B719DC22FCEC48E8501C2348C627DEB96D75BA72C52B75CA4`，`adb install -r` Success。

### 真机（SM-W9025 内屏 1856×2160 / 420dpi）

| 步骤 | 结果 |
| --- | --- |
| 我的页 | 「收藏 / 在详情页收藏后在这里统一回看」入口在 `(928,1445)`，下面是「追剧 / 关注后看 TMDB 官方播出」 |
| 收藏页（空） | `收藏 · 0` + 心形空态 + 「在作品详情页点「收藏」，这里就会出现」 |
| 详情页（《749局秘档：始皇陵下有人》，AI剧┃弹幕） | 主操作组五个位置：搜索片源 / 换源 / 追剧 / **收藏（心形）** / 播出日历；点收藏后心形变实心 |
| 日志 | `DETAIL favorite result=FavoriteToggle.added site=AiDj vod=7701396312436001817 scope=sub` |
| 我的页（回看） | 「收藏 / **已收藏 1 部** · 点开回看」 |
| 收藏页（1 条） | `收藏 · 1` + 海报 + 名称 + `AiDj` + `收藏于 2026-12-02` + 实心心形 |
| 追剧入口 | 「追剧 / 已关注 3 部 · 官方播出日期」→ 进入追剧页，3 部真实作品（两京十五日 / 指环王：力量之戒 / Amici） |

证据：`p10_8_mine_favorites_entry_2242.png`、`p10_9_favorites_page_one_item_2242.png`、
`p10_10_detail_favorite_selected_2242.png`、`p10_11_watchlist_from_mine_2242.png`、
`p10_12_detail_favorite_log_2242.txt`。

## 5. 结论

- **PASS**：收藏页、我的入口、详情页收藏开关三处接线打通；条数来自真实 store；
  取消收藏走 store（写墓碑）；追剧入口复用既有 `WatchlistView`。
- **PASS（数据协议未动）**：`favorites.v1` 身份仍是 `FavoritesStore.identityOf`（含订阅作用域），
  墓碑、备份、WebDAV 路径完全不变，未做任何迁移。
- **PARTIAL**：收藏页「点行 → 打开详情」在真机上没取到「站源仍存在」的样本截图
  （收藏的 AiDj 作品详情能进，但没逐条截图）；取消收藏的真机截图也没拍（只有单测覆盖）。
- **NOT TESTED**：收藏跨设备同步（WebDAV）与收藏身份迁移在这个入口下的行为，仍按既有 `docs` 里的
  验证口径（`MAZHA_BLOCKED_AND_UNVERIFIED_REGISTER.md` B-07）另行取证。

## 6. 补证（APK 2244 真机，把上面两条 PARTIAL 收掉一条半）

同一台 SM-W9025（1856×2160 / 420dpi），APK **2244**：

| 步骤 | 现场 |
| --- | --- |
| 我的 → 收藏（`已收藏 1 部 · 点开回看`）→ 点行 | 打开《749局秘档：始皇陵下有人》详情页，操作组显示 **`取消收藏`**（收藏态跨页保持） |
| 返回收藏页 → 点行尾 `取消收藏` | 标题变 **`收藏 · 0`**，空态「还没有收藏 / 在作品详情页点「收藏」，这里就会出现」 |

证据：`p10_13_favorite_row_opens_detail_2244.png`、`p10_14_favorite_removed_empty_2244.png`。

因此：

- 「点行 → 打开详情」由 PARTIAL 升为 **PASS**（AiDj 站源在订阅内、详情真实渲染）；
- 「列表内取消收藏」由 PARTIAL 升为 **PASS**（条数与空态同步变化）；
- 仍为 **PARTIAL** 的只剩「详情页心形 → 再点取消」这条反向路径（上一轮只取证了「加」）；
- **NOT TESTED** 不变（跨设备同步、身份迁移）。


## 7. 追剧行可点进详情（APK 2253）

问题：追剧列表（`lib/ui/watchlist/watchlist_view.dart`）的行只有「取消追剧」一个动作，点了进不了作品；而收藏页在 P10 第四片已经能点行回详情。两处体验不一致。

改法：

- `_FollowRow` 增 `required VoidCallback onOpen`，整行包进 `InkWell(onTap: onOpen, borderRadius: 12)` + `Padding(vertical: 4)`（不改变原有布局高度语义）。
- 页面 State 新增 `Future<void> _openShow(FollowedShow show)`：`aggregateSearchProvider(show.title)` 真实搜一次 → `SoftFadeRoute` 推 `UnifiedDetailView(title: show.title, year: '', hits: hits)`；搜索异常按空 hits 处理（详情页自己给空态，不伪造结果）。

真机（APK **2253**，`39,935,180 B`，`SHA256 C404173E5C055AA052937F9F9489954AE3B27024A30D334FCBE3F1EAF4CDB876`）：

| 步骤 | 现场 |
| --- | --- |
| 我的 → 追剧 | `追剧` 页 3 部（两京十五日 / 指环王：力量之戒 / Amici），行内 `暂无官方播出安排` + `取消追剧` |
| 点「两京十五日」行 | 进统一详情页，标题 `两京十五日`，操作组 `搜索片源 / 换源（48） / 追剧(已选) / 收藏 / 播出日历`，底部 `TMDB 正在匹配` |

证据：`p10_15_watchlist_rows_2253.png`、`p10_16_follow_row_opens_detail_2253.png`。

结论：**PASS**（点行进真实聚合搜索结果生成的详情页）；`year: ''` 未回填（追剧记录里没存年份）→ 该细节记 **PARTIAL**。