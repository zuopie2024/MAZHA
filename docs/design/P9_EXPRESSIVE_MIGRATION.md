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

## 4. 第二批（发现页）

基线 `f03478d`，本轮提交见 §9。发现页 `lib/ui/discover/discover_view.dart`（LF，34 KB）。

### 4.1 迁移清单

| 位置 | 迁移前 | 迁移后 |
|---|---|---|
| `_SourceTag` | `InkWell` + `Container(radius 999, surfaceContainerHighest)` 自制胶囊 | `ExpressiveChip(kind: status, dense: true)` |
| `_FacetWrap` 标签 | `Container(radius 999, SurfaceLevel.card)` 纯装饰胶囊 | `ExpressiveChip(kind: meta, dense: true)` |
| `_PosterCard` | `GestureDetector` + `ClipRRect(16)` | `MotionPressable(restRadius: ExpressiveTokens.cornerMd)`，圆角取 token |
| `_PersonTile` 容器 | `GestureDetector` | `MotionPressable(restRadius: ExpressiveTokens.cornerLg)` |
| 平台/公司磁贴 | `GestureDetector` + `Container(radius 18)` | `MotionPressable(restRadius: ExpressiveTokens.cornerLg)` |
| `_HeroSkeleton` 载入 | `CommonCircleLoading()` | `ExpressiveLoadingIndicator()` |
| `_RailSkeleton` 占位 | `DecoratedBox(surfaceContainerHighest, radius 16)` | `ExpressiveSkeleton(width/height/radius: cornerMd)` |
| `_EmptyLine` 空态 | 单行 `Text(caption1, onSurfaceVariant)` | `ExpressiveEmptyState(compact: true, leading: GlyphIcon(AppGlyphs.info))` |

### 4.2 有意保留

- `_ErrorLine` 保留「警告 glyph + `colorScheme.error` 文本」的行内错误样式：它是 rail 内部的错误行，不是整页空态；语义色来自 `colorScheme.error`，没有另造色值。
- `_Block` 只做「标题 + 副标题 + 内容」的布局，不含按钮与胶囊，继续复用，不重复造 SectionHeader。
- `common` 的 `Haptics.tap()` 保留在点击回调里，与 `MotionPressable` 的触觉分级不冲突（一处只触发一次）。

### 4.3 组件层改动

`ExpressiveEmptyState` 之前只接受 `IconData`，而 MAZHA 的空态图标是 `AppGlyphs`（`Glyph`，非 `IconData`）。本轮把它的 API 扩成：

```dart
const ExpressiveEmptyState({
  this.icon,          // Material IconData，可空
  this.leading,       // 自定义 glyph（GlyphIcon）
  required this.title,
  ...
}) : assert(icon != null || leading != null, 'icon or leading required');
```

这样正式页面不再为了「用一个统一空态」而退回 Material 图标。

### 4.4 守卫测试

`test/p9_page_migration_test.dart` 新增发现页条目，并新增第二类规则（不只禁按钮）：

- 必须出现：`ExpressiveChip(`、`ExpressiveChipKind.status`、`ExpressiveChipKind.meta`、`MotionPressable(`、`ExpressiveSkeleton(`、`ExpressiveLoadingIndicator(`、`ExpressiveTokens.`
- 不得出现：`FilledButton(` / `ElevatedButton(` / `OutlinedButton(` / `TextButton(` / `BorderRadius.circular(999)` / `InkWell(` / `GestureDetector(` / `CommonCircleLoading(`

### 4.5 验证

- `flutter analyze lib --no-pub`：**0 error**（357 issues 全是存量 warning/info）。
- 全量 `flutter test --concurrency=1`：**1909 passed / 9 skipped / 0 failed**。
- 守卫测试 `test/p9_page_migration_test.dart`：**12 passed**。
- 真机（Fold6 1856×2160 / 420dpi，APK 2397）：hero 载入态、继续观看 rail、热门/趋势/剧集 rail、空态均正常，卡片圆角与文字层级无回退。
- 证据：`docs/evidence/p9/p9_04_discover_2397.png`（首屏）、`p9_05_discover_loaded_2397.png`（内容加载后）、`p9_06_discover_scrolled_2397.png`（rail 滚动）、`p9_07_discover_facets_2397.png`（空态与人物 rail）。

### 4.6 状态

