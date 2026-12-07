# P9 全局 M3 Expressive 迁移（MAZHA）

本轮目标不是「换颜色」，而是把 MAZHA 交互件收敛到一套语义组件上：
**页面对基础控件（`FilledButton`/`TextButton`/`Material+InkWell` 拼的按钮/胶囊/卡片）零直接依赖**，
一切交互走 `lib/ui/expressive/`，形状与时长只来自 `MAZHA_DESIGN_TOKENS.md`。

## 1. 架构分层

| 层 | 位置 | 职责 |
|---|---|---|
| Token | `lib/ui/expressive/expressive_tokens.dart` + `docs/design-system/MAZHA_DESIGN_TOKENS.md` | 形状刻度（复用 `AppCorner` 4/8/16/20/24/28）、间距、描边、图标尺寸、控件高度、命中区 48、状态层不透明度、密度分档 |
| Motion | `expressive_motion.dart` + `AppMotion` + `motor` 弹簧 | 按压收角、状态层、触觉分级；`MotionPressable` 是唯一按压语义 |
| 组件 | `expressive_buttons/chips/cards/sheets/feedback/loading/progress` | 按钮（5 变体 × 3 尺寸）、相连按钮组、标签胶囊、卡片/海报卡/列表行、Sheet、Snackbar、空态、载入、进度 |
| 页面 | `lib/ui/**` | 只做布局与业务，交互件一律用上面两层 |

`MotionPressable` 的两个硬约束：
1. 命中区 `ConstrainedBox(minWidth: 48, minHeight: 48)` 做在组件内部，视觉尺寸与触控尺寸分离；
2. 收角是 `AppMotion` 曲线驱动的 `SingleMotionBuilder`（motor 的 `expressiveSpatialFast`），不是 `AnimatedContainer` 的固定时长。

## 2. 迁移状态（逐页）

| # | 页面 | 迁移内容 | 状态 |
|---|---|---|---|
| 1 | 点播源（`lib/ui/home/home_view.dart`） | 空态按钮 `FilledButton → ExpressiveButton(filled)`；类目栏「更多」`TextButton → ExpressiveButton(text, small)`；筛选胶囊 `Material+InkWell → ExpressiveChip(dense)`；海报卡 `Material+InkWell → MotionPressable(restRadius: 14)` | PASS（含守卫测试 + 真机截图） |
| 2 | 发现（`discover_view.dart`） | 本轮未迁移（仍用旧卡片/入口） | NOT STARTED |
| 3 | 搜索（`search_view.dart`） | 失败重试、部分结果重试、「清空最近搜索」三个 `TextButton → ExpressiveButton(text, small)` | PASS（按钮层；结果卡片未迁） |
| 4 | 记录（`history_view.dart`） | 顶部「清空」、确认弹层「取消/删除」`TextButton/FilledButton → ExpressiveButton` | PASS（按钮层；记录条未迁） |
| 5 | 我的（`mine_view.dart`） | 未迁移 | NOT STARTED |
| 6 | 详情 | P8.2 已迁快捷区（`ExpressiveButton`/`ExpressiveIconButton`） | PASS |
| 7 | 播放器 | P8.x 已自绘控件层（`stage_v2/*`），本轮只做 Logo 与控制区 | PASS |
| 8–12 | 云盘登录 / QR Drawer / 订阅源 / 设置与主题 / 日历与集数抽屉 / 公共弹层 | 未迁移 | NOT STARTED |

> 说明：把「按钮层已迁」和「整页已迁」分开写，避免用组件替换的局部成果冒充整页 PASS。

## 3. 模板替换清单（本次实际改动）

```
FilledButton(child: Text(x))            → ExpressiveButton(label: x)
TextButton(child: Text(x))              → ExpressiveButton(variant: text, size: small, label: x)
Material(color:…) + InkWell(…chip…)     → ExpressiveChip(label:, selected:, onTap:, dense:)
Material(type: transparency)+InkWell    → MotionPressable(onTap:, restRadius:, child:)
```

## 4. 守卫测试

`test/p9_page_migration_test.dart`：把「已迁移页面」列进表，断言
①必须出现 expressive 组件；②不得再出现 `FilledButton(`/`ElevatedButton(`/`OutlinedButton(`/`TextButton(`。
迁移一页就加一行，防止后续改动悄悄退回原样。当前覆盖点播源、搜索、记录。

## 5. 真机

- 设备：Fold6 `SM-W9025`，内屏 1856×2160 / 420dpi（707.0×822.9 dp）。
- 截图：`docs/evidence/p9/p9_01_home_expressive_2396.png`（点播源：更多=文字按钮、海报卡按压语义）、`p9_02_search_expressive_2396.png`、`p9_03_history_expressive_2396.png`。
- 深色主题下核对：海报卡不透明底、文字层级、Dock 液态形态未变。

## 6. 还没做 / 为什么

- 发现、我的、云盘、订阅源、设置、日历、集数抽屉、公共弹层：未迁移，理由是本轮时间用在**播放器收尾（P8.5）**上，P9 只完成了第一批里的 3 页按钮层与 1 页完整页。
- 未迁移页面**没有**改成半套：保持原样，避免出现两套设计语言并存但只做了一半的页面。
- 未做视觉 A/B 录屏：只有静态截图，动效证据仍是单测级（`expressive_system_test` 里的按压/切组动画断言）。
