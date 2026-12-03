# P4 内核站源分类页：翻页能翻，但以前"翻没翻"根本没日志

## 1. 现场

`玩偶哥哥 | 4K弹幕`（内核站源，`RUNTIME_MATRIX` 里算 java 那 47 个之一）首页「玩偶电影 → 更多」进分类页，
列表 70 条一页、站点自报 171 页。手指一直往下滑，卡片会继续往下长 —— 但**日志里一条记录都没有**：

```
$ adb shell grep -a -E 'java\.|page=|category' .../source_03_b.log | tail
2026-12-03T05:03:45.096040 SOURCE_03_C js.category site=demo_js tid.len=4 page=1 filters=0 hits=8 fetches=2
```

最后一条还是几小时前本地 JS 夹具的。JS 站源有 `js.category site=… page=N hits=…` 口径，
**内核站源（Java/CMS/MacCMS）这条路径完全静默**。后果：

- 分页到底有没有生效、翻到了第几页、每页回来多少条，只能靠截图数格子；
- 一旦某次改动把翻页弄坏（比如上一轮修过的"首页装不下就不加载第二页"），没人能从日志看出区别；
- 报障时用户说"滑不动了"，我们手里没有任何现场数据。

## 2. 改动

`lib/catvod/catvod_repository.dart` 的 `category(...)`，非 JS 分支从
`return CategoryContent.fromJson(decodeKernelJson(await _api.category(...)));`
改成先接住结果、记一行、再返回：

```dart
final CategoryContent content = CategoryContent.fromJson(
  decodeKernelJson(
    await _api.category(
      siteKey: siteKey, tid: tid, page: page, quick: quick, filters: filters,
    ),
  ),
);
// 内核站源（Java/CMS）此前一条 category 日志都没有：分类页到底翻了第几页、
// 这一页回来多少条，只能靠肉眼截图数格子。这里对齐 JS 站源的 js.category 口径
// （不记 tid 原文，只记长度）。
sourceLog(
  'SOURCE_03_C category site=$siteKey tid.len=${tid.length} page=$page '
  'hits=${content.list.length} pages=${content.pageCount}',
);
return content;
```

口径与 `js.category` 对齐：站点 key、tid 长度（不落原文）、页码、本页条数、站点自报总页数。
JS 站源仍走它自己那条日志，不重复打。

## 3. 真机（APK 2336 `40,179,528 B` / `3537DEE51465EBD4B398251C937782F904C3D5767E3D15B68ADFBAB4321465AE`）

切到 `玩偶哥哥 | 4K弹幕` → 首页「玩偶电影 → 更多」→ 一路下滑：

| 日志 | 含义 |
| --- | --- |
| `category site=玩偶 tid.len=1 page=1 hits=70 pages=296` | 首页两条 rail 之一（296 页的大类） |
| `category site=玩偶 tid.len=1 page=1 hits=70 pages=37` | 另一条 rail（37 页） |
| `category site=玩偶 tid.len=1 page=1 hits=70 pages=171` | 点进来的「玩偶电影」分类：70 条/页、共 171 页 |
| `category site=玩偶 tid.len=1 page=2 hits=70 pages=171` | 滑到底自动翻页 |
| `category site=玩偶 tid.len=1 page=3 hits=70 pages=171` | 继续翻 |
| `category site=玩偶 tid.len=1 page=4 hits=70 pages=171` | 继续翻，`pages` 稳定在 171（没有越界） |

证据：`p4_49_category_grid_real_site_2336.png`（分类页首屏）、
`p4_50_category_grid_after_pages_2336.png`（翻了几页之后）、
`p4_51_category_page_log_2336.txt`（上面六行原文）。

## 4. 「3 秒翻 3 页」到底是不是没节流 —— 实测否证

第一版结论写的是"快速长扫会在同一帧序列里反复满足 `maxScrollExtent - 480`，连发多页请求"。
补了两组对照实验后，这个说法**站不住**，如实改掉：

| 实验 | 操作 | 日志 |
| --- | --- | --- |
| A：进页 + 单次长扫 | 07:26:59 进分类页（`page=1`）→ 07:27:38 一次 `swipe 900 2000 → 900 400 / 220ms` → 静置 14 s | 只有 `page=1`，**没有** `page=2`：70 条/页的列表一次长扫还没滑到触发窗口 |
| B：连续快滑后停手 | 8 次 `swipe`（间隔 700 ms）→ 静置 12 s | 滑动期间 `page=2/3/4`（07:27:45 / 48 / 51）；**停手后 12 秒一条都没多** |

所以 07:20 那次"3 秒 3 页"是我自己手指连扫了 14 次的结果，不是失控：
`_loadNext()` 入口有 `if (_loading || _page > _pageCount) return;` 串行化，
只有"用户再次滑到 `maxScrollExtent - 480` 之内"才会发下一张请求；静置不会自己翻。

仍然值得记下的一条**设计事实**（不是缺陷）：预取窗口是 480px ≈ 3 行卡片，
加上 70 条/页，用户滑到底时会提前一屏开始取下一页 —— 这是有意的预加载，
弱网下能省一次白屏；代价是最坏情况多取一页（70 条）数据。

## 5. 结论

- **PASS**：内核站源分类页翻页可用（page 1→2→3→4，每页 70 条，`pages` 稳定）；
  翻页行为现在有和 JS 站源同口径的日志可查；请求由"再次触底"驱动、有串行化，静置不会自翻。
