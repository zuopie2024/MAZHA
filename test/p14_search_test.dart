import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/ui_localizations.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/ui/search/search_filters.dart';
import 'package:m3_catvod/ui/search/search_view.dart';

const TvBoxSite _siteA = TvBoxSite(
  key: 'siteA',
  name: 'Site A',
  type: 3,
  api: 'fixture-a',
  searchable: 1,
);

const TvBoxSite _siteB = TvBoxSite(
  key: 'siteB',
  name: 'Site B',
  type: 3,
  api: 'fixture-b',
  searchable: 1,
);

typedef _SessionBuilder = SearchSession Function(String keyword);

AggregateHit _hit(
  TvBoxSite site,
  String id,
  String title, {
  String year = '',
  String type = '',
  String remarks = '',
}) {
  return AggregateHit(
    site: site,
    vod: Vod(
      vodId: id,
      vodName: title,
      vodYear: year,
      typeName: type,
      vodRemarks: remarks,
    ),
    configVersion: 'test-version',
  );
}

List<AggregateHit> _fixtureHits() {
  return <AggregateHit>[
    _hit(_siteA, 'movie-a', '电影甲', year: '2024', type: '动作片', remarks: '备注电影甲'),
    _hit(_siteA, 'tv-a', '剧集乙', year: '2025', type: '国产剧', remarks: '备注剧集乙'),
    _hit(
      _siteA,
      'anime-a',
      '动漫丙',
      year: '2024',
      type: '日本动漫',
      remarks: '备注动漫丙',
    ),
    _hit(_siteB, 'movie-b', '电影甲', year: '2024', type: '动作片', remarks: '备注电影甲'),
    _hit(_siteB, 'movie-e', '电影戊', year: '2025', type: '科幻片', remarks: '备注电影戊'),
    _hit(_siteB, 'other-f', '其他己', year: '2022', type: '', remarks: '备注其他己'),
  ];
}

SearchSession _session(
  String keyword, {
  bool done = true,
  List<AggregateHit>? hits,
  List<SourceSearchState>? sources,
}) {
  return SearchSession(
    sessionId: 1,
    keyword: keyword,
    configVersion: 'test-version',
    sources:
        sources ??
        const <SourceSearchState>[
          SourceSearchState(
            sourceKey: 'siteA',
            sourceName: 'Site A',
            status: SourceSearchStatus.hasResults,
            resultCount: 3,
          ),
          SourceSearchState(
            sourceKey: 'siteB',
            sourceName: 'Site B',
            status: SourceSearchStatus.hasResults,
            resultCount: 3,
          ),
        ],
    hits: hits ?? _fixtureHits(),
    done: done,
    elapsedMs: 12,
  );
}

Vod _probeVod() {
  return const Vod(
    vodId: 'probe-1',
    vodName: '电影戊',
    vodYear: '2025',
    typeName: '科幻片',
    vodRemarks: '备注电影戊',
    vodPlayFrom: '线路A',
    vodPlayUrl: '第1集\$https://cdn.invalid/a1.m3u8',
  );
}

Widget _localizedApp(Widget home) {
  return MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: AppStrings.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppStrings.delegate,
      M3UiLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: home,
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 30));
  await tester.pump(const Duration(milliseconds: 150));
}

Future<ProviderContainer> _pumpSearch(
  WidgetTester tester, {
  Map<String, Object> initialPrefs = const <String, Object>{},
  bool resetPrefs = true,
  String? intent,
  Size size = const Size(700, 800),
  _SessionBuilder? sessionBuilder,
  void Function(String keyword)? onRequest,
  bool error = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  if (resetPrefs) {
    SharedPreferences.setMockInitialValues(initialPrefs);
  }
  final ProviderContainer container = ProviderContainer(
    overrides: [
      subscriptionProvider.overrideWith(
        (Ref ref) async =>
            const TvBoxConfig(sites: <TvBoxSite>[_siteA, _siteB]),
      ),
      searchableSitesProvider.overrideWith(
        (Ref ref) => const <TvBoxSite>[_siteA, _siteB],
      ),
      homeContentProvider.overrideWith(
        (Ref ref, String siteKey) async => const HomeContent(),
      ),
      configVersionProvider.overrideWithValue('test-version'),
      searchSessionProvider.overrideWith((Ref ref, String keyword) {
        onRequest?.call(keyword);
        if (error) {
          return Stream<SearchSession>.error(StateError('fixture failure'));
        }
        return Stream<SearchSession>.value(
          (sessionBuilder ?? _session)(keyword),
        );
      }),
      detailProvider.overrideWith((Ref ref, DetailQuery query) async {
        return _probeVod();
      }),
      tmdbInfoProvider.overrideWith((Ref ref, Object? query) async => null),
      tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
    ],
  );
  addTearDown(container.dispose);
  await container.read(playbackSettingsProvider.notifier).load();
  if (intent != null && intent.isNotEmpty) {
    container.read(searchIntentProvider.notifier).request(intent);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: _localizedApp(const Scaffold(body: SearchView())),
    ),
  );
  await _settle(tester);
  return container;
}

