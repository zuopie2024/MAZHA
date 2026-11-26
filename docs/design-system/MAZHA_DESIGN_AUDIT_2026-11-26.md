# MAZHA 设计体系审计（只读）与差距清单

> 审计日期：2026-11-26
> 范围：`lib/`（330 个 dart 文件，其中生产代码 309 个，`lib/dev/**` 21 个开发原型）
> 方法：静态盘点 + 逐文件阅读关键主题/组件文件；**未修改任何业务代码**
> 对照基准：`docs/design-system/vendor/material-design-3-ui-skill`（v1.1.1）+ 本目录八份规范

## 1. 结论摘要

| 维度 | 判定 | 说明 |
|---|---|---|
| 主题架构 | **PASS** | `buildAppTheme()` 单点拼装：`useMaterial3` → `ColorScheme.fromSeed` → `withAppShapes/Surfaces/Typography` |
| 动态色（Material You） | **PASS** | 系统 tone 40 作种子，取不到回退核心调色板，再回退默认色 |
| 语义 Token | **PARTIAL** | 颜色/形状/字阶/动效均有 Token 文件，但生产代码仍有 56 / 66 / 56 / 125 处字面值 |
| 表面层级 | **PARTIAL** | `SurfaceLevel` 四档清晰，但发现页存在"每个模块一个卡片"的扁平化用法 |
| 自适应 | **PARTIAL** | `LayoutBuilder` 37 处，但判定条件散落各处，无统一 `ViewportProfile`；存在按宽度猜面板的历史写法 |
| 无障碍 | **PARTIAL** | `Semantics(` 44 处覆盖不足；播放器胶囊命中区 40–44dp 低于 48dp |
| 动效 | **PARTIAL** | `AppMotion` 已是唯一来源，但 125 处字面 `Duration(milliseconds:)` 未全部迁移 |
| 状态完备 | **PARTIAL** | 详情/发现已有加载-空-错误三态；禁用态缺"原因"文案（播放器已补，其他页面未统一） |
| M3 防伪 | **PASS** | 未使用默认 Material 紫；未把 Material Symbols 当合规证明（用自绘 `AppGlyphs`） |

## 2. 现状盘点（有据）

### 2.1 主题与颜色

| 事实 | 证据 |
|---|---|
| 主题单点构建，扩展点清晰 | `lib/theme/app_theme.dart`：`buildAppTheme({colorScheme, brightness, fontFamily})` → `ThemeData(...).withAppShapes.withAppSurfaces.withAppTypography` |
| 暗色有 `ElevatedColorScheme` 扩展 | 同上 `extensions: [if dark ElevatedColorScheme(colorScheme.elevated)]` |
| 配色由种子生成，支持风格变体与纯黑 | `lib/theme/color_scheme.dart`：`ColorScheme.fromSeed(seedColor, brightness, dynamicSchemeVariant: style.variant)`；纯黑把 `surface/surfaceContainerLowest` 压到 `#000000` |
| 动态色取 tone 40（已修正 tone 200 发灰的问题） | `lib/theme/dynamic_accent.dart`：`core?.primary.get(40)` |
| 表面四档 + 暗色只升不降 | `lib/ui/surface.dart`：`SurfaceLevel{page,card,block,inset}`，`floatingOf` 暗色返回 `block` |
| 页面过渡全站统一 | `app_theme.dart` 的 `_pageTransitionsTheme`（`commonSharedXPageTransitions`） |

**字面颜色分布（生产代码 56 处，Top5）**：`lib/ui/player/player_theme.dart` 18（品牌暖金族，属合法品牌层）、`lib/ui/widgets/confetti.dart` 7（庆祝动画，可豁免但应登记）、`lib/theme/color_scheme.dart` 4（纯黑常量，合法）、`lib/ui/liquid_glass_capture.dart` 3、`lib/ui/discover/immersive_hero.dart` 3。

> 注：原始全仓统计 `Color(0x…)` 为 324 处，其中 **268 处在 `lib/dev/**` 原型**（Studio 单文件就 106 处）。生产代码的实际情况比总量看起来好得多。

### 2.2 形状

| 事实 | 证据 |
|---|---|
| 形状 Token 完整 | `lib/ui/shape.dart`：`AppCorner{none,xs4,sm8,md16,lg20,xl24,xxl28,alert34,full}` + `AppCorner.fit(shortestSide)` 夹取 |
| 超椭圆连续圆角（品牌特征） | `AppRadius` + `fit()`，属偏离 D-3 |
| 生产代码仍有 66 处 `BorderRadius.circular(N)` | Top：`lib/ui/theme/color_editor_dialog.dart` 9、`lib/ui/discover/discover_view.dart` 8 |
| 投影 11 处（生产） | Top：`lib/ui/navigation_dock.dart` 3、`lib/ui/mine/mine_view.dart` 1 |

