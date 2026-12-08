import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart' hide MaterialShapes;
import 'package:motor/motor.dart';

/// 运动层的兼容别名。
///
/// P3-2 之前这里还自己 `import 'package:motor/motor.dart'` 并直接构造
/// `MaterialSpringMotion.*`，与 `ExpressiveMotion.*` 构成两套并行语义。
/// 现在四个名字全部指向 [ExpressiveSpringProfile] 的四级档案，组件应当
/// 直接用 `ExpressiveSpringProfile.light / .standard / .emphasis / .immersive`。
abstract final class ExpressiveSprings {
  /// 按下/松开 —— [ExpressiveMotionTier.light]。
  static const Motion press = ExpressiveSpringProfile.light;

  /// 面板、封面、页面入场 —— [ExpressiveMotionTier.emphasis]。
  static const Motion enter = ExpressiveSpringProfile.emphasis;

  /// 退场（快而稳，避免拖尾）—— [ExpressiveMotionTier.standard]。
  static const Motion exit = ExpressiveSpringProfile.standard;

  /// 颜色/透明度这类"效果"变化 —— 效果轴标准档。
  static const Motion effects = ExpressiveSpringProfile.effects;
}

/// 一个把弹簧值交给 builder 的薄封装。
///
/// 与直接写 `SingleMotionBuilder` 的区别只有两点：统一读取"减少动态效果"，
/// 并在该偏好开启时把 `active` 关掉（弹簧退化为直接跳变，不再抖动）。
class ExpressiveSpringValue extends StatelessWidget {
  const ExpressiveSpringValue({
    super.key,
    required this.value,
    required this.builder,
    this.tier = ExpressiveMotionTier.light,
    this.motion,
    this.animateWhen,
  });

  /// 目标值（通常是 0/1，也可以是任意 double）。
  final double value;

  /// 收到当前弹簧值的构建器。
  final Widget Function(BuildContext context, double t) builder;

  /// 语义等级；默认轻量反馈（按下/松开）。
  final ExpressiveMotionTier tier;

  /// 显式覆盖弹簧（只有真正需要特殊物理的场景才用，必须写理由）。
  final Motion? motion;

  /// 额外条件：例如"只在可用时动"。
  final bool? animateWhen;

  @override
  Widget build(BuildContext context) {
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final bool active = animateWhen ?? true;
    // 减少动效下不再"跳变"（跳变会让用户怀疑手势没被识别），
    // 而是换成临界阻尼弹簧：单向、无回弹、约 100-150 ms 收敛。
    final Motion effective =
        motion ?? ExpressiveSpringProfile.motionFor(tier, reduce: reduce);
    return SingleMotionBuilder(
      motion: effective,
      value: value,
      active: active,
      builder: (BuildContext context, double t, Widget? _) => builder(context, t),
    );
  }
}

/// 按压形变容器：静止圆角 → 按下收角的超椭圆 Morph + 触觉 + 语义。
///
/// 这一版把 Bunpod 的做法（`SingleMotionBuilder` + `RoundedSuperellipseBorder`
/// + `ShapeBorderClipper`）收成一个组件，播放器按钮、卡片、行入口都复用它，
/// 避免每个页面各写一套 `AnimatedContainer` 曲线。
class ExpressivePressSurface extends StatefulWidget {
  const ExpressivePressSurface({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.restRadius = ExpressiveTokens.cornerMd,
    this.pressedRadius,
    this.color,
    this.semanticsLabel,
    this.haptic = true,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final double restRadius;

  /// 按下圆角；缺省沿用 Bunpod 的收角比例（约 0.6，且不小于 8）。
  final double? pressedRadius;

  final Color? color;
  final String? semanticsLabel;
  final bool haptic;
  final HitTestBehavior behavior;

  @override
  State<ExpressivePressSurface> createState() => _ExpressivePressSurfaceState();
}

class _ExpressivePressSurfaceState extends State<ExpressivePressSurface> {
  bool _down = false;

  double get _pressed =>
      widget.pressedRadius ??
      ExpressiveTokens.pressedCornerOf(widget.restRadius);

  void _setDown(bool value) {
    if (!widget.enabled) return;
    if (_down == value) return;
    setState(() => _down = value);
    if (value && widget.haptic) {
      ExpressiveHaptics.press();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color surface = widget.color ?? cs.surfaceContainerHigh;
    return Semantics(
      button: widget.onTap != null,
      enabled: widget.enabled,
      label: widget.semanticsLabel,
      child: GestureDetector(
        behavior: widget.behavior,
        onTap: widget.enabled ? widget.onTap : null,
        onLongPress: widget.enabled ? widget.onLongPress : null,
        onTapDown: (_) => _setDown(true),
        onTapUp: (_) => _setDown(false),
        onTapCancel: () => _setDown(false),
        child: ExpressiveSpringValue(
          tier: ExpressiveMotionTier.light,
          value: _down ? 1 : 0,
          builder: (BuildContext context, double t) {
            final double radius =
                widget.restRadius + (_pressed - widget.restRadius) * t;
            return ClipPath(
              clipper: ShapeBorderClipper(
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
              child: ColoredBox(color: surface, child: widget.child),
            );
          },
        ),
      ),
    );
  }
}
