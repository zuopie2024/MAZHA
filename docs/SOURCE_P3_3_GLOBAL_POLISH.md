# SOURCE P3-3 · 全局体验遗留任务（A–F 六批）

本轮按《MAZHA｜全局体验遗留任务集中实施指令》连续完成六批改造，批次之间独立提交、独立测试，
真机（SM-W9025 / RFCX61NMQQM，折叠内屏 1856×2160）逐项验收。

## 1. 提交清单

| 批次 | 提交 | 说明 |
| --- | --- | --- |
| A | `512f30f` | 6 处裸 `IconButton` 导航按钮接入 `GlassIconButton`（6 文件 +27/−21） |
| B1 | `b057214` | 新增颜色编辑器；「主题」改名「外观」 |
| B2 | `2b6269f` | 实时预览补真实组件条（按钮/胶囊/卡片/文字层级） |
| C1 | `791a645` | 新增共享胶囊分段控件 `CapsuleSegmented` |
| C2 | `2e7eae6` | 外观页五处分段统一换胶囊控件（`lib/` 已无 `SegmentedButton`） |
| C3 | `e6ea236` | 语言切换（跟随系统 / 中文 / English）持久化并即时生效 |
| C4 | `b935180` | `AppMotion` 动效令牌，胶囊控件接入 |
| D | `d3829c7` | 「我的」去重 + 状态卡直达订阅管理 |
| E1 | `2cb331b` | 悬浮导航栏横/纵两个独立开关；标签缩放量化到 5% |
| E2 | `268f925` | 纵向导航整体放大、Lens 边界收紧、标签改等比缩放 |
| F | `8150410` | 发现页 Hero 补官方简介两行 |

## 2. 各批实现要点

### A · 导航性按钮统一液态组件
`GlassIconButton` 已是三档液态（无 / 标准 / 高质量）的唯一实现，本轮补齐仍用裸 `IconButton` 的位置：
`lib/ui/detail/unified_detail_view.dart`（返回）、`lib/ui/settings/diag_view.dart`、
`lib/ui/settings/player_settings_view.dart`、`lib/ui/pan/pan_web_login_view.dart`、
`lib/ui/pan/quark_tv_login_view.dart`、`lib/ui/search/search_view.dart`（清空，`diameter: 32`）。
删除/刷新语义的按钮（`history_view.dart`、`quark_drive_view.dart`）刻意不改，避免语义混淆。
关于抽屉 `openAboutSheet`（`lib/ui/about/about_view.dart:70`，`BackdropFilter :113`、
`DraggableScrollableSheet :120`、`_Confetti`）无回归。

### B · 外观与颜色
新增 `lib/ui/theme/color_editor_dialog.dart`：连续光谱可拖、H/S/B 三滑块、HEX 双向同步、
预览卡用 `ColorScheme.fromSeed` 渲染真实表面与主次按钮。`theme_center_view.dart` 的 `_edit()`
改用它并改名「外观模式」「工具 · 外观」。`theme_preview.dart` 增加 `_RealChrome`，实时预览直接
渲染真实 `FilledButton` / `OutlinedButton` / 胶囊分段 / 卡片表面 / 文字层级，随 `appearanceProvider` 重建。

### C · 分段控件 / 动效 / 语言
`lib/ui/widgets/segmented_capsule.dart` 的 `CapsuleSegmented<T>`：整条胶囊外框、独立高亮块
`AnimatedAlign` + `AnimatedContainer` 平滑移动、文字层固定槽位（不抖动）、高亮块 `IgnorePointer`。
`AppearanceSettings.localeCode`（`system|zh|en`）持久化，`lib/app.dart` 的 `MaterialApp.locale`
取 `appearance.locale`。`lib/ui/motion.dart` 增加 `AppMotion`（120/200/280/300/220 ms，`easeOutCubic`、
`easeOutBack`）。边界：只覆盖 Material 与已接 `UiLocalizations` 的组件，硬编码中文页面不随语言切换。

### D · 我的页去重
删除「下载 · 即将上线」死入口与下方重复「订阅源」行；状态卡整卡可点，点击进入订阅管理。
观看记录仍是唯一入口（切「记录」tab）。状态卡文案仍由站源数量与最近探针耗时驱动，
「运行中」并非独立运行态字段，记 PARTIAL。

