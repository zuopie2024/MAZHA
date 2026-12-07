# Bunpod 页面与控件矩阵（MAZHA P9）

> 与 `BUNPOD_SOURCE_INVENTORY.md` 配套：那份讲"有哪些组件、怎么实现"，这份讲"哪些页面、哪些按钮、什么状态、能不能迁"。
> 来源：`C:\pt\bunpod\repo` @ `09b5fd6`，逐页读 `lib/features/**`。

## 1. 页面结构（13 个，含二级）

| 页面 | 源码 | 结构 | 关键交互 | MAZHA 对应 |
| --- | --- | --- | --- | --- |
| Feed | `features/feed/` | AppBar 折叠 + 列表 + docked player | `header.pushed/docked` 状态机、Hero 进 channel | 点播源首页（`home_view.dart`） |
| Explore | `features/explore/` | 搜索框 + 分类横滑 + morph 卡片 | 卡片按压形变、`explore_morph_card` | 发现（`discover_view.dart`） |
| Channel | `features/channel/` | 顶图 + `_ChannelHeaderDelegate` Sliver + 剧集列表 | `heroOpacity`/`barTitleOpacity` 双阈值、订阅开关 | 影视详情（`detail_shell.dart`） |
| Player | `features/player/` | 封面展开 + 控制层 + 进度 | 播放键形变、seek、拖动波浪、下载/收藏 | 播放器（`player_view.dart`） |
| Subscriptions | `features/subscriptions/` | 分组列表 + OPML 入口 | `SubscriptionRow/_SubscribeToggle` | 订阅源管理 |
| Favorites | `features/favorites/` | 网格 + 空态 | `FavoritesEmpty` | 记录/收藏 |
| Menu | `features/menu/` | `MenuSection` 连贯分组 + 开发者面板 | 分段圆角 28/4、`SegmentedButton` | 我的（`mine_view.dart`） |
| Welcome | `features/welcome/` | `WelcomeLogo`/`WelcomeScrim` + CTA | 主按钮圆角 36→20 | 首启/欢迎 |
| Onboarding | `features/onboarding/` | 4 个步骤页 | 主按钮 + 跳过 | 无（MAZHA 无引导流） |
| Add Link | `features/add_link/` | 输入 + 校验 + 主按钮 | `FilledButton` 原生、`AddLinkHelp` | 订阅源添加 |
| OPML Import | `features/opml_import/` | 封面牌堆 + 进度 | `OpmlCoverDeck` 220/110/60ms 节奏、`_longestWait=1500` | 订阅导入（MAZHA 无牌堆） |
| Changelog | `features/changelog/` | Sheet 内分段列表 | `MenuSection` 复用 | 关于/更新日志 |
| versionarte | `features/versionarte/` | 两个阻断**覆盖层**（非路由） | `AnimatedSwitcher(450ms)`、`_stage(t,0/0.12/0.28)` 错峰 | 无 |

## 2. 按钮状态矩阵（24 行，源码级）

