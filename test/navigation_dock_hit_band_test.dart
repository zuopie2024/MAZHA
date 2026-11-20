import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';
import 'package:material_ui/material_ui.dart';

/// D 阶段 P5-B：竖排 Dock 是否吞掉「药丸纵向带内、远处左侧」的点击。
///
/// 背景：真机上曾出现同一行在 y≈1040/1137 单点无反应、滚到 y≈717 单击即开，
/// 一度怀疑 Dock 有一条横向全宽命中带。本测试把这种布局原样复现出来测量，
/// 结论是**药丸带内的左侧空白区点击仍然到达页面** —— 命中带假设被证伪，
/// 保留此用例作为回归护栏（以后谁把 Dock 的命中盒放大到全宽，这里会红）。
void main() {
  Widget host({required ValueChanged<int> onTap}) {
    return MaterialApp(
      home: Scaffold(
        body: Stack(
          children: <Widget>[
            // 页面内容：三个按钮分别落在上、中（药丸带内）、下三处。
            Positioned.fill(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(height: 120),
                  TextButton(
                    key: const ValueKey<String>('row-top'),
                    onPressed: () => onTap(1),
                    child: const Text('top'),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey<String>('row-band'),
                    onPressed: () => onTap(2),
                    child: const Text('band'),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey<String>('row-bottom'),
                    onPressed: () => onTap(3),
                    child: const Text('bottom'),
                  ),
                  const SizedBox(height: 60),
                ],
              ),
            ),
            Positioned(
              bottom: 24,
              right: 0,
              child: NavigationDock(
                axis: Axis.vertical,
                onWake: () {},
                selectedIndex: 0,
                onSelected: (_) {},
                destinations: const <NavigationDockDestination>[
                  NavigationDockDestination(glyph: AppGlyphs.dashboard, label: 'A'),
                  NavigationDockDestination(glyph: AppGlyphs.sparkle, label: 'B'),
                  NavigationDockDestination(glyph: AppGlyphs.clock, label: 'C'),
                  NavigationDockDestination(glyph: AppGlyphs.search, label: 'D'),
                  NavigationDockDestination(glyph: AppGlyphs.profiles, label: 'E'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  testWidgets('P5B-1 药丸纵向带内、远离药丸的左侧点击必须到达页面', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final List<int> hits = <int>[];
    await tester.pumpWidget(host(onTap: hits.add));
    await tester.pumpAndSettle();

    // 药丸本身正常可点（对照组）
    await tester.tap(find.byType(NavigationDock));
    await tester.pumpAndSettle();

    // 关键点：屏幕最左侧，纵向落在药丸的中段。
    final Rect band = tester.getRect(find.byKey(const ValueKey<String>('row-band')));
    await tester.tapAt(Offset(24, band.center.dy));
    await tester.pumpAndSettle();

    expect(
      hits,
      contains(2),
      reason: '药丸纵向带内、距药丸很远的左侧点击被吞掉了 —— '
          '说明 Dock 的命中盒比它画出来的药丸更宽（回归）',
    );
  });
}
