# MAZHA Design Tokens（唯一权威清单）

> 规则：**页面里不允许出现未登记的裸值**。所有颜色/形状/字阶/间距/时长/高度必须能在此查到出处。
> 出处优先级：`lib/ui/color.dart`、`lib/ui/shape.dart`、`lib/ui/typography.dart`、`lib/ui/surface.dart`、`lib/ui/motion.dart`、`lib/ui/metrics.dart`。

## 1. 颜色 Token

### 1.1 语义角色（来源：`ColorScheme`，由 `resolveColorScheme()` 生成）

| 用途 | Token | 生成路径 |
|---|---|---|
| 页面底色 | `SurfaceLevel.page.colorOf(scheme)` | 暗色 `surface` / 亮色 `surfaceContainer` |
| 卡片底 | `SurfaceLevel.card.colorOf(scheme)` | 暗色 `surfaceContainer` / 亮色 `surfaceBright` |
| 区块底 | `SurfaceLevel.block.colorOf(scheme)` | 暗色 `surfaceContainerHigh` / 亮色 `surfaceContainer` |
| 内嵌底 | `SurfaceLevel.inset.colorOf(scheme)` | `surfaceContainerHighest` |
| 主文本 | `scheme.onSurface` | |
| 次文本 | `scheme.onSurfaceVariant` | |
| 分隔线 | `scheme.outlineVariant` | |
| 主操作 | `scheme.primary` / `onPrimary` | |
| 主操作容器 | `scheme.primaryContainer` / `onPrimaryContainer` | |
| 错误 | `scheme.error` / `errorContainer` | 仅用于真实错误与破坏性动作 |

### 1.2 品牌层（唯一允许的硬编码颜色，集中登记）

| 名称 | 值 | 使用位置 | 说明 |
|---|---|---|---|
| `cinemaGold` | `#E4C97A` | 播放器 Studio、进度条已播段、选中描边 | Cinema 主强调色，**不用于大面积背景** |
| `cinemaGoldDeep` | `#C79A3E` | 进度条渐变起点 | 与 `cinemaGold` 成对出现 |
| `cinemaInk` | `#F6EFE3` | 播放器标题、主数字 | 暖白，替代纯白以减少刺眼 |
| `cinemaDim` | `#B9AE9B` | 播放器次级文本 | 暖灰 |

除上表四项，**任何新增 `Color(0x…)` 都必须在 PR 中说明为何不能由 `ColorScheme` 角色表达**，并同步更新本表。

### 1.3 透明度规则

- 表面叠加：`color.withValues(alpha: 0.06 … 0.12)`（等价旧 `withOpacity`，全仓已迁移为 `withValues`）；
- 描边：`0x24 → 0x40 → 0x55` 三档（静止/悬停/按下）；
- 禁用：**不靠降低整体透明度**，见 `MAZHA_M3_ADAPTATION.md` 偏离 D-2。

## 2. 形状 Token（`lib/ui/shape.dart`）

```dart
AppCorner.none 0 / xs 4 / sm 8 / md 16 / lg 20 / xl 24 / xxl 28 / alert 34 / full 1000
AppCorner.fit(shortestSide)   // 依据短边夹取，避免小元件过度圆角
```

| 组件类别 | 形状 |
|---|---|
| 列表行容器 | `AppRadius.md`（16） |
| 卡片 / 面板 | `AppRadius.lg`（20） |
| 大面板 / 底部弹层 | `AppRadius.xl`（24） |
| 对话框（alert 血统） | `AppCorner.alert`（34） |
| 胶囊 / 药丸 | `AppRadius.full` |
| 分隔条 / 进度轨 | `AppRadius.xs`（4） |

**禁止**：同一屏出现 `md` 与 `lg` 混用表达同一层级；`BorderRadius.circular(N)` 直接写字面值（现存 126 处，属差距 G-2）。

### 2.1 按压收角（M3 Expressive，登记来源 `lib/ui/expressive/expressive_tokens.dart`）

| 场景 | 取值 |
|---|---|
| 静止 → 按下 | `ExpressiveTokens.pressedCornerOf(rest) = clamp(rest × 0.6, 8, 16)` |
| 大控件（rest ≥ 24） | 收到 16 |
| 中等控件（rest 20） | 收到 12 |
| 小控件（rest ≤ 12） | 收到 8 |

只用一档收角，不做连续形变；减少动效时直接取按下值（无动画）。


## 3. 字阶 Token（`lib/ui/typography.dart`）