| 检查项 | 状态 | 说明 |
|---|---|---|
| 胶囊/标签 | PASS | 统一 `ExpressiveChip` |
| 卡片与海报卡 | PASS | `MotionPressable` + token 圆角 |
| 图标 | PASS | 保留 `GlyphIcon`，空态也走 glyph |
| 载入/骨架 | PASS | 统一 `ExpressiveLoadingIndicator` / `ExpressiveSkeleton` |
| 空态 | PASS | `ExpressiveEmptyState(compact)` |
| 错误态 | PARTIAL | 行内错误保留语义色，未做整页错误模板 |
| 弹层（Sheet/Dialog） | NOT TESTED | 发现页无自有弹层，详情弹层属详情页范围 |
| 深浅色对比度 | PARTIAL | 深色实测；浅色仅代码路径检查 |
| 动效与触觉 | PARTIAL | 按压形变走 Motor 弹簧；未录屏 |

## 5. 第三批（我的）

### 5.1 迁移清单

| 位置 | 迁移前 | 迁移后 |
|---|---|---|
| `_Hero`（状态卡） | `GestureDetector(behavior: opaque)` | `MotionPressable(restRadius: ExpressiveTokens.cornerXl)` |
| `_SectionLabel`（库/偏好） | 裸 `TextStyle(fontSize 12.5, w700, letterSpacing .4)` | `AppTextStyle.caption2.of(context, emphasized: true)` + `onSurfaceVariant` |
| `MineRow` 标题 | 裸 `TextStyle(fontSize 15, w600)` | `AppTextStyle.subheadline.of(context, emphasized: true)` |
| `MineRow` 行尾值 | 裸 `TextStyle(fontSize 13)` | `AppTextStyle.footnote.of(context)` + `onSurfaceVariant` |
| `MineRow` 行尾动作 | `TextButton(minimumSize 0×34)` | `MotionPressable(restRadius: cornerSm)` + `AppTextStyle.caption1(emphasized)` |
| `MineRow` 按压 | `Pressable`（vendored） | `MotionPressable(restRadius: ExpressiveTokens.cornerLg)` |

### 5.2 为什么行内动作不用 `ExpressiveButton`

先按「统一按钮」写成 `ExpressiveButton(variant: text, size: small)`，`test/p11_mine_row_narrow_test.dart` 立刻抓到：393dp 下按钮的胶囊内边距把标题挤到只剩 1 个字宽（标题实测 18×20）。这不是测试苛刻，而是真实窄屏回归，所以行内次级动作改为「`MotionPressable` + token 文本」：仍然是同一套动效/触觉/语义（`Semantics(button: true)`、48dp 命中区由 `MotionPressable` 提供），但不吃宽度。整页主按钮仍走 `ExpressiveButton`。

### 5.3 组件级修复

`MotionPressable` 的命中区原实现是 `ConstrainedBox(minWidth/minHeight: 48) + Center(child)`。`Center` 在有界高度里会**铺满父级**，导致列表行被撑到整屏高（我的页行高实测 376px，`test/p11_mine_row_narrow_test.dart` 的 `card.height < title.height * 3` 断言抓到）。改成 `Align(alignment: center, widthFactor: 1, heightFactor: 1)`：命中区仍至少 48dp，但不再放大到父级尺寸。这个 bug 影响所有把 `MotionPressable` 放进 Column/列表行的页面，属公共层缺陷。

### 5.4 验证

- `flutter analyze lib --no-pub`：0 error（353 issues 全存量）。
- 全量 `flutter test --concurrency=1`：**1915 passed / 9 skipped / 0 failed**。
- `test/p11_mine_row_narrow_test.dart` + `test/p11_mine_row_gutter_test.dart` + `test/p9_page_migration_test.dart`：全绿（含 369dp×2.0 字号堆叠、393dp 单行、浮条让位）。
- 真机（Fold6 1856×2160 / 420dpi，APK 2398）：状态卡、库/偏好分组、行尾值与行内动作排版正常，无截断与溢出。
- 证据：`docs/evidence/p9/p9_08_mine_2398.png`。

### 5.5 状态

| 检查项 | 状态 | 说明 |
|---|---|---|
| 页面头部（状态卡） | PASS | `MotionPressable` + 原 FlowingBackground 保留 |
| 功能入口行 | PASS | 统一 `MineRow` → MotionPressable + token 字阶 |
| 图标 | PASS | 仍用 `GlyphIcon(AppGlyphs.*)` |
| 分隔与分组 | PASS | `_SectionLabel` 走 token；卡片间距沿用既有布局 |
| 行内次级动作 | PASS | MotionPressable 文本，48dp 命中区 |
| 弹层（数据与同步等子页） | NOT TESTED | 属子页面范围，本轮未迁 |
| 深浅色对比度 | PARTIAL | 深色实测；浅色仅代码路径检查 |
| 动效与触觉 | PARTIAL | 按压弹簧 + 触觉走公共层；未录屏 |