### 2.3 字阶

| 事实 | 证据 |
|---|---|
| 13 档 iOS 血统字阶 | `lib/ui/typography.dart`：`display/largeTitle/title1/pageTitle/title2/title3/headline/body/callout/subheadline/footnote/caption1/caption2` |
| 按平台选 SF Pro Display/Text 槽位 | `_slotOf(TextTheme)`（≥20pt 用 Display） |
| 文字放大适配 | `lib/ui/metrics.dart`：`.ap()`（完全缩放）与 `.mAp()`（上限 1.0） |
| 生产代码 56 处字面 `fontSize:` | Top：`lib/ui/mine/mine_view.dart` 9、`lib/ui/theme/color_editor_dialog.dart` 7、`lib/ui/pan/pan_login_view.dart` 5 |

### 2.4 动效

| 事实 | 证据 |
|---|---|
| 动效 Token 化 | `lib/ui/motion.dart`：`AppMotion{instant120,fast200,medium280,transition300,dialog220}` + `standard/spring/enter/exit` |
| 弹簧工具 | `SpringCurve`、`dropletSpring`（质量 1、刚度 165、阻尼比 0.8）、`riseAndFall()` |
| 生产代码 125 处字面 `Duration(milliseconds:)` | Top：`lib/ui/navigation_dock.dart` 12、`lib/ui/player/player_theme.dart` 11、`lib/dev/player_proto/proto_tokens.dart`（dev，不计） |

### 2.5 自适应

| 事实 | 证据 |
|---|---|
| `LayoutBuilder` 37 处，说明已有窗口意识 | 全仓统计 |
| `MediaQuery.size.width` 直接读 0 处（好事） | 全仓统计 |
| 但**没有**统一视口抽象 | 各处用自定义阈值（`>= 880`、`>= 600` 等），无 Profile 概念 |
| 折叠屏经验已形成但未固化 | 2026-11-26 实测：外屏 368.8×905.1 / 905.1×368.8，内屏 707.0×822.9 / 822.9×707.0；displayId 不稳定、刷新率随模式变化 |
| Studio 侧已有试点实现 | `lib/dev/player_studio/viewport_profile.dart`（A5-R5 引入，待提升为全站能力） |

### 2.6 组件

| 事实 | 证据 |
|---|---|
| 共享组件库完整（~90 个文件） | `lib/ui/*.dart`：`button.dart` 15.9KB、`card.dart` 8.6KB、`chip.dart` 6.2KB、`dialog.dart` 24.8KB、`list.dart` 18.5KB、`navigation_dock.dart` 86.4KB、`liquid_glass.dart` 49.2KB |
| 液态 Dock 是品牌核心 | `navigation_dock.dart`：`_barHeight=62`、`_barPadding=4`、`_edgeMargin=21`、`_maxItemExtent=86`、`_fullWidthCount=5`、`_iconSize=28`、`_labelSize=10` |
| 播放器控制层独立 | `lib/ui/player/**` 40 个文件，其中 `Text(` 104 处（控制层文本密集，需重点做字号/无障碍审查） |
| 设置页结构 | `lib/ui/settings/`：`settings_view.dart`、`player_settings_view.dart`、`diag_view.dart`、`tmdb_section.dart`、`diag_section.dart` |

### 2.7 无障碍

| 事实 | 证据 |
|---|---|
| `Semantics(` 生产代码 44 处 / 309 文件 | 覆盖率约 14%，明显不足 |
| `disableAnimations` 相关 13 处 | 已有减少动效意识 |
| 命中区：列表行 56dp 达标 | `listRowMinHeight = 56` |
| 命中区：播放器胶囊 40–44dp 不达标 | `a5_main.dart` 中胶囊 `height: 40/44`，图标 22–24 |

## 3. 差距清单（可执行）

