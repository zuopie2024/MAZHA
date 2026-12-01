import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/ui/favorites/favorites_entry.dart';
import 'package:m3_catvod/ui/favorites/favorites_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P10 第四片：收藏页与「我的 → 收藏」入口。
///
/// 只验证三件能被证伪的事实：
/// 1) 没有收藏时给空态，不假装有内容；
/// 2) 有条目时按最近收藏排序、标题带真实条数、站点与日期可见；
/// 3) 移除走 store（写墓碑那条路径），列表随之消失。
///
/// 数据直接预置进 SharedPreferences（`favorites.v1`）：`toggle` 的 `updatedAt`
/// 只能取当前时间，widget 测试的 fake async 里用 `Future.delayed` 拉开时间差
/// 会永久挂起，所以改成写盘 → `load()` 的真实路径。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> row({
    required String siteKey,
    required String vodId,
    required String vodName,
    required int updatedAt,
  }) => <String, Object?>{
    'identity': 'favorite:csp:$siteKey:$vodId',
    'siteKey': siteKey,
    'vodId': vodId,
    'vodName': vodName,
    'vodPic': '',
    'sourceKey': '',
    'origin': '',
    'subscriptionId': '',
    'createdAt': updatedAt,
    'updatedAt': updatedAt,
    'rev': 0,
  };

  Future<ProviderContainer> seeded(List<Map<String, Object?>> rows) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'favorites.v1': jsonEncode(rows),
    });
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(favoritesProvider.notifier).load();
    return container;
  }

  Future<void> pumpView(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FavoritesView()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('空收藏时显示空态，不显示条数', (WidgetTester tester) async {
    final ProviderContainer container = await seeded(<Map<String, Object?>>[]);
    await pumpView(tester, container);

    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.textContaining('已收藏'), findsNothing);
    expect(find.text('收藏 · 0'), findsOneWidget);
  });

  testWidgets('有条目时标题带真实条数，并按最近收藏排序', (WidgetTester tester) async {
    final ProviderContainer container = await seeded(<Map<String, Object?>>[
      row(siteKey: 'csp_A', vodId: '1', vodName: '旧片', updatedAt: 1000),
      row(siteKey: 'csp_B', vodId: '2', vodName: '新片', updatedAt: 9000),
    ]);
    await pumpView(tester, container);

    expect(find.text('收藏 · 2'), findsOneWidget);
    expect(find.text('新片'), findsOneWidget);
    expect(find.text('旧片'), findsOneWidget);
    expect(find.text('csp_B'), findsOneWidget);
    expect(find.textContaining('收藏于 '), findsWidgets);
    final double newest = tester.getTopLeft(find.text('新片')).dy;
    final double older = tester.getTopLeft(find.text('旧片')).dy;
    expect(newest < older, isTrue);
  });

  testWidgets('点取消收藏后条目从列表消失', (WidgetTester tester) async {
    final ProviderContainer container = await seeded(<Map<String, Object?>>[
      row(siteKey: 'csp_A', vodId: '1', vodName: '要被取消的片', updatedAt: 1000),
    ]);
    await pumpView(tester, container);
    expect(find.text('要被取消的片'), findsOneWidget);

    await tester.tap(find.byTooltip('取消收藏'));
    await tester.pumpAndSettle();

    expect(find.text('要被取消的片'), findsNothing);
    expect(find.text('收藏 · 0'), findsOneWidget);
    expect(container.read(favoritesProvider), isEmpty);
  });

  testWidgets('入口行显示真实收藏数', (WidgetTester tester) async {
    final ProviderContainer container = await seeded(<Map<String, Object?>>[
      row(siteKey: 'csp_A', vodId: '1', vodName: '片一', updatedAt: 1000),
      row(siteKey: 'csp_A', vodId: '2', vodName: '片二', updatedAt: 2000),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: FavoritesEntry())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('已收藏 2 部 · 点开回看'), findsOneWidget);
  });
}