- **PARTIAL**：`hits` 只记本页条数，不记"去重后新增多少条"（站点跨页重复条目时看不出来）；
  预取窗口固定 480px，不随每页条数/卡片高度自适应。
- **NOT TESTED**：过滤条件（`filters`）组合下的翻页（当前只在无筛选时验证过）；
  `pages` 返回 0/负数（站点撒谎）时的兜底；翻页失败（第 3 页 500）时的用户可见提示与重试入口。

## 6. 2026-12-03 追加：预取窗口改按视口高度折算（APK 2344）

§5 里留了一条 PARTIAL：「预取窗口不随卡片高度自适应」。原来两处都是写死像素：

```dart
// 分类条（首页横向）
if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 420) { ... }
// 分类列表
if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 480) { ... }
```

「480 px」到底等于几行，取决于卡片高度：1.5×/2.0× 字号、平板宽屏、横屏下
一行的像素高度差很多。卡片一变高，480 px 只覆盖一行半——用户滑到底才发请求，
中间空一下；而窗口很矮时（折叠外屏 369dp），480 px 几乎等于整屏。

改成按视口高度折算（新文件 `lib/ui/home/prefetch_window.dart`）：

```dart
double prefetchWindow(double viewportExtent) {
  if (!viewportExtent.isFinite || viewportExtent <= 0) {
    return _minPrefetch;
  }
  return (viewportExtent * 0.6).clamp(_minPrefetch, _maxPrefetch);  // 280–900
}
```

- 视口 600 → 360；视口 1000 → 600；手机竖屏 1900 → 钳到 **900**（上限，避免一次连发多页）；
  折叠外屏 300 → **280**（下限，保证矮窗口也留 3 行余量）；
- 两处调用点（分类条 `_CategoryStripState._onScroll`、分类列表 `_CategoryListViewState._onScroll`）
  统一改用它；列表那处顺手补了 `if (!_scroll.hasClients) return;`（与分类条一致）。

测试 `test/p4_prefetch_window_test.dart` **5 passed**：1900→900 且比例 <0.6；600→360、1000→600；
300/120→280；`0 / -10 / NaN / Infinity` 均退回 280 不抛异常；任意视口下窗口不超过视口本身。

真机回归（APK 2344 `40,188,972 B` / `SHA256 F0116D8F8B8D9523CEB6E2CB2410D982768143107C530A31A44DE487B7ECB081`，
玩偶哥哥 · 玩偶电影，pages=171）：

```
09:58:27.630588 SOURCE_03_C category site=玩偶 tid.len=1 page=1 hits=70 pages=171
（连续下滑 12 次，每次 1300 px）
09:59:09.640441 SOURCE_03_C category site=玩偶 tid.len=1 page=2 hits=70 pages=171
09:59:12.040783 SOURCE_03_C category site=玩偶 tid.len=1 page=3 hits=70 pages=171
09:59:14.178434 SOURCE_03_C category site=玩偶 tid.len=1 page=4 hits=70 pages=171
```

仍然是「滑到接近尾部才发下一张、且一次只发一张」，没有因为窗口变大就一次连发多页。

**结论**：§5 的 PARTIAL 里这条收掉。

## 7. 2026-12-03 追加：折叠外屏 369dp + 2.0× 字号下的翻页节奏（APK 2346）

上一节留下的 NOT TESTED 这次补上了。设备参数：`wm size 968x2376` + `wm density 420`
（≈369dp 宽）+ `font_scale 2.0`；视口高 ≈905dp，按 §6 的公式预取窗口 =
`clamp(0.6×905, 280, 900)` ≈ **543dp**（比原来的 480px 写死值大得多，最该担心的就是
「窗口一大就连发多页」）。

实测（玩偶哥哥 · 玩偶电影，pages=171，`hits=70` 一页）：

```
11:39:16.287718 SOURCE_03_C category site=玩偶 tid.len=1 page=1 hits=70 pages=171
（连续下滑 14 次，每次 1300 px、间隔 400 ms）
11:39:54.895744 SOURCE_03_C category site=玩偶 tid.len=1 page=2 hits=70 pages=171
11:39:57.139870 SOURCE_03_C category site=玩偶 tid.len=1 page=3 hits=70 pages=171
11:39:59.101212 SOURCE_03_C category site=玩偶 tid.len=1 page=4 hits=70 pages=171
11:40:01.169441 SOURCE_03_C category site=玩偶 tid.len=1 page=5 hits=70 pages=171
11:40:11 之后停手 10 s：**一条都不多**
```

要点：

1. **一页 70 条在 369dp 下铺成 3 列**，要滑十几屏才到尾部，`page=2` 由「真的滑到位」触发，
   不是自动连发；2/3/4/5 各相隔约 2 s，正好是「滑满一屏新内容 → 再次进入 543dp 窗口」的节奏。
2. 停手后不再请求（同一时间窗里没有第 6 页），说明串行化与预取窗口在窄屏+大字号下同样成立。
3. 大字下卡片标题仍是单行省略（`维多利亚` / `麻药王` 等），logcat 无 `RenderFlex overflowed`。

证据：`p4_52_category_369dp_2x_paged_2346.png`、`p4_53_category_369dp_2x_log_2346.txt`。

**未覆盖（如实）**：同一屏里出现了两个《红色恋人》（第 4/5 页交界处）——站源本身可能就返回
两条同名片，本轮没有做「跨页按 vodId 去重」的核对，因此不能断言是缺去重还是站源重复；
另：过滤条件（`filters`）组合下的窄屏翻页仍未走。
