# MAZHA × Material 3 / You / Expressive 适配规范

> 输入：`docs/design-system/vendor/material-design-3-ui-skill/references/*`（v1.1.1）
> 输出：MAZHA 该怎么用这些规则，以及**哪些地方我们故意不一样**。

## 1. 三层映射

SKILL.md 把 M3 拆成"通用设计原则 / Android 实现 / 具体库 API"。MAZHA 是 Flutter，所以第三层必须整体替换：

| M3 Skill 层 | MAZHA 对应物 | 说明 |
|---|---|---|
| 设计原则（层级、状态、无障碍、动效语义） | 直接吸收 | 与平台无关，全部生效 |
| Android/Compose 实现细节（`androidx.compose.material3`、`Surface`、`FilledTonalButton`） | 语义等价物 | 只借语义，不借 API。**禁止**把 Compose 类型名搬进 Flutter |
| 组件库 API 状态（alpha/experimental、版本号） | 不适用 | 我们的组件在 `lib/ui/*.dart`，版本由本仓库决定 |

结论：**把 SKILL.md 当"决策引擎"，不当"组件手册"。**

## 2. 逐条清单：M3 要求 → MAZHA 落地

### 2.1 Color（`references/color-system.md`）

| M3 要求 | MAZHA 现状 | 结论 |
|---|---|---|
| 语义角色而非裸色值 | `lib/theme/color_scheme.dart` 用 `ColorScheme.fromSeed` 一次生成；`lib/ui/color.dart` 提供角色访问 | 满足，但页面里仍有 324 处 `Color(0x…)`（见审计 §3.2） |
| `on*` 与容器成对使用 | `SurfaceLevel.colorOf()` 只接受 `ColorScheme`，强制成对 | 满足 |
| 明暗两套都要验证 | `resolveColorScheme(brightness:)` + `pureBlack` | 需补"暗色纯黑"截图基线 |
| 动态色是主题输入，不是免检通行证 | `lib/theme/dynamic_accent.dart` 取系统 tone 40 作种子 | 满足，且已修过"取 tone 200 发灰"的坑 |
| 不能用颜色单独表达状态 | 播放器禁用项已用"图标降饱和 + 文案原因" | 部分满足（见 §4 偏离 D-2） |

**MAZHA 规则**：新增颜色只能来自 `ColorScheme` 角色或 `lib/ui/color.dart` 的辅助函数；确需品牌常量（暖金 `#E4C97A`）时，必须写进 `MAZHA_DESIGN_TOKENS.md` §品牌层，并只允许在该文件登记的位置使用。

### 2.2 Typography（`references/typography.md`）

M3 的 Display/Headline/Title/Body/Label 五组，在 MAZHA 映射为 `AppTextStyle`（iOS Dynamic Type 血统，14 档）：

| M3 语义组 | MAZHA 对应 | 备注 |
|---|---|---|
| Display L/M/S | `AppTextStyle.display` | 仅用于发现页大标题/空态数字 |
| Headline L/M/S | `largeTitle` / `title1` / `pageTitle` | `pageTitle` 是 app bar 专用档，M3 无对应，属偏离 D-1 |
| Title L/M/S | `title2` / `title3` / `headline` | |
| Body L/M/S | `body` / `callout` / `subheadline` | 正文默认 `body` |
| Label L/M/S | `footnote` / `caption1` / `caption2` | 控件标签用 `footnote` 起 |

**MAZHA 规则**：
- 字号一律走 `AppTextStyle`，不写字面 `fontSize`（现存 `TextStyle(fontSize:)` 见审计 §3.3）；
- 文字放大必须不裁切：`lib/ui/metrics.dart` 的 `.ap(context)` / `.mAp(context)` 是唯一放大适配入口；
- 不用字号解决布局问题（M3 原文），空间不够就改结构。

### 2.3 Shape & Elevation（`references/shape-and-elevation.md`）

