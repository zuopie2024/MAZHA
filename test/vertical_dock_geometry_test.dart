import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/icons/icons.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';

const List<NavigationDockDestination> _dests = <NavigationDockDestination>[
  NavigationDockDestination(glyph: AppGlyphs.dashboard, label: '首页'),
  NavigationDockDestination(glyph: AppGlyphs.clock, label: '记录'),
  NavigationDockDestination(glyph: AppGlyphs.search, label: '搜索'),
  NavigationDockDestination(glyph: AppGlyphs.account, label: '我的'),
];

Widget _host(VerticalDockGeometry geometry) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 200,
          child: FloatingNavigationBar(
            destinations: _dests,
            selectedIndex: 0,
            onSelected: (_) {},
            axis: Axis.vertical,
            labelsVisible: geometry.labelExtent > 0,
            geometry: geometry,
          ),
        ),
      ),
    ),
  );
}

void main() {
  final cases = <double>[1.0, 0.8, 0.62];

  for (final t in cases) {
    testWidgets('vertical dock geometry at t=$t', (tester) async {
      final g = VerticalDockGeometry.at(t, _dests.length);
      await tester.pumpWidget(_host(g));
      await tester.pumpAndSettle();

      final bar = tester.getSize(find.byType(FloatingNavigationBar));
      expect(bar.height, moreOrLessEquals(g.barLength, epsilon: 1.5),
          reason: 'bar height must equal geometry.barLength');

      final icons = find.byType(GlyphIcon);
      expect(icons, findsNWidgets(_dests.length));

      for (var i = 0; i < _dests.length; i++) {
        final size = tester.getSize(icons.at(i));
        expect(size.width, moreOrLessEquals(g.iconSize, epsilon: 1.5),
            reason: 'icon $i keeps layout == paint size');
        expect(size.width, greaterThan(0));
      }

      // Icons stay centred in their own slot: the distance between two icons'
      // centres is exactly itemExtent + spacing, independent of the lens.
      final c0 = tester.getCenter(icons.at(0)).dy;
      final c1 = tester.getCenter(icons.at(1)).dy;
      final step = g.itemExtent + g.itemSpacing;
      expect(c1 - c0, moreOrLessEquals(step, epsilon: 2.0),
          reason: 'slot pitch must follow the geometry');

      // Labels leave the layout below 0.8.
      final labels = find.text('首页');
      if (g.labelExtent <= 0) {
        expect(tester.getSize(labels).height, lessThan(1.0));
      } else {
        expect(tester.getSize(labels).height, greaterThan(1.0));
      }
    });
  }

  test('geometry is monotonic and never degenerate', () {
    var previous = VerticalDockGeometry.at(1.0, 4);
    for (var i = 9; i >= 0; i--) {
      final t = 0.62 + (1 - 0.62) * i / 10;
      final g = VerticalDockGeometry.at(t, 4);
      expect(g.itemExtent, greaterThan(0));
      expect(g.iconSize, greaterThan(18));
      expect(g.thickness, greaterThan(30));
      expect(g.lensExtent, greaterThan(0));
      expect(g.lensStart(0), greaterThanOrEqualTo(0));
      expect(g.lensStart(3) + g.lensExtent,
          lessThanOrEqualTo(g.barLength + 0.001));
      expect(g.barLength, lessThanOrEqualTo(previous.barLength + 0.001));
      previous = g;
    }
  });
}
