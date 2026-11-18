# MAZHA 现有 UI 资产审计与保留清单

> 本批只审计，不改代码。统计基于工作区真实文件（`lib/**/*.dart` 共 **288** 个文件）与 grep 计数。

## 1. 设计资产分层（按代码归属）

| 层 | 位置 | 现状 | 处置 |
|----|------|------|------|
| 主题/令牌 | `lib/ui/theme/app_theme.dart`（`ThemeData(` 于 :40）、`lib/ui/theme/color_scheme.dart`（`ColorScheme.fromSeed` 于 :14） | 已有种子色体系 | **保留并收敛**：所有屏幕只许取 `colorScheme` |
| 排版 | `AppTextStyle`（被全项目引用） | 语义层级已存在 | **保留**，新增角色先扩这里 |
| 形状/组件主题 | `lib/ui/theme/shape.dart`（`MenuThemeData` :273 等）、`button.dart`（`FilledButtonThemeData` :495）、`dialog.dart`（`TextButtonThemeData` :630） | 组件主题已集中 | **保留**，禁止在页面内再建第二套 |
| 导航 | `lib/ui/shell/navigation_dock.dart`（约 1000+ 行，含 `IconButtonThemeData` :1009） | 原创液态 Dock（已验收） | **绝对保留**，不换 NavigationBar/Rail |
| 外壳 | `lib/ui/shell/app_shell.dart`（14.5 KB） | 单一 Shell | 保留；后续 list-detail 只在页面内实现 |
| 播放器 | `lib/ui/player/**`（控制栏、面板、手势） | 已验收的沉浸布局 | **保留布局**，只允许令牌化与动效微调 |
| 网盘扫码 | `lib/ui/pan/pan_qr_login_shell.dart`、`pan_qr_login_drawer.dart` | 统一原生抽屉（已验收，3 例 parity 测试锁死 8 个 Rect） | **保留**，新增网盘必须复用 |
| 图标 | `lib/ui/icons/glyph.dart` | `GlyphIcon` 自绘体系 | 保留，禁止混入 Material Symbols |

## 2. 量化现状（问题规模）

| 指标 | 计数 | 含义 | 目标 |
|------|------|------|------|
| `Color(0x…)` 硬编码 | **91** | 令牌外散落颜色 | P1 收敛到 0（白名单：品牌 logo 渐变） |
| `withOpacity` / `withValues` | **208** | 透明度滥用，深色模式易失衡 | 保留必要项，其余换语义角色 |
| `BackdropFilter` | **2** | 模糊层很少，克制 | 上限 ≤2/屏 |
| `Curves.*` / `SpringSimulation` | **123** | 动效已大量使用 | 统一到 3 条曲线规范 |
| `Semantics(` | **46** | 可访问性覆盖偏低 | P2 前补到交互控件全覆盖 |
| `ColorScheme.fromSeed` | 1 处 | 动态取色入口单一 | 保持 |

## 3. 保留清单（不得推倒重做）

1. `lib/ui/shell/navigation_dock.dart` 液态 Dock 及其选中形变逻辑。
2. `lib/ui/player/**` 播放器整体布局、手势、面板分层。
3. `lib/ui/pan/pan_qr_login_shell.dart` / `pan_qr_login_drawer.dart`（尺寸/圆角/入场动画已被测试锁死）。
4. `lib/ui/icons/glyph.dart` 图标体系。
5. `AppTextStyle` 与 `app_theme.dart` 的主题入口地位。
6. 订阅源隔离相关的展示逻辑（`source_sheet.dart` 的 `SourceSheetPhase` 状态机）。

## 4. 陈旧/冲突点

| 冲突 | 证据 | 处置 |
|------|------|------|
| 列表行包裹卡片 | 首页/发现/记录多处 `Card`/容器包裹 | P3 起只保留「独立内容单元」卡片 |
| 硬编码颜色 91 处 | grep 计数 | P1 令牌化 |
| 空/错/加载态样式不统一 | 搜索、订阅、网盘各自实现 | P2 抽 `EmptyState/ErrorState/LoadingState` |
| 字号层级偶发跳级 | 各页 `AppTextStyle` 使用不一致 | P1 统一并加 lint |
| 折叠屏未分栏 | 目前所有页面单栏 | P5 list-detail |

## 5. 与 M3 的偏差（有意为之，需在规范中声明）

- 不使用 NavigationBar/NavigationRail：以液态 Dock 替代（用户已验收）。
- 不使用 FAB：主操作位于页面内固定位置或 Dock。
- 卡片圆角大于 M3 默认值：属品牌语言，允许，但同一层级圆角必须一致。
