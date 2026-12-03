import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';
import 'package:material_ui/material_ui.dart';

/// 竖版导航栏收缩后图标没居中（真机实测偏左约 11dp）。
///
/// 根因：折叠档没有标签，`_FloatingBarItem` 的整列只有图标那么宽；而整列是被
/// `Stack` 的 start 对齐摆的，于是贴着药丸左壁。展开档有标签，标签里的 `Center`
/// 撑满了药丸宽度，所以只有收缩档看得出来。
///
/// 这条用例量的是「图标中心 vs 导航条中心」，两种档位都要成立——修折叠不能
/// 把展开档一起带偏。
void main() {
  const List<NavigationDockDestination> destinations =
      <NavigationDockDestination>[
        NavigationDockDestination(glyph: AppGlyphs.dashboard, label: '我的'),
        NavigationDockDestination(glyph: AppGlyphs.sparkle, label: '点播源'),
        NavigationDockDestination(glyph: AppGlyphs.clock, label: '发现'),
        NavigationDockDestination(glyph: AppGlyphs.search, label: '记录'),
        NavigationDockDestination(glyph: AppGlyphs.profiles, label: '搜索'),
      ];

  Widget host({required bool collapsed}) {
    return MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.centerRight,
          child: NavigationDock(
            axis: Axis.vertical,
            collapsed: collapsed,
            onWake: () {},
            selectedIndex: 1,
            onSelected: (_) {},
            destinations: destinations,
          ),
        ),
      ),
    );
  }

  /// 图标中心与导航条中心的横向偏差（dp）。
  Future<List<double>> offsets(WidgetTester tester, bool collapsed) async {
    await tester.pumpWidget(host(collapsed: collapsed));
    await tester.pumpAndSettle();
    final double barCenter = tester
        .getRect(find.byType(FloatingNavigationBar))
        .center
        .dx;
    return <double>[
      for (final Element element in find.byType(GlyphIcon).evaluate())
        if (element.renderObject case final RenderBox box)
          (box.localToGlobal(box.size.center(Offset.zero)).dx - barCenter).abs(),
    ];
  }

  testWidgets('收缩档：每个图标都落在药丸中线上', (WidgetTester tester) async {
    final List<double> deltas = await offsets(tester, true);
    expect(deltas, hasLength(5));
    for (final double delta in deltas) {
      expect(delta, lessThanOrEqualTo(1.0));
    }
  });

  testWidgets('展开档：图标仍然居中（修收缩不能带偏展开）', (WidgetTester tester) async {
    final List<double> deltas = await offsets(tester, false);
    expect(deltas, hasLength(5));
    for (final double delta in deltas) {
      expect(delta, lessThanOrEqualTo(1.0));
    }
  });
}
