# Bunpod 源码清单（MAZHA P9 迁移依据）

> 参考仓库：`https://github.com/kamranbekirovyz/bunpod`，本机 clone `C:\pt\bunpod\repo`，
> HEAD `09b5fd6f2123fedf7bca8d131aef079d855e350f`（v1.2.0 changelog），License **Apache-2.0**。
> 全部结论来自逐文件读源码（`packages/**` 31 个 dart、`lib/**` 余下）、`pubspec.yaml`/`pubspec.lock`、`LICENSE`/`NOTICE`，
> 未参考 README 结论。仓库**没有** `test/` 目录：这些包全部无单测、无 golden。

## 0. 结论先行

| 问题 | 结论 |
| --- | --- |
| 能不能直接复用？ | **能**：六个包 `sdk ^3.13.0` / `flutter >=3.47.0`，与 MAZHA 一致；`motor` 同为 `1.1.0`。已整体 vendor 到 `third_party/bunpod/`（见其 README）。 |
| 有没有带业务架构？ | **没有**：六个包只含 Widget 与绘制/运动机制，无 Bloc/GetIt/Drift/just_audio、无网络、无数据库。 |
| `material_ui ^1.9.0` 怎么办？ | 放宽为 `>=1.8.0 <2.0.0`；MAZHA 现有 `material_ui 1.8.0` 实测编译通过（`flutter analyze third_party\bunpod` **0 error**，7 条 info 全是上游遗留 lint）。 |
| 形状要不要两套？ | 要保留两套同名常量：`material_ui` 自带 `MaterialShapes`，vendored `expressive_shapes` 也有；Bunpod 上游本身就是这个状态，两边 import 明确、互不冲突。 |
| 有没有坑？ | 有 4 处，见 §5「文档漂移与坑」。 |

## 1. 独立 Expressive Packages（6 个，全部 vendor）

| 包 | 上游 | 许可 | 公开 API | 机制要点 |
| --- | --- | --- | --- | --- |
| `expressive_shapes` | vendored from `ksokolovskyi/material_shapes` | MIT | `MaterialShapes`(40 个 `RoundedPolygon`)、`MaterialShapeBorder`、`CornerRounding`、`Cubic`、`Morph`、`RoundedPolygon`、`pathFromCubics`、`Matrix4PointTransformer` | 纯几何层：多边形→贝塞尔 cubics、`Morph.toPath(progress)` 顶点插值；**无 Widget、无手势、无触觉** |
| `expressive_loading_indicator` | vendored from `ksokolovskyi/material_loading_indicator` | MIT | `LoadingIndicator`（默认 / `.contained` / `.determinate` / `.containedDeterminate`）、`LoadingIndicatorTheme(Data)` | 650ms 循环；每次完成 `globalAngle += 3π/4`、`morphIndex+1`；`Morph` 环形序列（softBurst→cookie9Sided→pentagon→pill→sunny→cookie4Sided→oval）；缩放脉冲 1→1.125→1；`_calculateScaleFactor` 用 bounds 防裁切 |
| `material_wavy_progress_indicator` | vendored from `ksokolovskyi/material_wavy_progress_indicator` | MIT | `WavyLinearProgressIndicator`、`CircularWavyProgressIndicator`、两个 Theme(Data) | 线性：波长/波速算位移周期、波幅 500ms 淡入淡出、`amplitude==0` 直接停表；圆形：`RoundedPolygon.circle` → `star(innerRadius .75)` 的 `Morph`（圆→齿轮），1080° 全局旋转 |
| `expressive_refresh_indicator` | 自研（Flutter `RefreshIndicator` 手势骨架，BSD 3-Clause 声明） | BSD-3（含上游通知） | `ExpressiveRefreshIndicator`(+`State`) | 临界阻尼弹簧 `stiffness 1500 / dampingRatio 1.0`；`BoundedSingleMotionController(0..2)`；位移 `1+(t-t²/4)`；阈值 80dp、阻尼 0.5；只认带 `dragDetails` 的滚动通知 |
| `expressive_sheet` | 自研 | 包内**无 LICENSE 文件**（随仓库 Apache-2.0） | `showExpressiveSheet`、`ExpressiveSheetRoute` | 入场 `expressiveSpatialDefault` / 退场 `standardSpatialFast`；500ms 正向、350ms 反向；拖动按 sheet 自身高度归一；松手 >0.9 屏高/s 或 >0.5 高度即关；过拖阻尼 `1/(1+overshoot*100)`；遮罩用钳制动画值 |
| `expressive_snack` | 自研 | 同上（无独立 LICENSE） | `showExpressiveSnack` | 最多 3 条堆叠（后移 12dp、缩 5%、阴影 +15%）；重复文案不加新条而是 `promote`+`shake`；按住暂停倒计时；拖 >24dp 或甩速 >300 关闭；图标用 `MaterialShapes.arch` 旋转 ±90° 做成穹顶 chip |

