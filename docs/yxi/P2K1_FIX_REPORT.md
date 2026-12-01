# P2K1 修复报告（详情页全域动态配色的真实取色纠偏）

- 基线：`ca686f0c9977e4794c93c8bb945206c3b08b0a19`（P2K）
- 本轮交付 APK：`2188`
- 逐组件追踪表：`docs/yxi/P2K1_COLOR_TRACE.md`
- 证据索引：`docs/yxi/P2K1_EVIDENCE.md`

## 1. 这一轮真正修掉的是什么

P2K 建立了 33 个语义颜色角色，也把 `dyn.xxx` 写进了很多 widget，但**真机上有一半组件仍然显示主题色**。
本轮不是继续「多加几处 dyn」，而是从渲染结果反查，定位到三类真实断点，并逐条修掉：

| # | 断点 | 后果 | 修复 |
| --- | --- | --- | --- |
| 1 | `ConnectedButtonGroup.build` 收下 `accent/selectedFill/unselectedFill/outline` 后**没有传给 `_Segment`** | 详情页主操作组、选集标题行右侧「站源｜季｜查看集数」始终用 `scheme.primary` 与 `surfaceContainerHigh`，与海报无关 | `build` 内统一构造 `_Segment(...)` 并透传五色；`_Segment` 新增 `unselectedFg` |
| 2 | 弹层（BottomSheet / Dialog）由 **root Navigator** 渲染，`DetailDynamicScope` 不在其祖先链上 | 抽屉 / 站源弹层 / 日历 / 预告片弹层里 `DetailDynamicScope.maybeOf/of` 恒为空，全部回落主题色（Material You 绿） | 弹层所需颜色改为**闭包传入**：`_openEpisodePicker` 传 `_semanticColors(context.colorScheme)`，`_openSourcePicker` 内 `final dyn = _semanticColors(...)`，sheet 内 `sheetDyn = dyn` |
| 3 | `detail_shell.dart` 中 TopControls / `_SoftPill` / `DetailCapsuleTabs` / `DetailEpisodeCard` / `DetailEpisodeRow` 仍用 `onSurface`/`onSurfaceVariant`/`surfaceContainer*` | 元信息胶囊、选集卡片、顶栏图标不随海报 | 全部改用 `dyn.*` 语义角色 |

## 2. 修改文件

| 文件 | 变更 | 说明 |
| --- | --- | --- |
| `lib/ui/widgets/connected_button_group.dart` | +28 / −23 | 参数透传修复（根因 1），新增 `unselectedFg` |
| `lib/ui/detail/detail_episode_media.dart` | 改写 sheet 内取色 | `_AirGrid/_AirTile/EpisodeThumb` 增 `colors` 参数并下传；文本/图标/占位/季切换全走 `dyn`；网格项未选中底 `dyn.surface` |
| `lib/ui/detail/detail_shell.dart` | 多处定点替换 | 顶栏 / 胶囊 / 选集卡片 / 选集行改用语义角色；删除未用变量 |
| `lib/ui/detail/unified_detail_view.dart` | 新增 `_semanticColors()` + 弹层传色 | 弹层不再读 Scope；站源弹层 `ListTileTheme` 与人员 `AlertDialog` 用动态色；`_MetaCapsules` 改 `chipBackground/outline/textSecondary` |
| `lib/ui/feedback/message_capsule.dart` | 取色入口 | 优先 `DetailDynamicScope` 的 `accent` |
| `lib/ui/detail/detail_trailer_card.dart` | 弹层底色 | 改用 `surfaceElevated` |
| `lib/ui/detail/detail_season_section.dart` | 选中态 | `selectedBackground` / `selectedOutline` |

## 3. 关键实现

```dart
/// 弹层由 root Navigator 渲染，Scope 不在其祖先链上，
/// 因此凡是「要传进弹层」的颜色都必须走这里取，不能读 Scope。
DetailDynamicColors _semanticColors(ColorScheme scheme) {
  return DetailDynamicColors.from(
    accent: _accent ??
        DetailAccent(color: scheme.primary, fromArtwork: false, degraded: 'pending'),
    scheme: scheme,
    brightness: scheme.brightness,
  );
}
```

```dart
// ConnectedButtonGroup.build
_Segment segmentAt(int i) => _Segment(
      action: actions[i], height: height, showLabel: showLabels,
      first: i == 0, last: i == actions.length - 1, scheme: scheme,
      accent: accent, selectedFill: selectedFill,
      unselectedFill: unselectedFill, unselectedFg: unselectedFg,
      outline: outline,
    );
```

## 4. 验证

- `flutter analyze lib --no-pub`：**0 error**（292 issues，均为既有 warning/info；基线 301 → 本轮因合并取色入口而减少）。
- `flutter test --no-pub`：**1097 passed / 18 failed**，与 P2K 基线完全一致；18 条为既有 `app_smoke_test`、`l10n_*`、`vertical_dock_geometry`、`player_tracks_test`（`0d53e01` 之后符号已移除的陈旧用例）等。
- 详情相关四套：31 passed（`detail_episode_media_test`、`detail_scroll_tap_test`、`detail_view_l10n_test`、`p2e_expressive_test`）。

## 5. 真机对照（2187 → 2188）

| 组件 | 2187（修复前） | 2188（修复后） |
| --- | --- | --- |
| 主操作组 | 随海报（根因 1 已先修） | 随海报 |
| 选集标题行右侧相连组 | 随海报 | 随海报 |
| 集数抽屉 | **主题薄荷绿 + 白色项块** | 作品色调（绿作品=绿、红作品=红）+ 缺图占位为海报渐变 |
| 站源弹层 | **主题绿底 + 绿勾** | 绿作品=绿、红作品=红、深色=深红 |
| 缺图缩略图占位 | 主题容器色 | `thumbnailPlaceholder → thumbnailPlaceholderDeep` 海报渐变 |

对照见 `docs/evidence/yxi_p2k1/`：`p2k1_1/2`（before）、`p2k1_4/5/7/8`（after）。

## 6. 仍未达标 / 未验证

- **无图占位**：已在《第五名发家》真实触发（无剧照集数），绿作品下占位为海报绿渐变；但仅一个作品、一种模式，标 PARTIAL。
- **快速 A→B→C→A 切换录屏**：未录（本轮只做了 绿→红 的静态对照），标 NOT TESTED。
- **日历**：《泥面人》为电影无播出日历、绿作品《第五名发家》无 TMDB 数据，日历面板本轮未能在真机打开，标 NOT TESTED（代码路径已接 `colors:`）。
- **PopupMenu**：详情页现无 PopupMenu 使用点，标 NOT TESTED。
- 三色板只覆盖「绿（无 TMDB）/ 红（TMDB）/ 蓝紫（2187 版详情）」；蓝紫的抽屉与弹层是 2187 抓的（仍是主题色），2188 未重抓蓝紫弹层，标 PARTIAL。
