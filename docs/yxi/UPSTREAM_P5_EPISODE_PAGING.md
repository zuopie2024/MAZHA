# P5 265 集不再一次铺满：「全部集数」抽屉分页 + 正序/倒序

## 1. 现场（APK 2333，公网站源 AI剧《异界争雄录》，站源 265 集）

详情页 `选集 265` → 点「查看集数」，「全部集数」抽屉里 265 张集卡一次性铺进一个可滚动的网格：
顶部只有一行 `AI剧 | 弹幕 · AI · 站源 265 集`，**没有正序/倒序、没有分组**。
用户想找第 200 集只能一路滑；在长列表里也看不出当前这一屏属于哪一段（证据 `p5_40_episode_sheet_unpaged_before_2333.png`）。

怪的是仓库里这套能力**早就写好了**：`lib/ui/detail/episode_selection.dart` 有
`kEpisodePageSize = 50`、`EpisodeOrder`（正序/倒序）、`episodePageCount/episodePageBounds/episodePageSlice/episodePageLabel`，
但只有同文件的 `EpisodeSelectionPanel`（被 `unified_detail_view.dart:666` 的「线路与选集」区块用）吃它；
而搜索/聚合进入的详情页用的是 `detail_episode_media.dart` 的紧凑选集条 + `_EpisodePickerSheet`，
这条路**完全没接**分组与排序。

## 2. 修法（只改抽屉这条渲染路径，复用既有纯函数）

`lib/ui/detail/detail_episode_media.dart`：

```dart
import 'episode_selection.dart';

class _EpisodePickerSheetState extends ConsumerState<_EpisodePickerSheet> {
  EpisodeOrder _order = EpisodeOrder.ascending;
  int _page = 0;

  // build 内：
  final int rows = official.isEmpty ? total : official.length;   // 站源集 + TMDB 补的「站源无此集」行
  final int pages = episodePageCount(rows);
  final int page = _page.clamp(0, pages - 1);
  final int mappedPage = _order == EpisodeOrder.ascending ? page : pages - 1 - page;
  final (int pageStart, int pageEnd) = episodePageBounds(rows, mappedPage);
  final List<int> shownRows = <int>[for (int i = pageStart; i < pageEnd; i++) i];
  if (_order == EpisodeOrder.descending) { /* 页内反转 */ }
```

- 标题下多一行：左「当前分组标签」（`episodePageLabel(rows, mappedPage)`），右「正序/倒序」开关（`TextButton.icon`，箭头向上/向下）。
- 页数 > 1 时出页码条（横向 `ListView`），标签**跟着显示顺序**：正序 `1-50 … 251-265`，倒序 `251-265 … 1-50`。
- 网格 `itemCount` 改成当前页条数，`itemBuilder` 里 `final int i = shownRows[slot];` —— **`onPlay(i)` 传回站源真实下标**，不是「本页第几张」（否则点第 51 张会播第 1 集）。
- 切季时 `_page = 0`；每页渲染最多 50 张卡，265 集的抽屉不再一次性构造 265 个 `InkWell`。

顺手修的一处（同一个 bug 的另一个副本）：`episode_selection.dart` 的页码 chip 原来无条件用
`episodePageLabel(len, p)`，而切片在倒序时是 `pages-1-p` —— 会出现「点 1-50 却看到 251-265」。
现在 chip 标签也按 `_order` 映射，正序行为不变。

## 3. 布局踩坑

加上「分组标签 + 正序/倒序」「页码条」两行后，抽屉的 `Column` 在 800×600 测试面（`0.82 * 600 = 492` 上限）里
出现 `A RenderFlex overflowed by 19 pixels on the bottom.`——原来的网格用 `ConstrainedBox(maxHeight: episodePickerGridMaxHeight(h))`
硬吃固定高度。改成 `Flexible(fit: FlexFit.loose, child: ConstrainedBox(...))`：剩余空间不够时网格自己收缩，
真机 265 集（每页 50 张）也不会被顶出去。注意是 **loose**：用默认 tight 会把网格拉满，短列表又变回「下面一大片空白」。

## 4. 测试

`test/p5_episode_sheet_paging_test.dart` **5 passed**：

| 用例 | 断言 |
| --- | --- |
| 120 集分三页 | 页码条 `1-50 / 51-100 / 101-120` 都在；初始只渲染第一页（`第 1 集` 在，`第 51 集`/`第 120 集` 不在） |
| 点 `51-100` | 出现 `第 51 集`，第一页集号消失 |
| 倒序 | 开关变「倒序」，首个分组是 `101-120`，首格 `第 120 集` |
| 播放回调下标 | 翻到第二页点 `第 51 集` → `onPlay(50)`（站源真实下标） |
| 3 集短列表 | 有 `1-3`、有「正序」，没有「倒序」以外的多余控件，不出页码条 |

回归：`episode_selection_test`（20）、`p5_episode_picker_height_test`、`p5_episode_order_test`（10）全过。

## 5. 真机

| APK | 结果 |
| --- | --- |
| **2333**（改前） | 265 张卡一次性铺开，无分组无排序（`p5_40`） |
| **2334** `40,179,664 B` / `SHA256 1E7922D33F829AF7BCC2AB646608F04522133D9D99055937707BA78F090C3FCD` | 抽屉出现 `1-50 … 251-265` 六个分组 + `正序 ↓`；点 `51-100` → 标签 `51-100`、首格 `第 51 集`；点 `正序` → 变 `倒序 ↑`、分组倒排（`251-265` 打头）、首格 `第 265 集` 依次递减 |

证据：`p5_37_episode_sheet_paged_2334.png`（分组 + 正序）、`p5_38_episode_sheet_page_51_2334.png`（翻到 51-100）、
`p5_39_episode_sheet_desc_2334.png`（倒序，251-265，首格 265）。

## 6. 结论

- **PASS**：265 集的「全部集数」抽屉按 50 集分组；正序/倒序切换后分组标签、页内顺序、播放回调下标三者一致。
- **PARTIAL**：分组偏好不持久化（关掉抽屉再开会回到第 1 页 / 正序）；`EpisodeSelectionPanel` 与这个抽屉仍是两套实现，样式有差异。
- **NOT TESTED**：上千集（20+ 分组）时页码条的横向滚动体验；`倒序 + 站源从第 11 集起排` 的组合（集号解析与页边界叠加）；横屏全屏下的抽屉高度。