## 6. 第四批（云盘登录与 QR Drawer）

范围：`lib/ui/pan/` 下 8 个文件（账号列表、登录中心、QR 抽屉、阿里 / 百度 / 夸克 / UC / WebView 登录体、夸克网盘）。

### 6.1 迁移清单

| 位置 | 迁移前 | 迁移后 |
|---|---|---|
| 抽屉遮罩（底部 Sheet） | `Colors.black.withValues(alpha: 0.42)` | `ExpressiveTokens.scrim`（0.42） |
| 抽屉遮罩（锚定卡片） | `0.28` | `ExpressiveTokens.scrimCard`（0.28） |
| 抽屉转场 | `Duration(milliseconds: 220)` | `ExpressiveTokens.durationDialog` |
| 抽屉圆角 | 字面量 `28` | `ExpressiveTokens.cornerSheet`（=28，`pan_qr_shell_test` 断言 token 值仍是 28） |
| 抽屉标题/副标题 | 裸 `TextStyle(16/w600)`、`TextStyle(11.5)` | `AppTextStyle.subheadline(emphasized)` / `AppTextStyle.caption2` |
| 抽屉头部图标 | `IconData` + `Icon(...)` | `Glyph` + `GlyphIcon(...)`（`showPanQrLoginDrawer` / `PanQrDrawerSheet` / `PanQrDrawerCard` / `PanQrDrawerHeader` 全链） |
| 抽屉关闭按钮 | `IconButton(Icons.close_rounded)` | `ExpressiveIconButton(icon: GlyphIcon(AppGlyphs.close))` |
| 登录中心厂商切换 | `ChoiceChip(avatar: Icon(...))` | `ExpressiveChip(kind: selectable, icon: GlyphIcon(entry.glyph))` |
| 登录中心空态 | `Text(bodySmall)` | `ExpressiveEmptyState(compact: true, leading: GlyphIcon(info))` |
| 各登录体按钮（31 处） | `FilledButton` / `FilledButton.icon` / `FilledButton.tonal` / `TextButton` / `TextButton.icon` | `ExpressiveButton`（variant: filled/tonal/text） |
| 进度条 | `LinearProgressIndicator` | `ExpressiveLinearProgress` |

### 6.2 没动的部分（有意）

- **认证流程一行未改**：Quark 仍是原生二维码渲染；阿里/百度/UC 仍是官方网页登录 + 本机校验后保存；没有任何「伪造扫码成功」的代码路径。
- 文案里的真实限制照旧展示（例如阿里云盘那条「官方页面已登录，但未向第三方客户端交付 refresh_token」的说明）。
- `GlassIconButton`（AppBar 返回等）保留：它是 MAZHA 自己的玻璃图标按钮，不是 Material `IconButton`。
- 抽屉几何仍是 520dp / 0.92 / 28dp，但用窗口约束计算，没有写死设备尺寸。

### 6.3 验证

- `flutter analyze lib --no-pub`：0 error。
- 全量 `flutter test --concurrency=1`：**1930 passed / 9 skipped / 0 failed**。
- 相关既有回归：`test/pan_qr_shell_test.dart`（阿里只读提取官方二维码、WebView 不可见、抽屉规格）、`test/pan_qr_drawer_parity_test.dart`（Sheet 与 Card 同一套头部与几何）、`test/pan_login_center_test.dart`、`test/p9_pan_*_test.dart`、`test/p9_uc_pan_test.dart`、`test/p9_baidu_pan_test.dart`。
- 真机（Fold6 1856×2160 / 420dpi，APK 2399）：`p9_09_pan_accounts_2399.png`（网盘账号页，夸克已登录 LIANGMINGQI、其余未登录）、`p9_10_qr_drawer_2399.png`（阿里云盘 QR 抽屉：glyph 头部、关闭、真实官方二维码、阻断点说明、重取二维码按钮）。

### 6.4 状态

| 检查项 | 状态 | 说明 |
|---|---|---|
| 抽屉形状/遮罩/转场 | PASS | 全部 token 化，几何仍按窗口约束 |
| 厂商切换胶囊 | PASS | `ExpressiveChip(kind: selectable)` + glyph |
| 空态 | PASS | `ExpressiveEmptyState(compact)` |
| 按钮（8 文件 31 处） | PASS | `ExpressiveButton` 全量替换，守卫测试覆盖 5 个文件 |
| 进度条 | PASS | `ExpressiveLinearProgress` |
| 扫码成功/失败/超时（真机） | NOT TESTED | 需要真实账号扫码；本轮只验证到「二维码已取到 + 阻断点提示」 |
| 浮层拖拽关闭 | PARTIAL | 底部 Sheet 由系统 `showModalBottomSheet` 提供拖拽；未逐帧验证 |
| 浅色主题 | PARTIAL | 深色实测；浅色仅代码路径检查 |