- M3 说"形状是可复用语义系统" → 我们已有 `AppCorner`（`none/xs4/sm8/md16/lg20/xl24/xxl28/alert34/full`）与 `AppRadius`，**这是唯一形状来源**。
- M3 说"不要让每个控件都变胶囊" → 这是我们 A2/A3 阶段踩过的坑（八项全做成圆角片被否），已写进偏离登记 D-3。
- M3 说"优先用 surface 层级而非到处投影" → `SurfaceLevel{page, card, block, inset}` 已经是我们的层级系统；`BoxShadow` 全仓 24 处，需逐个确认为"功能分离"而非装饰。

### 2.4 Spacing & Layout（`references/spacing-and-layout.md`）

- 4dp 节奏：MAZHA 的 `EdgeInsets` 421 处，绝大多数是 4 的倍数，但存在 2/6/10/14 等值（液态导航的 `_labelGap=2` 属刻意微调）。
- 规则：**常规间距只允许 4 的倍数**；小于 4 或非 4 倍数的值必须属于"光学修正"，并在代码注释写 `// optical`。

### 2.5 Components（`references/component-selection.md`）

按"行为"选组件，MAZHA 的对照表见 `MAZHA_COMPONENT_RULES.md`。三条硬规则：

1. 立即生效的独立开关不要加"保存"；事务性表单（订阅导入、网盘登录）必须显式提交。
2. 胶囊（chip）只用于筛选/选择/标签，**不得**当通用按钮或主导航（M3 原文 + 我们的播放器教训）。
3. 破坏性动作（删除订阅、清空记录）与常规主操作必须视觉可分。

### 2.6 Navigation（`references/navigation.md`）

MAZHA 的导航是**液态 Dock**（`lib/ui/navigation_dock.dart`，62dp 高、最多 5 个目的地、可展开液态镜片）。M3 的 NavigationBar/Rail/Drawer 是"形式"，我们要的是"职责分离"：

- 目的地（首页/发现/我的/…）与动作（搜索、播放、收藏）必须区分；
- 宽窗口下允许改形式（Dock → 侧栏），但**目的地顺序与选中态必须保持**；
- 不允许为了"宽屏好看"同时显示 Dock + 侧栏。

### 2.7 Feedback & Overlays（`references/feedback-and-overlays.md`）

- Snackbar：一次性结果（已加入稍后观看）；不得承载必须确认的错误。
- Dialog：只用于阻塞决策（删除确认）或必须聚焦的任务（网盘登录）；**禁止**用来显示常规说明。
- Bottom sheet：选集、线路、更多面板（`lib/ui/player/panels/*`）。M3 明确"不要叠加模态"——我们的"更多 → 二级面板"必须替换当前层，不能 Stack 叠两层。
- 加载：可测进度用确定型（播放起播缓冲），不可测用不确定型（搜索聚合）。

### 2.8 Adaptive（`references/adaptive-design.md`）

M3 宽度分级（Compact <600 / Medium 600–839 / Expanded 840–1199 / Large 1200–1599 / XL ≥1600）与 MAZHA 的折叠屏现实：

| MAZHA 窗口 | dp | M3 分级 |
|---|---|---|
| Fold6 外屏竖屏（样本） | 368.8 × 905.1 | Compact |
| Fold6 外屏横屏（样本） | 905.1 × 368.8 | Expanded（但高度极矮） |
| Fold6 内屏竖屏（样本） | 707.0 × 822.9 | Medium |
| Fold6 内屏横屏（样本） | 822.9 × 707.0 | Medium |

**关键教训**：外屏横屏宽度落进 Expanded，但高度只有 368.8dp——只按宽度分级会得出错误结论。所以 MAZHA 用 `ViewportProfile`（宽 + 高 + 宽高比 + 折叠状态）而非单一宽度阈值。详见 `MAZHA_ADAPTIVE_LAYOUT.md`。

### 2.9 Accessibility（`references/accessibility.md`）

见 `MAZHA_ACCESSIBILITY.md`。三条立即生效：

1. 交互目标 ≥48×48dp（视觉图标可小，命中区不可小）；播放器八项/胶囊当前 40–44dp，**不达标**，列入差距 G-1。
2. 图标按钮必须有 `Semantics(label:)`；全仓 `Semantics(` 仅 48 处，覆盖不足。
3. 文字放大 200% 不裁切；`metrics.dart` 已有缩放，但固定高度容器（`SizedBox(height:)` + Text）仍是风险点。