| ID | 差距 | 影响 | 建议动作 | 优先级 |
|---|---|---|---|---|
| G-1 | 播放器胶囊/图标键命中区 40–44dp < 48dp | 无障碍不达标，误触率高 | 视觉保持 40–44，外层命中扩到 48；或提高行高至 48 | P0 |
| G-2 | 生产代码 66 处 `BorderRadius.circular(N)` | 形状语义漂移，改版时需逐处找 | 逐屏替换为 `AppRadius.*`；非 4 倍数圆角需注释理由 | P1 |
| G-3 | 生产代码 125 处字面 `Duration(milliseconds:)` | 动效节奏不可统一调节、无法整体降速 | 迁移到 `AppMotion`；仅性能探针豁免 | P1 |
| G-4 | `Semantics(` 仅 44 处 | 读屏用户无法识别图标按钮与状态 | 优先补：播放器控制层、Dock、图标按钮、列表项 | P0 |
| G-5 | 56 处字面 `Color(0x…)`，其中 `player_theme.dart` 18 处未登记 | 品牌色散落，暗色/纯黑主题下易失效 | 18 处暖金族登记进 `MAZHA_DESIGN_TOKENS.md` §1.2；其余替换为语义角色 | P1 |
| G-6 | 56 处字面 `fontSize:` | 文字缩放与本地化风险 | 替换为 `AppTextStyle`；固定高度容器改 `.mAp()` | P1 |
| G-7 | 无统一 `ViewportProfile`（仅 Studio 有） | 折叠屏/平板判定重复且易错 | 把 `viewport_profile.dart` 提升到 `lib/ui/`，全站按 Profile 取布局参数 | P0 |
| G-8 | 发现页"每模块一卡片" | 层级扁平，M3 anti-pattern | 模块改"间距 + 标题"分组，卡片仅用于真正自成一体的单元 | P2 |
| G-9 | 禁用态缺统一"原因"文案机制 | 用户不知道为何不可用 | 组件层增加 `disabledReason` 参数（播放器已示范） | P1 |
| G-10 | 空态缺"下一步动作" | 用户卡住 | `null_status.dart` 增加 action slot，逐页补齐 | P2 |
| G-11 | 无对比度自动化检查 | 主题换色后可能跌破 4.5:1 | 增加 golden 对比度测试（抽取 `ColorScheme` 角色对，计算对比度） | P2 |
| G-12 | 生产代码 22 处 `Colors.white` | 纯黑主题下刺眼/不随主题 | 替换为 `onSurface`/`onInverseSurface` 或登记品牌白 | P2 |
| G-13 | `lib/ui/player/**` 40 文件、104 处 `Text(` 无字阶审计 | 播放器是核心场景，字号不成体系 | 做一次播放器字阶清点，输出 mapping 表 | P2 |
| G-14 | 缺少"设计变更留痕"机制 | 偏离 M3 无处登记 | 本目录 §3 偏离表 + PR 模板增加一行勾选 | P1 |

## 4. anti-patterns 逐条对照

| anti-pattern（原文） | MAZHA 是否命中 | 证据 / 处置 |
|---|---|---|
| Every section is inside a rounded card | **命中** | 发现页模块卡片化 → G-8 |
| Every control is a pill/capsule | 历史命中（A2/A3 八项全胶囊被否） | 已在播放器改回"图标 + 独立命中区" |
| Default Material purple everywhere | 未命中 | 种子色来自 Material You / 用户主色 |
| Shadows on every container | 轻度 | 生产 11 处，Dock 3 处为功能分离，可接受 |
| Multiple competing FABs | 未命中 | 无 FAB |
| Chips as primary navigation | 未命中 | Dock 承载导航 |
| Tabs for unrelated destinations | 未命中 | Tab 仅用于详情页平级视图 |
| Switch + redundant Save | 部分 | 设置项已立即生效；网盘登录为事务性（合规） |
| Tiny icon-only controls | **命中** | 播放器胶囊 40–44dp → G-1 |
| Color as only state | 部分 | 播放器禁用已加文案；其他页面 → G-9 |
| Text clips at larger sizes | 风险 | 56 处字面 fontSize → G-6 |
| Motion ignores reduced-motion | 部分 | 13 处判断已存在，未覆盖全部动画 → G-3 |

## 5. 建议改造顺序（只给建议，不含实施）

1. **P0（两周内）**：G-1 命中区、G-4 语义标签、G-7 视口抽象提升。
2. **P1（一个月内）**：G-2/G-3/G-5/G-6 Token 迁移（按"先播放器、再详情、再设置、最后发现"顺序）、G-9 禁用原因、G-14 留痕机制。
3. **P2（随迭代）**：G-8 卡片结构、G-10 空态动作、G-11 对比度测试、G-12 `Colors.white`、G-13 播放器字阶清点。

## 6. 本任务的边界声明

