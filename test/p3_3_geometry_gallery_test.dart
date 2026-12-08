import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:m3_catvod/ui/shape.dart';

/// P3-3 的视觉验证：把 Geometry Profile 真实渲染成一张 PNG。
///
/// * 不改造任何正式业务页面，只画规范本身；
/// * 用引擎真实绘制（Path / RoundedSuperellipseBorder / 文本排版），
///   不是手绘示意；
/// * 字体：优先加载 Flutter SDK 自带的 Roboto；缺失时退化为方块，
///   仍然记录文件的真实字节数与尺寸。
void main() {
  const double width = 1680;
  const double height = 1980;
  const String outDir = 'docs/evidence/p3_3';
  const String outPath = '$outDir/p3_3_geometry_gallery.png';

  setUpAll(() async {
    const String roboto =
        r'D:\dev\flutter\bin\cache\artifacts\material_fonts\Roboto-Regular.ttf';
    if (File(roboto).existsSync()) {
      final FontLoader loader = FontLoader('Roboto');
      loader.addFont(
        File(roboto)
            .readAsBytes()
            .then((List<int> b) => ByteData.view(Uint8List.fromList(b).buffer)),
      );
      await loader.load();
    }
    Directory(outDir).createSync(recursive: true);
  });

  test('渲染 Geometry Profile 可视化图', () async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, width, height),
      Paint()..color = const Color(0xFFF7F7FA),
    );

    void drawText(
      String text,
      Offset at, {
      double size = 16,
      Color color = const Color(0xFF1B1B1F),
      bool bold = false,
    }) {
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: size,
            color: color,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, at);
    }

    Color groupColor(ExpressiveShapeGroup g) => switch (g) {
      ExpressiveShapeGroup.foundational => const Color(0xFF3F5BA9),
      ExpressiveShapeGroup.expressive => const Color(0xFFC2410C),
      ExpressiveShapeGroup.brand => const Color(0xFF15803D),
    };

    double y = 24;
    drawText(
      'MAZHA Expressive Geometry Profile (P3-3)',
      Offset(32, y),
      size: 30,
      bold: true,
    );
    y += 44;
    drawText(
      'A. 34 shapes / 3 groups    B. press ladder 68-36-20    '
      'C. six button corners    D. same control, different constraints',
      Offset(32, y),
      size: 16,
      color: const Color(0xFF52525B),
    );
    y += 46;

    // ---------------------------------------------------------------- A
    drawText(
      'A. 28 foundational + 4 expressive + 2 brand',
      Offset(32, y),
      size: 22,
      bold: true,
    );
    y += 34;
    // 图例
    double legendX = 32;
    for (final ExpressiveShapeGroup group in ExpressiveShapeGroup.values) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(legendX, y + 4, 16, 16),
          const Radius.circular(5),
        ),
        Paint()..color = groupColor(group),
      );
      drawText(
        '${groupLabelEn(group)} (${group.count})',
        Offset(legendX + 24, y),
        size: 15,
        color: const Color(0xFF52525B),
      );
      legendX += 330;
    }
    y += 36;

    const int columns = 6;
    const double cellW = 260;
    const double cellH = 148;
    final List<ExpressivePolygon> ordered = <ExpressivePolygon>[
      ...ExpressiveShapeCatalog.foundational,
      ...ExpressiveShapeCatalog.expressive,
      ...ExpressiveShapeCatalog.brand,
    ];
    final List<String> names = <String>[
      ...ExpressiveShapeCatalog.foundational.map(
        (ExpressivePolygon s) => nameOf(s),
      ),
      ...ExpressiveShapeCatalog.expressive.map(
        (ExpressivePolygon s) => nameOf(s),
      ),
      ...ExpressiveShapeCatalog.brand.map((ExpressivePolygon s) => nameOf(s)),
    ];

    for (int i = 0; i < ordered.length; i++) {
      final int col = i % columns;
      final int row = i ~/ columns;
      final double cx = 32 + col * cellW;
      final double cy = y + row * cellH;
      final ExpressiveShapeGroup group = ExpressiveShapeCatalog.groupOf(
        ordered[i],
      );

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx, cy, cellW - 16, cellH - 16),
          const Radius.circular(18),
        ),
        Paint()..color = const Color(0xFFFFFFFF),
      );
      final Path path = ExpressiveShapes.scaledPath(
        ordered[i],
        const Size(84, 84),
        // scaledPath 以包围盒等比缩放并居中。
      );
      canvas.save();
      canvas.translate(cx + (cellW - 16 - 84) / 2, cy + 12);
      canvas.drawPath(path, Paint()..color = groupColor(group));
      canvas.restore();
      drawText(names[i], Offset(cx + 14, cy + cellH - 46), size: 15);
      drawText(
        '${i + 1}',
        Offset(cx + cellW - 44, cy + 12),
        size: 13,
        color: const Color(0xFF9CA3AF),
      );
    }
    y += (ordered.length / columns).ceil() * cellH + 24;

    // ---------------------------------------------------------------- B
    drawText(
      'B. press ladder: squaring = share of the rest corner removed',
      Offset(32, y),
      size: 22,
      bold: true,
    );
    y += 34;
    drawText(
      'rest = 20dp;  full 68% -> 6.4dp   medium 36% -> 12.8dp   light 20% -> 16dp',
      Offset(32, y),
      size: 15,
      color: const Color(0xFF52525B),
    );
    y += 32;
    for (final ExpressivePressLevel level in ExpressivePressLevel.values) {
      drawText(
        '${levelLabelEn(level)}  squaring ${(level.squaring * 100).round()}%',
        Offset(32, y + 22),
        size: 15,
        bold: true,
      );
      for (int step = 0; step <= 4; step++) {
        final double t = step / 4;
        final double r = ExpressivePressGeometry.cornerAt(20, t, level: level);
        final double bx = 300 + step * 190;
        final RRect rr = RRect.fromRectAndRadius(
          Rect.fromLTWH(bx, y, 150, 64),
          Radius.circular(r),
        );
        canvas.drawRRect(
          rr,
          Paint()..color = groupColor(ExpressiveShapeGroup.expressive),
        );
        drawText(
          't=${t.toStringAsFixed(2)}  r=${r.toStringAsFixed(1)}',
          Offset(bx, y + 68),
          size: 13,
          color: const Color(0xFF52525B),
        );
      }
      y += 104;
    }
    y += 16;

    // ---------------------------------------------------------------- C
    drawText(
      'C. six button corner levels (h = 68)',
      Offset(32, y),
      size: 22,
      bold: true,
    );
    y += 34;
    int ci = 0;
    for (final ExpressiveSurfaceKind kind in ExpressiveSurfaceKind.values.where(
      (ExpressiveSurfaceKind k) => k.isButton,
    )) {
      final double bx = 32 + ci * 270;
      final double rest = ExpressiveControlGeometry.restCornerOf(kind, 68);
      final ShapeBorder border = ExpressiveControlGeometry.borderOf(kind, 68);
      final Path path = border.getOuterPath(Rect.fromLTWH(bx, y, 240, 68));
      canvas.drawPath(
        path,
        Paint()
          ..color = groupColor(ExpressiveShapeGroup.brand)
              .withValues(alpha: 0.85),
      );
      drawText(kindLabelEn(kind), Offset(bx, y + 78), size: 15, bold: true);
      drawText(
        'rest ${rest.toStringAsFixed(1)}dp',
        Offset(bx, y + 100),
        size: 13,
        color: const Color(0xFF52525B),
      );
      ci++;
    }
    y += 138;

    // ---------------------------------------------------------------- D
    drawText(
      'D. same control under different constraints (corner is a ratio)',
      Offset(32, y),
      size: 22,
      bold: true,
    );
    y += 34;
    final List<double> widths = <double>[160, 320, 480];
    for (int i = 0; i < widths.length; i++) {
      final double bx = 32 + i * 500;
      final double w = widths[i];
      final Path restPath = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.heroButton,
        68,
      ).getOuterPath(Rect.fromLTWH(bx, y, w, 68));
      canvas.drawPath(restPath, Paint()..color = const Color(0xFFCBD5E1));
      final Path pressedPath = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.heroButton,
        68,
        t: 1,
      ).getOuterPath(Rect.fromLTWH(bx, y + 84, w, 68));
      canvas.drawPath(
        pressedPath,
        Paint()..color = groupColor(ExpressiveShapeGroup.foundational),
      );
      drawText(
        'w=${w.toInt()}  rest 34 / pressed '
        '${ExpressiveControlGeometry.pressedCornerOf(ExpressiveSurfaceKind.heroButton, 68).toStringAsFixed(1)}',
        Offset(bx, y + 160),
        size: 13,
        color: const Color(0xFF52525B),
      );
    }

    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(width.toInt(), height.toInt());
    final ByteData? bytes = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    expect(bytes, isNotNull);
    final Uint8List png = bytes!.buffer.asUint8List();
    final File file = File(outPath)..writeAsBytesSync(png);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(20000));
    // 尺寸就是渲染画布尺寸，防止「拿到一张空白图」也算通过。
    expect(image.width, width.toInt());
    expect(image.height, height.toInt());
  });
}

