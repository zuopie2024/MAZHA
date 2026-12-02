import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/ui/watchlist/watchlist_entry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的 → 追剧」那行的三种状态：
/// 还没读盘 ≠ 一部都没关注 ≠ 有 N 部。第一种以前会被显示成第二种。
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Map<String, Object> prefs = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final ProviderContainer container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: WatchlistEntry())),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('读盘完成前显示「正在读取」，不谎报 0 部', (WidgetTester tester) async {
    await _pump(tester, prefs: <String, Object>{
      WatchlistStore.storeKey: jsonEncode(<Object>[
        <String, Object>{'tmdbId': 1399, 'title': '指环王', 'followedAt': 1},
      ]),
    });

    expect(find.text('正在读取追剧列表…'), findsOneWidget);
    expect(find.text('关注后看 TMDB 官方播出'), findsNothing);
  });

  testWidgets('读完之后有 1 部就写「已关注 1 部」', (WidgetTester tester) async {
    final ProviderContainer container = await _pump(tester, prefs: <String, Object>{
      WatchlistStore.storeKey: jsonEncode(<Object>[
        <String, Object>{'tmdbId': 1399, 'title': '指环王', 'followedAt': 1},
      ]),
    });

    await container.read(watchlistStoreProvider.notifier).load();
    await tester.pumpAndSettle();

    expect(container.read(watchlistLoadedProvider), isTrue);
    expect(find.text('已关注 1 部 · 官方播出日期'), findsOneWidget);
  });

  testWidgets('读完之后确实没有才写空态文案', (WidgetTester tester) async {
    final ProviderContainer container = await _pump(tester);

    await container.read(watchlistStoreProvider.notifier).load();
    await tester.pumpAndSettle();

    expect(container.read(watchlistLoadedProvider), isTrue);
    expect(find.text('关注后看 TMDB 官方播出'), findsOneWidget);
    expect(find.text('正在读取追剧列表…'), findsNothing);
  });
}
