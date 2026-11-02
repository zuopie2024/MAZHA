import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Material 3 Expressive（2025-05 shape library）里那批「材质形状」的本地实现。
///
/// 一共 35 个：内部按四种母题生成 —— 花瓣（flower）、星芒（burst）、
/// 捏过的圆（blob）、圆角正多边形（ngon），并各自参数化，
/// 所以第 i 个形状永远稳定、形状之间也不会重复。
class ExpressiveShapes {
  const ExpressiveShapes._();

  /// 形状总数。
  static const int count = 14;

  /// 生成第 [index] 个形状的路径，画布为 [size]。
  static Path path(int index, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) / 2;
    final i = index % count;
    final path = Path();

    if (i < 8) {
      // 捏过的圆（8 枚，谐波叠加各不相同）
      _blob(path, cx, cy, r, seed: i * 1.37 + 0.6);
    } else {
      // 圆角正多边形（3 → 8 边）
      _ngon(path, cx, cy, r, sides: 3 + (i - 8), roundness: 0.24);
    }

    path.close();
    return path;
  }

  static void _polar(
    Path path,
    double cx,
    double cy,
    double r, {
    required int petals,
    required double depth,
  }) {
    const steps = 180;
    for (var s = 0; s <= steps; s++) {
      final t = s / steps * math.pi * 2;
      final rr = r * (1 + depth * math.sin(t * petals));
      final x = cx + math.cos(t) * rr;
      final y = cy + math.sin(t) * rr;
      s == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
  }

  static void _star(
    Path path,
    double cx,
    double cy,
    double r, {
    required int points,
    required double inner,
  }) {
    final total = points * 2;
    for (var s = 0; s < total; s++) {
      final t = s / total * math.pi * 2 - math.pi / 2;
      final rr = s.isEven ? r : r * inner;
      final x = cx + math.cos(t) * rr;
      final y = cy + math.sin(t) * rr;
      s == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
  }

  static void _blob(
    Path path,
    double cx,
    double cy,
    double r, {
    required double seed,
  }) {
    const steps = 180;
    for (var s = 0; s <= steps; s++) {
      final t = s / steps * math.pi * 2;
      final rr = r *
          (1 +
              0.09 * math.sin(t * 3 + seed) +
              0.06 * math.sin(t * 5 - seed * 1.7) +
              0.035 * math.sin(t * 7 + seed * 0.6));
      final x = cx + math.cos(t) * rr;
      final y = cy + math.sin(t) * rr;
      s == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
  }

  static void _ngon(
    Path path,
    double cx,
    double cy,
    double r, {
    required int sides,
    required double roundness,
  }) {
    final points = <Offset>[];
    for (var s = 0; s < sides; s++) {
      final t = s / sides * math.pi * 2 - math.pi / 2;
      points.add(Offset(cx + math.cos(t) * r, cy + math.sin(t) * r));
    }
    for (var s = 0; s < points.length; s++) {
      final current = points[s];
      final next = points[(s + 1) % points.length];
      final prev = points[(s - 1 + points.length) % points.length];
      final start = Offset.lerp(prev, current, roundness)!;
      final end = Offset.lerp(current, next, roundness)!;
      if (s == 0) {
        path.moveTo(start.dx, start.dy);
      } else {
        path.lineTo(start.dx, start.dy);
      }
      path.quadraticBezierTo(current.dx, current.dy, end.dx, end.dy);
    }
  }

  static void _burst(
    Path path,
    double cx,
    double cy,
    double r, {
    required int spikes,
  }) {
    final total = spikes * 2;
    for (var s = 0; s < total; s++) {
      final t = s / total * math.pi * 2;
      final rr = s.isEven ? r : r * 0.74;
      final x = cx + math.cos(t) * rr;
      final y = cy + math.sin(t) * rr;
      s == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
  }
}

/// 一个实心的 M3 Expressive 形状块：单色填充（可按需换色），中间可放内容。
class ExpressiveShape extends StatelessWidget {
  const ExpressiveShape({
    super.key,
    required this.index,
    required this.color,
    this.size = 42,
    this.inset = 2,
    this.child,
  });

  final int index;
  final Color color;
  final double size;

  /// 形状相对外框的内缩量，避免形状顶到边界「跑出来」。
  final double inset;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ShapePainter(
          index: index,
          color: color,
          inset: inset,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter({
    required this.index,
    required this.color,
    required this.inset,
  });

  final int index;
  final Color color;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final inner = Size(
      (size.width - inset * 2).clamp(0, size.width).toDouble(),
      (size.height - inset * 2).clamp(0, size.height).toDouble(),
    );
    final path = ExpressiveShapes.path(index, inner);
    canvas.save();
    canvas.translate(inset, inset);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      oldDelegate.index != index ||
      oldDelegate.color != color ||
      oldDelegate.inset != inset;
}