| 语义 | Token | size / leading / weight |
|---|---|---|
| 页面主标题 | `AppTextStyle.pageTitle` | 24 / 30 / w600（强调 w700） |
| 区块标题 | `AppTextStyle.title2` | 22 / 28 |
| 条目标题 | `AppTextStyle.headline` | 17 / 22 / w600 |
| 正文 | `AppTextStyle.body` | 17 / 22 |
| 次要正文 | `AppTextStyle.subheadline` | 15 / 20 |
| 控件标签 | `AppTextStyle.footnote` | 13 / 18 |
| 元数据 | `AppTextStyle.caption1` | 12 / 16 |
| 角标 / 极小标签 | `AppTextStyle.caption2` | 11 / 13 |
| 超大数字（空态/统计） | `AppTextStyle.display` | 40 / 44 / w700 |

共 **13 档**。文字放大适配走 `lib/ui/metrics.dart`：`.ap()`（完全放大）与 `.mAp()`（放大但不超过 1.0 倍，用于固定高度容器）。

## 4. 间距 Token

- 基础节奏：**4dp**。常规值：`4 / 8 / 12 / 16 / 20 / 24 / 32 / 40 / 48`。
- 页面左右边距：`16`（紧凑窗口）/ `24`（展开窗口 ≥600dp）。
- 区块间距：`24`；区块内条目间距：`12`；条目内图文间距：`8`。
- 光学修正（`2 / 6 / 10 / 14`）必须注释 `// optical`，且仅用于图标视觉居中与文字基线对齐。
- 固定高度常量（`lib/ui/metrics.dart`）：`listRowMinHeight 56`、`listRowVerticalPadding 10`、`pageToolbarHeight 72`、`sheetToolbarHeight 48`、`sheetAppBarHeight 68`。

## 5. 交互目标 Token

| 元素 | 视觉尺寸 | 命中区 | 依据 |
|---|---|---|---|
| 图标按钮 | 20–24 | **≥48** | M3 accessibility：48dp |
| 胶囊 chip | 高 40–44 | 高 ≥44（间距 ≥8 时不叠加） | 现状 40，差距 G-1 |
| 列表行 | 高 ≥56 | 整行 | `listRowMinHeight` |
| 播放器主键 | 56–64 | ≥56 | 全屏遥控可达性 |
| 列表内过滤条 chip（dense） | 高 32 | 高 ≥48（外扩命中） | `ExpressiveTokens.chipHeightDense` |
| Expressive 控件高度 | 32 / 40 / 48 | ≥48 | `controlHeightSm/Md/Lg` |


## 6. 动效 Token（`lib/ui/motion.dart` → `AppMotion`）

| 名称 | 值 | 用途 |
|---|---|---|
| `instant` | 120ms | 按下反馈、开关切换的即时响应 |
| `fast` | 200ms | 选中态、图标形变、HUD 显隐（低刷新率环境的下限） |
| `medium` | 280ms | 展开/收起、布局变化 |
| `transition` | 300ms | 页面/路由过渡 |
| `dialog` | 220ms | 弹层进出 |
| 曲线 | `standard=easeOutCubic`、`spring=easeOutBack`、`enter/exit` | 弹簧仅用于强调型吸附 |

**禁止**：直接写 `Duration(milliseconds: N)`（除 Studio 探针与性能测试）。现状：Studio 内允许，`lib/ui/**` 内为差距 G-3。

### 6.1 Expressive 弹簧层（来源 `lib/ui/expressive/expressive_tokens.dart`，依赖 `motor`）

| Token | 来源 | 用途 |
|---|---|---|
| `ExpressiveMotion.spatialFast` | `MaterialSpringMotion.expressiveSpatialFast()` | 按钮按压收角、图标 morph |
| `spatialDefault` / `spatialSlow` | 同上 Standard 档 | 大面板展开、卡片展开 |
| `effectsFast` / `effectsDefault` | `expressiveEffectsFast/Default()` | 颜色、透明度过渡 |
| `durationInstant/Fast/Medium/Transition/Dialog` | 转发 `AppMotion` | 组件里禁止再写裸 Duration |

约束：弹簧只用于空间关系明确的交互（按压、展开、形状变化）；普通选中/图标切换仍走 `AppMotion.instant/fast`；
`MediaQuery.maybeDisableAnimationsOf == true` 时一律跳过弹簧（`ExpressiveMotion.reduceMotionOf`）。


## 7. 表面与层级 Token（`lib/ui/surface.dart`）

```
page → card → block → inset   （越来越"靠近用户"）
暗色：只升不降（floatingOf 返回 block，而非 card）
```

用法：外层 `SurfaceScope(level: page)`，卡片 `card`，卡片内分区 `block`，再内嵌（如输入框槽位）`inset`。**禁止** card 里再套 card（M3 anti-patterns：nested cards）。

## 8. 视口 Token（折叠屏）

