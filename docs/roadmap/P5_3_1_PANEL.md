# P5-3-1 — 播放器面板容器与「更多」链路

> 阶段：P5-3 播放器六类功能面板 · 子阶段 1（容器 + 更多）
> 上游：`docs/roadmap/P5_3_0_AUDIT.md`（只读审计，缺口 G1–G12）
> 结论口径：只用 PASS / PARTIAL / FAIL / NOT TESTED。

## 1. 解决的是哪一条缺口

审计 G1：六类面板里只有「选集」走 P4-2 统一入口（`lib/ui/player/panels/player_episodes_sheet.dart:21`），其余各自为政——

| 面板 | 迁移前 | 迁移后 |
|---|---|---|
| 更多设置 | 原生 `showModalBottomSheet`（`player_stage.dart:1177`，`backgroundColor: 0xF2101012` + `isScrollControlled` + `useSafeArea`），面板自绘单边圆角与 44×44 关闭键 | `showPlayerPanel`（P4-2 `MazhaSheetRoute` + `MazhaSheetSurface` + 统一抓手） |
| 音轨 | 自研侧滑 `PageRouteBuilder`（340/280ms，无抓手无圆角） | 本轮不动（P5-3-3） |
| 字幕 | `MaterialPageRoute` 全屏页 | 本轮不动（P5-3-3） |
| 选集 | 已走统一入口 | 本轮不动（P5-3-2 只修视觉债与语义） |
| 清晰度 / HDR | 无面板（HUD 恒禁用） | P5-3-4 |
| 画面比例 | 无面板（图标循环） | P5-3-5 |

本轮只做「容器 + 更多」，把**唯一还在用 Material 弹层的播放器面板**收进统一壳；不碰其余五个。

## 2. 容器 API（`lib/ui/player/panels/player_panel.dart`）

```dart
Future<T?> showPlayerPanel<T>({
  required BuildContext context,
  required String title,
  required Widget child,
  String? summary,
  List<Widget> actions = const <Widget>[],
  double maxHeightFactor = 0.86,
  bool dismissible = true,
  String? semanticsLabel,
  bool scrollable = true,
});
```

- 打开链路**只有一条**：`showPlayerPanel → showMazhaSheet<T>(wrapSurface: false) → MazhaSheetSurface → PlayerPanelScaffold`。
  - 不新增状态机：拖动/回弹/关闭/触觉全部由 P4-2 的 `MazhaSheetPhase` 与 `MazhaSheetDragHandle` 负责。
  - 不新增弹簧：容器内 `SpringSimulation`/`ExpressiveSpringProfile` 调用数 == 0（测试钉死）。
- `wrapSurface: false` 的理由与选集面板一致：`PlayerPanelScaffold` 自带标题栏，需要控制 `maxHeightFactor` 与底色，重复包 Surface 会出现双抓手（P4-6 真机踩过）。
- 内容件：
  - `PlayerPanelSection(label)`：分组标题（12sp / w600 / letterSpacing 0.3）。
  - `PlayerPanelRow`：`label + icon + detail + trailing + selected + enabled + disabledReason + busy + hapticLevel + semanticLabel`。
    - 按压形状走 P3：`restRadius = ExpressiveTokens.cornerMd`、`pressedRadius = ExpressivePressGeometry.pressedFrom(cornerMd, level: light)`。
    - 触觉：默认 `ExpressiveHapticLevel.selection`（列表选择语义）；切换类行显式传 `toggle`；禁用/忙碌不发。
    - 语义：`Semantics(button: true, enabled: interactive, selected: selected, label: ..., excludeSemantics: true)`，禁用额外带 `disabledReason`。
    - 拖尾：`selected` 画 `Icons.check_rounded(18)`；`busy` 画 16px 加载环并吞掉点击。
  - `PlayerPanelNote` / `PlayerPanelDivider` / `PlayerPanelPalette`。
