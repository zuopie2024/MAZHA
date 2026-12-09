# P5-1 播放器基座：图标按钮、中央三键与锁定态

> 目标：播放器**控件层**先有唯一入口，再谈面板、进度条与布局。
> 报告口径见任务书 §12；结论只用 `PASS / PARTIAL / FAIL / NOT TESTED`。

## 1. 基线（实测）

| 项 | 值 |
|---|---|
| `HEAD` | `37cc6c4`（P4-6-R1） |
| 分支 / 上游 | `main` / `origin/main a0ff32f` |
| ahead / behind | 16 / 0 |
| 工作区 | `git status --short` 23 行（全部 P9），暂存区为空 |
| P9 未提交 27 文件 | SHA-256 全 SAME（`C:\pt\p4\p9_manifest_before.txt`） |

## 2. BunPod 源码参考位置（本轮实际读的）

| 用途 | 文件:行号 | 取用方式 |
|---|---|---|
| 图标/按压的形状与转角平滑 | `third_party/bunpod/expressive_shapes/lib/src/shapes/corner_rounding.dart:40-54`（`CornerRounding(radius, smoothing)`） | 机制（radius + smoothing 二元）→ 已由 `ExpressiveControlGeometry.restCornerOf` + `ExpressivePressGeometry.pressedFrom` 承担，不复制源码 |
| loading 指示器 | `third_party/bunpod/expressive_loading_indicator/lib/src/loading_indicator.dart:29`，形变序列 `:169-174`（softBurst/cookie9Sided/pentagon/pill/sunny/cookie4Sided），`_kMorphRotationAngle :17` | 直接复用 MAZHA 包装 `ExpressiveLoadingIndicator`，**不重写** |
| 按钮本体 | 上游无 button 包（只有 shapes/loading/refresh/sheet/snack） | 图标按钮按 MAZHA 设计系统 + M3 按钮语义自研，见 §4 |

## 3. 原实现与差异

| 项 | P5-1 之前（`ref_player_stage.dart:585 _IconButton`） | 现在 |
|---|---|---|
| 几何 | `restRadius: touch / 2`、`pressedRadius` 写死 14/16/12 | `ExpressiveControlGeometry.restCornerOf(iconButton, side)` + `ExpressivePressGeometry.pressedFrom` |
| 状态 | 只有 `onTap == null` 一种禁用；无 selected / loading | `visualEnabled` / `actionEnabled` / `semanticsEnabled` 三态分离 |
| 无障碍 | `Semantics` + `MotionPressable.semanticLabel` **双份 label** | 单一 `Semantics(button: true, enabled: semanticsEnabled, selected: selected, excludeSemantics: true)` |
| 命中区 | `compact ? 40 : 48`（40 时命中也不足 48） | 视觉可 40，命中恒定 ≥ `ExpressiveTokens.minTapTarget`(48) |
| 触觉 | `haptic: true` 恒发 press | `haptic && actionEnabled`，选中态走 `toggle`，禁用/loading 不发 |
| 中央三键 | 后退/前进 **15 秒**（`RefGlyph.replay15/forward15`） | **10 秒**（`replay10/forward10`、`_seek10`、标签「后退/前进 10 秒」） |
| 锁定键 | 只在图标上体现，无选中语义 | `selected: locked` → toggle 触觉 + 选中容器色 + 读屏 `selected` |

## 4. 新 API（`lib/ui/expressive/expressive_icon_button.dart`，159 行）

```dart
ExpressiveIconButton({
  required Widget icon, required String label, required VoidCallback? onPressed,
  bool selected = false, bool loading = false,
  double iconSize = ExpressiveTokens.iconMd, double? visualSize,
  Color? foreground, Color? containerColor, Color? selectedContainerColor,
  ExpressiveHapticLevel? hapticLevel, bool haptic = true, String? tooltip,
});
bool get visualEnabled   => onPressed != null || loading;   // 取色：loading 不落灰
bool get actionEnabled   => onPressed != null && !loading;  // 手势
bool get semanticsEnabled => actionEnabled;                 // 读屏
```

- 几何：`restCornerOf(ExpressiveSurfaceKind.iconButton, side)`；按压 `pressedFrom(radius, level: pressLevelOf(iconButton))`。
- 命中区：`BoxConstraints(minWidth: max(side, 48), minHeight: max(side, 48))`。
- loading：`Opacity(0)` 占位 + `ExpressiveLoadingIndicator(size: iconSize, semanticsLabel: null)`，尺寸不跳。
- 语义：`Semantics(container: true, button: true, enabled: semanticsEnabled, selected: selected, label: loading ? '$label，进行中' : label, excludeSemantics: true)`。

播放器侧只保留薄适配：`RefPlayerStage._IconButton` 把 `glyph/label/onTap/size/filled/compact/selected`
翻译成上述参数，图标仍是自绘 `RefGlyphIcon`（`AnimatedSwitcher` 保留形变）。

## 5. 文件与规模

