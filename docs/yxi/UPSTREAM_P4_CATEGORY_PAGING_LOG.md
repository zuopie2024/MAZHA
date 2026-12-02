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

## 4. 顺带量到的一件事：连翻页没有节流

07:20:40 → 07:20:43 → 07:20:46，**3 秒内翻了 3 页**。触发条件是
`position.pixels > maxScrollExtent - 480`，一次快速长扫会在同一帧序列里反复满足，
于是连着发 2、3、4 页请求。站点扛得住（70 条/页、响应 ~0.3 s），但：

- 弱网/慢站上会堆起并发请求，把用户真正想看的那一页挤在后面；
- 内存里一次性多塞 140~210 条卡片。

没在这轮改：加节流要动"翻页状态机"（在途标记 + 失败退避 + 到底判定），属于 P4 的下一片；
这里先如实记下来，避免以后误以为它是新引入的问题。

## 5. 结论

- **PASS**：内核站源分类页翻页可用（page 1→2→3→4，每页 70 条，`pages` 稳定）；
  翻页行为现在有和 JS 站源同口径的日志可查。
- **PARTIAL**：翻页无节流（快速滑动连发 3 页请求）；`hits` 只记本页条数，不记"去重后新增多少条"。
- **NOT TESTED**：过滤条件（`filters`）组合下的翻页（当前只在无筛选时验证过）；
  `pages` 返回 0/负数（站点撒谎）时的兜底；翻页失败（第 3 页 500）时的用户可见提示与重试入口。