- 本次**未修改任何业务代码**：`git status` 仅新增本目录文档与 `AGENTS.md`。
- 未升级 Flutter/依赖、未替换任何 Widget、未改动播放器/导航/主题实现。
- 上述差距全部只做**记录**，实施需另开任务并逐项验收。


## 9. 2026-11-26 修订：设备口径更正与自适应口径收敛

### 9.1 设备更正（测试环境，不是设计标准）

| 项 | 旧口径（作废） | 现口径 |
|---|---|---|
| 设备 | Samsung W25 | **Samsung Galaxy Z Fold6**（`ro.product.model = SM-W9025`，Android 15） |
| 内屏 | 707×822（取整） | `1856×2160 px @420dpi(2.625)` → **707.0×822.9 dp**，当前 modeId 6 = **24Hz** |
| 外屏 | 368×905（取整） | `968×2376 px @420dpi(2.625)` → **368.8×905.1 dp**，当前 modeId 10 = **60Hz** |
| displayId | 曾当作内外屏身份 | 实测两次读数互换，**不得作为身份** |

结论：设备样本见 `MAZHA_DEVICE_REFERENCE.md`；布局输入只允许窗口约束（`MAZHA_ADAPTIVE_LAYOUT.md` §1）。

### 9.2 本轮新增差距（接在原 G-1…G-15 之后）

| ID | 文件 / 位置 | 当前实现 | 对应规范 | 实际问题 | 影响范围 | 优先级 | 建议修复方向 | 涉及业务逻辑 | 需真机验证 |
|---|---|---|---|---|---|---|---|---|---|
| G-16 | `lib/dev/player_studio/viewport_profile.dart:resolveViewport` | 按参考尺寸 ±24dp 精确匹配得到 `ViewportProfile` | 自适应 §1/§6 | 这是"设备指纹匹配"，属开发工具语义；一旦被生产页面复用，换台机器就落进 generic 档 | 全站布局 | P1 | 生产侧新增 `decideLayout(windowSize, insets, posture)` 纯函数；`resolveViewport` 限定在 `lib/dev/**` 并加注释拦截 | 否 | 是（多尺寸） |
| G-17 | 全仓 `displayFeatures` / `FoldingFeature` 检索 | 生产代码无读取点 | 自适应 §3 | 无铰链/折痕避让、无半展开 posture 语义 | 详情、设置、播放器 | P1 | 新增 `FoldPosture` 解析（Kotlin 侧 `WindowLayoutInfo` → MethodChannel 或 `MediaQuery.displayFeatures`） | 否 | 是（半展开） |
| G-18 | 各页面 `LayoutBuilder`（37 处） | 多数只做尺寸探测，无栏数决策 | 自适应 §5 | 双栏/三栏策略未落地，"大屏只是把手机拉宽" | 发现/详情/设置/订阅/网盘 | P1 | 按 §5 表逐页实现 pane 决策，先做设置与详情 | 否 | 是 |
| G-19 | `MAZHA_DESIGN_TOKENS.md` 视口段 | 只有 profile 尺寸与 scale | Token 规范 | 缺"高度档 / 栏间距 / 内容最大行宽 / 铰链安全边距"四类 Token | 全站 | P2 | 补 4 组 Token 并与断点绑定 | 否 | 否 |
| G-20 | 视口实验台（Studio 一个开关） | 只支持单一预设 905.1×368.8 | `MAZHA_VIEWPORT_HARNESS.md` | 无法输入任意尺寸/insets/hinge，分屏与平板无法自检 | 开发效率/回归 | P2 | 按 §3 方案实现 `ViewportPreset` + 自定义输入 + 标注条 | 否 | 否 |
| G-21 | 硬编码计数（生产） | `Color(0x…)` 56、`BorderRadius.circular(` 66、`fontSize:` 56、`Duration(milliseconds:` 125 | Token 规范 | 页面各自维护设计参数，偏离无法集中审计 | 全站视觉一致性 | P2 | 分三批收敛：播放器主题 → 主题编辑/发现 → 其余；每批单独验收 | 否 | 是（视觉对照） |

### 9.3 优先级顺序（下一阶段建议）

1. **P0（底座）**：`decideLayout` 纯函数 + 单测（G-16）；`FoldPosture` 解析（G-17）。
2. **P1（页面）**：设置页主从式（G-18）→ 详情页左右分栏 → 发现页海报密度。
3. **P2（一致性）**：Token 补齐（G-19）→ 视口实验台扩展（G-20）→ 硬编码分批收敛（G-21）。
4. 每批独立提交 + 真机证据 + 评审清单打分；未实测项标 `NOT TESTED`。