| Profile | 参考尺寸（dp） | 布局密度 | HUD 内边距 |
|---|---|---|---|
| `outerLandscape` | 905.1 × 368.8 | 0.92 | 36 |
| `outerPortraitUnsupported` | 368.8 × 905.1 | 0.92 | 36 |
| `innerPortrait` | 707.0 × 822.9 | 1.00 | 36 |
| `innerLandscape` | 822.9 × 707.0 | 1.00 | 36 |
| `genericCompact` | — | 0.94 | 28–30 |
| `genericExpanded` | — | 1.00 | 36 |

定义位置：`lib/dev/player_studio/viewport_profile.dart`（Studio 先落地），正式播放器迁移时提升到 `lib/ui/`。**判定只允许用窗口尺寸 + 宽高比 + 折叠状态，禁止 displayId / 刷新率 / modeId。**

## 9. 几何律（P3-3 登记）

> 细节见 `MAZHA_GEOMETRY.md`；这里只登记数值，供 Token 审查时逐项对照。

| 名称 | 值 | 单位 | 用途 |
|---|---|---|---|
| 形状分组 | 28 / 4 / 2 | 枚 | 基础 / 重点表达 / 品牌（34 枚全覆盖） |
| 按压档位 full | 0.68 | 无量纲（移除比例） | 主操作按钮、浮动按钮 |
| 按压档位 medium | 0.36 | 无量纲 | 标准按钮、胶囊按钮、Dock 项 |
| 按压档位 light | 0.20 | 无量纲 | 图标按钮、卡片、封面、标签 |
| 按压保留下限 | 0.25 与 2dp | 比例 / dp | 小控件可见性底线 |
| 参考 CTA | 68 / 36 / 20 | dp（仅锚点） | BunPod CTA 的高 / 静止圆角 / 按压圆角 |
| 分组列表外圆角 | 28 | dp | `AppCorner.xxl` |
| 分组列表内圆角 | 4 | dp | `AppCorner.xs` |
| 分组列表间隙 | 2 | dp | 相邻瓦片 |

代码：`lib/ui/expressive/expressive_geometry_profile.dart`；守卫：`test/p3_3_geometry_guard_test.dart`。

## 10. MaterialGlass 原型与生产组件登记（P14-H 原型 → P14-C/P15 生产）

> `MaterialGlass` 是 MAZHA 自有命名，不是 Lumora 的公开 API。P14-H 原型保留在 `lib/dev/material_glass/`，P14-C 起生产播放器采用 `lib/ui/material_glass.dart`；P15 将组件层提升到 `lib/ui/material_glass_motion.dart` 与 `lib/ui/material_glass_components.dart`，只用于固定悬浮层（见 D-19/D-20）。

### 10.1 P14-H 原型（历史值，不代表生产接入范围）

| 名称 | 值 | 来源 / 说明 |
|---|---|---|
| 玻璃面板 | `LiquidGlassStyle.tinted(scheme, scheme.surfaceContainerHigh)`（82% 表面色、低透明可读表面）+ `SurfaceLevel.block` 回退 | 仅顶栏、底栏两块面板使用玻璃；`LiquidGlassScope` 关闭或 `forceFallback` 时使用实色块层，不新增玻璃风格；不用 `menu` 的 1.8× 提亮，避免亮场下白字被洗淡 |
| 原型文字对比 | 玻璃上文字只用 `scheme.onSurface`；面板内次级文字用 `onSurfaceVariant` | 亮底遮罩估算：玻璃主文字 8.66:1、玻璃次文字 6.62:1，回退表面 11.31/8.64:1；P14-H 测试断言全部 ≥4.5:1（非真实像素测色） |
| 边缘遮罩高度 | `top = safeTop + 110 × clamp(textScale, 1, 2)`；`bottom = safeBottom + 210 × clamp(textScale, 1, 2)` | 使用 `scheme.scrim` 的 `ExpressiveTokens.scrim`（0.42）在栏后形成完整遮罩、向画面中央渐隐；属原型实测值，生产采用前须再复核 |
| 合成场景 | 16 秒循环动画；进度初始 0.28；倍速循环 `1.0×/1.25×/1.5×/2.0×/0.75×` | 仅用于原型演示与性能采样；场景颜色由 `ColorScheme` 角色与 HSL 派生，另有白色高光，不保存为品牌色 token |
| 评审面板 | 最大高度 `screen.height × 0.82`，`showModalBottomSheet(isScrollControlled: true)` | 列表可滚动，`Flexible + ListView(shrinkWrap: true)`；200% 字号下不溢出 |
| 减少动效 | 系统 `MediaQuery.disableAnimations` 或面板本地开关任一为真即停常驻动画 | 常驻动画只在播放模式且未减少动效时运行；测试用 `pumpAndSettle` 验证停帧 |

