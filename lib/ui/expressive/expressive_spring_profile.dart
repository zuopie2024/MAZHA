import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart' show BuildContext, MediaQuery;
import 'package:m3_catvod/ui/motion.dart';
import 'package:motor/motor.dart';

/// 语义化动效档案：把 motor 的 Material 3 弹簧按「交互意图」分成四级。
///
/// 为什么要有这一层：迁移前 MAZHA 有两套并行的弹簧入口
/// （`ExpressiveMotion.spatialFast/spatialDefault/spatialSlow/effectsFast/effectsDefault`
/// 与 `ExpressiveSprings.press/enter/exit/effects`），加上底部 Dock 里 11 条
/// 手写 `SpringDescription`，同一个「按下」在不同组件里可能是三种参数。
/// 现在所有弹簧都从这里取，页面只表达意图（轻量/标准/强调/沉浸），不写物理值。
///
/// 参数不是拍脑袋填的，来源如下（motor 1.1.0 的 Material 弹簧令牌，
/// 数值见 `motion.dart` 的 `MaterialSpringMotion` 文档与构造）：
///
/// | 等级 | motor 令牌 | damping / stiffness | 依据 |
/// |---|---|---|---|
/// | 轻量反馈 [light] | `expressiveSpatialFast` | 0.6 / 800 | BunPod 全仓 44 处引用里最多的一档（16 处），按压、seek 键、主按钮 |
/// | 标准交互 [standard] | `standardSpatialFast` | 0.9 / 1400 | MD3 标准空间快档，几乎不过冲：用于控件切换与小范围布局变化 |
/// | 强调交互 [emphasis] | `expressiveSpatialDefault` | 0.8 / 380 | BunPod 13 处（面板、封面形变）；MAZHA 原 `ExpressiveSprings.enter` |
/// | 沉浸转场 [immersive] | `standardSpatialDefault` | 0.9 / 700 | BunPod `SpringPagePhysics` 的页面转场弹簧（`lib/common/theme/spring_page_physics.dart`） |
///
/// 效果类（颜色/透明度）单独一条轴：MD3 的 effects 令牌 damping 恒为 1，
/// 不产生过冲，所以不参与上面的空间分级。
abstract final class ExpressiveSpringProfile {
  /// 轻量反馈：按钮按压、微小形变、一点状态反馈。
  static const SpringMotion light =
      MaterialSpringMotion.expressiveSpatialFast();

  /// 标准交互：卡片展开、控件切换、常规状态变化。
  static const SpringMotion standard =
      MaterialSpringMotion.standardSpatialFast();

  /// 强调交互：Spring Sheet、弹性面板、封面形变、重要转场。
  static const SpringMotion emphasis =
      MaterialSpringMotion.expressiveSpatialDefault();

  /// 沉浸转场：大型页面转场、共享元素。
  static const SpringMotion immersive =
      MaterialSpringMotion.standardSpatialDefault();

  /// 效果-快：hover、按压色层这类瞬时视觉变化。
  static const SpringMotion effectsFast =
      MaterialSpringMotion.expressiveEffectsFast();

  /// 效果-标准：透明度、颜色渐变。
  static const SpringMotion effects =
      MaterialSpringMotion.expressiveEffectsDefault();

  /// 效果-慢：大面积的明暗过渡。
  static const SpringMotion effectsSlow =
      MaterialSpringMotion.expressiveEffectsSlow();

  /// 空间四级在索引上的顺序固定，便于测试与文档对照。
  static const List<SpringMotion> spatialLadder = <SpringMotion>[
    light,
    standard,
    emphasis,
    immersive,
  ];

  /// 取某一级的空间弹簧。
  static SpringMotion spatial(ExpressiveMotionTier tier) => switch (tier) {
    ExpressiveMotionTier.light => light,
    ExpressiveMotionTier.standard => standard,
    ExpressiveMotionTier.emphasis => emphasis,
    ExpressiveMotionTier.immersive => immersive,
  };