| 文件 | 变化 |
|---|---|
| `lib/ui/expressive/expressive_icon_button.dart` | 新增 159 行 |
| `lib/ui/player/stage_v2/ref_player_stage.dart` | 中央三键 10s、`_IconButton` 改适配层、锁定键 `selected`（P9 重叠文件，按 hunk 隔离提交） |
| `lib/ui/player/stage_v2/ref_glyph.dart` | `replay15/forward15` → `replay10/forward10`，`_seek15` → `_seek10` |
| `lib/ui/player/stage_v2/ref_more_sheet.dart` | `RefGlyph.forward15` → `forward10` |
| `test/ref_player_ui_test.dart` | 断言语义随 10s 更新 |
| `test/p5_1_icon_button_test.dart` | 新增 17 条 |
| `docs/roadmap/P5_0_AUDIT.md` / `P5_1_PLAYER_BASICS.md` | 新增 |

## 6. 测试

`flutter test test/p5_1_icon_button_test.dart test/ref_player_ui_test.dart` → **30 passed**。
全量 `flutter test --concurrency=1` → **2369 passed / 9 skipped / 0 failed**。
`flutter analyze lib test --no-pub` → **507 issues / 0 error**（与 P4-6-R1 基线持平）。

连带更新一条既有守卫：`test/p9_bunpod_convergence_test.dart` 原先断言
`ref_player_stage.dart` 里必须出现 `pressedRadius: 16/12`（按压收角写死）。P5-1 把收角搬进
`ExpressiveIconButton` 后该断言不再成立，改为断言「import 了 `expressive_icon_button.dart` +
调用了 `ExpressiveIconButton` + 文件内不再出现任何 `pressedRadius:` 字面量」——机制换了，
「几何只有一处来源」的契约没有放松。

新增用例（17）：

1. 三态四象限 4 条（可用 / loading+回调 / loading+空 / 非 loading+空）。
2. 点击一次回调一次，只发一次 `press`。
3. 选中态发 `toggle` 且画选中底色。
4. `haptic:false` 不发触觉但回调照常。
5. 禁用态无回调无触觉，图标 alpha 0.38。
6. loading 点击不触发、命中 `ExpressiveLoadingIndicator`、`label` 含「进行中」、`flagsCollection.isEnabled == Tristate.isFalse`。
7. loading 前后尺寸一致（宽度不跳）。
8. 命中区 ≥48 而视觉边长仍是 40。
9. 圆角 == `ExpressiveControlGeometry.restCornerOf(iconButton, 44)`，按压 < 圆角且 > 0。
10. 不传 `visualSize` 时边长 = 48。
11. `tooltip` 时包一层 `Tooltip`。
12. 连点 6 次回调 6 次，触觉 1–6 次。
13. 反向守卫：`ref_player_stage.dart` 不再出现 `pressedRadius: 12/16` 与任何 `restRadius: <数字>` 字面量，且已 import 新入口。
14. 反向守卫：`expressive_icon_button.dart` 的几何只有 Geometry 一处来源。

## 7. 验收

| 项 | 结论 |
|---|---|
| 图标按钮唯一入口 | PASS |
| 三态四象限 | PASS |
| 命中区 ≥48 / 视觉分离 | PASS |
| 中央三键 10 秒 | PASS |
| 锁定选中态语义 | PASS |
| 几何来自 Geometry | PASS |
| 面板/进度条/布局 | 未在本阶段（P5-3/4/5） |
| 真机截图 | 见 §8 |

## 8. 真机与证据

- 设备：Fold6 `SM-W9025` / Android 15 / 内屏 `1856×2160`（707×822.9dp）/ 未折叠。
- APK **2436** = `40,444,328 B` / SHA-256 `9FCC9B7CAAFA83DD814D72447F452AACD94AB48B9D494FE3B0948F15BF554A25`
  （`versionCode=2436` 已装机）。
- 证据（`docs/evidence/p5/`）：
  - `p5_1_player_controls_2436.png` —— 控制条：中央「后退 10s / 播放暂停 / 前进 10s」，右上 2 键、右下 3 键，底部 48dp 行含锁定键与进度条。
  - `p5_1_player_controls_full_2436.png` —— 同一控制层在另一帧（字幕轨正常渲染）。
  - `p5_1_seek10_2436.png` —— 连点两次「前进 10s」后 `00:50 → 01:10`，证明步长是 10 秒而非 15 秒。

## 9. NOT TESTED

- 平板/外屏/半折叠下的控件层（P5-5 布局阶段统一验收）。
- 触觉在真机的逐次时序（`dumpsys vibrator_manager`，P5-7 汇总）。
- Reduce Motion 下 `AnimatedSwitcher` 图标形变（P5-2 与动效一起验）。
- 锁定态真机截图：该 build 的 Flutter 语义树对 uiautomator 不可见（`uiautomator dump` 仅 3.6KB），
  按几何猜点击命中了进度条（时间从 `00:31` 跳到 `05:20`）。锁定**选中语义**目前只有单测与代码保证，
  真机点亮记 **NOT TESTED**，P5-6 处理锁定交互时用坐标拟合方式补拍。
