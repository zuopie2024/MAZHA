# P5-3-4-α-UI BunPod → MAZHA 迁移映射

> 依据：BunPod 源码快照 `C:\pt\bunpod\repo`（实际读到文件级符号），MAZHA vendored 能力
> `lib/ui/expressive/**` + `third_party/bunpod/expressive_shapes`。
> 原则：**借机制不借皮肤**——不复制品牌皮肤、不复制 GPL 布局，只把「同一根弹簧 + 形状 morph +
> 触觉分级 + 真实状态」映射到 MAZHA 已有组件。

## 1. 真实读过的 BunPod 文件

| 文件 | 关键符号 | 作用 |
|---|---|---|
| `lib/features/player/widgets/play_button.dart` | `SingleMotionBuilder(motion: MaterialSpringMotion.expressiveSpatialFast())`、`roundRadius = shortestSide / 2`、`pausedRadius = roundRadius * 0.42`、`_pressedRadius = 16`、`ClipPath(ShapeBorderClipper(RoundedSuperellipseBorder))`、loading 状态 72dp `LoadingIndicator` 与图标互斥淡入淡出 200ms | 主操作按钮的形状/弹簧/状态 |
| `lib/features/player/widgets/seek_button.dart` | 静止 `roundRadius` → 按下 `12`，`radius = roundRadius + (12 - roundRadius) * t` | 辅助键按压收角 |
| `lib/common/values/shape_values.dart` | `MaterialShapes.clover4Leaf` ↔ `cookie7Sided`，`MaterialShapeBorder.lerpTo` | 形状集合与 morph 插值 |
| `lib/common/helpers/haptics_helper.dart` | `success / warning / error / light / medium / heavy / selection / soft / rigid` | 触觉分级 |
| `lib/common/theme/spring_hero_curve.dart` | `SpringSimulation(motion.description, 0, 1, 0)` 当 `Curve` 用 | 弹簧 → 曲线 |

## 2. 能力对照

| 能力 | BunPod | MAZHA 现值 | 迁移方式 | 落地文件 |
|---|---|---|---|---|
| 弹簧数值驱动 | `SingleMotionBuilder` | `ExpressiveSpringValue{value, builder, tier, motion, animateWhen}`（内部就是 `SingleMotionBuilder`） | 直接复用 | `ui/expressive/expressive_spring.dart` |
| 主按钮形状 morph | 半径 26 ↔ 11（= R×0.42） | `_PlayPauseMorph`：`R=26` ↔ `_pausedRadius=16`（BunPod `_pressedRadius` 同值） | 用同一根弹簧插半径，`ClipPath` 裁形 | `stage_v2/ref_player_stage.dart` |
| 按下收角 | 26 → 12/16 | `ExpressivePressGeometry.pressedFrom(corner, level)` + `ExpressivePressSurface` | 复用 | `ui/expressive/expressive_geometry_profile.dart` |
| 形状集合 | MaterialShapes 全套 | `MaterialShapes` 全套 polygon（vendored） | 复用（播放器不需要换形状集合） | `lib/ui/expressive/expressive_shape.dart` |
| 超椭圆边框 | `RoundedSuperellipseBorder` | `material_ui` 未导出该 Border → MAZHA 用 `_RoundedClipper(RRect)` + 圆角 | **登记偏离**：视觉上圆角矩形，非超椭圆 | 同上 |
| 触觉分级 | 9 类 | `ExpressiveHaptics.{press, selection, toggle, success, warning, error}` | 复用，映射见 §3 | `ui/expressive/expressive_haptics.dart` |
| Reduced Motion | `MediaQuery.disableAnimations` | `ExpressiveSpringProfile.reduceMotionOf(context)` + 临界阻尼弹簧 | 复用 | `ui/expressive/expressive_spring_profile.dart` |
| 加载态 | 72dp `LoadingIndicator` | `ExpressiveLoadingIndicator` | 复用 | `ui/expressive/expressive_loading.dart` |
| 进度条 | 播放器内自绘 | `RefProgressBar{progress, buffered, ...}`（本阶段补 `buffered`） | 保留 MAZHA 结构，加缓冲段 | `stage_v2/ref_progress.dart` |

## 3. 触觉映射

| 交互 | BunPod | MAZHA |
|---|---|---|
| 普通按钮 | `light` | `ExpressiveHapticLevel.press` |
| 主操作（播放/暂停） | `medium` | `ExpressiveHapticLevel.press`（按下）+ 状态切换由图标/形状表达 |
| 选择项（比例/音轨/清晰度行） | `selection` | `ExpressiveHaptics.selection()` |
| 锁定/开关 | `rigid` | `ExpressiveHaptics.toggle()` |
| 失败 | `error` | `ExpressiveHaptics.warning()`（面板内错误行同时给文本） |

> 说明：MAZHA 的 `ExpressiveIconButton` 已内置按下触觉，播放器按钮不再二次发触觉，
> 避免「一次点击两次震动」（P5-1 已定，本阶段沿用）。

## 4. 动效等级

| 场景 | BunPod | MAZHA tier |
|---|---|---|
| 按压/松手 | expressive spatial fast | `ExpressiveMotionTier.light` |
| 播放↔暂停形状 | 同 | `ExpressiveMotionTier.standard` |
| 面板进出 | spring + fade | `ExpressiveMotionTier.emphasis`（`showPlayerPanel` 内部） |
| 图标切换 | 200ms 互斥 | `ExpressiveSpringProfile.durationFor(context)` + `AppMotion.enter/exit` |

## 5. 未迁移 / 明确不做

- BunPod 的 `loading → 播放` 三态字形（含转圈）：MAZHA 的加载由 `bufferingLabel` + `ExpressiveLoadingIndicator` 在别处表达，播放器主键不复制该皮肤。
- BunPod 的品牌色/渐变：不迁移；MAZHA 用 `PlayerPalette`（海报动态色）+ 固定 `0xF2FFFFFF` 前景。
- BunPod 的布局（播放器页结构）：不迁移；MAZHA 保留自己的顶/中/底三段布局（任务书 §二）。