- 配色全部集中在 `PlayerPanelPalette`（10 个常量），容器源码里 `Colors.` 命中 0（测试钉死）。对比度：title/label/detail/section/accent 对 surface 均 ≥ 4.5:1（含行底色合成后复算）。

## 3. 「更多」面板迁移前后

| 维度 | 迁移前 | 迁移后 |
|---|---|---|
| 打开方式 | `showModalBottomSheet<RefMoreAction>(backgroundColor: Color(0xF2101012), isScrollControlled: true, useSafeArea: true, barrierColor: Color(0x33000000))` | `showPlayerPanel<RefMoreAction>(title: '更多', summary: '低频功能都收在这里', semanticsLabel: '关闭更多设置')` |
| 圆角 | 面板自绘单边 `BorderRadius.vertical(top: Radius.circular(24))` | `MazhaSheetSurface`（`RoundedSuperellipseBorder(top: cornerSheet)`） |
| 抓手 | 无（自绘 44×44 关闭键） | 统一抓手（32×4，命中区 48） |
| 关闭 | 关闭键 / 遮罩点 | 抓手下拉 / 遮罩点 / 系统返回 / 关闭键（四路一致，均返回 `null`） |
| 触觉 | 每行 `MotionPressable(haptic: true)`（隐式 press） | 每行显式 `selection`；锁定行 `toggle`；抓手拖动由 P4-2 发 `snap`/`expand` |
| 动效 | Material 默认转场 | P4-2 弹簧入场 500ms / 退场 350ms，Reduce Motion 直落 |
| 文案 | 行内硬编码 | 完全保留原九项（`RefMoreAction` 枚举未变，switch 分发未变） |
| 私有色常量 | `_surface/_rowSurface/_title/_label/_trailing/_groupTitle` 六个（`ref_more_sheet.dart`） | 删除，统一 `PlayerPanelPalette` |

`RefMoreSheet` 现在的签名是**只提供内容**：`RefMoreSheet({aspectLabel, speedLabel, locked, hasEpisodes, hasLines, tracksSummary, subtitleSummary, onAction})`。它不再知道自己被谁打开，也不再自绘表面——这是本轮唯一的行为契约变化，九个 `RefMoreAction` 与调用侧的 `switch` 全部未改。

## 4. 需要 hunk 隔离的文件

`lib/ui/player/widgets/player_stage.dart` 是 P9 载体（manifest 第 2 条）。本轮只改 `_openRefMore()`（约 20 行），提交时按 hunk 暂存，判定标准：**暂存 diff 的新增行里 P9 标记命中 0，且 HEAD 原有标记行不变**。另两处改动（`player_view.dart` 的 import、`ref_more_sheet.dart` 重写）都不在 P9 manifest 内。

## 5. 守卫收口（收紧）

`showModalBottomSheet` 白名单 **3 → 2**：

- 删除 `lib/ui/player/widgets/player_stage.dart`（它已不再调用）
- 保留 `lib/ui/pan/pan_qr_login_drawer.dart`（anchored sheet 定位参数，Adapter 未覆盖）
- 保留 `lib/ui/subscription/subscription_success_sheet.dart`（自定义进场，Adapter 未覆盖）

同步修改：`test/support/design_guard.dart` 的 `_sheetAllow` 与 title、`test/p9_legacy_scan_test.dart` 的期望集合与注释。这是**删条目**，不是放宽。

## 6. 测试

`test/p5_3_panel_test.dart`（13 条，全绿）：

1. 打开：标题 / 摘要 / 分组 / 行 / trailing
2. 只有一个抓手（`MazhaSheetDragHandle` findsOneWidget）
3. 只有一个表面（`MazhaSheetSurface` findsOneWidget）
4. 关闭键返回 `null`
5. 系统返回同出口
6. `dismissible: false`：下滑不关（抓手仍在），关闭键可关
7. 行语义：`selected` 播 `SemanticsFlag.isSelected`；禁用行 `hasAction(tap) == false` 且点不动
8. 触觉语义：`selection` / `press` / 忙碌 0 次
9. 长内容：720×900 视口下滚动到底，抓手仍在（滚动不抢关闭手势）
10. Reduced Motion：开→内容在；关闭 60 帧内消失
11. 配色对比度：5 组前景对 surface 均 ≥ 4.5，行底色合成后仍成立
12. 源码守卫：入口引用方恰为容器 + `player_stage.dart`，定义处只调用一次；容器内无 `Colors.`
13. 源码守卫：`lib/ui/player/panels/` 内无 `showModalBottomSheet` / `ApplicationSidePanel` / `MaterialPageRoute`；容器调 `showMazhaSheet` + `MazhaSheetSurface`，且不调 `SpringSimulation` / `ExpressiveSpringProfile`