### 2.10 Motion（`references/motion.md`）

`AppMotion`（`lib/ui/motion.dart`）已是唯一来源：`instant 120 / fast 200 / medium 280 / transition 300 / dialog 220`，曲线 `standard=easeOutCubic`、`spring=easeOutBack`。规则见 `MAZHA_MOTION_LANGUAGE.md`。

### 2.11 M3 Expressive（`references/m3-expressive.md`）

MAZHA 的产品方向就是 Cinema × Expressive，但 M3 的告诫必须遵守：

> If everything is expressive, nothing is emphasized.

**MAZHA 的 Expressive 预算**（每个页面最多两处）：

| 页面 | 允许的 Expressive 时刻 |
|---|---|
| 发现页 | 英雄区沉浸视差 + 一次大标题缩放 |
| 详情页 | 海报到播放的共享转场 + 选集格的选中形变 |
| 播放器 | 控制层显隐的一次滑入 + 手势 HUD 的粗滑块回弹 |
| 设置页 | 无（保持冷静，密集表单） |
| 我的 | 无（列表为主） |

### 2.12 Anti-patterns（`references/anti-patterns.md`）

逐条对照结果见审计报告 §4。已确认命中的：Every section in a card（发现页模块）、Every control a pill（A2/A3 已否）、Shadows on every container（24 处待查）、Tiny icon-only controls（播放器）、Color as only state（禁用项）。

### 2.13 全局页面转场规范（R4.3，对标 BunPod）

1. **平台默认转场由 `pageTransitionsTheme` 统一**（`lib/theme/app_theme.dart` `_pageTransitionsThemeOf`）：
   - Android：`FadeForwardsPageTransitionsBuilder(backgroundColor: SurfaceLevel.page.colorOf(colorScheme))`——与 BunPod 对齐，旧的共享 X 轴推进不再作为全站默认；显式传 `backgroundColor` 为页面底色，避免转场期间露黑缝。
   - iOS / macOS：不覆写，沿用 `material_ui` 默认的 `CupertinoPageTransitionsBuilder`（本仓库不直接依赖 `cupertino_ui`，不手写该类）。
   - 其余平台由 `PageTransitionsTheme` 默认回退（Zoom）。
2. **所有页面跳转走 `MaterialPageRoute`**（首页 → 查看全部、首页/查看全部 → 分类、我的 → 外观/网盘/直播、设置类子页），不新增自定义全屏转场；BunPod 式的 FadeForwards 只通过主题生效一次，页面代码不重复声明。
3. **共享元素只用于真实海报**（`VodPosterFan.heroTagPrefix` → `_FanPoster` 内 `Hero(tag, transitionOnUserGestures: true)`）：
   - 首页扇组 ↔ 查看全部扇组：`vod-hero-<colorKey>-<i>`；
   - 首页分类卡扇组 ↔ 分类页扇组：`vod-cat-<siteKey>-<typeId>-<i>`；
   - 扇组的倾斜角度放在 `Hero` 内部（`Transform.rotate` 包裹 poster），飞行过程中保留倾角；`Hero` tag 以「站源 + 分类」为命名空间，避免跨页面冲突。
   - `animate: false` 的到达页扇组在首帧即展开，来源页 `initialVods` 预取保证 Hero 首帧有真实海报可配对。
