# Bunpod Expressive 源码研究与 MAZHA 移植映射

> 研究方式：`git clone --depth 1 https://github.com/kamranbekirovyz/bunpod` 到 `C:\pt\bunpod\repo`，
> 逐文件读源码（不是读 README / 截图）。
>
> | 项 | 值 |
> |---|---|
> | 仓库 | https://github.com/kamranbekirovyz/bunpod |
> | 快照 commit | `09b5fd6f2123fedf7bca8d131aef079d855e350f`（`feat: add 1.2.0 changelog`） |
> | LICENSE | **Apache-2.0**（仓库根 `LICENSE`，另有 `NOTICE`） |
> | SDK 要求 | `sdk: ^3.13.0` / `flutter: >=3.47.0` |
> | MAZHA 现状 | `Flutter 3.47.8 stable` / `Dart 3.13.7` → **一致，无需升级 SDK** |

## 1. 研究范围与结论摘要

| 能力 | bunpod 位置 | MAZHA 处置 |
|---|---|---|
| 页面转场 | `lib/common/theme/material_themes.dart` | **机制照搬**（`FadeForwardsPageTransitionsBuilder` 走 Android 默认），不搬主题基座 |
| 弹簧滚动 | `lib/common/theme/spring_page_physics.dart` | 记录，播放器不使用（会与 `video_player` 手势冲突） |
| Hero 弹簧曲线 | `lib/common/theme/spring_hero_curve.dart` | **移植**为 `SpringHeroCurve` 思路的选项，本轮先不启用（避免与共享元素改造叠加） |
| 形状形变 | `lib/common/values/shape_values.dart` | **移植**（`MaterialShapes` + `MaterialShapeBorder.lerpTo`）→ 用在封面/按钮态，不用在播放器控件 |
| 播放按钮按压形变 | `lib/features/player/widgets/play_button.dart` | **移植**（`SingleMotionBuilder` + `RoundedSuperellipseBorder` + `ShapeBorderClipper`）→ `MotionPressable` |
| 快进按钮按压 | `lib/features/player/widgets/seek_button.dart` | **移植**（按压收到小半径，同一弹簧） |
| Expressive Sheet | `packages/expressive_sheet` | **重新实现**（MAZHA 已有 `sheet.dart`/`snap_sheet.dart`，只吸收圆角 28 + 把手 + 320/220 进出） |
| Expressive Snack | `packages/expressive_snack` | **重新实现**为 `ExpressiveFeedback`（统一语义色 + 图标 + 动作） |
| Loading Indicator | `packages/expressive_loading_indicator` | **重新实现**（三段弧呼吸，reduce-motion 退化为静态描边） |
| Refresh Indicator | `packages/expressive_refresh_indicator` | 本轮不移植（MAZHA 列表用 `RefreshIndicator` 语义已够） |
| Wavy Progress | `packages/material_wavy_progress_indicator` | **重新实现** `ExpressiveWavyProgress`，**只用于等待型进度**；播放器进度条保持参考形态 |
| 动态封面色 | `lib/features/feed/**` + `material_color_utilities` | **移植思路**（`dominantColorOfRgba` 已在播放器实现对近黑/近白/低饱和加权过滤） |
| 触觉反馈 | `haptic_feedback ^0.8.0` | **不引入依赖**，用 MAZHA 既有 `common/haptics.dart` 分层（tap/select/confirm/settle） |
| 业务层 | Bloc / GetIt / Drift / just_audio | **一律不移植**（见 §4） |

## 2. 关键机制的源码级记录

### 2.1 播放按钮（本轮视觉基准的直接来源）

```dart
// lib/features/player/widgets/play_button.dart（节选，逐字读到的结构）
SingleMotionBuilder(
  motion: MaterialSpringMotion.expressiveSpatialFast(),
  value: target,                       // 播放/暂停/加载三态
  builder: (context, radius, child) => ClipPath(
    clipper: ShapeBorderClipper(
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius.clamp(0, roundRadius)),
      ),
    ),
    child: child,
  ),
)
// _pressedRadius = 16；静止时：playing ? roundRadius : roundRadius * 0.42
```

* 依赖：`motor ^1.1.0`（`MaterialSpringMotion` / `SingleMotionBuilder`）。
* 移植：MAZHA 的 `MotionPressable` 用同一弹簧 + 同一 `RoundedSuperellipseBorder` 裁剪，
  把"按下收角、松手弹回"做成**所有按钮共用**的能力，而不是只给播放按钮。
* 性能：一次 `SingleMotionBuilder` 只重建被裁剪的那一层；不触发整页重建。

### 2.2 快进按钮

```dart
// lib/features/player/widgets/seek_button.dart
// 按下把半径从 roundRadius 收到 12，松手回弹；与播放按钮同一弹簧族。
```

### 2.3 转场

```dart
// lib/common/theme/material_themes.dart
pageTransitionsTheme: const PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
  },
),
```

* 含义：Android 用 M3 的「淡入推进」，**没有横向缝合线**——这正是 MAZHA 上一轮"闪黑"的根因之一
  （MAZHA 当时用的是 `SharedAxis` + `fillColor: transparent`，新页未覆盖的缝隙没人画 → 露出窗口黑底）。
* 结论：转场"填色"必须来自主题表面色，不能透明。

### 2.4 Hero 曲线

```dart
// lib/common/theme/spring_hero_curve.dart
class SpringHeroCurve extends Curve {
  // SpringSimulation(motion.description, 0, 1, 0)，用户手势进行中退回线性 t
}
```

