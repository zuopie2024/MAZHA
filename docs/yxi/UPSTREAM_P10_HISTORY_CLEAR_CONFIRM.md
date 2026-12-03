# P10 · 「清空观看记录」一点就全没了

## 1. 现场

记录页右上角那颗「清空」按钮原来只有一行代码：

```dart
TextButton(
  onPressed: () {
    Haptics.tap();
    notifier.clear();   // ← 没有任何确认
  },
  child: const Text('清空'),
),
```

一次误触就删掉**全部**观看记录：所有作品的进度、续播位置（继续观看那张卡）一起没了，没有撤销。
对比同一片里刚补的「继续观看卡移除」：单条删除都要过一层 `AlertDialog`，批量删除反而无护栏 —— 轻重倒挂。

## 2. 修法（`lib/ui/history/history_view.dart`）

```dart
Future<void> _confirmClear(
  List<WatchRecord> records,
  WatchHistoryNotifier notifier,
) async {
  Haptics.tap();
  final int rawCount = ref.read(visibleWatchHistoryProvider).length;
  final int works = records.length;         // 按作品折叠后的部数
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('清空观看记录？'),
      content: Text(
        works == rawCount
            ? '会删掉全部 $works 条观看记录，继续观看和进度都会被清空。收藏和追剧不受影响。'
            : '会删掉全部 $rawCount 条观看记录（按作品折叠后 $works 部），继续观看和进度都会被清空。收藏和追剧不受影响。',
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('清空')),
      ],
    ),
  );
  if (ok != true) return;
  notifier.clear();
  sourceLog('P10 history.clear raw=$rawCount works=$works');
}
```

三点设计：

1. **把代价写清楚**：原始条数 + 折叠后的作品数。列表本来就是按作品折叠的（`collapseHistoryByWork`），
   只说「2 部」会让人以为只删 2 条，而底层是 6 条按集的记录。
2. **不写假的「可撤销」**：这里没有 undo，所以文案只说会删什么、什么不受影响（收藏 / 追剧）。
3. **走 `sourceLog`**：清空是破坏性操作，留一条 `P10 history.clear raw=… works=…` 便于事后追查。

## 3. 测试

`test/p10_history_clear_confirm_test.dart` **3 passed**（真 `HistoryView` + 假 `WatchHistoryNotifier`）：

| 用例 | 断言 |
| --- | --- |
| 点「清空」 | 弹「清空观看记录？」，正文含「3 条观看记录」「2 部」「收藏和追剧不受影响」，且**尚未**调用 `clear()` |
| 点「取消」 | `clearCalls == 0`，列表仍在 |
| 点确认「清空」 | `clearCalls == 1`（只清一次） |

写法要点：`SharedPreferences.setMockInitialValues({})`（`watchlistStoreProvider` 要读盘）；
只覆写 `watchHistoryProvider`（假 notifier 记账）与 `visibleWatchHistoryProvider`（固定三条记录），
其余 provider 用真实实现。

## 4. 真机（APK 2346 `40,193,380 B` / `SHA256 E9C4BF726504AD8541311DEE09AD8452FDD3AFCCC00FFA93793EBA2381661F48`）

- 记录页当前 `观看记录 2`（七零猎神 96% / 异界争雄录 100%），点右上「清空」→
  弹「清空观看记录？ 会删掉全部 **6 条**观看记录（按作品折叠后 **2 部**），继续观看和进度都会被清空。收藏和追剧不受影响。」+ 取消 / 清空。
- 用系统返回键关掉对话框（等同取消）：两条记录**原样还在**（96% / 100% 两行都未变）。

证据 `p10_35_history_clear_confirm_2346.png`、`p10_36_history_clear_cancelled_keeps_records_2346.png`。

## 5. 结论

- **PASS**：批量清空有二次确认、文案给出真实代价、取消（含系统返回）不删任何记录。
- **NOT TESTED**：确认按钮「真的清空并让记录页回到空态」这一条**没有**在真机上点过 ——
  本机这两条记录是当前唯一的历史，点掉就没有可对照的样本，只在单测里断言了 `clear()` 被调用一次。
  如实记录，不拿「单测过了」冒充真机验证。
- 仍 **PARTIAL**：没有「撤销 / 最近删除」，误删后的恢复要走整包备份。