  /// 某一级在不做动画时的时长（给不支持弹簧的组件，比如 `AnimatedContainer`）。
  static Duration duration(ExpressiveMotionTier tier) => switch (tier) {
    ExpressiveMotionTier.light => AppMotion.instant,
    ExpressiveMotionTier.standard => AppMotion.fast,
    ExpressiveMotionTier.emphasis => AppMotion.medium,
    ExpressiveMotionTier.immersive => AppMotion.transition,
  };

  /// 当前上下文的时长入口：不支持弹簧的组件（`AnimatedSwitcher`、`AnimatedOpacity`、
  /// `AnimatedContainer`）一律从这里取，页面里不再出现写死的毫秒数。
  ///
  /// 减少动效下走 [reducedDuration]（更快、单向、仍可感知），不是跳变——跳变会让用户
  /// 怀疑操作没被识别，与 [motionFor] 的理由一致。
  static Duration durationFor(
    BuildContext context, {
    ExpressiveMotionTier tier = ExpressiveMotionTier.light,
  }) => reduceMotionOf(context) ? reducedDuration(tier) : duration(tier);

  /// 减少动效下的时长：更快结束，但仍保留一次可感知的状态变化。
  static Duration reducedDuration(ExpressiveMotionTier tier) => switch (tier) {
    ExpressiveMotionTier.light => AppMotion.instant,
    ExpressiveMotionTier.standard => AppMotion.instant,
    ExpressiveMotionTier.emphasis => AppMotion.fast,
    ExpressiveMotionTier.immersive => AppMotion.fast,
  };

  /// 减少动效下的弹簧：**临界阻尼**（ratio = 1，绝不振荡），刚度按等级递增，
  /// 保证「快速、明确、不弹跳」。刚度沿用 MD3 effects 令牌的 3800/1600/800
  /// 三档并按空间等级插值排队，不是随口写的数字。
  static SpringDescription reducedPhysics(ExpressiveMotionTier tier) =>
      switch (tier) {
        // ~2200 → 约 150 ms 收敛
        ExpressiveMotionTier.light => SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: 2200,
          ratio: 1,
        ),
        ExpressiveMotionTier.standard => SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: 1800,
          ratio: 1,
        ),
        ExpressiveMotionTier.emphasis => SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: 1400,
          ratio: 1,
        ),
        ExpressiveMotionTier.immersive => SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: 1000,
          ratio: 1,
        ),
      };

  /// 减少动效下的一整条弹簧（供 `SingleMotionBuilder` 使用）。
  static SpringMotion reduced(ExpressiveMotionTier tier) =>
      SpringMotion(reducedPhysics(tier));

  /// 统一入口：按等级 + 减少动效偏好取弹簧。
  ///
  /// 注意这里**不是**「减少动效就跳变」：跳变会让按压、展开失去反馈，
  /// 用户会怀疑手势没被识别。减少动效时改用临界阻尼弹簧，保留一次
  /// 快速、单向、无回弹的状态变化。
  static SpringMotion motionFor(
    ExpressiveMotionTier tier, {
    required bool reduce,
  }) => reduce ? reduced(tier) : spatial(tier);

  /// 全仓唯一的「减少动态效果」判定入口。
  ///
  /// 之前有三个副本（`ExpressiveMotion.reduceMotionOf`、`ExpressiveMotionReduce.of`
  /// 与各组件里的 `MediaQuery.maybeDisableAnimationsOf`），现在都转到这里。
  static bool reduceMotionOf(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// 某一级弹簧的物理参数（测试与文档用）。
  static SpringDescription physics(ExpressiveMotionTier tier) =>
      spatial(tier).description;

  /// 数值求解弹簧收敛时间（秒）。测试用它证明「轻量比沉浸快」，
  /// 也用它证明减少动效档确实更快且不过冲。
  ///
  /// 做法：以 240 Hz 采样 `SpringSimulation`，直到 `isDone`；上限 2 s。
  static double settleSeconds(SpringDescription description) {
    final SpringSimulation simulation = SpringSimulation(description, 0, 1, 0);
    const double dt = 1 / 240;
    double t = 0;
    while (t < 2 && !simulation.isDone(t)) {
      t += dt;
    }
    return double.parse(t.toStringAsFixed(4));
  }

  /// 最大过冲量（0 表示单调收敛；负数不会出现）。
  ///
  /// 用于验证「减少动效档没有弹跳」以及「强调档确实比标准档更有回弹」。
  static double overshoot(SpringDescription description) {
    final SpringSimulation simulation = SpringSimulation(description, 0, 1, 0);
    const double dt = 1 / 240;
    double t = 0;
    double maxValue = 0;
    while (t < 2 && !simulation.isDone(t)) {
      final double x = simulation.x(t);
      if (x > maxValue) maxValue = x;
      t += dt;
    }
    return double.parse(
      (maxValue - 1).clamp(0, double.infinity).toStringAsFixed(4),
    );
  }
}

