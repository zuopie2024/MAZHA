# P4-3 Expressive Chip / Pill：语义几何与交互统一

> 本轮只做 Chip / Pill 一类共享控件。不碰 P4-4 Loading / Refresh，不做页面视觉迁移，不改 P9 遗留文件。

## 1. 开工基线与 P9 保护

| 项 | 实测 |
|---|---|
| HEAD（开工） | `cbbd6232b2dbe3f3e0237343586436fe064fe16f`（P4-2） |
| 分支 / origin | `main` / `origin/main = a0ff32fb729a287d9cf8d22879dd058fb44c99fd` |
| ahead / behind | **11 / 0**（未 push） |
| 工作区 | `git status --short` **23 行**，展开 **27 个文件**（全部 P9） |
| P9 哈希 | 27 个文件重新采 SHA-256 → `C:\pt\p4_3\p9_manifest_before.txt`；与 P4-0 基线比对 `changedVsP4_0 = 0` |

P9 保护手法沿用 P4-1/P4-2：只做显式路径 `git add`，绝不 `git add -A`；提交后逐文件复核 SHA-256。

## 2. 全仓调用点矩阵

扫描范围 `lib/**`（排除 `lib/dev`）。**真实数量是 12 个 `ExpressiveChip` 调用点**（第 13 个命中是构造器声明本身），另有 2 处 Material `Chip`、1 处 `SegmentedButton`、3 处手拼药丸。旧报告里的「13」把构造器声明算成了调用点，本轮按真实数字记账。

### 2.1 ExpressiveChip 旧调用点（12）

| # | 位置 | 业务语义 | 可选中 | 多选 | 禁用 | 数量/状态 | 需滚动 | 旧形状与交互 | 迁移后 role |
|---|---|---|---|---|---|---|---|---|---|
| 1 | `lib/ui/detail/detail_season_section.dart:87` | 季切换 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 药丸 + press + **页面内联再发一次触觉** | `choice` |
| 2 | `lib/ui/detail/detail_shell.dart:513` | 详情页 tab | 是（互斥） | 否 | 否 | 无 | 是 | 同上（双重触觉） | `choice` |
| 3 | `lib/ui/detail/line_chips.dart:48` | 线路切换 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 药丸 + press | `choice` |
| 4 | `lib/ui/discover/discover_view.dart:337` | 源标签（点击换源） | 否 | 否 | 否 | 无 | 是 | `kind: status` **却带 onTap** + press | `action` |
| 5 | `lib/ui/discover/discover_view.dart:861` | TMDB facet 只读展示 | 否 | 否 | 否 | 无 | 是 | `kind: meta`（只读但仍走 MotionPressable） | `ExpressiveStatusPill` |
| 6 | `lib/ui/home/home_view.dart:659` | 分类切换 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 + press + dense | `choice` |
| 7 | `lib/ui/live/live_view.dart:309` | 频道分组 | 是（互斥） | 否 | 否 | **label 里拼数字** | 是 | h/2 + press | `choice` + `count:` |
| 8 | `lib/ui/pan/pan_login_center.dart:291` | 网盘类型 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 + icon + press | `choice` |
| 9 | `lib/ui/player/panels/player_episodes_sheet.dart:125` | 线路切换 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 + press | `choice` |
| 10 | `lib/ui/settings/player_settings_view.dart:206` | 字幕语言 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 + press + **内联再发触觉** | `choice` |
| 11 | `lib/ui/theme/theme_center_view.dart:242` | 字体族 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 + press | `choice` |
| 12 | `lib/ui/theme/theme_center_view.dart:376` | 配色风格 | 是（互斥） | 否 | 否 | 无 | 是 | h/2 + press | `choice` |

结论：**现网没有任何多选 / Filter 场景**，全部是互斥的 `choice`（10）+ 1 个 `action` + 1 个只读展示。多选与 filter 能力按 M3 语义补齐并测试，但本轮没有擅自把任何互斥场景改成多选。

