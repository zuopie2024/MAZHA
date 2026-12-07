import 'dart:math' as math;

import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Expressive 载入指示器：一个 squircle 在旋转中呼吸形变。
///
/// 与 `CircularProgressIndicator` 的差别：形状会变化（M3 Expressive 语言），
/// 但速度恒定、无回弹，不会拖慢感知。
class ExpressiveLoadingIndicator extends StatefulWidget {
  const ExpressiveLoadingIndicator({
    super.key,
    this.size = 32,
    this.color,
    this.strokeWidth = 3,
  });

  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  State<ExpressiveLoadingIndicator> createState() =>
      _ExpressiveLoadingIndicatorState();
}

class _ExpressiveLoadingIndicatorState extends State<ExpressiveLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color color = widget.color ?? Theme.of(context).colorScheme.primary;
    if (ExpressiveMotionReduce.of(context)) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: color, width: widget.strokeWidth),
            borderRadius: BorderRadius.circular(widget.size / 2),
          ),
        ),
      );
    }
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (BuildContext context, Widget? child) {
          return CustomPaint(
            painter: _ExpressiveSpinnerPainter(
              t: _ctrl.value,
              color: color,
              strokeWidth: widget.strokeWidth,
            ),
          );
        },
      ),
    );
  }
}

class _ExpressiveSpinnerPainter extends CustomPainter {
  _ExpressiveSpinnerPainter({
    required this.t,
    required this.color,
    required this.strokeWidth,
  });

  final double t;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = (size.shortestSide - strokeWidth) / 2;

    // 三段弧，长度随时间呼吸（0.22 → 0.38），旋转恒速。
    final double baseSweep = 0.22 + 0.16 * (0.5 - 0.5 * math.cos(t * 2 * math.pi));
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 3; i++) {
      final double start = t * 2 * math.pi + i * (2 * math.pi / 3);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        2 * math.pi * baseSweep,
        false,
        paint..color = color.withValues(alpha: i == 0 ? 1 : 0.35 + 0.15 * (2 - i)),
      );
    }
  }

  @override
  bool shouldRepaint(_ExpressiveSpinnerPainter old) =>
      old.t != t || old.color != color || old.strokeWidth != strokeWidth;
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
  static bool of(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}