4. **沉浸头 + 海报网格是全站点播页面的统一构图**：首页用可收缩 `VodExploreHeaderSliver`（展开 368 → 收缩 56，底部圆角 52→36，展开层在 t=0.7 前淡出、紧凑栏在 t=0.6 后淡入，见 D-12）；查看全部与分类页用 `SliverAppBar(pinned, stretch, expandedHeight 288, 底部圆角 36, FlexibleSpaceBar centerTitle expandedTitleScale 1.5, zoomBackground)`；网格统一 `VodPosterWallSliver`（`maxCrossAxisExtent: 148`，主/次间距 16/12，childAspectRatio 0.54，列数随可用宽度自适应，不用机型/分辨率分支）。
5. **搜索与我的**：搜索页根节点自绘 `Material(color: SurfaceLevel.card.colorOf(cs))` 主题底色（不再透出 AppShell 的 `SurfaceLevel.page` 近黑底）；来源胶囊为独立 `MotionPressable` + 右上角 `ExpressiveCountBadge` 外层上标（`Stack(clipBehavior: Clip.none)`，徽章在按压层之外、不占胶囊内部宽度；列表容器 `clipBehavior: Clip.none`）；我的页顶部为订阅源信息大状态面板，三张快捷卡（外观/网盘/直播）等宽等高。
6. **导航 Dock 不参与本轮布局**：R4.3 不改 `NavigationDock` / `DockGutterScope` / `shellTailGap`；页面尾部只保留系统手势安全区，不叠加内容间隙（`shellTailGap(context)`，无 `contentGap`）。
7. **减少动效**：主题转场由平台/系统设置决定；页面内 TweenAnimationBuilder/动画控制器仍读 `ExpressiveSpringProfile.reduceMotionOf(context)` 并停用（如 Mine 面板循环动效）。

## 3. 偏离登记表

