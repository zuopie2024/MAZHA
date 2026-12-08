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
