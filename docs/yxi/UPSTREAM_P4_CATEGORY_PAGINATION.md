# P4 分类分页：一页装不满时自动补下一页

## 1. 现场

真机（APK 2310，订阅切到本地夹具 `http://127.0.0.1:8899/config.json`，
夹具每页 8 条、`pagecount: 3`）：

- 点播源 → `自检 JS 源 A` → `自检分类` 的「更多」 → 分类页只显示 `分类片 P1-01 … P1-08`；
- 手指往上滑**滑不动**（内容不足一屏），日志里只有一条 `js.category … page=1 hits=8 fetches=2`；
- 第 2 / 3 页永远不出现。

根因在 `lib/ui/home/home_view.dart` 的 `_CategoryListViewState`：

```dart
void _onScroll() {
  if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 480) {
    unawaited(_loadNext());
  }
}
```

续页**只挂在滚动事件**上。一页装不满视口时 `maxScrollExtent == 0`，没有滚动事件，
`_onScroll` 一次都不会被调用 —— 列表就停在第 1 页。
（8 条一页的站源在手机上很常见，平板/桌面上更容易撞到。）

## 2. 修法

`_loadNext()` 成功之后主动检查一次视口，必要时补下一页：

```dart
setState(() {
  _items.addAll(content.list);
  _pageCount = content.pageCount;
  _page++;
});
_fillViewportIfNeeded();
```

```dart
/// 一页装不满屏幕时 `_onScroll` 永远不会触发（没有滚动事件），
/// 于是第 2 页永远不加载。这里在首页装下之后主动补一次，直到填满视口或没有下一页。
void _fillViewportIfNeeded() {
  if (_page > _pageCount) {
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) {
      return;
    }
    if (_scroll.position.maxScrollExtent <= 0) {
      unawaited(_loadNext());
    }
  });
}
```

要点：

- 用 `addPostFrameCallback` 而不是立刻 `_loadNext()`：必须等这一页真正布局完，`maxScrollExtent` 才是当前内容的高度；
- 终止条件是 `maxScrollExtent > 0`（装满了）**或** `_page > _pageCount`（没有下一页），
  再加上 `_loadNext` 自身的 `_loading` 闸门，不会出现连环请求；
- 装填是 `_items.addAll`，补上来的页是**追加**，不会覆盖第 1 页。

## 3. 验证

- `test/p4_category_pagination_test.dart` **2 passed**（假的 `CatVodRepository`，`pageCount: 3`）：
  - `perPage: 8` → 请求序列 `[1, 2]`，`分类片 P1-01` 与 `分类片 P2-01` 同时可见（一页装不满 → 补一页，补到装下为止）；
  - `perPage: 2` → 请求序列 `[1, 2, 3]`，**不会**出现第 4 次请求（`分类片 P3-02` 可见）。
- `flutter analyze lib --no-pub`：0 error。
- APK **2311** `40,127,716 B` / `SHA256 E53389FED7ADEFE8E7B1914203CDBAC2FC6571B624EEB6EE3178C4CAD920E948`。
- 真机复验（同一夹具，进分类页后**不滑动**）：

```
2026-12-02T23:58:37.596837 js.category site=demo_js tid.len=4 page=1 filters=0 hits=8 fetches=2
2026-12-02T23:58:37.610522 js.category site=demo_js tid.len=4 page=2 filters=0 hits=8 fetches=3
```

  两条日志相差 14ms，界面上 `P1-01…P1-08` 后面直接接上 `P2-09`、`P2-10`…
  证据 `p4_47_category_auto_page2_2311.png`、`p4_48_category_auto_page2_log_2311.txt`；
  修前对照 `p4_46_category_only_page1_before_2310.png`。

## 4. 夹具

`C:\pt\jsdemo\server.py` 的 `/api/list` 改成 3 页 × 8 条：

```python
TOTAL_PAGES = 3
PER_PAGE = 8
rows = []
for i in range(PER_PAGE):
    idx = (page - 1) * PER_PAGE + i + 1
    name = ("筛选片 %s P%d-%02d" % (area, page, idx)) if area else ("分类片 P%d-%02d" % (page, idx))
    rows.append({"vod_id": str(3000 + idx), "vod_name": name, "vod_year": "2026",
                 "vod_remarks": ("地区=" + area) if area else "不限"})
self._send(json.dumps({"list": rows, "page": page, "pagecount": TOTAL_PAGES,
                       "total": TOTAL_PAGES * PER_PAGE}, ensure_ascii=False).encode())
```

`vod_name` 里直接带 `P<页>-<序号>`，一眼就能看出这一条来自第几页；
带 `area` 时前缀变成 `筛选片 <area>`，用来同时验证筛选 + 分页的组合。

## 5. 结论

- **PASS**：一页装不满时自动补页；补到装下或没有下一页就停；补上来的是追加不是覆盖；真机日志与界面双向可证。
- **PARTIAL**：夹具只有 3 页 24 条，没有验证「几十页」时的滚动续页节奏；首页横向分类条（`_CategoryStrip`）仍是纯滚动触发，短内容时不会自动续拉（它是预览条，点「更多」才是完整列表）。
- **NOT TESTED**：真实公网站点的多页数据（依赖站源自己给 `pagecount`）；下拉刷新与补页同时发生时的竞态。
