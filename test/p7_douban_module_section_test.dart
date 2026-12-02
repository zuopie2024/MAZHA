import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/providers/douban_providers.dart';
import 'package:m3_catvod/ui/discover/douban_module_section.dart';

/// P7：发现页的豆瓣榜单一栏。
void main() {
  Widget host(List<DoubanHot> items, {ValueChanged<DoubanHot>? onOpen}) {
    return ProviderScope(
      overrides: [
        doubanHotProvider('movie').overrideWith((Ref ref) async => items),
      ],
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: Scaffold(
          body: DoubanModuleSection(
            kind: 'movie',
            titleKey: 'discover.module.doubanMovie',
            onOpen: onOpen ?? (DoubanHot _) {},
          ),
        ),
      ),
    );
  }

  testWidgets('有数据时渲染片名与豆瓣分，并如实标注来源', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(const <DoubanHot>[
        DoubanHot(id: '1', title: '可能的爱', rate: '8.6'),
        DoubanHot(id: '2', title: '峡谷', rate: '8.0'),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('可能的爱'), findsOneWidget);
    expect(find.text('峡谷'), findsOneWidget);
    expect(find.textContaining('8.6'), findsOneWidget);
    expect(find.textContaining('豆瓣'), findsWidgets);
  });

  testWidgets('空表时说明取不到，不编造条目', (WidgetTester tester) async {
    await tester.pumpWidget(host(const <DoubanHot>[]));
    await tester.pumpAndSettle();

    expect(find.textContaining('豆瓣榜单暂时取不到'), findsOneWidget);
    expect(find.text('可能的爱'), findsNothing);
  });

  testWidgets('点一张卡把条目交给调用方', (WidgetTester tester) async {
    DoubanHot? tapped;
    await tester.pumpWidget(
      host(const <DoubanHot>[
        DoubanHot(id: '7', title: '峡谷', rate: '8.0'),
      ], onOpen: (DoubanHot item) => tapped = item),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('峡谷'));
    await tester.pump();

    expect(tapped, isNotNull);
    expect(tapped!.id, '7');
  });
}
