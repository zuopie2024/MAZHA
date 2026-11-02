import 'dart:math';

import 'package:flutter/widgets.dart';

/// 轻量彩带（订阅成功时用）：纯 CustomPainter + 一条 AnimationController，
/// 不引第三方包，粒子数量按屏幕宽度收敛，低端机也不会掉帧。
class Confetti extends StatefulWidget {
  const Confetti({
    super.key,
    this.particleCount = 42,
    this.duration = const Duration(milliseconds: 1600),
  });

  final int particleCount;
  final Duration duration;

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _ConfettiPainter(
            progress: _controller.value,
            seed: 7,
            count: widget.particleCount,
          ),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({
    required this.progress,
    required this.seed,
    required this.count,
  });

  final double progress;
  final int seed;
  final int count;

  static const _colors = [
    Color(0xFF007AFF),
    Color(0xFFCB30E0),
    Color(0xFFFF2D55),
    Color(0xFFFF8D28),
    Color(0xFFFFCC00),
    Color(0xFF34C759),
    Color(0xFF00C7BE),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0 || size.isEmpty) {
      return;
    }
    final random = Random(seed);
    final paint = Paint();
    final center = Offset(size.width / 2, size.height * 0.32);
    for (var i = 0; i < count; i++) {
      final angle = random.nextDouble() * pi * 2;
      final speed = 0.55 + random.nextDouble() * 0.85;
      final spread = Curves.easeOutCubic.transform(progress) * size.height * 0.9 * speed;
      final drift = sin(progress * pi * 2 + i) * 14;
      final position = center +
          Offset(cos(angle) * spread + drift, sin(angle) * spread + progress * 120);
      if (position.dy > size.height) {
        continue;
      }
      final fade = (1 - progress).clamp(0.0, 1.0);
      paint.color = _colors[i % _colors.length].withValues(alpha: fade);
      final side = 4.0 + random.nextDouble() * 5;
      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate(progress * pi * 2 * (0.4 + random.nextDouble()));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: side, height: side * 1.6),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
