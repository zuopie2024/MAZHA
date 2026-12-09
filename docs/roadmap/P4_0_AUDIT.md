# P4-0 开工审计与迁移顺序（2026-12-09）

> 本文件是 P4 阶段的开工基线：实测数值 + 迁移顺序 + 第一个迁移单元的定义。
> 所有数字都在 HEAD `c441bd0` 上现场采集，不引用旧报告。

## 1. 基线（实测）

| 项 | 实测值 |
|---|---|
| HEAD | `c441bd0cda1c50108c02fecabe24c9013bb58554`（P3-5） |
| origin/main | `a0ff32fb729a287d9cf8d22879dd058fb44c99fd` |
| ahead / behind | **9 / 0**（未 push） |
| 工作区 | P9 遗留 **23 条**（`git status --short` 行数，目录展开后 **27 个文件**） |
| 提交链 | `6d88d11` A4 → `8c85930` E → `6d04f6b` F → `13f0c9b` G → `e883d0f` P3-1 → `3e2b69d` P3-2 → `0d6d1e3` P3-3 → `db5e5b2` P3-4 → `c441bd0` P3-5 |

P3 五个提交的文件规模（`git show --stat`）：

| 提交 | 变更 |
|---|---|
| `e883d0f` P3-1 | 11 files, +964 / −237 |
| `3e2b69d` P3-2 | 16 files, +1202 / −114 |
| `0d6d1e3` P3-3 | 7 files, +1932 / −0 |
| `db5e5b2` P3-4 | 71 files, +1833 / −452 |
| `c441bd0` P3-5 | 14 files, +2149 / −288 |

## 2. P9 工作区保护

- 现场清单与逐文件 SHA-256：`C:\pt\p4\p9_manifest_before.txt`（27 个文件）。
- 与 `_backup_p3_1_20261208_191327\worktree_copy` 的逐文件比对：**9 个未改文件 SAME**；`MainActivity.kt`、`lib/ui/about/about_view.dart`、`lib/ui/player/widgets/player_stage.dart` 三处 DIFF，差异**只有 P3-4 的触觉行**（`HapticsBridge` 挂载、`Haptics.*` → `ExpressiveHaptics.*`）。
- 本轮禁止事项：reset / clean / rebase / 覆盖工作区 / stash pop / 强制 checkout / push；P9 文件一个都不进 P4 提交。
- 迁移单元与 P9 重叠检查：**首个单元（`lib/ui/expressive/expressive_buttons.dart`、`expressive_motion.dart`）与 P9 无交集**（P9 只碰播放器、dock、about、l10n、android 构建脚本与 `docs/p9`）。

## 3. P3 留下的兼容层与待迁移项

| 类型 | 位置 | 状态 |
|---|---|---|
| `@Deprecated` 兼容入口 | `lib/common/haptics.dart:16` | 全仓唯一一条；四个方法转发 `ExpressiveHaptics`，供 P9 未提交文件编译；P5 播放器迁移时删除 |
| 守卫白名单 | `test/support/design_guard.dart` 共 14 处 `GuardAllow(` | 逐文件、带理由；`reduceAllow` 里 2 条 `lib/ui/pan/*` 是「P3-2 未纳入迁移」的存量，P4 收口 |
| 未接入页面的 P3 API | `ExpressiveShapeCatalog.` **0**、`ExpressiveControlGeometry.` **0**（P4 首单元前） | P3 只做基础设施，页面尚未消费；P4 的任务就是让它们进入产品界面 |
| 未接入页面的形状组件 | `ExpressiveShapeMorph(` **1**（`lib/ui/null_status.dart`） | 已有一处；卡片/头像等按压形变待 P4-3 起接入 |

## 4. 当前 P3 API 采用度（`lib/**` 排除 `lib/dev`，实测）

| API | 调用点 |
|---|---|
| `ExpressiveHaptics.` | 189 |
| `ExpressiveShapes.` | 76 |
| `ExpressiveMotionTier.` | 33 |
| `MotionPressable(` | 22 |
| `ExpressiveSpringProfile.` | 21 |
| `ExpressiveWidgetSprings.` | 12 |
| `ExpressiveDockSprings.` | 11 |
| `ExpressivePressGeometry.` | 5 |
| `ExpressiveButton(` | 99 |
| `ExpressiveShapeCatalog.` / `ExpressiveControlGeometry.` | 0 / 0（首单元后为 2 处） |

## 5. 共享控件就绪度（缺什么）