### 2.5 形状形变

```dart
// lib/common/values/shape_values.dart
RoundedPolygon cover = MaterialShapes.clover4Leaf;
RoundedPolygon coverFocused = MaterialShapes.cookie7Sided;
ShapeBorder coverBorder(double t) =>
    MaterialShapeBorder(shape: cover).lerpTo(MaterialShapeBorder(shape: coverFocused), t)!;
```

* MAZHA 已有 `material_new_shapes`，可复用；本轮只在组件库里预留接口，未在业务页启用
  （避免"形状乱变"违反 `MAZHA_MOTION_LANGUAGE.md` 的 Expressive 预算）。

## 3. 依赖与许可证核对

| 依赖 | 版本 | 许可证 | MAZHA 是否引入 |
|---|---|---|---|
| `motor` | `^1.1.0` | MIT | **已引入**（与 bunpod 同版本） |
| `material_ui` | bunpod `^1.9.0` / MAZHA `^1.8.0` | Apache-2.0 | 已有 |
| `material_new_shapes` | — | Apache-2.0 | 已有（MAZHA 自带） |
| `material_color_utilities` | `^0.13.0` | Apache-2.0 | 未引入（MAZHA 自写提色，够用） |
| `haptic_feedback` | `^0.8.0` | MIT | **未引入**（用自有 `haptics.dart`） |
| bunpod 六个 `expressive_*` | path 包 | Apache-2.0 | **未引入**（重新实现，见 §1） |

**Apache-2.0 合规**：

1. 本仓库**没有复制** bunpod 的源文件逐字代码；`MotionPressable`、`ExpressiveSheetScaffold`、
   `ExpressiveFeedback`、`ExpressiveLoadingIndicator`、`ExpressiveWavyProgress` 均为按机制自行实现。
2. 机制层面的借鉴（弹簧参数、收角比例、`ShapeBorderClipper` 用法）已在本文件与本仓库
   `docs/design-system/MAZHA_DESIGN_TOKENS.md` §6.1 注明来源。
3. 若后续要逐字搬运某个包，必须在该文件头保留 Apache-2.0 许可头，并在仓库根 `NOTICE`
   追加归属行；本条为后续动作的硬约束。
4. bunpod 的 `NOTICE` 已在研究过程中读取，其中不含指向第三方的额外限制条款。

## 4. 架构隔离（明确不搬的东西）

| bunpod | MAZHA 保留 |
|---|---|
| Bloc / Cubit | Riverpod |
| GetIt | Riverpod provider + 构造注入 |
| Drift（播客数据库） | 现有 Isar/SharedPreferences 数据层 |
| just_audio（播客播放） | `video_player` 播放内核（不改） |
| 播客业务页面 / 导航结构 | MAZHA 五页 Dock + 既有路由 |

> 移植准则：**只搬"看起来怎么动"的机制，不搬"数据怎么流"的架构。**

## 5. 映射表（bunpod 概念 → MAZHA 落地文件）

| bunpod | MAZHA 文件 | 说明 |
|---|---|---|
| `MaterialSpringMotion.expressiveSpatialFast()` | `lib/ui/expressive/expressive_tokens.dart` → `ExpressiveMotion.spatialFast` | 统一弹簧入口 |
| `play_button` 收角 | `lib/ui/expressive/expressive_motion.dart` → `MotionPressable` | 所有按钮共用 |
| `MaterialShapeBorder.lerpTo` | `expressive_tokens.dart` → `ExpressiveShape` | 预留 |
| `expressive_sheet` | `lib/ui/expressive/expressive_sheets.dart` | 圆角 28 + 把手 + 320/220 |
| `expressive_snack` | `lib/ui/expressive/expressive_feedback.dart` | 语义色 + 图标 + 动作 |
| `expressive_loading_indicator` | `lib/ui/expressive/expressive_loading.dart` | 三段弧 + reduce-motion 退化 |
| `material_wavy_progress_indicator` | `lib/ui/expressive/expressive_progress.dart` | 仅等待型进度 |
| `FadeForwardsPageTransitionsBuilder` | `lib/theme/app_theme.dart`（既有）+ `lib/ui/navigator.dart` | 已按"填色不透明"修正 |
| 封面动态色 | `lib/ui/player/stage_v2/ref_palette.dart` | 只服务播放器进度条 |

## 6. 性能风险与边界

| 风险 | 规避 |
|---|---|
| 弹簧动画过多导致掉帧 | `MotionPressable` 只在按下/抬起驱动一次，不常驻 ticker |
| 大量组件各自建 `AnimatedContainer` | 一律用 `ExpressiveTokens.durationFast`（200ms），禁止逐组件自定时长 |
| 镜像二次解码 | 复用同一 `video_player` textureId，不新建 controller（见 `ref_mirror.dart` 注释） |
| 动态取色请求风暴 | `PlayerPaletteCache` LRU 32 + in-flight 去重 + 6s 超时 |
| reduce-motion | `ExpressiveMotion.reduceMotionOf(context)` 统一判断，弹簧直接取终值 |

## 7. 本轮尚未启用（如实记录）

* `SpringPagePhysics`（弹簧滚动）：与播放器手势冲突，未启用。
* `SpringHeroCurve`（Hero 弹簧）：需要共享元素改造，未启用。
* `MaterialShapes` 形状形变：接口预留，业务页未启用。
* `expressive_refresh_indicator`：未移植。
