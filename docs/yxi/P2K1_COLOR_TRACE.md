# P2K.1 逐组件颜色追踪（真实渲染反查）

基线：`ca686f0c9977e4794c93c8bb945206c3b08b0a19`（P2K）
方法：从每个组件的 `build` 入口顺着参数与 `Theme.of(context)` / `DetailDynamicScope` 读取点反查，确认最终进入 `BoxDecoration.color`、`TextStyle.color`、`Icon.color`、`Border.all.color` 的实际值。**不看变量名，只看值从哪来。**

## 0. 结论先行：P2K 只改了「容器」，没改「内容」

| 层 | P2K 状态 | 原因 |
| --- | --- | --- |
| 整页底、Hero、卡片容器、抽屉外壳 | 已动态 | 读 `DetailDynamicScope` |
| 按钮 / 相连组 / 胶囊 / 标签 / 图标 / 描边 / 抽屉内部文字 | **未动态** | 见下方 1–6 类真实断点 |

## 1. 连通按钮组：参数被静默丢弃（决定性缺陷）

`lib/ui/widgets/connected_button_group.dart`

| 环节 | 代码 | 实际取值 |
| --- | --- | --- |
| 调用方（详情页主操作组 `unified_detail_view.dart:690`） | `ConnectedButtonGroup(accent: dyn.accent, unselectedFill: dyn.surface, selectedFill: dyn.accentFill, outline: dyn.outline, …)` | 传了 |
| 组内 `build` 构造 `_Segment` | 只传 `action / height / first / last / showLabel / scheme` | **四个色参被丢弃** |
| `_Segment.build` | `fg = on ? scheme.primary : scheme.onSurface@0.82`；`bg = on ? scheme.primary@0.16 : scheme.surfaceContainerHigh@0.62` | **永远是主题紫 / 主题灰** |

→ 主按钮、相连组（站源/季/查看集数）、抽屉季 chips 全部如此。这就是「只有背景随海报变、按钮不变」的根因。
修复：`build` 内统一构造 `_Segment segmentAt(i)` 并透传 `accent/selectedFill/unselectedFill/unselectedFg/outline`；`_Segment` 用它们优先于主题兜底。

## 2. 集数抽屉 / 播出日历抽屉：外壳动态、内部主题

`lib/ui/detail/detail_episode_media.dart`

| 组件 | 行 | 修复前来源 | 预期角色 | 结果 |
| --- | --- | --- | --- | --- |
| Sheet 背景 | 276 / 601 | `dyn.surfaceElevated` | same | 已对 |
| 标题 `全部集数` / `播出日历` | 338 / 682 | `AppTextStyle.title3`（主题 onSurface） | `textPrimary` | 已修 |
| `TMDB 官方` / `站源 N 集` | 344 / 700 | `scheme.onSurfaceVariant` | `textSecondary` | 已修 |
| 关闭按钮 | 347 / 684 | Theme 默认 iconColor | `iconSecondary` | 已修 |
| 季切换 chips | 358 / 706 | `ConnectedButtonGroup` 未传色 | `accent/accentFill/surface/textSecondary/outline` | 已修 |
| 分组标签 `即将播出` | 475 | `scheme.onSurfaceVariant` | `textSecondary` | 已修 |
| 空态/失败文案 | 413 / 425 / 733 | `scheme.onSurfaceVariant` | `textSecondary` / `textMuted` | 已修 |
| 集名 `S1E1 · …` | 558 | `scheme.onSurface` | `textPrimary` | 已修 |
| 日期·时长 | 569-570 | `upcoming ? scheme.primary : scheme.onSurfaceVariant` | `thumbnailSelected` / `textSecondary` | 已修 |
| 网格 `第 N 集` / 时长 | 803 / 836 | `scheme.onSurfaceVariant` | `textMuted` | 已修 |
| 网格集名 | 820 | `scheme.onSurface` | `textPrimary` | 已修 |
| 选中集图标 | 847 | `dyn.thumbnailSelected` | same | 已对 |
| `_AirTile` 剧照 | 539 | **无颜色参数**（`EpisodeThumb` 走 Scope → 抽屉不在 Scope 内 → fallback 主题） | 显式传 `colors` | 已修 |
| 无图占位 | 113-149 | 已用 `colors.thumbnailPlaceholder/Deep/iconPrimary` | same | 已对（P2K） |

