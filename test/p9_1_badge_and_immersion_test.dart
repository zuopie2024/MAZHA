import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';import 'package:m3_catvod/ui/expressive/expressive_badge.dart';

/// P9.1-F：海报标注 / 数量角标 / 点播源顶部沉浸。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 直接给 `ColorScheme.dark()` / `ColorScheme.light()`：vendor 的
  /// `ColorScheme.fromSeed` 在这两版上不跟着 brightness 走，绕开它才测得准。
  Widget host(Widget child, {Brightness brightness = Brightness.dark}) {
    final ColorScheme cs = brightness == Brightness.dark
        ? const ColorScheme.dark()
        : const ColorScheme.light();
    return MaterialApp(
      theme: ThemeData(colorScheme: cs),
      home: Scaffold(body: Center(child: child)),
    );
  }

  group('F1 海报更新标注', () {
    test('inverse 档在深浅主题下都翻转，且字/底对比度足够', () {
      double contrast(Color a, Color b) {
        final double l1 = a.computeLuminance();
        final double l2 = b.computeLuminance();
        return l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05);
      }

      for (final ExpressiveBadgeTone tone in ExpressiveBadgeTone.values) {
        final (Color dbg, Color dfg) = expressiveBadgeColors(
          const ColorScheme.dark(),
          tone,
        );
        final (Color lbg, Color lfg) = expressiveBadgeColors(
          const ColorScheme.light(),
          tone,
        );
        expect(
          contrast(dfg, dbg),
          greaterThanOrEqualTo(4.5),
          reason: '${tone.name} 暗色对比度不足（\$dfg on \$dbg）',
        );
        expect(
          contrast(lfg, lbg),
          greaterThanOrEqualTo(4.5),
          reason: '${tone.name} 亮色对比度不足（\$lfg on \$lbg）',
        );
        // 深浅主题必须给出不同的字色（随主题翻转，而不是写死一种）
        expect(dfg, isNot(lfg), reason: '\${tone.name} 没有跟随主题翻转');
      }
    });

    testWidgets('角标实际用的是同一组语义色', (tester) async {
      await tester.pumpWidget(
        host(
          const ExpressiveBadge(
            label: '更新至第16集',
            tone: ExpressiveBadgeTone.inverse,
          ),
        ),
      );
      final Text text = tester.widget(find.text('更新至第16集'));
      final DecoratedBox box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(ExpressiveBadge),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final ColorScheme cs = Theme.of(
        tester.element(find.byType(ExpressiveBadge)),
      ).colorScheme;
      final (Color bg, Color fg) = expressiveBadgeColors(
        cs,
        ExpressiveBadgeTone.inverse,
      );
      expect(text.style?.color, fg);
      expect((box.decoration as ShapeDecoration).color, bg);
      expect(tester.getSize(find.byType(ExpressiveBadge)).height, lessThan(24));
    });

    testWidgets('长文案被省略而不是把海报撑爆', (tester) async {
      await tester.pumpWidget(
        host(
          const ExpressiveBadge(
            label: '更新至第1234集全集合集高清',
            tone: ExpressiveBadgeTone.inverse,
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(ExpressiveBadge)).width,
        lessThanOrEqualTo(104),
      );
    });

    test('海报角标不再用 scrim 黑遮罩一刀切', () {
      final String home = File('lib/ui/home/home_view.dart').readAsStringSync();
      expect(home.contains('ExpressiveBadge('), isTrue);
      expect(
        home.contains('scrim.opacity60'),
        isFalse,
        reason: 'F1：更新标注不能用 60% 黑遮罩，深浅主题下必有一半读不出来',
      );
    });
  });

  group('F2 数量角标', () {
    testWidgets('0 / 一位 / 两位一样高，宽度按位增长', (tester) async {
      final Map<int, Size> sizes = <int, Size>{};
      for (final int n in <int>[0, 7, 12, 128]) {
        await tester.pumpWidget(host(ExpressiveCountBadge(count: n)));
        sizes[n] = tester.getSize(find.byType(ExpressiveCountBadge));
      }
      final double h = sizes[0]!.height;
      for (final Size s in sizes.values) {
        expect(s.height, h, reason: '数字变化不能让行高跳动');
      }
      expect(sizes[0]!.width, lessThanOrEqualTo(sizes[7]!.width));
      expect(sizes[7]!.width, lessThanOrEqualTo(sizes[12]!.width));
      expect(sizes[12]!.width, lessThanOrEqualTo(sizes[128]!.width));
      // 最小盒保证「0」不会缩成一个点，点击区域仍由 chip 提供
      expect(sizes[0]!.width, greaterThanOrEqualTo(18));
    });

    testWidgets('超过上限显示 999+', (tester) async {
      await tester.pumpWidget(host(const ExpressiveCountBadge(count: 1200)));
      expect(find.text('999+'), findsOneWidget);
    });

    testWidgets('数字用等宽字形，变化时不会左右抖', (tester) async {
      await tester.pumpWidget(host(const ExpressiveCountBadge(count: 8)));
      final Text text = tester.widget(find.text('8'));
      expect(
        text.style?.fontFeatures?.contains(const FontFeature.tabularFigures()),
        isTrue,
      );
    });

    test('搜索页的站源数字已经是角标而不是裸 Text', () {
      final String search = File('lib/ui/search/search_view.dart')
          .readAsStringSync();
      final DartCodeView searchView =
          DartCodeView.parse('search_view.dart', search);
      expect(searchView.calls('ExpressiveCountBadge'), isNotEmpty);
      expect(
        search.contains(
          "Container(\n                  padding: const EdgeInsets.symmetric(\n                    horizontal: 5,",
        ),
        isFalse,
        reason: 'F2：手拼的 Container 角标应已换成组件',
      );
    });
  });

  group('E1 补充：与 F 同文件的两个列表页', () {
    test('home / search 的末尾也只走 shellTailGap', () {
      for (final String path in <String>[
        'lib/ui/home/home_view.dart',
        'lib/ui/search/search_view.dart',
      ]) {
        final String src = File(path).readAsStringSync();
        expect(src.contains('shellTailGap('), isTrue, reason: path);
        expect(src.contains('+ context.bottomInset'), isFalse, reason: path);
      }
    });
  });

  group('F3 点播源顶部沉浸', () {
    test('分类页顶部改沉浸式 sliver，不再用 Material AppBar', () {
      final String home = File('lib/ui/home/home_view.dart').readAsStringSync();
      expect(home.contains('SliverAppBar('), isTrue);
      expect(
        home.contains('appBar: AppBar(title: Text(widget.title))'),
        isFalse,
        reason: 'F3：Material AppBar 的 scrolledUnderElevation 会压出色带/分隔线',
      );
      expect(home.contains('scrolledUnderElevation: 0'), isTrue);
      expect(home.contains('surfaceTintColor: Colors.transparent'), isTrue);
    });
  });
}
