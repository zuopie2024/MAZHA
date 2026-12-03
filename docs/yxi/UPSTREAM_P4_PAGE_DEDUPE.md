# P4 · 分类页跨页重复：站源分页重叠，不是渲染重复

## 1. 问题从哪来

2026-12-03 做「折叠外屏 369dp + 2.0× 字号」的分类翻页实测时，同一屏里出现了
**两个《红色恋人》**（第 4/5 页交界处）。当时文档里如实写着「不能断言是站源本身重复，
还是跨页未按 `vodId` 去重」——本轮把它查清了。

## 2. 代码侧先看有没有去重

`lib/ui/home/home_view.dart` 两条追加路径原本都是裸拼接：

| 位置 | 原写法 |
| --- | --- |
| 分类条 `_loadMore`（L429） | `_items = [..._items, ...content.list];` |
| 分类列表 `_loadNext`（L929） | `_items.addAll(content.list);` |

**没有任何去重**。所以只要站源相邻两页出现同一条，界面上就一定会出现两次。

## 3. 修法

新增 `lib/ui/home/vod_page_merge.dart`：

```dart
List<Vod> mergePageUnique(List<Vod> base, List<Vod> page) {
  if (page.isEmpty) return base;
  final Set<String> seen = <String>{
    for (final Vod vod in base)
      if (vod.vodId.isNotEmpty) vod.vodId,
  };
  final List<Vod> merged = <Vod>[...base];
  for (final Vod vod in page) {
    if (vod.vodId.isEmpty) { merged.add(vod); continue; }  // 无 id 不敢丢
    if (seen.add(vod.vodId)) merged.add(vod);
  }
  return merged;
}
```

口径：**只有 `vodId` 非空且已出现过才跳过**；`vodId` 为空的条目一律保留（宁可重复，
也不把无法判定身份的条目吃掉）；顺序不变（已有条目次序不变，新条目按站源先后追加）。

两处调用点接上，并在真的丢掉条目时打一行诊断日志：

```dart
final List<Vod> merged = mergePageUnique(_items, content.list);
final int dropped = _items.length + content.list.length - merged.length;
if (dropped > 0) {
  sourceLog('CATEGORY dedupe list page=$_page dropped=$dropped');
}
```

诊断日志只在 `dropped > 0` 时写，所以**日志里没有这行 = 这几页没有同 id 重复**，
可以用它当反证。

## 4. 单测

`test/p4_vod_page_merge_test.dart` **6 passed**：

| 用例 | 断言 |
| --- | --- |
| 无重叠 | `1,2` + `3` → `1,2,3`（顺序不变） |
| 跨页重复 | `1,2,7` + `7,8` → `1,2,7,8`，`红色恋人` 只剩 1 条 |
| 同页自重复 | `1` + `5,5` → `1,5` |
| `vodId` 为空 | `1` + `'' ,''` → 长度 3（宁留勿丢） |
| 空页 | 返回**同一个** List 实例（`same(base)`） |
| 重复追加同一页 | 两次追加都不再增长 |

回归：`p4_category_pagination_test.dart`、`p4_prefetch_window_test.dart`、
`p4_live_view_test.dart` 合跑 **12 passed**；`flutter analyze lib --no-pub` errors=0。

## 5. 真机取证（APK 2348 `40,195,756 B` / `SHA256 B3B2AD147C9426B949BF26754C434FCD64F06B3C4665C07B7E119BB25AAB17B8`）

玩偶哥哥 · 玩偶电影（pages=171，一页 70 条），连续下滑 13 次：

```
12:01:57.214682 SOURCE_03_C category site=玩偶 tid.len=1 page=2 hits=70 pages=171
12:01:57.214766 CATEGORY dedupe list page=2 dropped=1
12:01:58.808581 SOURCE_03_C category site=玩偶 tid.len=1 page=3 hits=70 pages=171
12:02:00.727870 SOURCE_03_C category site=玩偶 tid.len=1 page=4 hits=70 pages=171
12:02:02.687928 SOURCE_03_C category site=玩偶 tid.len=1 page=5 hits=70 pages=171
12:02:04.437378 SOURCE_03_C category site=玩偶 tid.len=1 page=6 hits=70 pages=171
```

**结论**：`page=2 dropped=1` —— 站源第 2 页确实把第 1 页的一条作品又返回了一次。
所以之前的《红色恋人》双份不是渲染重复，而是**站源分页重叠**；现在同 id 的第二条被丢掉，
第 3~6 页没有再出现 `dropped` 行（这几页没有同 id 重复）。

证据：`p4_54_category_dedupe_dropped1_2348.txt`。

## 6. 结论

- **PASS**：分类条与分类列表追加都按 `vodId` 去重；站源分页重叠已实测被拦下（`dropped=1`）。
- **PARTIAL**：不同 `vodId`、同名同片的重复（站源真的上了两条记录）仍会显示两条——
  这不是分页缺陷，去重也不该按片名合并（同名不同片会误删）。
- **NOT TESTED**：分类条的 `_loadMore`（首页 rail「更多」那条）没有单独造出重叠样本，
  只有单测覆盖；「分页重叠 + 过滤条件」组合未测。
