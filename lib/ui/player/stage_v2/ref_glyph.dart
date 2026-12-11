import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 播放器新图标体系的字形集合。
///
/// 这里**不是**通用图标库的转发：每个字形都按参考视频里的按钮重画
/// （`docs/player/reference-component-map.md` 的「外观」列）。
/// 统一约定：
/// - 线宽 1.8（参考帧放大后量到 ≈ 2px @ 1x 屏），端点圆头、拐角圆角；
/// - 所有字形绘制在 [size] 的正方形里，四周留 6% 内边距，避免贴边被裁；
/// - 视觉尺寸由 [size] 决定，触控区由外层按钮给（两者互不影响）。
enum RefGlyph {
  /// 左上角退出（参考帧：两条等长斜线交叉）。
  close,

  /// 显示模式：16:9 圆角框 + 左上/右下两条斜向箭头。
  displayMode,

  /// 更多设置：八齿齿轮 + 中孔。
  settings,

  /// 后退 15 秒：逆时针圆弧 + 箭头 + 圈内「15」。
  replay10,

  /// 前进 15 秒：顺时针圆弧 + 箭头 + 圈内「15」。
  forward10,

  /// 播放：圆角三角形。
  play,

  /// 暂停：两条圆角竖条。
  pause,

  /// 锁定：闭合挂锁。
  lock,

  /// 解锁：挂锁 + 锁梁开口。
  unlock,

  /// 字幕：圆角矩形 + 两条下划线（参考帧是「CC」样式的方框）。
  subtitle,

  /// 音轨：扬声器 + 两道声波。
  audio,

  /// 画面比例（P5-3-4-α-UI §5.2）：画面框 + 四角裁切标记。
  ///
  /// 与 [displayMode] 刻意区分：那个是「18:9 框 + 两条斜箭头」，表示切屏幕形态；
  /// 这个只画框与四角标记，表示「画面按什么比例装进窗口」。
  aspect,
}

/// 按参考图重绘的播放器图标。
class RefGlyphIcon extends StatelessWidget {
  const RefGlyphIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    this.color = const Color(0xFFFFFFFF),
    this.strokeWidth = 1.8,
    this.filled = false,
  });

  final RefGlyph glyph;
  final double size;
  final Color color;
  final double strokeWidth;

  /// 仅对 [RefGlyph.play] 生效：参考帧的播放三角是实心的。
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RefGlyphPainter(
          glyph: glyph,
          color: color,
          strokeWidth: strokeWidth,
          filled: filled,
        ),
      ),
    );
  }
}

class _RefGlyphPainter extends CustomPainter {
  _RefGlyphPainter({
    required this.glyph,
    required this.color,
    required this.strokeWidth,
    required this.filled,
  });

  final RefGlyph glyph;
  final Color color;
  final double strokeWidth;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    final double inset = s * 0.06;
    final Rect box = Rect.fromLTWH(inset, inset, s - inset * 2, s - inset * 2);
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final Paint fill = Paint()
      ..style = PaintingStyle.fill
      ..color = color;