/// 分组 / 档位 / 控件类别的英文标识（图里一律 ASCII，避免 CJK 缺字变方框）。
String groupLabelEn(ExpressiveShapeGroup g) => switch (g) {
  ExpressiveShapeGroup.foundational => 'foundational',
  ExpressiveShapeGroup.expressive => 'expressive',
  ExpressiveShapeGroup.brand => 'brand',
};

String levelLabelEn(ExpressivePressLevel level) => switch (level) {
  ExpressivePressLevel.full => 'full',
  ExpressivePressLevel.medium => 'medium',
  ExpressivePressLevel.light => 'light',
};

String kindLabelEn(ExpressiveSurfaceKind kind) => switch (kind) {
  ExpressiveSurfaceKind.iconButton => 'icon button',
  ExpressiveSurfaceKind.standardButton => 'standard button',
  ExpressiveSurfaceKind.capsuleButton => 'capsule button',
  ExpressiveSurfaceKind.heroButton => 'hero button',
  ExpressiveSurfaceKind.floatingButton => 'floating button',
  ExpressiveSurfaceKind.brandButton => 'brand button',
  ExpressiveSurfaceKind.card => 'card',
  ExpressiveSurfaceKind.poster => 'poster',
  ExpressiveSurfaceKind.chip => 'chip',
  ExpressiveSurfaceKind.dockItem => 'dock item',
};

/// 形状的英文标识（图里用 ASCII，避免字体缺字）。
String nameOf(ExpressivePolygon shape) {
  const List<String> names = <String>[
    'circle',
    'square',
    'slanted',
    'arch',
    'semiCircle',
    'oval',
    'pill',
    'arrow',
    'fan',
    'diamond',
    'clamShell',
    'pentagon',
    'gem',
    'sunny',
    'verySunny',
    'cookie4Sided',
    'cookie6Sided',
    'cookie7Sided',
    'cookie9Sided',
    'cookie12Sided',
    'clover4Leaf',
    'clover8Leaf',
    'burst',
    'softBurst',
    'boom',
    'softBoom',
    'flower',
    'puffy',
    'puffyDiamond',
    'ghostish',
    'pixelCircle',
    'pixelTriangle',
    'bun',
    'heart',
  ];
  final int index = ExpressiveShapes.all.indexWhere(
    (ExpressivePolygon s) => identical(s, shape),
  );
  return index >= 0 && index < names.length ? names[index] : 'shape';
}