## 2. 动效与运动机制（motor + 形状）

Bunpod 全仓 `MaterialSpringMotion` **44 处**：`expressiveSpatialFast` 16、`expressiveSpatialDefault` 13、`standardSpatialFast` 5、`standardSpatialSlow` 5、`standardSpatialDefault` 3、`expressiveSpatialSlow` 1、`standardEffectsSlow` 1。
`HapticsHelper` **40 处**：`light` 13、`selection` 9、`success` 8、`medium` 5、`soft` 2、`error` 2、`rigid` 1。

| 机制 | Bunpod 用法 | MAZHA 落点 |
| --- | --- | --- |
| `SingleMotionBuilder` / `MotionBuilder` | 按压半径、层深、进度波幅 | `ExpressiveSpringValue`、`ExpressivePressSurface` |
| `MaterialSpringMotion.expressiveSpatialFast` | 播放键/seek/主按钮/explore 卡片 | `ExpressiveSprings.press` |
| `MaterialSpringMotion.expressiveSpatialDefault` | sheet 入场、封面 Hero | `ExpressiveSprings.enter` |
| `MaterialSpringMotion.standardSpatialFast` | sheet 退场、snack 回弹 | `ExpressiveSprings.exit` |
| `Morph` / `RoundedPolygon` / `MaterialShapeBorder` | 封面 clover4Leaf ↔ cookie7Sided | `ExpressiveShapes.cover / focused / coverBorder(t)` |
| `SpringHeroCurve`（`common/theme/spring_hero_curve.dart:5`） | Hero 跟手：`navigator.userGestureInProgress ? t : SpringSimulation.x(t*duration)` | 见 §4 待迁移项（尚未接 Hero） |
| 页面切换 | Bunpod 用 Material 的 fade-forwards + 自定义 Hero 曲线 | MAZHA 保留 `FadeForwardsPageTransitionsBuilder` |
| 减少动态效果 | **全族缺失**（6 包无一处 `MediaQuery.disableAnimations`） | MAZHA 补上：`ExpressiveMotionReduce.of(context)`，`active:false` 时弹簧退化为跳变、波幅归零 |

## 3. 应用层组件（按复用价值排序）