    switch (glyph) {
      case RefGlyph.close:
        final double d = box.width * 0.34;
        final Offset c = box.center;
        canvas.drawLine(c + Offset(-d, -d), c + Offset(d, d), stroke);
        canvas.drawLine(c + Offset(d, -d), c + Offset(-d, d), stroke);

      case RefGlyph.displayMode:
        final RRect frame = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            box.left + box.width * 0.04,
            box.top + box.height * 0.16,
            box.width * 0.92,
            box.height * 0.68,
          ),
          Radius.circular(s * 0.1),
        );
        canvas.drawRRect(frame, stroke);
        _arrow(canvas, stroke, frame.outerRect.topLeft, 1, 1, s);
        _arrow(canvas, stroke, frame.outerRect.bottomRight, -1, -1, s);

      case RefGlyph.settings:
        _gear(canvas, stroke, box);

      case RefGlyph.replay10:
      case RefGlyph.forward10:
        _seek10(canvas, stroke, box, forward: glyph == RefGlyph.forward10);

      case RefGlyph.play:
        final Path p = Path()
          ..moveTo(box.left + box.width * 0.24, box.top + box.height * 0.1)
          ..lineTo(box.right - box.width * 0.08, box.center.dy)
          ..lineTo(box.left + box.width * 0.24, box.bottom - box.height * 0.1)
          ..close();
        canvas.drawPath(p, filled ? fill : stroke);

      case RefGlyph.pause:
        final double barW = box.width * 0.17;
        final double gap = box.width * 0.2;
        final double h = box.height * 0.82;
        final double top = box.center.dy - h / 2;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(box.center.dx - gap / 2 - barW, top, barW, h),
            Radius.circular(barW * 0.42),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(box.center.dx + gap / 2, top, barW, h),
            Radius.circular(barW * 0.42),
          ),
          fill,
        );

      case RefGlyph.lock:
      case RefGlyph.unlock:
        _lock(canvas, stroke, box, open: glyph == RefGlyph.unlock);

      case RefGlyph.subtitle:
        final RRect r = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            box.left + box.width * 0.04,
            box.top + box.height * 0.2,
            box.width * 0.92,
            box.height * 0.6,
          ),
          Radius.circular(s * 0.12),
        );
        canvas.drawRRect(r, stroke);
        final double y = r.outerRect.center.dy;
        final double w = r.outerRect.width;
        canvas.drawLine(
          Offset(r.outerRect.left + w * 0.14, y),
          Offset(r.outerRect.left + w * 0.46, y),
          stroke,
        );
        canvas.drawLine(
          Offset(r.outerRect.left + w * 0.56, y),
          Offset(r.outerRect.left + w * 0.86, y),
          stroke,
        );

      case RefGlyph.audio:
        final double l = box.left + box.width * 0.14;
        final double cy = box.center.dy;
        final double unit = box.width * 0.1;
        final Path spk = Path()
          ..moveTo(l, cy - unit * 0.9)
          ..lineTo(l + unit * 1.6, cy - unit * 0.9)
          ..lineTo(l + unit * 3.4, cy - unit * 2.1)
          ..lineTo(l + unit * 3.4, cy + unit * 2.1)
          ..lineTo(l + unit * 1.6, cy + unit * 0.9)
          ..lineTo(l, cy + unit * 0.9)
          ..close();
        canvas.drawPath(spk, stroke);
        for (int i = 1; i <= 2; i++) {
          final double r = unit * (1.5 + i * 1.15);
          canvas.drawArc(
            Rect.fromCircle(center: Offset(l + unit * 3.4, cy), radius: r),
            -math.pi / 3.2,
            math.pi / 1.6,
            false,
            stroke,
          );
        }

      case RefGlyph.aspect:
        final RRect frame = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            box.left + box.width * 0.08,
            box.top + box.height * 0.22,
            box.width * 0.84,
            box.height * 0.56,
          ),
          Radius.circular(s * 0.08),
        );
        canvas.drawRRect(frame, stroke);
        final Rect r = frame.outerRect;
        final double tick = s * 0.1;
        for (final Offset c in <Offset>[
          r.topLeft,
          r.topRight,
          r.bottomLeft,
          r.bottomRight,
        ]) {
          final double sx = c.dx <= r.center.dx ? 1 : -1;
          final double sy = c.dy <= r.center.dy ? 1 : -1;
          canvas.drawLine(c, c + Offset(tick * sx, 0), stroke);
          canvas.drawLine(c, c + Offset(0, tick * sy), stroke);
        }
    }
  }

  void _arrow(
    Canvas canvas,
    Paint paint,
    Offset corner,
    double sx,
    double sy,
    double s,
  ) {
    final double len = s * 0.16;
    canvas.drawLine(corner, corner + Offset(len * sx, 0), paint);
    canvas.drawLine(corner, corner + Offset(0, len * sy), paint);
  }

  void _gear(Canvas canvas, Paint paint, Rect box) {
    const int teeth = 8;
    final double outer = box.width * 0.46;
    final double inner = box.width * 0.3;
    final Offset c = box.center;
    final Path path = Path();
    for (int i = 0; i < teeth * 2; i++) {
      final double angle = (math.pi / teeth) * i - math.pi / 2;
      final double r = i.isEven ? outer : inner;
      final Offset p = c + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
    canvas.drawCircle(c, inner * 0.52, paint);
  }

  void _seek10(Canvas canvas, Paint paint, Rect box, {required bool forward}) {
    final double r = box.width * 0.4;
    final Offset c = box.center + Offset(0, box.height * 0.02);
    final Rect arcRect = Rect.fromCircle(center: c, radius: r);
    final double start = forward ? -math.pi * 0.62 : math.pi * 0.62;
    final double sweep = forward ? math.pi * 1.72 : -math.pi * 1.72;
    canvas.drawArc(arcRect, start, sweep, false, paint);

    // 箭头贴在弧末端的切向，指向绕行方向。
    final double endAngle = start + sweep;
    final Offset tip =
        c +
        Offset(math.cos(endAngle) * r, math.sin(endAngle) * r);
    final double tangent = endAngle + (forward ? math.pi / 2 : -math.pi / 2);
    final double head = r * 0.42;
    for (final double spread in <double>[0.62, -0.62]) {
      final Offset p =
          tip +
          Offset(
            math.cos(tangent + spread) * head,
            math.sin(tangent + spread) * head,
          );
      canvas.drawLine(tip, p, paint);
    }

    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '10',
        style: TextStyle(
          color: paint.color,
          fontSize: r * 0.86,
          fontWeight: FontWeight.w600,
          height: 1,
          letterSpacing: -0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  void _lock(Canvas canvas, Paint paint, Rect box, {required bool open}) {
    final RRect body = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        box.left + box.width * 0.14,
        box.center.dy - box.height * 0.02,
        box.width * 0.72,
        box.height * 0.56,
      ),
      Radius.circular(box.width * 0.14),
    );
    canvas.drawRRect(body, paint);
    final Rect shackle = Rect.fromCircle(
      center: Offset(box.center.dx, body.top - box.height * 0.06),
      radius: box.width * 0.24,
    );
    canvas.drawArc(
      shackle,
      math.pi,
      open ? math.pi * 0.9 : math.pi,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_RefGlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.filled != filled;
}