## 3. 详情页骨架（`detail_shell.dart`）

| 组件 | 行 | 修复前 | 预期 | 结果 |
| --- | --- | --- | --- | --- |
| 顶栏圆钮前景 | 76 | `foreground ?? colorScheme.onSurface` | `iconPrimary` | 已修 |
| `_SoftPill` 底/前景 | 453-456 | `onSurface@0.08` / `accent@0.20` | `chipBackground` / `accentFill` / `textPrimary` | 已修 |
| 分组胶囊选中底/文字 | 550-562 | `onSurface@0.92` / `surface`（黑白硬层） | `accent` + `onAccent` | 已修 |
| 分组胶囊未选中 | 552 / 562 | `onSurface@0.07` / `onSurface` | `chipBackground` + `textSecondary` | 已修 |
| `DetailEpisodeCard` 占位/图标/文字/选中罩 | 251-284 | `onSurface@0.06`、`onSurfaceVariant`、`primary@0.22` | `thumbnailPlaceholder` / `iconPrimary` / `textPrimary` / `textSecondary` / `thumbnailSelected` | 已修 |
| `DetailEpisodeRow` 占位/图标/标题/副标题/动作 | 607-655 | 全主题 | `thumbnailPlaceholder` / `iconPrimary` / `textPrimary` / `textSecondary` / `iconSecondary` | 已修 |

## 4. 元信息胶囊（`unified_detail_view.dart:1219`）

| 属性 | 修复前 | 预期 | 结果 |
| --- | --- | --- | --- |
| 底 | `onSurface@0.06` | `chipBackground` | 已修 |
| 描边 | `onSurface@0.10` | `outline` | 已修 |
| 文字 | `onSurface@0.80` | `textSecondary` | 已修 |

## 5. 弹层与 Popup

| 弹层 | 位置 | 修复前 | 预期 | 结果 |
| --- | --- | --- | --- | --- |
| 站源选择（BottomSheet） | `unified_detail_view.dart:1026` | 背景已 `surfaceElevated`；`ListTile` 选中/图标走 Theme primary | `ListTileTheme(textColor/iconColor/selectedColor)` + `dyn.accent` 勾选 | 已修 |
| 演职人员（AlertDialog） | `:1057` | 无背景覆盖，标题/正文/按钮主题默认 | `surfaceElevated` + `textPrimary/textSecondary` + `accent` 按钮 | 已修 |
| 剧照大图（Dialog） | `:1857` | 无背景覆盖 | `surfaceElevated` | 已修 |
| 预告片（BottomSheet） | `detail_trailer_card.dart:103` | 背景 `surfaceElevated`，正文 `onSurfaceVariant` | `textSecondary` | 已修（正文见 EVIDENCE） |
| 播出日历 / 全集数（BottomSheet） | `detail_episode_media.dart:270/612` | 外壳 `surfaceElevated`，内部见第 2 节 | 同第 2 节 | 已修 |

## 6. 明确不改的部分（附理由）

| 组件 | 理由 |
| --- | --- |
| 评分徽标 `RatingBadgeRow` | 平台品牌标识语义，染色会破坏「哪家平台的分」的可读性 |
| 真实海报 / 剧照 / 演员照片 / 平台 Logo | 任务约束：不得染色真实素材 |
| `episode_selection.dart`、`detail_air_bar.dart` | 零引用，不参与渲染（P2K 已判定） |
| 正文 `onSurfaceVariant`（简介等） | 长文本需最高对比度，主题文字色是设计系统约定；动态色只用于图标/描边/标签 |

## 7. 修复后的颜色来源收敛情况

```
lib/ui/detail/*.dart
  DetailDynamicScope / DetailDynamicColors 引用：~120 处
  scheme.primary（表面/图标用途）：0 处（仅 fallback 与 danger 语义保留）
  surfaceContainer*：0 处
  outlineVariant：0 处
  Colors.white / black87：仅存在于顶栏「海报上按钮」的可读性兜底层（有 Scope 优先）
```