/// 四个语义等级。顺序即「能量」顺序：越往后越慢、位移越大。
enum ExpressiveMotionTier {
  /// 轻量反馈：按下、松开、微小形变。用户必须感觉「立刻就动」。
  light('轻量反馈', 'expressiveSpatialFast'),

  /// 标准交互：卡片展开、控件切换、常规状态变化。
  standard('标准交互', 'standardSpatialFast'),

  /// 强调交互：Sheet、弹性面板、封面形变。
  emphasis('强调交互', 'expressiveSpatialDefault'),

  /// 沉浸转场：页面级转场、共享元素。
  immersive('沉浸转场', 'standardSpatialDefault');

  const ExpressiveMotionTier(this.label, this.token);

  /// 中文语义名（文档、日志用）。
  final String label;

  /// 对应的 MD3 motor 令牌名（可追溯）。
  final String token;
}

/// 底部 Dock 的特例弹簧。
///
/// Dock 的镜片是**逐帧数值弹簧**（`SpringSimulation` + `Ticker`，见
/// `lib/ui/navigation_dock.dart` 的 `_Spring`），不是 widget 动画，
/// 所以需要 `SpringDescription` 而不是 `Motion`；同时它的手感经过多轮真机
/// 调过，不能为了「统一」而改数值。这里只做**集中登记 + 分级标注**：
/// 数值与迁移前逐位一致，任何一个都不允许在别处再写一遍。
///
/// 每一条都注明它属于哪一级，便于将来换档时成组调整。
abstract final class ExpressiveDockSprings {
  /// 跟手拖动（120 ms、无回弹）—— [ExpressiveMotionTier.light]
  static final SpringDescription track =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 120),
      );

  /// 按压（311 / 0.593）—— [ExpressiveMotionTier.light]
  ///
  /// 比 motor 的 0.6 / 800 软：镜片是每帧重算的数值弹簧，
  /// 刚度太高会在 60 Hz 采样下出现可见抖动，这是**保留特例的原因**。
  static final SpringDescription press = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 311,
    ratio: 0.593,
  );

  /// 拖动跟随（1024 / 0.9）—— [ExpressiveMotionTier.standard]
  static final SpringDescription follow = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1024,
    ratio: 0.9,
  );

  /// 抬起（250 ms）—— [ExpressiveMotionTier.standard]
  static final SpringDescription lift = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 250),
  );

  /// 镜片跨槽位移（400 ms、bounce 0.15）—— [ExpressiveMotionTier.immersive]
  static final SpringDescription travel =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 400),
        bounce: 0.15,
      );

  /// 果冻形变（100 / 0.4）—— [ExpressiveMotionTier.emphasis]
  ///
  /// 低刚度低阻尼是刻意的：这是全应用唯一允许「明显回弹」的地方（品牌标志动作）。
  static final SpringDescription jelly = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 100,
    ratio: 0.4,
  );

  /// 落定（500 ms、bounce 0.32）—— [ExpressiveMotionTier.emphasis]
  static final SpringDescription settle =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 500),
        bounce: 0.32,
      );

  /// 悬停（260 ms、bounce 0.18）—— [ExpressiveMotionTier.standard]
  static final SpringDescription hover =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 260),
        bounce: 0.18,
      );

  /// 悬停淡入（200 ms）—— [ExpressiveMotionTier.light]
  static final SpringDescription fade = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 200),
  );

  /// 光晕亮起（100 ms）—— [ExpressiveMotionTier.light]
  static final SpringDescription glowIn =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 100),
      );

  /// 光晕熄灭（500 ms）—— [ExpressiveMotionTier.emphasis]
  static final SpringDescription glowOut =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 500),
      );

  /// 全部特例（守卫测试用它核对「没有新增未登记的手写弹簧」）。
  static final List<SpringDescription> all = <SpringDescription>[
    track,
    press,
    follow,
    lift,
    travel,
    jelly,
    settle,
    hover,
    fade,
    glowIn,
    glowOut,
  ];
}