| ID | 偏离项 | M3 标准 | MAZHA 做法 | 产品理由 | 复核条件 |
|---|---|---|---|---|---|
| D-1 | 字阶 | Display/Headline/Title/Body/Label 五组 | `AppTextStyle` 13 档（iOS Dynamic Type） | 品牌与既有 330 个文件已经建立 iOS 字阶；换血成本 > 收益 | 若做跨端统一或开源拆分时重评 |
| D-2 | 禁用态 | 用 `onSurface` 38% 透明度 | 图标降饱和 + 保留完整图形 + 文案原因 | 播放器禁用项需要"为什么不能用"，纯透明度无法表达 | 接入 B3 真实能力后复核 |
| D-3 | 形状 | 按钮/卡片有固定形状族 | 允许超椭圆连续圆角（`AppCorner.fit`） | iOS 27 血统的连续曲率是品牌识别的一部分 | 若出现性能问题（大列表裁剪）时复核 |
| D-4 | 导航 | NavigationBar/Rail/Drawer | 液态 Dock（自绘，62dp，5 项） | 液态镜片是 MAZHA 的核心识别；M3 的职责分离原则仍遵守 | 若 Dock 在 48dp 命中或无障碍上不可救时复核 |
| D-5 | 表面层级 | surface / surfaceContainer* 五档 | `SurfaceLevel{page,card,block,inset}` 四档 + 暗色只升不降 | 暗色下"退回更暗"会丢失分组 | 若引入大屏多面板时复核 |
| D-6 | 播放器控制 | 标准 M3 传输控件 | 中央三键 + 六项胶囊 + 独立时间轴 | 影视全屏场景的可达性与遥控焦点需求 | B2/B3 落地后复核 |
| D-7 | 手势 HUD 滑块 / 播放进度条 | 标准 M3 Expressive Slider / 线性进度条 | 亮度/音量：竖向分体轨道（gapped）+ 横向手柄 + 拖拽时顶部百分比气泡 + 过冲；进度条：粗圆端分段轨道（已播/未播/缓冲分块）+ 竖向手柄 + 拖拽时顶部时间气泡 + 刻度圆点（M3TickedProgressBar 语义） | 全屏视频手势 HUD 需要 ≥48dp 命中与「拖动中数值实时可见」；标准 Slider 的横向手柄/固定轨道在竖向手势下辨识与可触性不足 | 若上游 M3 Expressive 提供对应竖向分体滑块与 ticked progress bar 规范，按规范复核 |
| D-8 | 点播源 / 搜索沉浸式头部 | TopAppBar 直角 + 标准 surface | 点播源页（P5 VOD Explore R4；R4.2 起容器色改为按站源从主题派生色板动态选取，前景取 onContainer）：头部换成铺满屏幕顶部的容器（底部圆角 52，内容用 `MediaQuery.paddingOf(context).top` 让位，背景延伸进状态栏后方）；搜索页仍用底部圆角 44 的 `surfaceContainerHigh` 头部 | Explore 设计语言移植：沉浸式顶部容器与页面背景切分，状态栏区域与页头同色连续（对应 BunPod ExploreInk 底部圆角 52 / primaryContainer 语义） | 若 M3 Expressive 上游给出官方顶部容器形状规范或统一 token，改为 token 并复核 |
| D-9 | 分类卡片配色 | 全部走 `ColorScheme` 角色（primaryContainer 等） | 每个分类以 `typeId` FNV-1a 哈希得 hue，按当前主题亮度用 HSL 派生 container / onContainer / accent（亮暗两套参数，不写死色值） | 多分类并列时需要独立可辨识配色；只从真实 `home.categories` 取数据、颜色由主题亮度派生，保证深浅色一致 | 若上游提供分类调色板，或对比度审计发现不达标时复核 |
| D-10 | 点播源主页海报扇组与分类网格构图 | 标准 M3 卡片（图标 + 标题）与栅格 | 顶部用当前站源 `home.list` 的真实海报做错位叠压扇组（最多 5 张：中央 112×158 主海报用 Expressive cover 形，两侧 84×118 / 64×90 依次倾斜缩小在后；无海报时用统一占位，不重复凑数）；「查看全部」为 56 高 Morph 胶囊（圆角 28→16）；分类网格为响应式大卡（R4.2 起列数 = `max(1, ceil(可用宽度 / 272))`，窄屏 2/1 列、宽屏多列；标题在卡片上方，卡内展示 `categoryProvider` 该分类第一页真实海报的同款扇组） | 2026-12-16 MAZHA-P5-VOD-EXPLORE-R4 对标 BunPod Explore 首页（ExploreCoverFan / ExploreSeeAllButton / ExploreCategoryTile），真实数据驱动，无虚构海报 | 若 M3 官方提供 cover fan / 海报叠压组件规范，或性能/对比度审计发现问题时复核 |
| D-11 | 点播源分类页沉浸容器与排行列表 / 我的页 Wallet 状态面板（R4.2） | 标准 M3 TopAppBar + 平铺列表；Mine 为普通设置分组列表 | 分类页：`SliverAppBar(pinned: true, stretch: true, expandedHeight: 288, 底部圆角 36)`，容器色取 `vodExplorePaletteOf(cs, typeId).container`，背景为分类真实海报扇组；列表行 `VodExploreRankTile`（36 序号 + 58×80 cover 形海报 + 标题/副标题）；搜索分类胶囊为 Morph 胶囊 + 右上角 `ExpressiveCountBadge` 上标（外层 Semantics 保留「分类名，N 条结果」）；首页顶部配色按站源从 10 个主题派生候选里选取（同源稳定、换源不同、深浅分离，`TweenAnimationBuilder` 平滑过渡）；我的页为 Wallet 式大状态面板（当前点播源原样名 + 真实站点数/解析耗时/订阅数/内核状态 + 站源切换入口）+ 三个快速入口（外观 ThemeCenterView / 网盘 PanAccountsView / 影视资源来源 SubscriptionView）+ 既有圆角行列表（无重复项）；点播源页面尾部只保留系统手势安全区（`shellTailGap(context)`，不叠内容间隙） | 2026-12-16 MAZHA-P5-VOD-EXPLORE-R4.2 对标 BunPod Explore 分类页（ExploreCategoryHeader / ExploreChartTile / ExploreRank）与 Wallet 参考图；数据全部来自既有 provider，不新建重复页面 | 若 M3 官方提供对应组件规范，或真机验收发现对比度/布局问题时复核 |
| D-12 | 全局页面转场（R4.3） | M3 建议各平台用默认过渡；MAZHA 旧版全平台统一共享 X 轴推进 450ms | Android 改用 `FadeForwardsPageTransitionsBuilder(backgroundColor: SurfaceLevel.page.colorOf(colorScheme))`；iOS/macOS 沿用 `material_ui` 默认 Cupertino；页面内 `MaterialPageRoute` 不变；海报 Hero（`transitionOnUserGestures: true`，旋转角在 Hero 内）用于首页↔查看全部与分类卡↔分类页 | 2026-12-16 对标 BunPod（`PageTransitionsTheme` android→FadeForwards、iOS→Cupertino）；FadeForwards 与海报共享元素组合更接近「内容推进」而不是全页横滑，且 `backgroundColor` 取页面底色避免黑缝；iOS 不引入新依赖 | 若 Flutter/material_ui 升级后默认转场/`cupertino_ui` 依赖策略变化，或真机反馈转场生硬时复核 |
| D-13 | 首页可收缩顶栏与 Hero 扇组（R4.3） | 标准 M3 TopAppBar / 固定大标题 | 首页 `VodExploreHeaderSliver`（`SliverPersistentHeader` pinned，展开 368 → 收缩 56，底部圆角 52→36，展开层在 t>0.7 前淡出、紧凑栏在 t>0.6 后淡入并翻译 -20t；`t=shrinkOffset/(maxExtent-minExtent)`）；分类卡扇组与查看全部扇组接 Hero；查看全部页替换旧透明 `SliverAppBar(floating)` 为与分类页同构的 `SliverAppBar(pinned, stretch, 288, 底部圆角 36)` | 2026-12-16 对标 BunPod ExplorePage 滚动收缩头部 + 共享封面过渡（对应 BunPod `ExploreCoverFan` 的 Hero tag 规则） | 若 M3 Expressive 给出官方 collapsing header 规范，或真机滚动性能不达标时复核 |
| D-14 | 查看全部 / 分类页统一海报网格（R4.3） | 标准 M3 栅格卡片 | 两页均用 `VodPosterWallSliver`（`SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 148, mainAxisSpacing: 16, crossAxisSpacing: 12, childAspectRatio: 0.54)`），列数随可用宽度自适应；分类页移除旧 `VodExploreRankTile` 排行列表；查看全部页分类入口为 `ExpressiveChip` 胶囊行（48 高） | 2026-12-16 R4.3 明确要求分类与查看全部统一成海报网格、全宽度自适应（用户 §二/§三） | 若 M3 官方给出网格密度规范或窄屏列数过少导致扫描效率下降时复核 |
| D-15 | 我的页订阅源大状态面板 + 液态玻璃三档可视化选择器（R4.3） | 标准 M3 设置列表；开关类设置使用 SegmentedButton | 顶部大面板（`_SubscriptionPanel`）展示真实订阅源数量（`subscriptionListProvider.urls.length`，大号 64 数字）、当前点播源原样名、运行状态绿点（`#4ADE80`）、循环播放抽象动效（`_LoopPlayPainter`，6s 周期，可在 lifecycle/reduceMotion/TickerMode 下暂停）；**移除站源切换入口**；三张等尺寸快捷卡（外观 `AppGlyphs.palette` / 网盘 `AppGlyphs.resources` / 直播 `AppGlyphs.liveTv`），直播卡进入既有 `LiveView`；列表补「订阅源」行（进入 `SubscriptionView`）并移除原 LiveEntry；外观页液态玻璃改用 `LiquidGlassPicker` 三档预览卡（关闭/标准/高质量：无模糊 → sigma 8 单层模糊 → sigma 20 + 顶部高光 + 更强描边），持久化走既有 `AppearanceNotifier.setLiquidGlassMode` | 2026-12-16 R4.3 任务（用户 §六–§八）：避免 Mine 出现重复切换入口、让液态玻璃档位选择能「看得见差别」；实际渲染由既有 `AppFrame → LiquidGlassScope/LiquidGlassHost` 消费 | 若 M3 官方提供 glass/elevation 三档 token 或订阅源管理改版时复核 |
| D-16 | 搜索页底色与来源胶囊上标（R4.3） | 标准 M3 SearchBar 直接落在 `surface` 上 | 搜索页根节点自绘 `Material(color: SurfaceLevel.card.colorOf(cs))`；头部 `surfaceContainerHigh` 底部圆角 44；「全部」与来源胶囊为 `MotionPressable` 圆角胶囊，`ExpressiveCountBadge` 作为**独立的右上角上标**放在按压层之外（`PositionedDirectional(top: -6, end: -6)`，`Stack(clipBehavior: Clip.none)`，列表 `clipBehavior: Clip.none`、行高 52、右侧间距 14），不占胶囊内部宽度；热词胶囊底色 `surfaceContainerHighest` | 避免搜索页结果区透出 AppShell 近黑页面底色（用户 §四）、让角标不挤压来源名且不被胶囊裁剪（用户 §五） | 若 M3 SearchBar 规范或上游 Badge 定位策略变化时复核 |
| D-17 | MaterialGlass 播放器玻璃原型（P14-H，仅 opt-in dev 入口） | 标准 M3 实色播放器表面；不给每个控件叠加玻璃 | `lib/dev/material_glass/` 独立原型：只在播放器顶栏与底栏两块面板上使用既有 `LiquidGlassStyle.tinted(scheme, scheme.surfaceContainerHigh)`（82% 深色低透明表面，替代亮场下会发灰的 `menu` 提亮风格），中心视频与列表不叠玻璃，按钮逐项不叠玻璃；`LiquidGlassScope` 关闭、档位为「实色回退」或 `forceFallback` 时使用 `SurfaceLevel.block` 实色表面；提供亮场/高饱和/列表场景、200% 字号、系统/面板减少动效与评审面板 | 先验证玻璃层可读性、减少动效和模糊成本；遵守 P9 保护，不修改 `lib/ui/player/**`，也不把上游 Lumora 当作 MaterialGlass 的来源 | 若 P9 解禁并决定在生产播放器采用，需在真实视频/截屏场景重测对比度与帧时间后再复核；否则保持原型、不在生产入口启用 |
| D-18 | 共享 Expressive 控件语义与超长文本（P14-I） | M3 标准控件自带语义边界与固定高度；交互控件默认单行 | `ExpressiveButton`、旧 `ExpressiveIconButton`、`ExpressiveChip`、`ExpressiveStatusPill` 与 `ExpressiveConnectedGroup` 由最外层单一 `Semantics` 节点承载 label/role/selected/enabled/onTap，内部视觉与按压层 `ExcludeSemantics`；输入型 chip 的移除按钮保留为独立子节点。字号 >130% 时按钮/标签/连接组最多 2 行，以最小高度 token + 垂直内边距代替固定高度，不缩小 48dp 命中目标；`ExpressiveConnectedGroup` 用 `IntrinsicHeight` 行高。`MotionPressable` 新增 opt-in 键盘焦点（Enter/Space 激活）与焦点环，关闭语义时仍可键盘操作 | 读屏只应朗读一次且选中/禁用/加载状态与标签在同一节点；200% 字号下不裁切、不重叠，并让焦点可见 | 若 M3 上游共享组件提供等价内建语义/自适应高度行为，或 Flutter 可访问性语义合成规则变化时复核 |
| D-19 | MaterialGlass 生产播放器 HUD 单材质接入（P14-CLOSURE-R1 C） | 标准 M3 实色播放器表面；不给每个控件叠加玻璃 | 新增生产 `lib/ui/material_glass.dart`（从 P14-H 原型提升，保留 tinted 82% `surfaceContainerHigh`、`LiquidGlassScope`/`forceFallback` 回退到 `SurfaceLevel.block`），`PlayerHudSurface` 的玻璃分支统一委托它，非玻璃分支、形状、尺寸、热区、按压回弹与自动隐藏保持不变；不改 P9 保护文件，不把普通列表/卡片/页面按钮新增为玻璃，悬浮菜单仍为既有不透明 Expressive Sheet；全局液态玻璃设置仍为 opt-in，三档「无/标准/高质量」语义不变 | 既要真实视频 HUD 的亮场可读性与单材质一致性，又要守住 P9 播放器交互和「不做无差别玻璃化」边界 | 若真实视频/内屏外屏/低端设备上的帧时间、热稳定或对比度不达标，立即退回既有 `regular`/`pill` 或关闭玻璃；若 M3 上游提供官方玻璃表面规范时复核 |
| D-21 | Lumora 首页移植与响应式英雄卡（P15FR3 Home） | 旧点播源首页（分类网格）单一布局 | 新增 `HomeSwitchView`：默认 `LumoraHomeView`，设置可切回经典首页并持久化；首页头部 MAZHA 品牌、真实站源/切换、刷新与设置；英雄卡由真实 `homeContentProvider` 数据驱动，断点 600dp 切换双列，内容宽度上限 705dp（居中），真实记录可直接续播，英雄点击进入 `openVodDetail`；心情 chips 由真实 `typeName/vodTag` 生成，继续观看复用 `ContinueWatchingRail`，分类行用真实 `categoryProvider`，页内设置控制英雄/继续观看/心情/分类行数（0–8）并持久化；窗口缩放保留页内 `PageController`、表情筛选、分类滚动而非重建页面 | 2026-12-29 MAZHA-LUMORA-FULL-PORT；参考上游行为但不复制 Kotlin/Compose/资源（双方 GPL-3.0，仅行为参考） | 若真机/不同字号下英雄卡遮挡、对比度、断点或滚动性能不达标时复核；折叠屏左 Dock 仍由 MAZHA 自己的导航策略决定 |
| D-20 | MaterialGlass 生产组件与页面固定悬浮层（P15-A/B） | 标准 M3 实色表面；控件不使用玻璃材质，按压为 M3 Expressive 收角 | 在 `lib/ui/material_glass_motion.dart`、`lib/ui/material_glass_components.dart` 复用既有 Flutter `LiquidGlass` 引擎实现 `MaterialGlassPress`/IconButton/ButtonGroup/FloatingToolbar/SplitButton/FabMenu/RadialMenu/MediaControls；只用于固定悬浮层：Discover 固定搜索条（避让真实状态栏）、年份/类型筛选（状态持久化）、FAB 快捷菜单、候选卡/模块卡长按径向菜单，Detail 顶栏工具按钮，Search 固定输入框，Search 结果卡长按径向菜单，播放器 `PlayerPlaybackGroup` 在玻璃开启时改为 `MaterialGlassMediaControls`（实色分支保留）；按压统一 1.12× + 按高度收角，释放阈值 .75；ButtonGroup 选中态用宽度缓动；`MaterialGlassMediaControls` 已通过 `GooSurface` 接入 travel merge 60dp（展开/收起途中按 4t(1−t) 钟形生效，静止为 0；ButtonGroup 仍不做 SDF 合并）；展开/收起用不同弹簧；玻璃关闭或 `forceFallback` 全走 `SurfaceLevel.block` 实色，减少动效直接落终态；普通列表/卡片不玻璃化；不复制 Lumora 源码或资源（P14-B 审计目标上游 LumoraPlayer/Lumora 为 PolyForm Noncommercial License 1.0.0；本地 GPL-3.0 参考副本亦未复制或引入依赖），MaterialGlass 为 MIT，仅作语义/几何参考 | 需要 Material Glass 的组件级交互语言与 Lumora 式悬浮体验，同时守住既有 MAZHA 三页面数据/导航/测试与「玻璃只悬浮在内容之上」规则 | 若折叠屏外屏、200% 字号、TalkBack 或真实页面出现可读性/触控/性能问题，按组件逐个退回实色；若上游 MaterialGlass API 或 M3 官方玻璃规范变化时复核 |

## 4. 不允许的"伪 M3"

以下做法在代码评审中直接打回（对应 anti-patterns 原文）：

1. 给所有区块加 `Card` + 大圆角 + 阴影，然后声称"M3 化"；
2. 把现有 `IconButton` 全换成 Material Symbols 就算完成；
3. 引入 `Color(0xFF6750A4)`（默认 Material 紫）当品牌色；
4. 为了"Expressive"给每个控件加 `easeOutBack` 弹性；
5. 用 `Theme.of(context)` 里没有的角色常量，绕过 Token 系统。