### 2.2 其他同类控件

| 位置 | 类型 | 语义 | 处理 |
|---|---|---|---|
| `lib/ui/detail/unified_detail_view.dart:2210` | Material `Chip` | 影片类型标签（只读） | → `ExpressiveStatusPill` |
| `lib/ui/player/widgets/player_media_info.dart:149` | Material `Chip` | genre（只读） | → `ExpressiveStatusPill` |
| `lib/ui/detail/detail_air_bar.dart:135` | 手拼 `Semantics + InkWell + AnimatedContainer(999)` | 「追剧」toggle 动作 | → `ExpressiveChip(role: action, selected: following)`，**同时补上了原本缺失的触觉** |
| `lib/ui/settings/tmdb_section.dart:69` | `SegmentedButton<TmdbConnectionMode>` | 3 段互斥 | **保留**：段数固定且是 Material 的段控件语义，不在 chip 范围；记入 NOT TESTED 说明 |
| `lib/ui/detail/detail_episode_media.dart:73` / `unified_detail_view.dart:1699`、`:1767`、`:2434`、`:2735` / `entity_header.dart:125` | `BorderRadius.circular(999)` 手拼 | 集数角标 / 类型 chip / tag pill / hero 状态 pill / 带图 pill / 头部标签 | **本轮不改**：体积/带图/分层背景各自有排版约束，属详情页视觉迁移范围（B-06），只在此登记 |
| `ExpressiveBadge` / `ExpressiveCountBadge` | 已有 P9 组件 | 角标 | 不动（P9 已收口，`ExpressiveBadge` 本就使用 `ExpressiveShapes.pillBorder`） |

## 3. 控件分类与迁移依据

按 M3 的 chip 分类，落到 7 个语义角色，而不是「一个可点胶囊套所有」：

| role | M3 对应 | 可交互 | 可选中 | 触觉 | 本轮使用 |
|---|---|---|---|---|---|
| `filter` | Filter chip | 是 | 是 | `toggle` | 0（无现网场景，能力+测试） |
| `choice` | Choice chip | 是 | 是 | `toggle` | 10 |
| `multi` | Filter chip（多选） | 是 | 是 | `toggle` | 0（能力+测试） |
| `input` | Input chip | 是（含 × 移除） | 否 | `press` | 0（保留能力，等真实业务） |
| `assist` | Assist chip | 是 | 否 | `press` | 0（能力+测试） |
| `status` | —（不是按钮） | **否** | 否 | **无** | 3（facet、类型、genre） |
| `action` | Assist / Suggestion 的轻量动作 | 是 | 可选 | `press` | 2（源标签、追剧） |

`ExpressiveStatusPill` 是 `status` 的结构化捷径：**它没有 onTap 参数**，所以「状态伪装成按钮」在类型层面就写不出来。`ExpressiveChip` 用 assert 兜底（`role == status` 时传 `onTap` 直接抛）。

## 4. 新 API 与几何

`lib/ui/expressive/expressive_chips.dart`（唯一 chip/pill 入口）：

- `enum ExpressiveChipRole { filter, choice, multi, input, assist, status, action }` —— 每项带 `label`（中文名）、`interactive`、`selectable`、`haptic`（`ExpressiveHapticLevel?`）。
- `enum ExpressiveStatusTone { neutral, accent, success, warning, danger, inverse, outline }` + `(Color, Color, Color?) expressiveStatusColors(ColorScheme, ExpressiveStatusTone)`（底色 / 文字 / 可选描边），纯函数、可单测对比度。
- `ExpressiveChip({label, role, selected, onTap, onRemove, icon, count, tone, dense, enabled, loading, semanticLabel})`。
- `ExpressiveChipGroup<T>({values, labelOf, selected, onChanged, mode: single|multiple, role, iconOf, countOf, dense, enabled, scrollable, spacing, padding, semanticLabelOf})` —— **选中状态所有权在 group**：单选点已选项不取消、多选独立 toggle、永远发新 `Set`（不原地改传入集合）。
- `ExpressiveStatusPill({label, tone, icon, count, dense, semanticLabel})`。

