import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';

/// 把 MAZHA 的形状层（[ExpressiveShapes]）画成一块彩色几何标记。
///
/// 形状取值 **只来自** `lib/ui/expressive/expressive_shape.dart`
/// （上游 BunPod `expressive_shapes` 的 34 枚 Material 3 Expressive 形状）——
/// 本文件以前自带一套 14 枚程序化形状，属于第二套并行 Shape API，已删除。
class ExpressiveShape extends StatelessWidget {
  const ExpressiveShape({
    super.key,
    required this.index,
    required this.color,
    this.size = 42,
    this.inset = 2,
    this.child,
  });

  /// 形状索引；按 [ExpressiveShapes.all] 的长度回绕。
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
          shape: ExpressiveShapes.of(index),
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
    required this.shape,
    required this.color,
    required this.inset,
  });

  final ExpressivePolygon shape;
  final Color color;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final Size inner = Size(
      (size.width - inset * 2).clamp(0, size.width).toDouble(),
      (size.height - inset * 2).clamp(0, size.height).toDouble(),
    );
    if (inner.isEmpty) {
      return;
    }
    canvas.save();
    canvas.translate(inset, inset);
    canvas.drawPath(
      ExpressiveShapes.scaledPath(shape, inner),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      !identical(oldDelegate.shape, shape) ||
      oldDelegate.color != color ||
      oldDelegate.inset != inset;
}
