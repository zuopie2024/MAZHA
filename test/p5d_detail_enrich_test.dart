import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// P5d：搜索命中项没有线路时，详情页要自己补一次站源详情。
///
/// 真机现象（APK 2277，JS 站源 `demo_js`）：搜索结果是 `searchContent` 给的条目，
/// 没有 `vod_play_from`，统一详情页直接显示「选集 0」，用户点不动。
/// 修法：`_ensureDetail` 对没有线路的命中项补一次 `detailProvider`。
void main() {
  final TvBoxSite site = TvBoxSite(
    key: 'demo_js',
    name: '自检 JS 源',
    type: 4,
    api: 'http://127.0.0.1:8899/spider.js',
  );

  /// 搜索接口返回的形状：有条目，但**没有任何线路**。
  final Vod bareVod = Vod(vodId: '1001', vodName: '自检片 A', vodRemarks: '自检样本');

  /// 详情接口返回的形状：有线路与选集。
  final Vod richVod = Vod(
    vodId: '1001',
    vodName: '自检片 A',
    vodContent: '本地自检样本，用于验证 JS 站源整链。',
    vodPlayFrom: '自检线路',
    vodPlayUrl: '第1集\$http://127.0.0.1:8899/media/demo.m3u8',
  );

  Widget harness({required List<int> calls}) {
    return ProviderScope(
      overrides: [
        detailProvider.overrideWith((Ref ref, DetailQuery query) async {
          calls.add(1);
          return query.vodId == '1001' ? richVod : null;
        }),
        tmdbInfoProvider.overrideWith((Ref ref, TmdbQuery query) async => null),
        tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
      ],
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: UnifiedDetailView(
          title: '自检片 A',
          year: '',
          hits: <AggregateHit>[AggregateHit(site: site, vod: bareVod)],
        ),
      ),
    );
  }

  testWidgets('没有线路的命中项会补取详情，并把选集显示出来', (WidgetTester tester) async {
    final List<int> calls = <int>[];
    await tester.pumpWidget(harness(calls: calls));
    await tester.pumpAndSettle();
    // 诊断日志有 200ms 去抖定时器，先让它落地，避免 pending timer 报错。
    await tester.pump(const Duration(milliseconds: 300));

    expect(calls.isNotEmpty, isTrue, reason: '没有线路时必须补取一次站源详情');
    // 补到之后页面用的是详情里的线路：主按钮从「搜索片源」变成「播放」。
    expect(find.text('播放'), findsWidgets);
    expect(find.text('搜索片源'), findsNothing);
    expect(find.textContaining('本地自检样本'), findsWidgets);
  });

  testWidgets('补取失败时保持原样，不崩也不造假', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          detailProvider.overrideWith(
            (Ref ref, DetailQuery query) async => null,
          ),
          tmdbInfoProvider.overrideWith(
            (Ref ref, TmdbQuery query) async => null,
          ),
          tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
        ],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: UnifiedDetailView(
            title: '自检片 A',
            year: '',
            hits: <AggregateHit>[AggregateHit(site: site, vod: bareVod)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 诊断日志有 200ms 去抖定时器，先让它落地，避免 pending timer 报错。
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('搜索片源'), findsOneWidget);
  });

  testWidgets('已经带线路的命中项不重复请求详情', (WidgetTester tester) async {
    final List<int> calls = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          detailProvider.overrideWith((Ref ref, DetailQuery query) async {
            calls.add(1);
            return richVod;
          }),
          tmdbInfoProvider.overrideWith(
            (Ref ref, TmdbQuery query) async => null,
          ),
          tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
        ],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: UnifiedDetailView(
            title: '自检片 A',
            year: '',
            hits: <AggregateHit>[AggregateHit(site: site, vod: richVod)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 诊断日志有 200ms 去抖定时器，先让它落地，避免 pending timer 报错。
    await tester.pump(const Duration(milliseconds: 300));

    expect(calls, isEmpty, reason: '命中项本身有线路时不该再补详情');
    expect(find.text('播放'), findsWidgets);
  });
}