相邻与守卫回归（6 个文件合跑）：`p5_1_icon_button_test` + `p9_bunpod_convergence_test` + `player_more_panel_test` + `p9_legacy_scan_test` + `p3_5_guard_self_test` + `p5_3_panel_test` = **77 passed**。

## 7. 静态分析

`flutter analyze lib --no-pub`：**error 0 / warning 107 / info 257 = 364**（P5-2 基线 lib 369；减少源于 `ref_more_sheet.dart` 删掉整套自绘表面与六个色常量）。

## 8. 全量与真机

| 项 | 结果 |
|---|---|
| 新增测试 | `test/p5_3_panel_test.dart` 13 passed |
| 相邻/守卫回归（6 文件合跑） | 77 passed |
| 全量 | **2399 passed / 9 skipped / 0 failed** |
| 静态分析 | `flutter analyze lib --no-test` error 0 / warning 107 / info 257 = **364** |
| APK | **2438** = 40,450,008 B / SHA-256 `12500049B82AB105B5CFEFBDAC6296B49154DF1C71B2465A68C471B9B4523B94`（SM-W9025 内屏 1856×2160 已装机 `versionCode=2438`） |

真机证据（`docs/evidence/p5/`，全部为真实播放页，非离线 Gallery）：

- `p5_3_player_controls_2438.png`：进播放器后的控制条（迁移前基线状态）
- `p5_3_more_panel_2438.png`：**新「更多」面板**——顶部单条抓手、标题「更多」+ 摘要、三个分组（播放 / 声音与字幕 / 线路与连接）、行内图标与右侧当前值（自适应 / 1.00x / 已加载字幕 / 音频·字幕可切换）、右上关闭键
- `p5_3_more_reopen_2438.png`：再次打开（连开合）
- `p5_3_more_row_tap_2438.png`：点「画面比例」后**面板关闭且画面比例确实切换**（与迁移前一致：选择即执行并返回）
- `p5_3_more_drag_closed_2438.png`：**拖抓手下滑关闭**，回到播放画面且控制条自动隐藏
- `p5_3_vibrator_2438.txt`：`dumpsys vibrator_manager` 原文，行点击记录 `Primitive=TICK(scale=0.55)`、`usage: TOUCH`、`reason: null`（走 `VibrationEffect.startComposition()` 原生通道，非 `performHapticFeedback`）

真机未测（不猜）：

- 面板内**滚到底**（本轮只见首屏三组，长内容滚动只在单测 720×900 视口覆盖）
- **触觉逐次核对**（只采到行点击的 TICK，未逐个抓 toggle/none）
- **外屏 / 半折叠**下的面板（物理折叠需要人手，adb 无法驱动）
- **系统字体放大**与面板行高

## 9. 未做（下一阶段）

- 选集面板的视觉债（G11 双圆角）与选中语义（G8）→ P5-3-2
- 音轨侧滑 → 统一壳（G1 剩余）与行语义（G9）→ P5-3-3
- 字幕全屏页改面板（G10）→ P5-3-3
- 清晰度 / HDR 无底层（G4 / G6）、视频轨无入口（G5）→ P5-3-4 给出「不可用但诚实」的界面
- 画面比例无面板（G7）→ P5-3-5
- 死代码（G2，约 2900 行）与失败态缺失（G3）→ P5-6（本轮不删，删除需要单独真机验收）