Future<void> _tapScope(WidgetTester tester, String label) async {
  final Finder finder = find.descendant(
    of: find.byKey(const ValueKey('search-scope-filter')),
    matching: find.text(label),
  );
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _tapSource(WidgetTester tester, String label) async {
  final Finder finder = find.descendant(
    of: find.byKey(const ValueKey('search-source-filter')),
    matching: find.text(label),
  );
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SearchScope 按类型桶匹配并安全回退', () {
    expect(SearchScope.all.matches(''), isTrue);
    expect(SearchScope.all.matches('动作片'), isTrue);
    expect(SearchScope.movie.matches('动作片'), isTrue);
    expect(SearchScope.movie.matches('纪录片'), isTrue);
    expect(SearchScope.movie.matches('国产剧'), isFalse);
    expect(SearchScope.tv.matches('国产剧'), isTrue);
    expect(SearchScope.tv.matches('美剧'), isTrue);
    expect(SearchScope.anime.matches('日本动漫'), isTrue);
    expect(SearchScope.variety.matches('综艺'), isTrue);
    expect(SearchScope.variety.matches('真人秀'), isTrue);
    expect(SearchScope.other.matches(''), isTrue);
    expect(SearchScope.other.matches('儿童'), isTrue);
    expect(SearchScope.other.matches('动作片'), isFalse);
    expect(SearchScope.fromValue('tv'), SearchScope.tv);
    expect(SearchScope.fromValue('anime'), SearchScope.anime);
    expect(SearchScope.fromValue('unknown-value'), SearchScope.all);
    expect(SearchScope.fromValue(null), SearchScope.all);
  });

  testWidgets('范围筛选、站源筛选和空筛选可清除', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(tester, intent: 'x', size: const Size(700, 800));
      expect(find.text('筛选'), findsOneWidget);
      expect(
        find.bySemanticsLabel('电影甲 · 2024 · Site A / Site B · 2 源'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('剧集乙 · 2025 · Site A'), findsOneWidget);
      expect(find.bySemanticsLabel('其他己 · 2022 · Site B'), findsOneWidget);
      expect(find.bySemanticsLabel('Site A，3 条结果'), findsOneWidget);
      expect(find.bySemanticsLabel('Site B，3 条结果'), findsOneWidget);

      await _tapScope(tester, '电影');
      expect(
        find.bySemanticsLabel('电影甲 · 2024 · Site A / Site B · 2 源'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('电影戊 · 2025 · Site B'), findsOneWidget);
      expect(find.bySemanticsLabel('剧集乙 · 2025 · Site A'), findsNothing);
      expect(find.bySemanticsLabel('动漫丙 · 2024 · Site A'), findsNothing);
      expect(find.bySemanticsLabel('Site A，1 条结果'), findsOneWidget);
      expect(find.bySemanticsLabel('Site B，2 条结果'), findsOneWidget);

      await _tapSource(tester, 'Site B');
      expect(find.bySemanticsLabel('电影甲 · 备注电影甲 · 2 源'), findsOneWidget);
      expect(find.bySemanticsLabel('电影戊 · 备注电影戊'), findsOneWidget);
      expect(find.bySemanticsLabel('剧集乙 · 2025 · Site A'), findsNothing);
      expect(
        find.bySemanticsLabel('电影甲 · 2024 · Site A / Site B · 2 源'),
        findsNothing,
      );

      await _tapScope(tester, '综艺');
      expect(find.text('当前筛选下没有结果'), findsOneWidget);
      expect(find.text('清除筛选'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-source-filter')), findsNothing);

      await tester.tap(find.text('清除筛选'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('当前筛选下没有结果'), findsNothing);
      expect(
        find.bySemanticsLabel('电影甲 · 2024 · Site A / Site B · 2 源'),
        findsOneWidget,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('范围和站源写入偏好并在新页面恢复', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    try {
      await _pumpSearch(
        tester,
        intent: 'x',
        initialPrefs: <String, Object>{
          'search_history': <String>['旧词'],
          'search_scope': 'tv',
          'search_active_site': 'siteA',
        },
        size: const Size(700, 800),
      );
      expect(find.bySemanticsLabel('剧集乙 · 备注剧集乙'), findsOneWidget);
      expect(find.text('电影甲'), findsNothing);

      await _tapScope(tester, '电影');
      expect(find.bySemanticsLabel('电影甲 · 备注电影甲 · 2 源'), findsOneWidget);
      await _tapSource(tester, 'Site B');
      expect(find.bySemanticsLabel('电影戊 · 备注电影戊'), findsOneWidget);
      expect(find.bySemanticsLabel('电影甲 · 备注电影甲 · 2 源'), findsOneWidget);

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('search_scope'), 'movie');
      expect(prefs.getString('search_active_site'), 'siteB');
      expect(prefs.getStringList('search_history')?.first, 'x');
      expect(prefs.getStringList('search_history'), contains('旧词'));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await _pumpSearch(
        tester,
        intent: 'x',
        resetPrefs: false,
        size: const Size(700, 800),
      );
      expect(find.bySemanticsLabel('电影甲 · 备注电影甲 · 2 源'), findsOneWidget);
      expect(find.bySemanticsLabel('电影戊 · 备注电影戊'), findsOneWidget);
      expect(find.text('剧集乙'), findsNothing);
      expect(find.text('电影甲'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('250ms 防抖只查询最后一次输入，清空后不再请求', (WidgetTester tester) async {
    final List<String> requests = <String>[];
    await _pumpSearch(
      tester,
      initialPrefs: <String, Object>{
        'search_history': <String>['旧词'],
      },
      onRequest: requests.add,
    );
    final Finder input = find.byKey(const ValueKey('search-input'));

    await tester.enterText(input, 'mat');
    await tester.pump(const Duration(milliseconds: 200));
    expect(requests, isEmpty);

    await tester.enterText(input, 'matrix');
    await tester.pump(const Duration(milliseconds: 200));
    expect(requests, isEmpty);

    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(requests, <String>['matrix']);

    // 防抖只负责预览查询；显式提交才会写入搜索历史。
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    var prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('search_history')?.first, 'matrix');

    await tester.enterText(input, 'abc');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('search-clear')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(requests, <String>['matrix']);

    prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('search_history')?.first, 'matrix');
  });

  testWidgets('加载、无结果与错误状态都给出明确的界面反馈', (WidgetTester tester) async {
    await _pumpSearch(
      tester,
      intent: 'x',
      sessionBuilder: (String keyword) => _session(
        keyword,
        done: false,
        hits: const <AggregateHit>[],
        sources: const <SourceSearchState>[
          SourceSearchState(
            sourceKey: 'siteA',
            sourceName: 'Site A',
            status: SourceSearchStatus.searching,
          ),
          SourceSearchState(
            sourceKey: 'siteB',
            sourceName: 'Site B',
            status: SourceSearchStatus.searching,
          ),
        ],
      ),
    );
    expect(find.textContaining('正在'), findsOneWidget);
    expect(find.textContaining('「x」'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-skeleton-grid')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await _pumpSearch(
      tester,
      intent: 'x',
      sessionBuilder: (String keyword) => _session(
        keyword,
        hits: const <AggregateHit>[],
        sources: const <SourceSearchState>[
          SourceSearchState(
            sourceKey: 'siteA',
            sourceName: 'Site A',
            status: SourceSearchStatus.empty,
          ),
          SourceSearchState(
            sourceKey: 'siteB',
            sourceName: 'Site B',
            status: SourceSearchStatus.empty,
          ),
        ],
      ),
    );
    expect(find.text('没有结果'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-scope-filter')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await _pumpSearch(tester, intent: 'x', error: true);
    expect(find.text('搜索失败'), findsOneWidget);
    expect(find.text('重新搜索'), findsOneWidget);
  });

  testWidgets('窄屏和宽屏排版都不溢出', (WidgetTester tester) async {
    await _pumpSearch(tester, intent: 'x', size: const Size(360, 640));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('search-scope-filter')), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);

    tester.view.physicalSize = const Size(1024, 700);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    expect(find.byType(GridView), findsOneWidget);
  });

  testWidgets('结果海报在手机宽度为 3 列、展开宽度为 5 列', (WidgetTester tester) async {
    await _pumpSearch(tester, intent: 'x', size: const Size(368, 900));
    final double phoneFirst = tester.getTopLeft(find.text('电影甲')).dy;
    final double phoneFifth = tester.getTopLeft(find.text('电影戊')).dy;
    expect(phoneFifth, greaterThan(phoneFirst + 50));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await _pumpSearch(tester, intent: 'x', size: const Size(707, 900));
    final double unfoldedFirst = tester.getTopLeft(find.text('电影甲')).dy;
    final double unfoldedFifth = tester.getTopLeft(find.text('电影戊')).dy;
    expect((unfoldedFifth - unfoldedFirst).abs(), lessThan(20));
  });

  testWidgets('从搜索打开统一详情并返回后保留输入、范围和站源', (WidgetTester tester) async {
    await _pumpSearch(tester, intent: 'x', size: const Size(700, 800));
    await _tapScope(tester, '电影');
    await _tapSource(tester, 'Site B');
    expect(find.text('电影戊'), findsOneWidget);

    await tester.tap(find.text('电影戊'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(UnifiedDetailView), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));

    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.pop();
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );

    expect(find.byType(UnifiedDetailView), findsNothing);
    final Finder input = find.byKey(const ValueKey('search-input'));
    expect(input, findsOneWidget);
    final TextField field = tester.widget<TextField>(input);
    expect(field.controller?.text, 'x');
    expect(find.text('电影戊'), findsOneWidget);
    expect(find.text('电影甲'), findsOneWidget);
    expect(find.text('剧集乙'), findsNothing);
  });
}
