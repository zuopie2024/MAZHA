# P10「继续观看」那条记录以前没有出口，现在可以移除（带确认）

## 1. 现场

「我的」顶上那张续播卡（`ContinueWatchingCard`）只做一件事：点开接着看。
卡片上除了播放键没有任何入口 —— 于是这几种情况用户完全没法自救：

- 手滑点开某集又马上退出，记录被写成 1%（`minResumeMs = 10000` 以下不进卡，但 10 秒以上就会进）；
- 想从第 1 集重看，卡片却一直停在"第 137 集 还剩 3 分钟"；
- 站点换了线路/地址，那条记录指向一个已经播不动的地址，点开就失败。

「记录」页里那条是可以左滑删除的，但用户看到的是**首屏这张卡**，他不知道要去记录页。

## 2. 改动（`lib/ui/mine/continue_watching_card.dart`）

1. 卡片右侧播放键前面加一个 18px 的 `IconButton(Icons.close_rounded)`，
   `tooltip: '从继续观看移除'`（无障碍名字与 tooltip 一致，方便测试与读屏）；
2. 点它先弹确认框 —— 因为这张卡与「记录」页共用同一条 `WatchRecord`，
   删掉之后记录页也看不到了，误触代价不该是"再去重新找这部片"：

```dart
Future<void> _dismiss(BuildContext context, WidgetRef ref, WatchRecord record) async {
  Haptics.tap();
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('从继续观看移除？'),
      content: Text('只删掉「${record.vodName} · ${record.episodeName}」这一条观看记录，'
          '收藏和追剧不受影响。下次播放会重新记录进度。'),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('移除')),
      ],
    ),
  );
  if (confirmed != true) return;
  await ref.read(watchHistoryProvider.notifier).remove(record);
  sourceLog('P10 continue.dismiss site=${record.siteKey} '
      'vod=${logDescribeRef(record.vodId)} flag=${record.flag}');
  if (!context.mounted) return;
  AppFeedback.info(context, '已从继续观看移除：${record.vodName}');
}
```

口径：
- 删的是**播放历史里的这一条**（`WatchHistoryNotifier.remove`，与记录页左滑删除同一个 API），不碰收藏/追剧/墓碑；
- 文案明确写"下次播放会重新记录进度"，不假装有"撤销"（没有实现撤销，就不给这个承诺）；
- 日志带 `vod=id(len=19)` 这种长度化描述（仓库既有 `logDescribeRef` 口径，不落 id 原文）。

## 3. 测试 `test/p10_continue_dismiss_test.dart` **3 passed**

用真卡片 + 真 Provider，只把 `visibleWatchHistoryProvider` 换成固定一条、
`watchHistoryProvider` 换成会记账的假 Notifier：

| 用例 | 断言 |
| --- | --- |
| 入口存在 | 卡片上有文案名 `从继续观看移除`；点一下出现「从继续观看移除？」与「移除」 |
| 确认后删除 | 假 Notifier 收到 1 次 `remove`，且 `vodName=异界争雄录`、`episodeName=第2集` |
| 取消不删 | `removed` 为空，卡片仍在 |

写测试踩的坑：仓库的 `MaterialApp / AlertDialog / IconButton` 来自 **`package:material_ui/material_ui.dart`**，
测试里若 import `package:flutter/material.dart`，`showDialog` 会抛
`No MaterialLocalizations found`（两套 material 的 Localizations 不通用）。

## 4. 真机（APK 2337 `40,181,452 B` / `9FCF2B0E2324B627006DF37E9B5787E38FA8BAB14F534C75DEF9B5BDC0DE7A09`）

| 步骤 | 结果 | 证据 |
| --- | --- | --- |
| 我的页 | 续播卡右侧出现 `×`（在播放键左边），仍点卡片任意处播放 | `p10_28_continue_card_dismiss_icon_2337.png` |
| 点 `×` | 弹「从继续观看移除？/ 只删掉「异界争雄录 · 第2集」这一条观看记录…」+ 取消/移除 | `p10_29_continue_dismiss_confirm_2337.png` |
| 点「移除」 | 卡片整块消失（下方「库」上移），日志 `P10 continue.dismiss site=AiDj vod=id(len=19) flag=AI` | `p10_30_continue_card_removed_2337.png`、`p10_32_continue_dismiss_log_2337.txt` |
| 进「记录」 | 只剩**已看完**的那条（`异界争雄录 · AI · 第1集 · 100% 已看完`），被删的第 2 集不再出现 | `p10_31_history_keeps_finished_only_2337.png` |

顺带印证了设计：已看完的记录**不会**进续播卡（卡里原本是"第2集 还剩1分钟"，记录页里是"第1集 100%"），两处口径一致。

## 5. 结论

- **PASS**：续播卡有了移除入口；确认后只删这一条历史，记录页同步；无记录时整卡消失不占位。
- **PARTIAL**：没有"撤销"（删完只能重新播放来重建记录）；未提供长按快捷删除；移除后不会顺带把"已看完"的那条顶上来（下一次播放或重启页面才会重算）。
- **NOT TESTED**：369dp 折叠外屏 × 2.0 字号下这张卡加了 `×` 之后的排布；同一条记录在两个站点各有一份时的移除粒度。
