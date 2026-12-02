# P11 · 宽窗口竖挂浮条压住内容（底部让位 + 右侧留白）

宽窗口（可用宽度 ≥ 600dp）时导航是「右下角竖挂浮条」。它在 `lib/ui/shell/app_shell.dart`
里 `PositionedDirectional(bottom: cornerMargin, end: 0)` 浮在页面之上，而页面当时拿到的
`BottomInsetScope.inset` 是 **0**（注释写的是「内容从 dock 下方滑过，右侧留白会形成空带」）。
结果两处真实可见：

- 我的页滚动到底：「关于 MAZHA」这一行紧贴浮条，最后一行与浮条重叠；
- 记录页的大号百分比（`95% / 98% / 99%`）被浮条整块挡住，只剩一半。

## 1 底部让位

新增 `lib/ui/shell/shell_inset.dart`：

```dart
double shellBottomInset({
  required bool floating,
  required double dockHeight,
  required double cornerMargin,
  required double barInset,
});
```

- 横栏（`floating == false`）：原样返回 `barInset`（`NavigationDock.insetOf`）。
- 竖挂浮条：返回 `dockHeight + cornerMargin`；`dockHeight` 取不到或 ≤ 0 时只留角落间距，
  绝不返回负值。

`app_shell.dart` 用它替换原来的 `floating ? 0 : insetOf`。

## 2 右侧留白（只给贴右的组件）

全局加右留白会画出一条空带（这是原注释的取舍），所以改成按需：

- `lib/ui/inherited.dart` 新增 `DockGutterScope{right}`，`right = floating ? NavigationDock.verticalInsetOf(context) : 0`；
  由 `app_shell.dart` 包在页面外层。
- `lib/ui/history/history_card.dart` 的卡片内边距改成
  `EdgeInsets.fromLTRB(10, 10, 10 + DockGutterScope.of(context), 10)` —— 只有这张卡把
  大号百分比放在最右边，所以只有它消费这个值。

## 3 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `test/p11_shell_inset_test.dart` | 4 | 横栏沿用 inset；浮条 = 高度 + 角落间距；NaN/负数不产生负值；两种形态互不影响 |
| `test/p11_dock_gutter_test.dart` | 2 | gutter=0 时百分比贴右；gutter=96 时百分比右边界 ≤ 卡片右边 − 96，即不再压在浮条下 |

## 4 验证

- `flutter analyze lib --no-pub`：**0 error**（316 issues，均为既有 info 级）。
- 全量 `flutter test --no-pub`：**1460 passed / 18 failed**，失败集与基线 `C:\pt\p0\base_fail.txt` 完全一致。
- APK **2262**（仅底部让位）：`39,997,128 B` / `SHA256 FF0EF54DAEB92FAB0962461E23D1AC19BB87DC47A4BD233E486341ED20FCCB19`；
  真机我的页滚到底，「关于 MAZHA」整行停在浮条上方（`p11_23_mine_bottom_above_dock_2262.png`）。
- APK **2263**（含右侧留白）：`39,997,468 B` / `SHA256 698746A0177A010A5A4B13F0CA32F5188CC1B646162EFBF3381C8A048A8DC738`；
  真机记录页 6 张卡的百分比（95% / 98% / 99% / 31% / 2% / 0%）全部完整可见
  （`p11_22_history_percent_cleared_2263.png`，对比修复前 `p11_21_history_percent_under_dock_before_2262.png`）。

## 5 结论

- **PASS**：底部让位（浮条高度 + 角落间距）与记录卡右侧留白都已生效，真机两处可见问题消失。
- **PARTIAL**：只有记录卡消费 `DockGutterScope`；其它「内容贴最右」的组件（发现页横向卡片末端、
  点播源列表尾部）没有逐一改造，仍是浮条下方的老样子。
- **NOT TESTED**：折叠外屏（968×2376，宽度 < 600dp 走横栏）与平板/桌面窗口的回归。