几何（**不新增第二套 Geometry API**，全部复用 P3）：

```dart
final double h = dense ? ExpressiveTokens.chipHeightDense : ExpressiveTokens.chipHeight;
final double rest = ExpressiveControlGeometry.restCornerOf(ExpressiveSurfaceKind.chip, h);
final double pressed = ExpressivePressGeometry.pressedFrom(
  rest,
  level: ExpressiveControlGeometry.pressLevelOf(ExpressiveSurfaceKind.chip),
);
```

chip 的静止圆角是 `min(AppCorner.sm, h/2)`（16/13.3dp，**不是 h/2 药丸**），按压收角到 `pressed` —— 由此 chip 与 Button（`iconButton`/`capsuleButton`/`heroButton`）在几何上可区分，测试钉住 `rest < h/2`。命中区仍由 `MotionPressable` 保证 ≥48dp（dense 视觉 32dp）。

## 5. 修改文件清单

| 文件 | 改动 |
|---|---|
| `lib/ui/expressive/expressive_chips.dart` | 重写：7 角色 + 状态丸 + chip group + 状态色纯函数 |
| `lib/ui/detail/detail_season_section.dart` | `choice` + 删内联 `ExpressiveHaptics.press()`（原双重触觉） |
| `lib/ui/detail/detail_shell.dart` | 同上 + 删 `tone: selected ? cs.primary : null`（tone 只属 status） |
| `lib/ui/detail/line_chips.dart` | `choice` |
| `lib/ui/detail/unified_detail_view.dart` | Material `Chip` → `ExpressiveStatusPill` |
| `lib/ui/detail/detail_air_bar.dart` | 手拼药丸 → `ExpressiveChip(role: action)`，补触觉 |
| `lib/ui/discover/discover_view.dart` | 源标签 `action`；facet → `ExpressiveStatusPill` |
| `lib/ui/home/home_view.dart`、`lib/ui/live/live_view.dart` | `choice`（live 的数量拆到 `count:`） |
| `lib/ui/pan/pan_login_center.dart` | `choice` + icon |
| `lib/ui/player/panels/player_episodes_sheet.dart`、`lib/ui/player/widgets/player_media_info.dart` | `choice` / `ExpressiveStatusPill`（**仅这两个文件局部改动，不涉及 P9 的 `player_stage.dart`**） |
| `lib/ui/settings/player_settings_view.dart` | `choice` + 删内联触觉 |
| `lib/ui/theme/theme_center_view.dart` | `choice` ×2 |
| `lib/dev/expressive_preview/expressive_preview_main.dart` | `ExpressiveChipKind.*` → `ExpressiveChipRole.status` + `tone` |
| `test/p4_3_chip_test.dart` | 新增 25 条 |
| `test/p9_page_migration_test.dart` | marker `ExpressiveChipKind.{status,meta}` → `ExpressiveChipRole.action` / `ExpressiveStatusPill(` |
| `docs/roadmap/P4_3_CHIP.md` | 本文档 |

## 6. P3 体系接入

| P3 能力 | 接入位置 |
|---|---|
| Geometry Profile | `ExpressiveControlGeometry.restCornerOf(chip)` / `pressLevelOf(chip)` / `ExpressivePressGeometry.pressedFrom` —— chip 不自己算圆角 |
| Shapes | 状态丸的裁剪走 `ExpressiveShape`（P3-1 适配层），不引 `expressive_shapes` 包 |
| Spring Profile | `MotionPressable(tier: ExpressiveMotionTier.light)`，不写任何 `SpringDescription` |
| Haptics | `role.haptic`：选中类 `toggle`、动作类 `press`、状态类 `null`；一次点击只发一次（页面内联触觉已删） |
| Reduced Motion | 走 `MotionPressable` 内部统一判定（`ExpressiveSpringProfile.reduceMotionOf`），chip 不自己读 MediaQuery |
| 颜色 / 字阶 | `ColorScheme` 派生 + `AppTextStyle`，未新增裸色值；warning 因 M3 无独立家族，用 `surfaceContainerHigh/onSurface` + `tertiary` 描边 |