### 10.2 P15 MaterialGlass 组件生产登记

| 名称 | 值 | 用途 / 说明 |
|---|---|---|
| 按压缩放 | `MaterialGlassMotion.pressScaleValue = 1.12`；释放判定阈值 `0.75` | 图标、按钮组、工具栏、SplitButton、FAB/径向菜单共用；外层热区不随缩放改变 |
| 按压收角 | 高度停点 `32→8、40→12、56→16、64→16、96→20、136→24`（线性插值，≤32 取 8、>136 取 24） | `MaterialGlassMotion.pressCorner(height)`；`ref_hud_buttons.dart` 的 `_PressScale` 同步使用 |
| travel 合并 | `MaterialGlassMotion.travelMergeRadius = 60`；钟形 `4t(1−t)` | 正式播放器 `PlayerPlaybackGroup` 的玻璃分支使用 `MaterialGlassMediaControls`，通过 `GooSurface.blend` 接入 SDF 平滑合并；仅展开/收起途中生效，静止为 0。ButtonGroup 仍用宽度缓动 |
| 图标按钮阶梯 | 视觉/图标：extraSmall 32/16、small 40/18、medium 56/22、large 80/26；外层命中区最小 48 | `MaterialGlassIconButton`，玻璃关闭/回退为实色圆面 |
| 按钮组 / 悬浮工具栏 | ButtonGroup 默认高 56、段宽 56、内边距 6、选中段加宽 12；FloatingToolbar 默认高 64、内边距 8、选中段加宽 14 | 单玻璃承载多段；选中段用 `scheme.primary` 薄膜与图标色插值；不用于滚动内容 |
| SplitButton | 高 56、主段水平内边距 18/图标 20/间距 8、菜单段 48×48、分隔线宽 1（高 42%） | 同一片玻璃的主操作 + 菜单分段；无菜单回调时菜单段禁用 |
| FAB 菜单 | FAB 默认 56；item 高 56、间距 8、关闭间距 8、默认宽 200（Discover 传入 212）；最多 6 项 | 展开 stiffness 180 / damping .55，收起 stiffness 700 / damping 1；`AppMotion.dialog` 用于选中宽度过渡，减少动效为 0；未展开项不进入语义树 |
| 径向菜单 | 半径 96、item 56、最多 6 项；打开 stagger 40ms（左起） | `showMaterialGlassRadialMenu`：中心 lens + 放射项，最近项放大/填色，松手选择或取消；scrim 由 overlay 负责 |
| 媒体控制条 | 高 96、侧键宽 64、主键宽 128、间距 8、侧键图标 32、主键图标 40；播放时主键圆角 24，暂停时 48 | `MaterialGlassMediaControls` 独立组件（272dp 总宽；展开/收起时通过 `GooSurface` 做 60dp travel merge 与统一 SDF 轮廓；侧键收起用缩放/图标淡出，未实现上游邻居挤压弹簧；播放中展开、暂停时仅主键；缓冲中显示 `ExpressiveLoadingIndicator`；正式播放器 `PlayerPlaybackGroup` 在开启玻璃时使用，关闭时保留 M3 实色三段组） |
| 玻璃表面 / 回退 | 开启：`LiquidGlassStyle.tinted(scheme, scheme.surfaceContainerHigh)`（82%）；关闭/`forceFallback`：`SurfaceLevel.block` | 由 `MaterialGlass` 统一；全局 `LiquidGlassScope` 关闭或 reduce motion 时不启用动画；生产只挂固定悬浮层，列表/卡片保持实色 |

生产代码：`lib/ui/material_glass.dart`、`material_glass_motion.dart`、`material_glass_components.dart`、`lib/ui/goo.dart`、`lib/ui/player/stage_v2/ref_hud_surface.dart`、`ref_hud_buttons.dart`、`lib/ui/discover/discover_explorer.dart`、`discover_modules.dart`、`discover_view.dart`、`lib/ui/detail/detail_shell.dart`、`lib/ui/search/search_view.dart`；测试：`test/p15_material_glass_test.dart`、`test/p15_discover_integration_test.dart`、`test/p15_tmdb_candidate_fallback_test.dart`、`test/p15_discover_candidate_async_test.dart`、`test/p15_search_longpress_test.dart`、`test/p14_closure_r1_material_glass_test.dart`、`test/p5_4_r3_hud_test.dart`、`test/p5_4_r4_hud_test.dart`、`test/p5_4_r6_hud_test.dart`。原型：`lib/dev/material_glass/material_glass.dart`、`material_glass_page.dart`、`material_glass_main.dart`（独立 `-t` 入口）；守卫测试：`test/p14_h_material_glass_test.dart`。
