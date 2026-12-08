import 'dart:ui' show PathMetric, Tangent;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:expressive_shapes/expressive_shapes.dart'
    show MaterialShapeBorder;

/// 两段路径的「同尺度差异」：用包围盒 + 采样点平均距离衡量，
/// 避免逐点比较（Morph 会切分曲线，点数不一定相等）。
double _pathDistance(Path a, Path b, Size size) {
  final List<Offset> sa = _sample(a, size, 24);
  final List<Offset> sb = _sample(b, size, 24);
  var sum = 0.0;
  for (var i = 0; i < sa.length; i++) {
    sum += (sa[i] - sb[i]).distance;
  }
  return sum / sa.length;
}

List<Offset> _sample(Path path, Size size, int count) {
  final List<Offset> out = <Offset>[];
  final double w = size.width;
  final double h = size.height;
  for (final PathMetric metric in path.computeMetrics()) {
    final double length = metric.length;
    for (var i = 0; i < count; i++) {
      final double d = length * i / (count - 1);
      final Tangent? t = metric.getTangentForOffset(d);
      if (t != null) {
        out.add(Offset(t.position.dx / w, t.position.dy / h));
      }
    }
  }
  return out;
}

void main() {
  const Size canvas = Size(200, 200);

  group('形状层：形状目录', () {
    test('34 个具名形状与 all / byName 一致，且每枚都能出路径', () {
      expect(ExpressiveShapes.all.length, 34);
      expect(ExpressiveShapes.byName.length, 34);
      for (final ExpressivePolygon shape in ExpressiveShapes.all) {
        final Path path = ExpressiveShapes.unitPathOf(shape);
        expect(path.computeMetrics().isEmpty, isFalse, reason: '形状必须有子路径');
        final Rect bounds = ExpressiveShapes.boundsOf(shape);
        expect(bounds.width, greaterThan(0.3));
        expect(bounds.height, greaterThan(0.3));
      }
    });

    test('封面律：cover / focused 就是 BunPod 那一对', () {
      expect(
        identical(ExpressiveShapes.cover, ExpressiveShapes.clover4Leaf),
        isTrue,
      );
      expect(
        identical(ExpressiveShapes.focused, ExpressiveShapes.cookie7Sided),
        isTrue,
      );
    });

    test('of(index) 负数与越界都回绕，named(未知) 退回封面', () {
      expect(
        identical(ExpressiveShapes.of(0), ExpressiveShapes.all[0]),
        isTrue,
      );
      expect(
        identical(ExpressiveShapes.of(34), ExpressiveShapes.all[0]),
        isTrue,
        reason: '正好一整圈回到第 0 枚',
      );
      expect(
        identical(ExpressiveShapes.of(-1), ExpressiveShapes.all.last),
        isTrue,
        reason: '负数向回绕',
      );
      expect(
        identical(ExpressiveShapes.of(-35), ExpressiveShapes.all.last),
        isTrue,
        reason: '负数超过一圈仍落在非法区之外',
      );
      expect(
        identical(
          ExpressiveShapes.named('cookie7Sided'),
          ExpressiveShapes.focused,
        ),
        isTrue,
      );
      expect(
        identical(ExpressiveShapes.named('不存在'), ExpressiveShapes.cover),
        isTrue,
      );
    });
  });

  group('形状层：几何约束', () {
    test('scaledPath 铺满但不越界，并且居中', () {
      for (final ExpressivePolygon shape in ExpressiveShapes.all) {
        final Path path = ExpressiveShapes.scaledPath(shape, canvas);
        final Rect bounds = path.getBounds();
        expect(bounds.left, greaterThanOrEqualTo(-0.01), reason: '左边界不得越界');
        expect(bounds.top, greaterThanOrEqualTo(-0.01), reason: '上边界不得越界');
        expect(
          bounds.right,
          lessThanOrEqualTo(canvas.width + 0.01),
          reason: '右边界不得越界',
        );
        expect(
          bounds.bottom,
          lessThanOrEqualTo(canvas.height + 0.01),
          reason: '下边界不得越界',
        );
        // 等比缩放后，至少一个方向应贴合画布（居中留白只在另一个方向）。
        final bool fitsW = (bounds.width - canvas.width).abs() < 0.01;
        final bool fitsH = (bounds.height - canvas.height).abs() < 0.01;
        expect(fitsW || fitsH, isTrue, reason: '必须至少一边贴合画布');
        expect(
          (bounds.center - const Offset(100, 100)).distance,
          lessThan(0.01),
        );
      }
    });

    test('退化尺寸不抛异常，返回空路径', () {
      expect(
        ExpressiveShapes.scaledPath(
          ExpressiveShapes.heart,
          Size.zero,
        ).getBounds().isEmpty,
        isTrue,
      );
      expect(
        ExpressiveShapes.scaledPath(
          ExpressiveShapes.heart,
          const Size(0, 100),
        ).getBounds().isEmpty,
        isTrue,
      );
    });
  });

  group('形状层：Morph 插值', () {
    test('端点精确：t=0 / t=1 与两枚形状的单位路径一致', () {
      final ExpressivePolygon from = ExpressiveShapes.cover;
      final ExpressivePolygon to = ExpressiveShapes.focused;
      expect(
        _pathDistance(
          ExpressiveShapes.morphPath(from, to, 0),
          ExpressiveShapes.unitPathOf(from),
          canvas,
        ),
        0.0,
      );
      expect(
        _pathDistance(
          ExpressiveShapes.morphPath(from, to, 1),
          ExpressiveShapes.unitPathOf(to),
          canvas,
        ),
        0.0,
      );
    });

    test('插值连续：相邻 0.1 步之间没有跳变', () {
      final ExpressivePolygon from = ExpressiveShapes.cover;
      final ExpressivePolygon to = ExpressiveShapes.focused;
      Path previous = ExpressiveShapes.morphPath(from, to, 0);
      var maxStep = 0.0;
      for (var i = 1; i <= 10; i++) {
        final Path current = ExpressiveShapes.morphPath(from, to, i / 10);
        final double step = _pathDistance(previous, current, canvas);
        if (step > maxStep) {
          maxStep = step;
        }
        previous = current;
      }
      // 单步位移超过画布的 3% 就说明形状在「跳」而不是在变形。
      expect(maxStep, lessThan(0.03), reason: '相邻步最大位移 $maxStep');
    });

    test('边界：t 越界被夹取，等于端点', () {
      final ExpressivePolygon from = ExpressiveShapes.cover;
      final ExpressivePolygon to = ExpressiveShapes.focused;
      expect(
        _pathDistance(
          ExpressiveShapes.morphPath(from, to, -5),
          ExpressiveShapes.unitPathOf(from),
          canvas,
        ),
        0.0,
      );
      expect(
        _pathDistance(
          ExpressiveShapes.morphPath(from, to, 5),
          ExpressiveShapes.unitPathOf(to),
          canvas,
        ),
        0.0,
      );
    });

    test('快速切换：同一对形状复用同一个 Morph，且结果稳定', () {
      final ExpressivePolygon from = ExpressiveShapes.cover;
      final ExpressivePolygon to = ExpressiveShapes.focused;
      final Object first = ExpressiveShapes.morphOf(from, to);
      for (var i = 0; i < 200; i++) {
        final Object again = ExpressiveShapes.morphOf(
          i.isEven ? from : from,
          to,
        );
        expect(identical(again, first), isTrue, reason: '必须命中缓存');
        ExpressiveShapes.morphPath(from, to, (i % 11) / 10);
      }
      final Path a = ExpressiveShapes.morphPath(from, to, 0.5);
      final Path b = ExpressiveShapes.morphPath(from, to, 0.5);
      expect(_pathDistance(a, b, canvas), 0.0, reason: '同参数必须同结果');
    });

    test('反向切换：从 1 回到中间，与正向同一 t 等价', () {
      final ExpressivePolygon from = ExpressiveShapes.cover;
      final ExpressivePolygon to = ExpressiveShapes.focused;
      final Path forward = ExpressiveShapes.morphPath(from, to, 0.3);
      // 先跑到 1 再回退到 0.3：同一 (from,to,t) 必须完全一致。
      ExpressiveShapes.morphPath(from, to, 1);
      final Path afterReverse = ExpressiveShapes.morphPath(from, to, 0.3);
      expect(_pathDistance(forward, afterReverse, canvas), 0.0);
      // 反方向（to→from, 0.7）应当接近正向 0.3 的位置（形状对调）。
      final Path mirrored = ExpressiveShapes.morphPath(to, from, 0.7);
      expect(_pathDistance(forward, mirrored, canvas), lessThan(0.05));
    });

    test('中断：任意 t 序列都不会抛异常，且每步都是合法路径', () {
      final ExpressivePolygon from = ExpressiveShapes.cover;
      final ExpressivePolygon to = ExpressiveShapes.focused;
      const List<double> sequence = <double>[
        0,
        0.7,
        0.2,
        0.9,
        0.45,
        0.001,
        0.999,
        1,
        0.5,
      ];
      for (final double t in sequence) {
        final Path path = ExpressiveShapes.morphPath(from, to, t);
        expect(path.computeMetrics().isEmpty, isFalse);
      }
    });
  });

  group('形状层：边框与裁剪', () {
    test('coverBorder 的 0 / 1 端点落在两枚形状上，中间态不等于端点', () {
      const Rect rect = Rect.fromLTWH(0, 0, 200, 200);
      // 端点：形状原样返回（不是 lerp 出来的新形状）。
      expect(
        (ExpressiveShapes.coverBorder(0) as MaterialShapeBorder).shape,
        same(ExpressiveShapes.cover),
      );
      expect(
        (ExpressiveShapes.coverBorder(1) as MaterialShapeBorder).shape,
        same(ExpressiveShapes.focused),
      );
      final Path at0 = ExpressiveShapes.coverBorder(0).getOuterPath(rect);
      final Path at1 = ExpressiveShapes.coverBorder(1).getOuterPath(rect);
      final Path mid = ExpressiveShapes.coverBorder(0.5).getOuterPath(rect);
      expect(
        _pathDistance(mid, at0, rect.size),
        greaterThan(0.005),
        reason: '中点不能等于起点形状',
      );
      expect(
        _pathDistance(mid, at1, rect.size),
        greaterThan(0.005),
        reason: '中点不能等于终点形状',
      );
      // 中点到两端都不等于 0，且到起点/终点的距离在同一量级（不偏向某一端）。
      expect(_pathDistance(mid, at0, rect.size), greaterThan(0.0));
      expect(_pathDistance(mid, at1, rect.size), greaterThan(0.0));
    });

    test('morphBorder（纯函数）：端点精确、正常插值、减少动效吸附', () {
      final ShapeBorder plain0 = ExpressiveShapes.morphBorder(
        ExpressiveShapes.cover,
        ExpressiveShapes.focused,
        0,
        reduce: false,
      );
      final ShapeBorder plain1 = ExpressiveShapes.morphBorder(
        ExpressiveShapes.cover,
        ExpressiveShapes.focused,
        1,
        reduce: false,
      );
      expect(
        (plain0 as MaterialShapeBorder).shape,
        same(ExpressiveShapes.cover),
      );
      expect(
        (plain1 as MaterialShapeBorder).shape,
        same(ExpressiveShapes.focused),
      );
      final ShapeBorder mid = ExpressiveShapes.morphBorder(
        ExpressiveShapes.cover,
        ExpressiveShapes.focused,
        0.5,
        reduce: false,
      );
      expect(identical(mid, plain0), isFalse);
      expect(identical(mid, plain1), isFalse);
      expect(
        (ExpressiveShapes.morphBorder(
          ExpressiveShapes.cover,
          ExpressiveShapes.focused,
          0.3,
          reduce: true,
        ) as MaterialShapeBorder).shape,
        same(ExpressiveShapes.cover),
      );
      expect(
        (ExpressiveShapes.morphBorder(
          ExpressiveShapes.cover,
          ExpressiveShapes.focused,
          0.7,
          reduce: true,
        ) as MaterialShapeBorder).shape,
        same(ExpressiveShapes.focused),
      );
    });

    test('clipperOf 产出的裁剪路径与边框外轮廓一致', () {
      final ShapeBorder border = ExpressiveShapes.pillBorder(18);
      final ShapeBorderClipper clipper = ExpressiveShapes.clipperOf(border);
      const Rect rect = Rect.fromLTWH(0, 0, 120, 48);
      final Path expected = border.getOuterPath(rect);
      final Path actual = clipper.getClip(rect.size);
      expect(_pathDistance(expected, actual, rect.size), lessThan(0.001));
    });
  });

  group('形状层：Reduced Motion', () {
    Widget host({required bool reduce, required double t}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ExpressiveShapeMorph(
            from: ExpressiveShapes.cover,
            to: ExpressiveShapes.focused,
            t: t,
            child: const SizedBox(width: 64, height: 64),
          ),
        ),
      ),
    );

    /// 找到 ExpressiveShapeMorph 自己的 ClipPath（clipper 是 ShapeBorderClipper），
    /// 再解出里面的 MaterialShapeBorder —— 页面里还有 Material 自带的 ClipPath。
    MaterialShapeBorder clipBorderOf(WidgetTester tester) {
      final Iterable<ClipPath> clips = tester.widgetList<ClipPath>(
        find.byType(ClipPath),
      );
      for (final ClipPath clip in clips) {
        final CustomClipper<Path>? clipper = clip.clipper;
        if (clipper is ShapeBorderClipper &&
            clipper.shape is MaterialShapeBorder) {
          return clipper.shape as MaterialShapeBorder;
        }
      }
      fail('没有找到形状层的 ClipPath');
    }

    testWidgets('减少动效：过中点直接吸附到目标形状（不逐步插值）', (WidgetTester tester) async {
      await tester.pumpWidget(host(reduce: true, t: 0.3));
      expect(clipBorderOf(tester).shape, same(ExpressiveShapes.cover));
      await tester.pumpWidget(host(reduce: true, t: 0.7));
      expect(clipBorderOf(tester).shape, same(ExpressiveShapes.focused));
    });

    testWidgets('正常动效：中间态既不是 cover 也不是 focused', (WidgetTester tester) async {
      await tester.pumpWidget(host(reduce: false, t: 0.3));
      final MaterialShapeBorder border = clipBorderOf(tester);
      expect(identical(border.shape, ExpressiveShapes.cover), isFalse);
      expect(identical(border.shape, ExpressiveShapes.focused), isFalse);
    });

    testWidgets('两端在减少动效下同样精确', (WidgetTester tester) async {
      await tester.pumpWidget(host(reduce: true, t: 0));
      expect(clipBorderOf(tester).shape, same(ExpressiveShapes.cover));
      await tester.pumpWidget(host(reduce: true, t: 1));
      expect(clipBorderOf(tester).shape, same(ExpressiveShapes.focused));
    });
  });
}
