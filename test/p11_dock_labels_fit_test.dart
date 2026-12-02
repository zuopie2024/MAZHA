import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';

/// P11 窄屏 dock：每格窄到放不下标签时整排都不画标签。
///
/// 现场（折叠外屏 ≈370dp，每格 ~59dp）：原本只有「我的」「发现」两项丢标签，
/// 邻居各留一半，看起来像坏了。改成按 pitch 一刀切：窄就全不画，只留图标，
/// 名称交给 Tooltip / 无障碍读屏。
void main() {
  List<NavigationDockDestination> destinations() => const <NavigationDockDestination>[
    NavigationDockDestination(glyph: AppGlyphs.profiles, label: '我的'),
    NavigationDockDestination(glyph: AppGlyphs.dashboard, label: '点播源'),
    NavigationDockDestination(glyph: AppGlyphs.sparkle, label: '发现'),
    NavigationDockDestination(glyph: AppGlyphs.clock, label: '记录'),
    NavigationDockDestination(glyph: AppGlyphs.search, label: '搜索'),
  ];

  Future<void> pumpDock(WidgetTester tester, double width) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: width,
              height: 120,
              child: NavigationDock(
                destinations: destinations(),
                selectedIndex: 1,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('窄屏（每格 58.7dp）不画标签，只留图标', (WidgetTester tester) async {
    // 370dp 宽 / 5 项 ≈ 58.7dp 一格，落在这个设备的真实读数上。
    await pumpDock(tester, 300); // 300 - 两侧 barPadding 后每格 ~58dp
    for (final String label in <String>['我的', '点播源', '发现', '记录', '搜索']) {
      expect(find.text(label), findsNothing, reason: '窄屏不该再画 "$label"');
    }
  });

  testWidgets('常规宽度（每格 ~140dp）标签全部回来', (WidgetTester tester) async {
    await pumpDock(tester, 707);
    for (final String label in <String>['我的', '点播源', '发现', '记录', '搜索']) {
      expect(find.text(label), findsOneWidget, reason: '常规宽度要画 "$label"');
    }
  });}