/// 基础组件库（`lib/ui/*.dart`，iOS 27 / FlClash 血统）里的特例弹簧。
///
/// 这些是**逐帧 `SpringSimulation` / `SpringCurve`**，与 motor 的 `Motion`
/// 不是同一套 API，但同样属于「手写物理参数」。P3-2 要求把它们也收进唯一
/// 登记表：数值逐位不变，只补语义等级与「为什么不能直接用四级档」的说明。
///
/// 之所以不强行改成 `ExpressiveSpringProfile.light/standard/…`：
/// 这些动画的时长与过冲是照 iOS 27 的具体交互量出来的（弹窗打开、搜索框
/// 变形、拖拽把手回弹），换成通用档会改变既有手感，属于 P4 之后的统一评审。
abstract final class ExpressiveWidgetSprings {
  /// 按钮组指针滑动的标记位移动画（2350 / 0.95）—— 标准交互
  static final SpringDescription markSlide = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 2350,
    ratio: 0.95,
  );

  /// 按钮组指针淡出（380 ms）—— 轻量反馈
  static final SpringDescription markFade =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 380),
      );

  /// 警告弹窗入场（275 ms，配 404 ms 的 `_alertDuration`）—— 强调交互
  static final SpringDescription alert =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 275),
      );

  /// 搜索框"水滴"（165 / 0.8，跨组件复用）—— 强调交互
  static final SpringDescription droplet = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 165,
    ratio: 0.8,
  );

  /// 弹层打开（400 / 0.754）—— 强调交互
  static final SpringDescription popupOpen = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 400,
    ratio: 0.754,
  );

  /// 弹层胶囊方角化（324 / 0.75）—— 标准交互
  static final SpringDescription popupCorners =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 324, ratio: 0.75);

  /// 弹层展开（420 ms，bounce 0.15）—— 沉浸转场
  static final SpringDescription popupUnfold =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 420),
        bounce: 0.15,
      );

  /// 弹层收起（340 ms）—— 标准交互
  static final SpringDescription popupFold =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 340),
      );

  /// 搜索框展开（390 / 0.75）—— 强调交互
  static final SpringDescription search = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 390,
    ratio: 0.75,
  );

  /// 搜索框收起（600 / 0.75）—— 标准交互
  static final SpringDescription searchClose =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 600, ratio: 0.75);

  /// 搜索框形变（241 / 0.77）—— 强调交互
  static final SpringDescription searchMorph =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 241, ratio: 0.77);

  /// 拖拽把手回弹（350 ms，bounce 0.55 —— 全应用最高回弹）—— 强调交互
  ///
  /// bounce 0.55 是排序拖拽"放手后甩回去"的刻意效果，不能用通用强调档替代。
  static final SpringDescription sortableHandle =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 350),
        bounce: 0.55,
      );

  /// 全部基础组件特例。
  static final List<SpringDescription> all = <SpringDescription>[
    markSlide,
    markFade,
    alert,
    droplet,
    popupOpen,
    popupCorners,
    popupUnfold,
    popupFold,
    search,
    searchClose,
    searchMorph,
    sortableHandle,
  ];
}
