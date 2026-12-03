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
          width: geometry.thickness,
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
      final barRect = tester.getRect(find.byType(FloatingNavigationBar));
      expect(bar.height, moreOrLessEquals(g.barLength, epsilon: 1.5),
          reason: 'bar height must equal geometry.barLength');
      expect(bar.width, greaterThan(0));

      final icons = find.byType(GlyphIcon);
      expect(icons, findsNWidgets(_dests.length));

      for (var i = 0; i < _dests.length; i++) {
        final size = tester.getSize(icons.at(i));
        expect(size.width, moreOrLessEquals(g.iconSize, epsilon: 1.5),
            reason: 'icon $i keeps layout == paint size');
        expect(size.width, greaterThan(0));
        expect(tester.getCenter(icons.at(i)).dx,
            moreOrLessEquals(tester.getCenter(icons.at(0)).dx, epsilon: 0.5),
            reason: 'icon $i must share one column with the others');
      }

      final c0 = tester.getCenter(icons.at(0)).dy;
      final c1 = tester.getCenter(icons.at(1)).dy;
      final step = g.itemExtent + g.itemSpacing;
      expect(c1 - c0, moreOrLessEquals(step, epsilon: 2.0),
          reason: 'slot pitch must follow the geometry');

      final slots = tester
          .widgetList<SizedBox>(find.byType(SizedBox))
          .where((box) => box.height != null)
          .where((box) => (box.height! - g.itemExtent).abs() < 0.01)
          .length;
      expect(slots, _dests.length,
          reason: 'hit area height must equal the drawn item extent');

      final labels = find.text('首页');
      if (g.labelExtent <= 0) {
        // 收起档本来就不画文字（`labelsVisible: geometry.labelExtent > 0`），
        // 用 `getSize` 找 0 个 widget 会抛 "No element"——这里断言「根本没有」才对。
        expect(labels, findsNothing);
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
      expect(g.thickness, greaterThan(36));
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

      test('the pill keeps a wall gutter (t=$t)', () {
        final edgeGutter = (g.thickness - g.lensThickness) / 2;
        expect(edgeGutter, greaterThanOrEqualTo(2.9),
            reason: 'lens must keep a gutter to both edges');
        expect(g.lensThickness, lessThan(g.thickness));
      });

      test('the icon never touches the pill (t=$t)', () {
        final inner = (g.lensThickness - g.iconSize) / 2;
        expect(inner, greaterThanOrEqualTo(5.9),
            reason: 'the lens wraps the icon on every side');
      });

      test('the lens wraps its slot, not a sticker inside it (t=$t)', () {
        expect(g.lensExtent, greaterThanOrEqualTo(g.itemExtent));
        expect(g.lensThickness, greaterThan(g.iconSize * 1.5),
            reason: 'the lens must read as a liquid area around the icon');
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
      expect(collapsed.barLength, greaterThan(collapsed.iconSize * 3.4));
      expect(collapsed.thickness, lessThan(expanded.thickness));
      expect(collapsed.lensExtent, lessThan(expanded.lensExtent));
      expect(expanded.thickness / expanded.barLength, lessThan(0.25));
      expect(collapsed.thickness / collapsed.barLength, lessThan(0.4));
    });
  });

  group('inner and outer capsules share one centre line', () {
    for (final t in <double>[1.0, 0.8, 0.62]) {
      final g = VerticalDockGeometry.at(t, 4);

      test('cross axis at t=$t', () {
        final rect = verticalLensRect(
            geometry: g, position: 0, stretch: 0, jelly: 0);
        expect(rect.center.dx, moreOrLessEquals(g.thickness / 2, epsilon: 0.01),
            reason: 'the lens must sit on the capsule centre line');
        expect(g.thickness - rect.right,
            moreOrLessEquals(rect.left, epsilon: 0.01),
            reason: 'equal gutters on both walls');
      });

      test('along axis at t=$t', () {
        for (var i = 0; i < g.count; i++) {
          final rect = verticalLensRect(
              geometry: g, position: i.toDouble(), stretch: 0, jelly: 0);
          final slotCentre = g.itemStart(i) + g.itemExtent / 2;
          expect(rect.center.dy, moreOrLessEquals(slotCentre, epsilon: 0.01),
              reason: 'lens centre must match icon centre at slot $i');
        }
      });
    }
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
      final a =
          verticalLensRect(geometry: g, position: 0, stretch: 0, jelly: 0);
      final mid =
          verticalLensRect(geometry: g, position: 0.5, stretch: 0, jelly: 0);
      final b =
          verticalLensRect(geometry: g, position: 1, stretch: 0, jelly: 0);
      expect(mid.top, greaterThan(a.top + 1));
      expect(mid.top, lessThan(b.top - 1));
      expect(mid.top, moreOrLessEquals((a.top + b.top) / 2, epsilon: 0.5),
          reason: 'the pill rides the spring, so halfway is halfway');
    });

    test('elastic feedback is bounded, never a blow-up', () {
      final g = VerticalDockGeometry.at(0.62, 4);
      for (final stretch in <double>[-5, -1, 0, 0.5, 1, 5, 40]) {
        final rect = verticalLensRect(
            geometry: g, position: 0, stretch: stretch, jelly: 0);
        expect(rect.height, lessThanOrEqualTo(g.lensExtent * 1.201));
        expect(rect.height, greaterThanOrEqualTo(g.lensExtent * 0.799));
        expect(rect.width, lessThanOrEqualTo(g.thickness + 0.01));
        expect(rect.width, greaterThanOrEqualTo(24));
      }
    });

    test('press lift swells the blob past its resting box', () {
      final g = VerticalDockGeometry.at(1.0, 4);
      final rest =
          verticalLensRect(geometry: g, position: 1, stretch: 0, jelly: 0);
      final swelled = verticalLensRect(
          geometry: g, position: 1, stretch: 0, jelly: 0, lift: 1);
      expect(swelled.height, greaterThan(rest.height + 10),
          reason: 'the press has to be visible, not a nuance');
      // 横向只能长到「胶囊内壁留 2px」为止（`verticalLensRect` 里 cross 的上界是
      // `geometry.thickness - 2`）。t=1.0 时 58 → 64 正好顶到上界，所以这里是 >= 而不是 >。
      expect(swelled.width, greaterThanOrEqualTo(rest.width + 6));
      // ... but never wider than the capsule it lives in.
      expect(swelled.width, lessThanOrEqualTo(g.thickness + 0.01));
    });

    test('jelly stretches along the bar and squashes across it', () {
      final g = VerticalDockGeometry.at(1.0, 4);
      final rest =
          verticalLensRect(geometry: g, position: 1, stretch: 0, jelly: 0);
      final moving =
          verticalLensRect(geometry: g, position: 1, stretch: 0.2, jelly: 1);
      expect(moving.height, greaterThan(rest.height + 5));
      expect(moving.width, lessThan(rest.width));
    });

    test('settled springs return the base geometry', () {
      final g = VerticalDockGeometry.at(1.0, 4);
      final settled = verticalLensRect(
          geometry: g, position: 2, stretch: 0, jelly: 0, lift: 0);
      expect(settled.width, moreOrLessEquals(g.lensThickness, epsilon: 0.01));
      expect(settled.height, moreOrLessEquals(g.lensExtent, epsilon: 0.01));
      expect(settled.top, moreOrLessEquals(g.lensStart(2), epsilon: 0.01));
    });

    test('jelly still moves the lens', () {
      final g = VerticalDockGeometry.at(1.0, 4);
      final rest =
          verticalLensRect(geometry: g, position: 1, stretch: 0, jelly: 0);
      final pushed =
          verticalLensRect(geometry: g, position: 1, stretch: 0, jelly: 1.5);
      expect(pushed.top, greaterThan(rest.top));
      expect(pushed.top - rest.top, lessThanOrEqualTo(3.01),
          reason: 'jelly is a nuance, not a jump');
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
        expect(rect.center.dx, moreOrLessEquals(g.thickness / 2, epsilon: 0.01));
      }
    }
  });
}