未选中底色从「1dp 描边」改成 `surfaceContainerHigh` 软底：squircle 收角会把 hairline 的左右竖边压成亚像素，2403 真机上看起来像坏控件（这条记入组件规则 TODO，不在本轮改文档）。

## 7. 测试

`test/p4_3_chip_test.dart` **25 passed**，分七组：

1. 角色语义：7 角色、只有 `status` 不可交互、可选中恰 3 个、中文名唯一、`status` + `onTap` 抛 `AssertionError`。
2. 交互：状态丸无 `MotionPressable` 且无 `isButton/isEnabled` 语义；choice 互斥且点已选项不变；multi 多选与反选互不覆盖；禁用不响应且 `hasEnabledState=true / isEnabled=false`；loading 显示指示器并拒点；input 的 × 只回调 `onRemove`。
3. 触觉：filter/choice/multi 各发 1 次 `toggle`；assist/action 发 `press`；**双发回归**用例断言 `haptics.length == 1`。
4. 并发：20 连点回调 20 次、触觉 ≤20 次、无异常；30ms 动画中断后状态正确；Reduced Motion 下仍切换且触觉照发。
5. 几何/命中区：`rest == min(AppCorner.sm, h/2)` 且 `< h/2`；`pressed < rest` 且 ≥2dp；dense 视觉 32dp 但命中区 ≥48dp；`MotionPressable.restRadius` 与几何调用一致。
6. 颜色：7 tone × 浅/深 = 14 组对比度 ≥4.5:1（含 alpha 合成到 surface）；选中/未选中/禁用三态底色互异。
7. 源码守卫 + 反向验证：全仓无 `ExpressiveChipKind`；`lib` 非 dev 无裸 `Chip(`；`role: status` 的调用点窗口内不得出现 `onTap`；三个曾内联触觉的页面已无 `ExpressiveHaptics.press()`。

**一条确证过的假阳性**：`role: status 的调用点不得带 onTap` 最初把模块自身的构造器声明（`:124`，assert 文案里同时有 status 与 onTap）判成违规 —— 已改为跳过 `lib/ui/expressive/expressive_chips.dart` 本身。这条正好反向证明了守卫确实会抓。

## 8. P4-2 Sheet 形状核对（只记录，不越界修改）

`lib/ui/expressive/expressive_sheet.dart:551` 的 `MazhaSheetSurface` 直接构造 `RoundedSuperellipseBorder(top: ExpressiveTokens.cornerSheet)`，**没有**走 `ExpressiveControlGeometry`（`ExpressiveSurfaceKind` 目前没有 `sheet` 这一档）。它没有绕开 token，也没有引入第二套 Shape API（`RoundedSuperellipseBorder` 就是 P3-1 适配层的原语），但确实绕开了 Geometry Profile。建议在 P4-4 之后补 `ExpressiveSurfaceKind.sheet` 并让 sheet 走 `restCornerOf`；本轮不改。

另：`lib/ui/expressive/expressive_cards.dart` 完全没用 Geometry（0 命中），Card 的圆角仍是自带值，属后续 Card 单元。

## 9. 构建、测试与真机

| 项 | 结果 |
|---|---|
| `flutter test --concurrency=1` | **2278 passed / 9 skipped / 0 failed**（P4-2 基线 2253，+25 = 本单元新增） |
| `flutter analyze lib test --no-pub` | **0 error / 133 warning / 383 info = 516**，与 P4-1、P4-2 基线逐项持平（迁移中途曾出现 8 error + 2 warning，全部在本单元内修掉） |
| APK | **2431** = `40,422,020 B` / SHA-256 `13E83B39F421F09ADC757ABFB4E49FDEB5E8B1B54E0E0F8FF68934D0A14CBF17`，`adb install -r` 成功，`versionCode=2431` |
| 设备 | SM-W9025（Fold6）/ Android 15 / 内屏 1856×2160 |

