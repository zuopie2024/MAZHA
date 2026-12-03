import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/providers/douban_providers.dart';
import 'package:m3_catvod/ui/discover/douban_module_section.dart';

/// P7：发现页的豆瓣榜单一栏。
void main() {
  Widget host(
    DoubanHotFeed feed, {
    ValueChanged<DoubanHot>? onOpen,
    VoidCallback? onMore,
  }) {
    return ProviderScope(
      overrides: [
        doubanHotProvider('movie').overrideWith((Ref ref) async => feed),
      ],
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: Scaffold(
          body: DoubanModuleSection(
            kind: 'movie',
            titleKey: 'discover.module.doubanMovie',
            onOpen: onOpen ?? (DoubanHot _) {},
            onMore: onMore,
          ),
        ),
      ),
    );
  }

  testWidgets('有数据时渲染片名与豆瓣分，并如实标注来源', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const DoubanHotFeed(
          items: <DoubanHot>[
            DoubanHot(id: '1', title: '可能的爱', rate: '8.6'),
            DoubanHot(id: '2', title: '峡谷', rate: '8.0'),
          ],
          failed: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('可能的爱'), findsOneWidget);
    expect(find.text('峡谷'), findsOneWidget);
    expect(find.textContaining('8.6'), findsOneWidget);
    expect(find.textContaining('豆瓣'), findsWidgets);
  });

  testWidgets('请求失败时说接口不可达，不编造条目', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(const DoubanHotFeed(items: <DoubanHot>[], failed: true)),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('豆瓣榜单暂时取不到'), findsOneWidget);
    expect(find.text('可能的爱'), findsNothing);
  });

  testWidgets('真的没有条目时不说成接口故障', (WidgetTester tester) async {
    await tester.pumpWidget(host(DoubanHotFeed.empty));
    await tester.pumpAndSettle();

    expect(find.textContaining('豆瓣这一栏现在没有条目'), findsOneWidget);
    expect(find.textContaining('取不到'), findsNothing);
  });

  testWidgets('有数据时给出更多入口', (WidgetTester tester) async {
    bool moreTapped = false;
    await tester.pumpWidget(
      host(
        const DoubanHotFeed(
          items: <DoubanHot>[DoubanHot(id: '7', title: '峡谷', rate: '8.0')],
          failed: false,
        ),
        onMore: () => moreTapped = true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('更多'));
    await tester.pump();

    expect(moreTapped, isTrue);
  });

  testWidgets('点一张卡把条目交给调用方', (WidgetTester tester) async {
    DoubanHot? tapped;
    await tester.pumpWidget(
      host(
        const DoubanHotFeed(
          items: <DoubanHot>[DoubanHot(id: '7', title: '峡谷', rate: '8.0')],
          failed: false,
        ),
        onOpen: (DoubanHot item) => tapped = item,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('峡谷'));
    await tester.pump();

    expect(tapped, isNotNull);
    expect(tapped!.id, '7');
  });
}
