import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart' show ExpressiveMotionReduce;
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart' hide MaterialShapes;
import 'package:motor/motor.dart';

/// 运动层：Bunpod 用的就是我们依赖里的 `motor` + `MaterialSpringMotion`。
///
/// 这里不复制参数，而是**直接引用同一组弹簧**（Bunpod 全仓 44 处引用分布：
/// expressiveSpatialFast 16、expressiveSpatialDefault 13、standardSpatialFast 5…），
/// 保证 MAZHA 的按压、入场、退场与参考实现同一条曲线。
abstract final class ExpressiveSprings {
  /// 按下/松开（Bunpod 播放键、seek 键、主按钮都用它）。
  static const Motion press = MaterialSpringMotion.expressiveSpatialFast();

  /// 面板、封面、页面入场。
  static const Motion enter = MaterialSpringMotion.expressiveSpatialDefault();

  /// 退场（快而稳，避免拖尾）。
  static const Motion exit = MaterialSpringMotion.standardSpatialFast();

  /// 颜色/透明度这类"效果"变化。
  static const Motion effects = MaterialSpringMotion.standardEffectsSlow();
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
    this.motion = ExpressiveSprings.press,
    this.animateWhen,
  });

  /// 目标值（通常是 0/1，也可以是任意 double）。
  final double value;

  /// 收到当前弹簧值的构建器。
  final Widget Function(BuildContext context, double t) builder;

  final Motion motion;

  /// 额外条件：例如"只在可用时动"。
  final bool? animateWhen;

  @override
  Widget build(BuildContext context) {
    final bool reduce = ExpressiveMotionReduce.of(context);
    final bool active = (animateWhen ?? true) && !reduce;
    return SingleMotionBuilder(
      motion: motion,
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
      widget.pressedRadius ?? ExpressiveTokens.pressedCornerOf(widget.restRadius);

  void _setDown(bool value) {
    if (!widget.enabled) return;
    if (_down == value) return;
    setState(() => _down = value);
    if (value && widget.haptic) {
      Haptics.tap();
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
          value: _down ? 1 : 0,
          builder: (BuildContext context, double t) {
            final double radius = widget.restRadius + (_pressed - widget.restRadius) * t;
            return ClipPath(
              clipper: ShapeBorderClipper(
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
              ),
              child: ColoredBox(color: surface, child: widget.child),
            );
          },
        ),
      ),
    );
  }
}