## 7. 第五批（订阅源管理）

范围：`lib/ui/subscription/subscription_view.dart`、`lib/ui/subscription/subscription_success_sheet.dart`。

| 位置 | 迁移前 | 迁移后 |
|---|---|---|
| 订阅源页 7 处动作（导入/添加并解析/删除/取消/确认等） | `FilledButton` / `FilledButton.icon` / `TextButton` / `TextButton.icon` | `ExpressiveButton`（filled / text，`loading:` 承接忙碌态） |
| 导入成功 Sheet 的「知道了」 | `FilledButton` + 固定 `SizedBox(height: 52)` | `ExpressiveButton`（size 默认，容器由组件给 48dp 命中区） |

**修过的真错误**（不是放宽断言）：批量替换把 `label:` 接到了原来的 `Text(style: …)` 上，导致 `label` 收到 Widget；同时新增 import 被插到文件末尾触发 `Directives must appear before any declarations`。两处都改回正确形态：`ExpressiveButton(label: '添加并解析', loading: _busy, onPressed: _busy ? null : …)`；import 归位到 import 区，文件 EOL 统一为 LF，`dart format` 复跑。

### 7.1 验证

- `flutter analyze lib --no-pub`：0 error。
- 全量 `flutter test --concurrency=1`：**1930 passed / 9 skipped / 0 failed**。
- 守卫新增两页条目（`subscription_view` 要求 `ExpressiveButton(` + import 标记；`subscription_success_sheet` 要求 `ExpressiveButton(`；两页都禁 Material 按钮）→ `test/p9_page_migration_test.dart` **39 passed**。
- APK **2400**：`40,292,068 B` / SHA-256 `BB35ADC19503C7117E5F0D7F10AED214829625A9C0FBB6C3FB52835394F8C179`（装机，设备 `versionCode=2400`）。

### 7.2 状态

| 检查项 | 状态 | 说明 |
|---|---|---|
| 按钮与 import 结构 | PASS | analyze + 全量测试 + 守卫 |
| 真机截图 | NOT TESTED | 「订阅源管理」页唯一入口是首页无订阅源时的「去换一个订阅源」；清空现网 6 条订阅才能进页，代价是破坏用户当前源配置，本轮不执行。设备同时刻截图见 `docs/evidence/p9/p9_11_switch_source_sheet_2400.png`（长按 Dock 打开的「切换播放源」Sheet，属另一处待迁移弹层） |
| 成功 Sheet 真机 | NOT TESTED | 需要真实订阅导入成功才能弹出 |
| 浅色主题 | PARTIAL | 沿用前几批的代码路径检查 |

## 8. 第六批（设置与主题）

范围：`lib/ui/settings/**`（设置主页卡片、播放设置、TMDB 资料、诊断、站源运行时）与 `lib/ui/theme/**`（外观中心、取色编辑器）。

### 8.1 迁移清单

| 文件 | 旧写法 | 现写法 |
|---|---|---|
| `lib/ui/settings/diag_view.dart` | `TextButton('取消')`、`FilledButton('清空')` 两处对话框动作；`Center(CircularProgressIndicator())` | `ExpressiveButton(variant: text/filled, size: small)`；`ExpressiveLoadingIndicator(size: 36)` |
| `lib/ui/settings/tmdb_section.dart` | 卡片外壳 `Material(borderRadius: 18) + InkWell`；对话框 4 个 `TextButton/FilledButton` | `MotionPressable(restRadius: ExpressiveTokens.cornerLg, color: SurfaceLevel.card)`；`ExpressiveButton` |
| `lib/ui/settings/diag_section.dart` | 同上卡片外壳 | `MotionPressable(restRadius: cornerLg)` |
| `lib/ui/settings/player_settings_view.dart` | 字幕语言 `ChoiceChip`；两个 `TextButton` | `ExpressiveChip`（选中态走同一套胶囊形变与触觉）；`ExpressiveButton(text, small)` |
| `lib/ui/settings/site_runtime_view.dart` | `Center(CircularProgressIndicator())` | `ExpressiveLoadingIndicator(size: 36)`（Bunpod 七形 morph） |
| `lib/ui/theme/theme_center_view.dart` | 字体族与配色风格两处 `ChoiceChip`；重置 `TextButton` | `ExpressiveChip`；`ExpressiveButton(text, small)` |
| `lib/ui/theme/color_editor_dialog.dart` | 两个 `TextButton/FilledButton` | `ExpressiveButton(text/filled, small)` |