| 控件 | 文件 | 已有 | 缺口 |
|---|---|---|---|
| Button | `expressive_buttons.dart` | MotionPressable / 五变体 / loading / 禁用 | 圆角原本写死 `height / 2`、按压挑 token；**P4-1 已修** |
| Chip / Pill | `expressive_chips.dart` | MotionPressable + duration | 未走 Geometry（按压档位靠默认推导）、无 selected→toggle 触觉 |
| Card | `expressive_cards.dart` | MotionPressable + duration | 未走 Geometry 的 card 种类、缺按压反馈语义分级 |
| Sheet | `expressive_sheet.dart` / `expressive_sheets.dart` | 现成布局 | **零弹簧、零触觉**：拖动/阻尼/回弹/展开状态都还没有 |
| Loading | `expressive_loading.dart` | `ExpressiveMotionReduce` + Bunpod LoadingIndicator | 页面仍大量使用自研 `CommonCircleLoading`（30 处调用 vs 自研并存） |
| Refresh | `expressive_refresh.dart` | 包装 `expressive_refresh_indicator` | 无 Fenced 状态机接入页面的统一入口 |
| Empty / Error | `expressive_feedback.dart` | 触觉 + ExpressiveEmptyState | 与 `NullStatus`（`lib/ui/null_status.dart`）两套并行，页面各取一套 |

## 6. 迁移顺序（本轮确认）

### 共享控件

1. **Expressive Button**（本单元，已完成）—— 99 个调用点，几何 + 触觉语义一次到位。
2. Expressive Sheet —— 14 个 `showExpressiveSheet` 调用点，且是唯一「零弹簧、零触觉」的共享容器。
3. Expressive Chip / Pill —— 13 个调用点，接 Geometry + selected 触觉。
4. Loading / Refresh 统一 —— 消除 `CommonCircleLoading` 与 Adapter 并存。
5. Empty / Error 统一 —— `NullStatus` 与 `ExpressiveEmptyState` 二选一。
6. Card —— 调用点最少（1 处显式），随页面迁移一起收口。

### 页面（按 UI_CHAPTERS 的 REWRITE/ADD 与 B-06 闸门排序）

1. 首页 / 发现（`home_view.dart:188/327/748/995/1028`、`immersive_hero.dart:211` 三处硬编码时长）
2. 详情页（`unified_detail_view.dart`，B-06 解锁闸门；`2.4-1 / 2.5-11 / 2.6-1 / 2.6-3 / 2.6-12` 五条判定挂在这里）
3. 订阅与源管理（`subscription_view.dart`、`site_runtime_view.dart`）
4. 收藏 / 历史 / 继续观看（`history_view.dart:149` 的 `AlertDialog`、`continue_watching_card.dart:127/151`）
5. 我的与设置（`mine_view.dart`、`settings/*`）
6. 搜索与二级面板（`search_view.dart:237/812` 自绘胶囊、`watchlist_view.dart:102`）

播放器单独排期（P5），本阶段不动：半折叠倒影、展开横屏、Logo 三分之一的既有结论不重开。

## 7. 第一个迁移单元：Expressive Button

改造前：

```dart
final double radius = height / 2;                       // 固定胶囊，不看控件种类
pressedRadius: height >= controlHeightLg
    ? ExpressiveTokens.cornerMd                        // 大按钮 16
    : ExpressiveTokens.cornerSm,                       // 其余 8
```

改造后：

```dart
ExpressiveSurfaceKind get _surfaceKind => switch (size) {
  ExpressiveButtonSize.large => ExpressiveSurfaceKind.heroButton,
  ExpressiveButtonSize.small || ExpressiveButtonSize.medium =>
    ExpressiveSurfaceKind.capsuleButton,
};

final double radius = ExpressiveControlGeometry.restCornerOf(kind, height);
final double pressedRadius = ExpressivePressGeometry.pressedFrom(
  radius,
  level: ExpressiveControlGeometry.pressLevelOf(kind),
);
```

图标按钮：`kind = ExpressiveSurfaceKind.iconButton`，`hapticLevel = selected ? toggle : press`。
`MotionPressable` 新增 `hapticLevel`（默认 `press`，不改变既有 22 个调用点的行为）。

几何结果对照（dp）：

| 场景 | 改造前静止 / 按压 | 改造后静止 / 按压 |
|---|---|---|
| small（高 32） | 16 / 8 | 16 / 12.8（胶囊 · 中等档） |
| medium（高 40） | 20 / 8 | 20 / 12.8（胶囊 · 中等档） |
| large（高 56） | 28 / 16 | 28 / 8.96（主操作 · 完整档） |
| icon（40） | 20 / 16 | 20 / 16.0（图标 · 轻量档） |

即：中等按钮按压更克制（收角 36%），大按钮按压更明显（收角 68%），与 P3-3「尺寸越大、形变越充分」的语义一致。

## 8. NOT TESTED（本轮不冒充）

- Fold6 **外屏**与**半折叠**截图：需要物理折叠，`adb` 无法切换姿态 → NOT TESTED（内屏截图见证据目录）。
- 真机逐帧耗时：未接入 `FrameTiming` 采样，动效流畅度只做主观观察 → NOT TESTED。
- 详情页 B-06、播放器相关项：本轮不涉及。