真机截图（`docs/evidence/p4/`）：

| 文件 | 内容 |
|---|---|
| `p4_3_live_chips_2431_light.png` | 直播页分组行：6 个 chip 全部显示「名称 + 数量」，`央视频道` 选中为实心、其余为软底 |
| `p4_3_live_chip_selected_2431.png` | 点第二个分组后选中迁移到 `卫视频道`，内容随之切换 |
| `p4_3_live_chips_2431_dark.png` | 深色主题下同一行（选中 `晴彩频道`），chip 底色/文字对比正常 |
| `p4_3_theme_chips_2431_light.png` | 外观页：外观模式、纯黑模式、主题色、配色风格的 chip 形态 |
| `p4_3_theme_chips_lower_2431_light.png` | 配色风格四枚（`鲜明` 选中）+ 导航栏样式 |
| `p4_3_theme_chips_lower_2431_dark.png` | 同上深色主题 |
| `p4_3_vibrator_2431.txt` | `dumpsys vibrator_manager` 原始输出 |

触觉实测（真机、APK 2431）：

```
12-09 12:00:48.080 | effect | finished | duration: 93ms | usage: TOUCH | com.m3catvod
  | reason: null | played: [Primitive=TICK(scale=0.50, delay=0ms), Primitive=CLICK(scale=0.45, delay=24ms)]
```

一次 chip 点击只出现 **一条** `TICK+CLICK` 组合（= `toggle` 语义），`reason` 为 `null` 说明走的是 `VibrationEffect.startComposition()` 原生通道，不是 Flutter 的 `View#performHapticFeedback` 兜底；整段 dump 里 `performHapticFeedback` 在 12:00 之后 **0 次**。

## 10. NOT TESTED

- `SegmentedButton`（`tmdb_section.dart:69`）未纳入 chip 体系，触觉与几何未统一。
- 详情页 6 处 `BorderRadius.circular(999)` 手拼药丸未迁移（属 B-06 详情页视觉迁移）。
- 外屏、半折叠姿态：真机无法用 adb 控制折叠角度，标 NOT TESTED。
- 触觉「实际手感」只能靠 `dumpsys vibrator_manager` 证明下发到了 `VibrationEffect`，强度与节奏的主观评价不在自动化范围内。
- `filter` / `multi` / `input` / `assist` 四种角色现网无调用点，只有单测覆盖。

## 11. 验收

| 任务要求 | 结论 |
|---|---|
| 开工基线 + 27 个 P9 文件 SHA-256 复核 | PASS（27/27 SAME，提交后复核） |
| 全仓调用点矩阵（真实数量） | PASS（12 个 chip + 2 个 Material Chip + 3 处手拼 + 1 SegmentedButton 登记） |
| 七类语义、不得全做成可点胶囊 | PASS（7 角色；status 在类型层面无 onTap） |
| 接 P3 Geometry / Spring / Haptics / Reduce / 动态色 | PASS（几何经 `ExpressiveControlGeometry`，触觉 `toggle`/`press`/无，reduce 走统一判定） |
| 选中/取消、互斥、多选反选、禁用、状态不可点、连点、动画中断、reduce、触觉不重复、对比度、横向滚动、无障碍 | PASS（25 条单测，含 3 条反向验证） |
| Fold6 内屏、深浅色、选中未选中、实际点击与触觉 | PASS |
| 外屏、半折叠、禁用态、多选态 | NOT TESTED / PARTIAL（无生产调用点或 adb 不可控） |
| 不删功能、不改筛选逻辑、不扩白名单、不删跳测试、全量绿 | PASS |
| P4-2 Sheet / P4-1 Button 无回归 | PASS（Sheet 27 条、Button 12 条、四个 P3 守卫全绿） |
| 独立提交 | PASS（见 §12） |
