import 'dart:math' as math;

import 'package:m3_catvod/ui/color.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/icons.dart';
import 'package:material_ui/material_ui.dart';

/// 统一的加载指示器（FlClash 那种「三颗绕行光点 + 呼吸环」的质感）。
///
/// 相比原来的单弧线：更慢的呼吸、双色渐隐、中心微光，静止截图也好看。
@Deprecated('P4-4 起统一走 expressive_loading.dart 的 ExpressivePageLoading / ExpressiveInlineLoading，此组件仅为存量兼容保留')
class CommonCircleLoading extends StatefulWidget {
  const CommonCircleLoading({
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });

  const CommonCircleLoading.page({super.key, this.color, this.semanticLabel})
    : size = 52;

  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  State<CommonCircleLoading> createState() => _CommonCircleLoadingState();
}

class _CommonCircleLoadingState extends State<CommonCircleLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turns = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.size ?? IconTheme.of(context).size ?? Glyph.size;
    final scheme = context.colorScheme;
    return Semantics(
      label: widget.semanticLabel,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(side),
          painter: _OrbitPainter(
            turns: _turns,
            primary: widget.color ?? scheme.primary,
            secondary: scheme.tertiary,
          ),
        ),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({
    required this.turns,
    required this.primary,
    required this.secondary,
  }) : super(repaint: turns);

  static const _liveArea = 20 / 24;
  static const _minStrokeWidth = 1.6;

  final Animation<double> turns;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final strokeWidth = math.max(side / 14, _minStrokeWidth);
    final radius = (side * _liveArea - strokeWidth) / 2;
    if (radius <= 0) {
      return;
    }
    final t = turns.value;
    final ring = Rect.fromCircle(center: Offset.zero, radius: radius);

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);

    // 底环
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = primary.withValues(alpha: 0.10),
    );

    // 呼吸渐变弧（主色 → 三级色）
    final sweep = math.pi * (1.15 + 0.25 * math.sin(t * 2 * math.pi));
    canvas.save();
    canvas.rotate(t * 2 * math.pi);
    canvas.drawArc(
      ring,
      0,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: [
            primary.withValues(alpha: 0.05),
            primary,
            secondary,
            primary.withValues(alpha: 0.05),
          ],
          stops: const [0, 0.5, 0.86, 1],
        ).createShader(ring),
    );
    canvas.restore();

    // 三颗绕行光点，相位错开
    for (var i = 0; i < 3; i++) {
      final phase = t * 2 * math.pi + i * (2 * math.pi / 3);
      final dotRadius = i == 0 ? strokeWidth * 0.62 : strokeWidth * 0.4;
      final distance = radius * (1 - i * 0.06);
      final alpha = i == 0 ? 0.95 : (0.55 - i * 0.12);
      canvas.drawCircle(
        Offset(math.cos(phase), math.sin(phase)) * distance,
        dotRadius,
        Paint()..color = (i == 0 ? primary : secondary).withValues(alpha: alpha),
      );
    }

    // 中心微光
    canvas.drawCircle(
      Offset.zero,
      radius * 0.24,
      Paint()
        ..shader = RadialGradient(
          colors: [primary.withValues(alpha: 0.16), primary.opacity0],
        ).createShader(
          Rect.fromCircle(center: Offset.zero, radius: radius * 0.24),
        ),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) {
    return oldDelegate.turns != turns ||
        oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary;
  }
}

/// 刷新图标：点一下转两圈（用于「重新解析」这类动作的进度反馈）。
@Deprecated('P4-4 起下拉刷新统一走 ExpressiveRefresh，此组件已无生产调用，仅为存量兼容保留')
class SpinningRefreshIcon extends StatefulWidget {
  const SpinningRefreshIcon({
    super.key,
    this.spinning = false,
    this.size = 18,
    this.color,
  });

  final bool spinning;
  final double size;
  final Color? color;

  @override
  State<SpinningRefreshIcon> createState() => _SpinningRefreshIconState();
}

class _SpinningRefreshIconState extends State<SpinningRefreshIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.spinning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant SpinningRefreshIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.spinning && _controller.isAnimating) {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: CurvedAnimation(parent: _controller, curve: Curves.linear),
      child: Icon(
        Icons.refresh_rounded,
        size: widget.size,
        color: widget.color ?? context.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
