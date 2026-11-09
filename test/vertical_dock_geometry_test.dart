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

      // The tappable slot is exactly the drawn slot: one SizedBox per item.
      final slots = tester
          .widgetList<SizedBox>(find.byType(SizedBox))
          .where((box) => box.height != null)
          .where((box) => (box.height! - g.itemExtent).abs() < 0.01)
          .length;
      expect(slots, _dests.length,
          reason: 'hit area height must equal the drawn item extent');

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
      expect(g.iconSize, greaterThanOrEqualTo(20));
      expect(g.thickness, greaterThan(40));
      expect(g.lensExtent, greaterThan(0));
      expect(g.lensStart(0), greaterThanOrEqualTo(0));
      expect(g.lensStart(3) + g.lensExtent,
          lessThanOrEqualTo(g.barLength + 0.001));
      expect(g.barLength, lessThanOrEqualTo(previous.barLength + 0.001));
      previous = g;
    }
  });

  test('grow is continuous: no step between adjacent progress values', () {
    var last = VerticalDockGeometry.at(0.62, 4);
    for (var i = 1; i <= 38; i++) {
      final t = 0.62 + i * 0.01;
      final g = VerticalDockGeometry.at(t, 4);
      // A 0.01 step may move the bar by a few dp (it grows ~90dp across the
      // whole ramp); a discontinuous switch would move it by 15dp+.
      expect((g.barLength - last.barLength).abs(), lessThan(8.0),
          reason: 'bar length jumped at t=$t');
      expect((g.iconSize - last.iconSize).abs(), lessThan(0.5),
          reason: 'icon size jumped at t=$t');
      expect((g.lensExtent - last.lensExtent).abs(), lessThan(2.5),
          reason: 'lens extent jumped at t=$t');
      last = g;
    }
  });

  group('capsule proportions', () {
    for (final t in <double>[1.0, 0.8, 0.62]) {
      final g = VerticalDockGeometry.at(t, 4);

      test('the pill never touches the capsule (t=$t)', () {
        final edgeGutter = (g.thickness - g.lensThickness) / 2;
        expect(edgeGutter, greaterThanOrEqualTo(5.9),
            reason: 'lens must keep a gutter to both edges');
        expect(g.lensThickness, lessThan(g.thickness));
      });

      test('the icon never touches the pill (t=$t)', () {
        final inner = (g.lensThickness - g.iconSize) / 2;
        expect(inner, greaterThanOrEqualTo(5.9));
      });

      test('first and last slots are symmetric (t=$t)', () {
        final head = g.itemStart(0) - g.padding;
        final tail = g.barLength - g.padding - (g.itemStart(3) + g.itemExtent);
        expect(head, moreOrLessEquals(0, epsilon: 0.01));
        expect(tail, moreOrLessEquals(head, epsilon: 0.01));
      });
    }

    test('the capsule stays compact at both ends', () {
      final expanded = VerticalDockGeometry.at(1.0, 4);
      final collapsed = VerticalDockGeometry.at(0.62, 4);
      // Compact but not a sliver: at least icon + two gutters per slot.
      expect(collapsed.barLength, greaterThan(collapsed.iconSize * 3.4));
      expect(collapsed.thickness, lessThan(expanded.thickness));
      expect(collapsed.lensExtent, lessThan(expanded.lensExtent));
      expect(expanded.thickness / expanded.barLength, lessThan(0.25));
      expect(collapsed.thickness / collapsed.barLength, lessThan(0.4));
    });
  });

  group('vertical lens rect', () {
    for (final t in <double>[1.0, 0.8, 0.62]) {
      final g = VerticalDockGeometry.at(t, 4);

      test('at rest the pill is exactly the geometry (t=$t)', () {
        for (var i = 0; i < g.count; i++) {
          final rect = verticalLensRect(
            geometry: g,
            position: i.toDouble(),
            stretch: 0,
            jelly: 0,
          );
          expect(rect.width, moreOrLessEquals(g.lensThickness, epsilon: 0.01));
          expect(rect.height, moreOrLessEquals(g.lensExtent, epsilon: 0.01));
          expect(
              rect.left,
              moreOrLessEquals(
                  (g.thickness - g.lensThickness) / 2, epsilon: 0.01));
          expect(rect.top, moreOrLessEquals(g.lensStart(i), epsilon: 0.01));
        }
      });
    }

    test('travel is continuous, never a hard cut', () {
      final g = VerticalDockGeometry.at(1.0, 4);
      final a = verticalLensRect(
          geometry: g, position: 0, stretch: 0, jelly: 0);
      final mid = verticalLensRect(
          geometry: g, position: 0.5, stretch: 0, jelly: 0);
      final b = verticalLensRect(
          geometry: g, position: 1, stretch: 0, jelly: 0);
      expect(mid.top, greaterThan(a.top + 1));
      expect(mid.top, lessThan(b.top - 1));
      expect(mid.top,
          moreOrLessEquals((a.top + b.top) / 2, epsilon: 0.5),
          reason: 'the pill rides the spring, so halfway is halfway');
    });

    test('elastic feedback is bounded, never a blow-up', () {
      final g = VerticalDockGeometry.at(0.62, 4);
      for (final stretch in <double>[-5, -1, 0, 0.5, 1, 5, 40]) {
        final rect = verticalLensRect(
            geometry: g, position: 0, stretch: stretch, jelly: 0);
        expect(rect.height, lessThanOrEqualTo(g.lensExtent * 1.13));
        expect(rect.height, greaterThanOrEqualTo(g.lensExtent * 0.87));
      }
    });

    test('pill never leaves the bar', () {
      final g = VerticalDockGeometry.at(0.62, 4);
      for (var i = 0; i < g.count; i++) {
        for (final jelly in <double>[-50, -1, 0, 1, 50]) {
          final rect = verticalLensRect(
              geometry: g, position: i.toDouble(), stretch: 1, jelly: jelly);
          expect(rect.top, greaterThanOrEqualTo(-0.01));
          expect(rect.bottom, lessThanOrEqualTo(g.barLength + 0.01));
          expect(rect.width, lessThanOrEqualTo(g.thickness + 0.01));
        }
      }
    });

    test('non-finite spring output falls back to the rest pill', () {
      final g = VerticalDockGeometry.at(0.62, 4);
      final rect = verticalLensRect(
        geometry: g,
        position: double.nan,
        stretch: double.nan,
        jelly: double.infinity,
      );
      expect(rect.height, moreOrLessEquals(g.lensExtent, epsilon: 0.01));
      expect(rect.top, moreOrLessEquals(g.lensStart(0), epsilon: 0.01));
    });

    test('an out-of-range position still lands inside the bar', () {
      final g = VerticalDockGeometry.at(0.62, 4);
      for (final position in <double>[-3, 99]) {
        final rect = verticalLensRect(
            geometry: g, position: position, stretch: 0, jelly: 0);
        expect(rect.top, greaterThanOrEqualTo(-0.01));
        expect(rect.bottom, lessThanOrEqualTo(g.barLength + 0.01));
      }
    });
  });

  test('extreme item counts stay inside sensible bounds', () {
    for (final count in <int>[2, 3, 6, 8]) {
      for (final t in <double>[1.0, 0.62]) {
        final g = VerticalDockGeometry.at(t, count);
        expect(g.barLength, greaterThan(0));
        expect(g.lensStart(0), greaterThanOrEqualTo(0));
        expect(g.lensStart(count - 1) + g.lensExtent,
            lessThanOrEqualTo(g.barLength + 0.001));
        final rect = verticalLensRect(
            geometry: g, position: count - 1, stretch: 0, jelly: 0);
        expect(rect.bottom, lessThanOrEqualTo(g.barLength + 0.01));
      }
    }
  });
}