| 按钮 | 默认 | 按下 | 聚焦 | 禁用 | 加载 | 形状 | 动效 | 触觉 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `PlayButton` | 圆 = 短边/2（暂停态 0.42×） | 收到 16 | 仅 InkWell 高亮 | 不适用 | 72dp `LoadingIndicator` 交叉淡入 200ms | `RoundedSuperellipseBorder` | `expressiveSpatialFast` | 无（在外层调用） |
| `SeekButton` | 圆 | 收到 12 | 仅 InkWell | 不适用 | — | 超椭圆 | 同上 | 无 |
| `PlayerProgress` | 平直 4dp | 波浪收平 + 加粗 6dp | — | — | — | 圆头线 | 波幅 3→0 | light/rigid/selection |
| `ExpressiveActionButton` | 圆角 36 | 收到 20 | 仅 Material 高亮 | `onPressed=null` 时色降级 | 40dp Loading 替换文字 | 超椭圆 | `expressiveSpatialFast` | 无 |
| `_SubscribeButton` | `AnimatedScale(1)` | `0.97`/120ms | **无 focus ring** | 无 | — | 胶囊 | `AnimatedScale` | 无 |
| `MenuTile` | 透明 | InkWell | InkWell | 关闭态灰 | — | 分组内 4/28 | 无 | 无 |
| `FilledButton`(add_link) | 原生 | 原生 ripple | 原生 | 原生 | — | 原生 | 原生 | 无 |
| `OutlinedButton`(app_unavailable) | 原生 | 原生 | 原生 | 原生 | — | 原生 | 原生 | 无 |
| `TextButton`(feed:65) | 原生 | 原生 | 原生 | 原生 | — | 原生 | 原生 | 无 |
| `IconButton`(search/back) | 原生 | 原生 | 原生 | 原生 | — | 原生 | 原生 | 无 |
| `SegmentedButton`(menu:100) | 原生 | 原生 | 原生 | 原生 | — | 原生 | 原生 | 无 |
| `CloseButton`(opml:33) | 原生 | 原生 | 原生 | — | — | 原生 | 原生 | 无 |
| Snack 药丸 | arch 图标 + Stadium | 拖动跟手 | — | — | — | `MaterialShapeBorder(arch)` | 弹簧 + 抖动 | 无 |
| Sheet | 底部 | 拖动跟手 | — | — | — | 由 builder 决定 | 弹簧 + 过拖阻尼 | 无 |

**焦点态合计：0 个自定义 focus ring。** 全站在键盘/无障碍聚焦上依赖 Material 默认高亮 —— MAZHA 迁移时必须补
`focusColor`/`Focus` 描边，否则"看起来能聚焦、其实看不出焦点在哪"。

## 3. 三套体系必须分清（防止冒充）

| 来源 | 例子 | 迁移策略 |
| --- | --- | --- |
| Bunpod 独立包（`packages/`） | `LoadingIndicator`、`WavyLinearProgressIndicator`、`showExpressiveSheet`、`showExpressiveSnack`、`ExpressiveRefreshIndicator`、`MaterialShapes` | **直接 vendor 源码**（已做） |
| Bunpod 应用层自定义 | `PlayButton`、`SeekButton`、`PlayerProgress`、`MenuSection`、`ExploreMorphCard`、`ShimmerPlaceholder`、`ProgressiveFade`、`SpringHeroCurve`、`ExpandableCover` | 移植**算法/参数**到 Adapter，或整文件 vendor（不含业务模型耦合者） |
| Flutter Material 原生 | `FilledButton`、`TextButton`、`IconButton`、`SegmentedButton`、`CloseButton` | 由 `ExpressiveButton/ExpressiveIconButton/ExpressiveChip` 统一替换，**不冒充 Bunpod 组件** |

## 4. MAZHA 迁移映射（当前状态）

| MAZHA 组件 | 使用的 Bunpod 机制 | 状态 |
| --- | --- | --- |
| `ExpressiveButton` / `ExpressiveIconButton` | 超椭圆形状 + `pressedCornerOf` + 弹簧 | 已接（P9 前批） |
| `ExpressivePressSurface` / `ExpressiveSpringValue` | `SingleMotionBuilder` + `RoundedSuperellipseBorder` + `ShapeBorderClipper` | 本批新增 |
| `ExpressiveLoadingIndicator` | `LoadingIndicator`（形变序列） | 本批替换自研弧线 |
| `ExpressiveWavyProgress` | `WavyLinearProgressIndicator` + grab→amplitude 0 | 本批新增 |
| `showMazhaSheet` / `MazhaSheetSurface` | `showExpressiveSheet` + MAZHA 圆角/抓手 | 本批新增 |
| `showMazhaSnack` | `showExpressiveSnack`（堆叠/去重/抖动） | 本批新增 |
| `ExpressiveRefresh` | `ExpressiveRefreshIndicator` | 本批新增（尚未接到页面） |
| 播放器 4 键 + 进度条 | 同一组弹簧 + 波浪 grab | 待本批后续接入 |
| 详情 Hero / 封面形变 | `SpringHeroCurve` + `ExpandableCover` 阈值 | 未接（排期在后） |
| 列表分组连贯圆角 | `MenuSection.radiusFor` | 未接 |
| 骨架斜扫 | `ShimmerPlaceholder` 时间常量 | 未接 |
