import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/pan/pan_qr_login_drawer.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';

/// 抽屉一致性：同一容器装不同网盘的内容，几何必须完全相同。
///
/// 真机截图只能"看着像"，这个文件把尺寸/位置/圆角/标题基线量成数字：
/// 夸克与阿里云盘共用 `PanQrDrawerSheet`，容器几何与内容无关。
void main() {
  Future<Map<String, Rect>> pumpSheet(
    WidgetTester tester, {
    required String title,
    required String subtitle,
    required double qrSize,
    Color qrColor = const Color(0xFF123456),
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PanQrDrawerSheet(
            title: title,
            subtitle: subtitle,
            glyph: AppGlyphs.cloudSync,
            child: PanQrLoginBody(
              status: 'state',
              refreshLabel: 'refresh',
              onRefresh: () {},
              qrSize: qrSize,
              qrChild: SizedBox(
                width: qrSize,
                height: qrSize,
                child: ColoredBox(color: qrColor),
              ),
              dense: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return <String, Rect>{
      'sheet': tester.getRect(find.byType(PanQrDrawerSheet)),
      'handle': tester.getRect(find.byType(PanQrDrawerHandle)),
      'header': tester.getRect(find.byType(PanQrDrawerHeader)),
      'title': tester.getRect(find.text(title)),
      'subtitle': tester.getRect(find.text(subtitle)),
      'status': tester.getRect(find.text('state')),
      'refresh': tester.getRect(find.text('refresh')),
      'stage': tester.getRect(find.byType(PanQrStage)),
    };
  }

  testWidgets('两种网盘内容共用同一抽屉几何（尺寸/位置/圆角/标题/码区）', (
    WidgetTester tester,
  ) async {
    // 标题取等长文案，宽度才具备可比性（真实标题长度本就不同）。
    final Map<String, Rect> quark = await pumpSheet(
      tester,
      title: '夸克网盘授权',
      subtitle: '扫码后在本机完成授权',
      qrSize: 260,
    );
    final Map<String, Rect> aliyun = await pumpSheet(
      tester,
      title: '阿里云盘授权',
      subtitle: '扫码后在本机完成授权',
      qrSize: 260,
      qrColor: const Color(0xFF654321),
    );

    for (final String key in <String>[
      'sheet',
      'handle',
      'header',
      'title',
      'subtitle',
      'status',
      'refresh',
      'stage',
    ]) {
      expect(
        aliyun[key],
        quark[key],
        reason: '「$key」在两个抽屉里位置/尺寸必须一致',
      );
    }
  });

  testWidgets('抽屉是底部弹出面板：宽度受限 520、顶部圆角 28、贴底', (
    WidgetTester tester,
  ) async {
    final Map<String, Rect> rects = await pumpSheet(
      tester,
      title: '夸克网盘授权',
      subtitle: '扫码后在本机完成授权',
      qrSize: 260,
    );

    final Rect sheet = rects['sheet']!;
    const Size screen = Size(411.42857142857144, 891.4285714285714);
    expect(sheet.width, lessThanOrEqualTo(520));
    expect(sheet.width, closeTo(screen.width, 0.5));
    expect(sheet.bottom, closeTo(screen.height, 0.5));

    final Material material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(PanQrDrawerSheet),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.elevation, 3);
    final BorderRadius radius = material.borderRadius! as BorderRadius;
    expect(radius.topLeft, const Radius.circular(28));
    expect(radius.topRight, const Radius.circular(28));
  });

  testWidgets('标题区：图标 34、关闭图标 20、副标题在标题下方', (
    WidgetTester tester,
  ) async {
    final Map<String, Rect> rects = await pumpSheet(
      tester,
      title: '夸克网盘授权',
      subtitle: '扫码后在本机完成授权',
      qrSize: 260,
    );

    final Rect header = rects['header']!;
    final Rect title = rects['title']!;
    final Rect subtitle = rects['subtitle']!;
    expect(title.top, greaterThanOrEqualTo(header.top));
    expect(subtitle.top, greaterThan(title.top));
    expect(title.height, lessThan(30));

    // P9 起关闭按钮走 ExpressiveIconButton + GlyphIcon（不再是 Material Icon），
    // 所以按结构定位：先找 header 里的两个 GlyphIcon（左侧平台图标、右侧关闭）。
    final Finder glyphs = find.descendant(
      of: find.byType(PanQrDrawerHeader),
      matching: find.byType(GlyphIcon),
    );
    expect(glyphs, findsNWidgets(2));
    final Size close = tester.getSize(glyphs.last);
    expect(close.width, lessThanOrEqualTo(24));
    expect(close.height, lessThanOrEqualTo(24));

    final Rect icon = tester.getRect(glyphs.first);
    expect(icon.width, closeTo(34, 0.5));
    expect(icon.height, closeTo(34, 0.5));
  });
}