有意保留：

- `SwitchListTile`（`diag_view.dart`、`tmdb_section.dart`）：Material 3 原生开关行本身就是语义正确组件，MAZHA 没有第二套开关；只在卡片外壳与标题字阶上统一。
- `Slider`（字幕/文字/圆角等数值项）：同上，原生滑杆已有 M3 指示器。
- `showDialog` 系列：对话框内容已统一按钮与字阶，但**容器仍是 Material `AlertDialog`**（Bunpod 没有 dialog 实现，强行改写会自造第二套弹层语言）→ 记为待办。

### 8.2 守卫

`test/p9_page_migration_test.dart` 追加 7 个条目（diag_view / tmdb_section / diag_section / player_settings_view / site_runtime_view / theme_center_view / color_editor_dialog），断言必须出现 expressive 标记（含 `ExpressiveTokens.cornerLg`、`ExpressiveLoadingIndicator(`），且不得出现 `FilledButton(`/`TextButton(`/`ChoiceChip(` 等旧写法 —— 现为 **60 passed**。

### 8.3 验证

| 项 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | 0 error |
| `test/p9_page_migration_test.dart` | 60 passed |
| `test/p8h_subtitle_settings_test.dart` / `tmdb_settings_test.dart` / `theme_preview_test.dart` / `diag_manage_test.dart` / `playback_diag_test.dart` | 70 passed |
| 真机截图 | 见 §8.4 |
| 浅色主题 | PARTIAL（代码路径一致，未逐页取浅色截图） |

### 8.4 真机

（随本轮 APK 2403 采集：设置主页、播放设置选择态、外观中心、TMDB 资料、诊断页。见 `docs/evidence/p9/`。）

## 9. 第七批（集数抽屉与播出日历）

### 9.1 迁移清单

| 文件 | 旧写法 | 现写法 |
|---|---|---|
| `lib/ui/player/panels/player_episodes_sheet.dart` | 线路横滑条 `GestureDetector + AnimatedContainer(radius 999)`；集数格 `GestureDetector` | 线路 → `ExpressiveChip(selected:)`；集数格 → `MotionPressable(cornerSm → cornerXs)` + 语义标签 |
| `lib/ui/detail/episode_selection.dart` | `_Chip` 的 `Material(radius 12) + InkWell`；`_TextAction` 的 `TextButton` | `MotionPressable(cornerSm, color: 选中 0.14 主色 / 常态块)`；`ExpressiveButton(text, small)` |
| `lib/ui/detail/detail_episode_media.dart` | 两处 `IconButton(Icons.close_rounded)`；`CircularProgressIndicator(color: dyn.accent)`；页码 `TextButton.styleFrom(...)` | `ExpressiveIconButton(GlyphIcon(AppGlyphs.close))`；`ExpressiveLoadingIndicator(size: 32, color: dyn.accent)`；`ExpressiveButton(text, small, containerColor/contentColor: 动态色)` |

有意保留：`ConnectedButtonGroup`（季切换）——它是 MAZHA 自己的"相连按钮组"，Bunpod 没有同类实现，换成手写 Row 反而丢语义；`AnimatedContainer` 的选中描边保留，只把外层手势换成 `MotionPressable`。

踩到两个真实坑，都记在这里避免复发：

1. `player_episodes_sheet.dart` 是 `part of '../player_view.dart'`，**import 必须加在 `lib/ui/player/player_view.dart`**；加在 part 文件里编译器会报 `undefined_method ExpressiveChip` / `Undefined name ExpressiveTokens`。
2. `ExpressiveIconButton` 的参数名是 `variant: ExpressiveButtonVariant.text` 与 `foregroundColor:`；写成 `ExpressiveIconButtonVariant` / `color:` 会报 `Undefined name` 与 `named parameter 'color' isn't defined`。

### 9.2 验证

| 项 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | 0 error |
| `test/p9_page_migration_test.dart` | **69 passed**（新增 3 个文件条目，其中 `detail_episode_media.dart` 因残留页码 `TextButton` 首次失败，改成 `ExpressiveButton` 后通过） |
| 真机 | 见 §9.3 |

### 9.3 真机

（随 APK 2406 采集：集数抽屉的线路胶囊 + 集数网格、播出日历的季切换与日期行。见 `docs/evidence/p9/`。）