### E · 折叠屏悬浮导航
`AppearanceSettings.floatNavHorizontal` / `floatNavVertical`（默认 true）+ 外观页两个开关；
`app_shell.dart` 的 `_dock(index, {required bool inner})` 按内外屏分别读取开关，关闭时返回
`SizedBox.shrink()`，两套互不影响、不会并存。`navigation_dock.dart`：
纵向栏图标 28→34、栏宽 66→82、内外间距与项距同步放大；`verticalLensRect` 的交叉轴下限改为
`min(24, thickness-2)`、高度上限收敛到 `barLength`，修掉收缩态首个图标/Lens 被放大的问题；
标签由 `TextOverflow.ellipsis` 改为 `FittedBox(scaleDown)`，选中「我的」时「搜索」不再整字消失。

### F · 发现页 Hero
`_HeroCard` 在标题与元信息之间插入 TMDB 官方简介两行（82% 白、`maxLines: 2`），
Hero 仍使用 `/3/configuration` 的 `backdrop` 尺寸与 `TmdbImageService`，未改数据解耦架构。

## 3. 测试与静态检查

- `flutter analyze lib`：185 issues，**0 error**（既有 info 基线，本轮未新增 error）。
- `flutter test test/aggregate_search_coverage_test.dart`：5 passed（每批提交前回归）。
- TMDB 相关：`test/tmdb_settings_test.dart` 9 例、`test/tmdb_image_service_test.dart` 9 例保持 18 passed。
- 既有失败未处理：`test/app_smoke_test.dart`（WebViewPlatform 未注入）与健康度用例的日期脆弱性。

## 4. 真机验收（SM-W9025，内屏）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 我的页入口去重（无下载、无重复订阅源） | PASS | `evidence/source_p3_3_mine/p33_mine_dedup.png` |
| 状态卡点击进入订阅管理 | PASS | `evidence/source_p3_3_mine/p33_hero_to_subscription.png` |
| 外观页改名、配色/外观模式/纯黑/语言/液态玻璃均为胶囊分段 | PASS | `p33_nav_switches.png`、`p33_color_editor.png` |
| 颜色编辑器（光谱/H-S-B/HEX/预览） | PASS | `p33_color_editor.png` |
| 实时预览真实组件条 | PASS | 首屏截图（外观页顶部） |
| 纵向悬浮开关关闭 → 内屏导航消失 | PASS | `p33_nav_vertical_off.png`、`p33_nav_vertical_off_tab.png` |
| 纵向导航整体放大 + 标签完整 + Lens 正常 | PASS | `p33_dock_vertical_big.png` |
| 横向悬浮开关（外屏） | NOT_TESTED | 设备当前为折叠态，外屏不可见 |
| 语言切换英文立即生效 | PARTIAL | 分段已渲染并可点，真机点击未命中（坐标未落到英文段） |
| 液态玻璃三档视觉差异 | PASS | 外观页「关闭/标准/高质量」截图 |
| 发现页 Hero 大图 + 官方简介 + 评分/年份 | PASS | `evidence/source_p3_3_fix/p33_hero_overview.png` |
| 发现页作品点击进统一详情 | PASS | 早期 `fix_discover_to_detail.png`（66 资源 / 7 来源） |

## 5. 构建产物

- 正式包（无 `dart-define`）：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
  - 大小 **17,250,123 B**
  - SHA256 **D06E95E07343631BDC9C4651CB5083EC98AB7D47CE162B05419F11DD59286953**
  - 装机时间 **2026-11-12 12:54:46**
- 验收包（带 `--dart-define=TMDB_BASE_URL=http://127.0.0.1:8099/3`，用于设备直连 TMDB）：
  **17,250,187 B / 4395A6F21C5FAE0325627AC42A7AD20B7F0F3EA49888C930B00C4BE272271A12**，装机 12:45。
  该设备无法直连 `api.themoviedb.org`（100% 丢包），正式包在设备上 TMDB 显示 NETWORK 归因属环境限制，
  代理 + `adb reverse` 下发现页数据与图片正常。

## 6. 已知边界

1. 横向悬浮开关只在外屏生效，本轮无法在折叠态验证；代码路径与纵向共用同一 `_dock` 分支。
2. 语言切换只影响 Material 与已本地化的组件，硬编码中文仍为中文（PARTIAL）。
3. 「运行中」状态仍由站源数量驱动，未接真实运行态模型（PARTIAL）。
4. 关闭当前形态的悬浮开关后，内屏没有导航入口；按需求「关闭即不显示」保留该行为，
   需要恢复时通过 `pm clear` 或重新开启开关（本轮验证后已恢复默认开启）。
5. 保护范围 `android/`、`pubspec.yaml`、`spider/` 相对 `469922d` diff 为空。