| # | 组件 | 源码 | 作用 | MAZHA 对应 | 迁移 |
| --- | --- | --- | --- | --- | --- |
| 1 | `SpringHeroCurve` | `lib/common/theme/spring_hero_curve.dart:5` | 唯一能让 Hero 跟手的曲线 | 无 | 待接（详情→播放器封面） |
| 2 | `ExpandableCover` + `CoverArt*`(8 文件) | `lib/common/widgets/expandable_cover/` | Hero + 四叶草↔圆角形变 + 拖拽双阈值(110/700) + blur24/dim0.5 | `DetailHero` 简化版 | 待接 |
| 3 | `ExploreMorphCard` | `lib/features/explore/widgets/explore_morph_card.dart:4` | `BorderRadius.lerp(radius, pressedRadius, tc)` | `MotionPressable` | 已由 Adapter 覆盖 |
| 4 | `MenuSection.radiusFor` | `lib/features/menu/widgets/menu_section.dart:5` | 首尾外圆 28 / 中间内圆 4 的连贯列表 | `MineRow` 分组 | 待接 |
| 5 | `ExpressiveActionButton` | `lib/features/versionarte/widgets/expressive_action_button.dart:11` | 圆角 36→20 的整宽 CTA | `ExpressiveButton(large, expand)` | 已有等价实现 |
| 6 | `ShimmerPlaceholder` / `ShimmerReveal` | `lib/common/widgets/shimmer_placeholder.dart` | 2000ms 时钟 + 800ms 斜扫 + 300ms 擦除 | `ExpressiveSkeleton` | 待接（骨架升级） |
| 7 | `ProgressiveFade` | `lib/common/widgets/progressive_fade.dart:3` | 6 段 alpha 渐隐遮罩 | 无 | 待接（横向 rail 边缘） |
| 8 | `ChannelColors` / `GrayscaleFade` | `lib/features/channel/widgets/` | InheritedModel 分片 + 灰度过渡 | 动态取色（播放器） | 不迁（MAZHA 取色走另一套） |
| 9 | `PlayButton` | `lib/features/player/widgets/play_button.dart` | 按压 16、静止 round/0.42、loading 交叉淡入 | 播放器中央键 | 已用同参数重写为 `ExpressivePressSurface` 变体 |
| 10 | `SeekButton` | `seek_button.dart` | 按压收到 12 | ±15 键 | 同上 |
| 11 | `PlayerProgress` | `player_progress.dart` | 三套手势 + `_ticks=20` + 波浪 grab | `RefProgressBar` | 已迁移（见 P9 §8） |
| 12 | `PlayerTitle` | `player_title.dart` | 第二词后插内联封面、按字号降磅 | 无 | 待接（标题 Logo 已用 TMDB 图，不插封面） |

其余约 60 个应用层私有件（feed/channel/explore/opml/launch 等）属于播客业务，**不迁**。

## 4. 分类声明（防止把 Material 冒充成"Bunpod 自定义"）

- `material_ui` **就是 Flutter 的 Material 库本体**（`package:material_ui/material_ui.dart`）。因此 `FilledButton / OutlinedButton / TextButton / IconButton / SegmentedButton / CloseButton / AppBar` 一律算**原生**。
- `motor` 提供的 `SingleMotionBuilder / MotionBuilder / SingleMotionController / Motion / MaterialSpringMotion.*` 是**第三方 pub**，不算 Bunpod 自研；但 Bunpod 的**用法**（哪一处用哪一支弹簧）是可迁移的经验。
- 任务书里的 `MorphSignInButton` **在源码里不存在**：唯一出现是 `expressive_action_button.dart:9` 的 doc 注释（"same shape language as [MorphSignInButton]"），实际类是 `ExpressiveActionButton`。

## 5. 文档漂移与坑（照抄会出错）

1. `expressive_loading_indicator`：文档称 contained 模式容器色默认 `onPrimaryContainer`，实现只有一条 `containerColor ?? theme?.containerColor ?? colorScheme.primaryContainer`，**没有 isContained 分支**。
2. `material_wavy_progress_indicator`：theme 文档示例类名写成 `WavyLinearProgressIndicatorData`，真实类名是 `WavyLinearProgressIndicatorThemeData`；`amplitude` 在线性主题里只要求 `>=0`，圆形指示器却要求 `[0,1]`。
3. `expressive_sheet` 的 `barrierColor` 写死 `Colors.black54`，构造函数不给覆盖；MAZHA 的 `ExpressiveTokens.scrim(0.42)` 因此**没有**用在 bunpod sheet 上（本次不改上游源码）。
4. `lib/features/player/widgets/download_button.dart` 的 `_onTap` 首行是 `ComingSoon.show(context); return;`，后续全是 `// ignore: dead_code` 死代码 —— 这个"下载按钮"当前点了只弹提示，不能按完整功能描述。
5. 六个包**全部无测试**；`ExpressiveRefreshIndicator` 的嵌套滚动辉光抑制留了 TODO。
6. 全族**无触觉调用**、**无减少动态动效降级** —— 这两件事 MAZHA 在 Adapter 层补。
