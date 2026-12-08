import 'package:expressive_loading_indicator/expressive_loading_indicator.dart'
    show LoadingIndicator;
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Expressive 载入指示器 —— **直接使用 Bunpod vendor 进来的
/// `LoadingIndicator`**（`third_party/bunpod/expressive_loading_indicator`）。
///
/// 它会按 Material 3 Expressive 的形状序列连续 Morph（圆 → 软爆形 → 花瓣…），
/// 不是自绘弧线。外层 [size] 只是给调用方一个正方形盒子，内部按 48dp 规范绘制。
class ExpressiveLoadingIndicator extends StatelessWidget {
  const ExpressiveLoadingIndicator({
    super.key,
    this.size = 32,
    this.color,
    this.semanticsLabel,
    this.contained = false,
  });

  /// 命中盒子的边长。内部指示器按 48 逻辑像素的容器比例缩放。
  final double size;

  /// 前景色；缺省取 `colorScheme.primary`。
  final Color? color;

  final String? semanticsLabel;

  /// 是否带底色容器（Bunpod 的 contained 变体）。
  final bool contained;

  @override
  Widget build(BuildContext context) {
    final Color active = color ?? Theme.of(context).colorScheme.primary;
    final Widget indicator = contained
        ? LoadingIndicator.contained(activeIndicatorColor: active, semanticsLabel: semanticsLabel)
        : LoadingIndicator(
            activeIndicatorColor: active,
            semanticsLabel: semanticsLabel,
            containerColor: const Color(0x00000000),
          );
    // 内部按 48dp 容器比例绘制，这里用 FittedBox 收进调用方给的边长。
    return SizedBox(
      width: size,
      height: size,
      child: FittedBox(fit: BoxFit.contain, child: indicator),
    );
  }
}

/// 骨架屏：柔和呼吸的高光，不用生硬的灰色方块。
class ExpressiveSkeleton extends StatefulWidget {
  const ExpressiveSkeleton({
    super.key,
    this.width,
    this.height = 16,
    this.radius = ExpressiveTokens.cornerSm,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<ExpressiveSkeleton> createState() => _ExpressiveSkeletonState();
}

class _ExpressiveSkeletonState extends State<ExpressiveSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (BuildContext context, Widget? child) {
        final double a = 0.06 + 0.06 * _ctrl.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: cs.onSurface.withValues(alpha: a),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}

/// 供组件内部判断"系统是否要求减少动效"。
abstract final class ExpressiveMotionReduce {
  /// 兼容别名：判定逻辑统一在 [ExpressiveSpringProfile.reduceMotionOf]。
  static bool of(BuildContext context) =>
      ExpressiveSpringProfile.reduceMotionOf(context);
}
