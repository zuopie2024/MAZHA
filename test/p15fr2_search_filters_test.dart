import 'dart:async';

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
    _hit(_siteA, 'movie-a', '电影甲', year: '2024', type: '动作片'),
    _hit(_siteA, 'tv-a', '剧集乙', year: '2025', type: '国产剧'),
    _hit(_siteA, 'anime-a', '动漫丙', year: '2024', type: '日本动漫'),
    _hit(_siteB, 'movie-b', '电影甲', year: '2024', type: '动作片'),
    _hit(_siteB, 'movie-e', '电影戊', year: '2025', type: '科幻片'),
    _hit(_siteB, 'other-f', '其他己', year: '2022', type: ''),
    _hit(_siteB, 'old-g', '老片庚', year: '1984', type: '动作片'),
  ];
}

SearchSession _session(String keyword, List<AggregateHit> hits) {
  return SearchSession(
    sessionId: 1,
    keyword: keyword,
    configVersion: 'test-version',
    sources: const <SourceSearchState>[
      SourceSearchState(
        sourceKey: 'siteA',
        sourceName: 'Site A',
        status: SourceSearchStatus.hasResults,
        resultCount: 5,
      ),
      SourceSearchState(
        sourceKey: 'siteB',
        sourceName: 'Site B',
        status: SourceSearchStatus.hasResults,
        resultCount: 3,
      ),
    ],
    hits: hits,
    done: true,
    elapsedMs: 12,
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
  String? intent,
  List<AggregateHit>? hits,
  Size size = const Size(700, 900),
  Stream<SearchSession> Function(Ref ref, String keyword)? sessionStream,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(initialPrefs);
  final List<AggregateHit> fixture = hits ?? _fixtureHits();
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
        if (sessionStream != null) {
          return sessionStream(ref, keyword);
        }
        return Stream<SearchSession>.value(_session(keyword, fixture));
      }),
      detailProvider.overrideWith(
        (Ref ref, DetailQuery query) async =>
            const Vod(vodId: 'movie-e', vodName: '电影戊'),
      ),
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

Future<void> _openMenu(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey<String>(key)));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('本地年份/类型筛选与排序纯函数', () {
    expect(SearchResultFilters.yearOf('2024'), 2024);
    expect(SearchResultFilters.yearOf('2024-05-01'), 2024);
    expect(SearchResultFilters.yearOf('abcd'), isNull);
    expect(SearchResultFilters.yearBucketOf('2025'), SearchYearFilter.y2020s);
    expect(SearchResultFilters.yearBucketOf('2011'), SearchYearFilter.y2010s);
    expect(SearchResultFilters.yearBucketOf('2003'), SearchYearFilter.y2000s);
    expect(SearchResultFilters.yearBucketOf('1995'), SearchYearFilter.y1990s);
    expect(SearchResultFilters.yearBucketOf('1984'), SearchYearFilter.older);
    expect(SearchResultFilters.yearBucketOf(''), isNull);
    expect(SearchYearFilter.fromValue('2010s'), SearchYearFilter.y2010s);
    expect(SearchYearFilter.fromValue('bogus'), SearchYearFilter.any);
    expect(SearchSort.fromValue('sources'), SearchSort.sources);
    expect(SearchSort.fromValue('bogus'), SearchSort.relevance);

    final List<AggregateHit> hits = _fixtureHits();
    expect(SearchResultFilters.genresOf(hits[0]), containsAll(<String>['动作']));
    expect(SearchResultFilters.genresOf(hits[2]), contains('动画'));
    expect(SearchResultFilters.genresOf(hits[5]), isEmpty);
    expect(
      SearchResultFilters.apply(
        hits,
        year: SearchYearFilter.y2020s,
        genre: '动作',
      ).map((hit) => hit.vod.vodName),
      <String>['电影甲', '电影甲'],
    );
    expect(
      SearchResultFilters.apply(hits, year: SearchYearFilter.y2020s).length,
      6,
    );
    expect(
      SearchResultFilters.apply(
        hits,
        year: SearchYearFilter.older,
      ).single.vod.vodName,
      '老片庚',
    );
    expect(
      SearchResultFilters.apply(hits, genre: '科幻').single.vod.vodName,
      '电影戊',
    );
    final List<SearchGenreOption> options = SearchResultFilters.genreOptions(
      hits,
    );
    expect(
      options.map((option) => option.label),
      containsAll(<String>['动作', '动画', '科幻']),
    );
    expect(options.first.label, '动作');
    expect(options.first.count, 3);

    final List<SearchGroup> groups = <SearchGroup>[
      SearchGroup(
        titleKey: 'a',
        title: 'Alpha',
        year: '2020',
        hits: <AggregateHit>[hits[0], hits[1]],
      ),
      SearchGroup(
        titleKey: 'b',
        title: 'Beta',
        year: '2024',
        hits: <AggregateHit>[hits[2]],
      ),
      SearchGroup(
        titleKey: 'c',
        title: 'Gamma',
        year: '',
        hits: <AggregateHit>[hits[3]],
      ),
    ];
    expect(
      SearchResultFilters.sortGroups(
        groups,
        SearchSort.title,
      ).map((group) => group.title),
      <String>['Alpha', 'Beta', 'Gamma'],
    );
    expect(
      SearchResultFilters.sortGroups(
        groups,
        SearchSort.newest,
      ).map((group) => group.title),
      <String>['Beta', 'Alpha', 'Gamma'],
    );
    expect(
      SearchResultFilters.sortGroups(groups, SearchSort.sources).first.title,
      'Alpha',
    );
    expect(
      SearchResultFilters.sortHits(<AggregateHit>[
        hits[3],
        hits[0],
      ], SearchSort.newest).first.vod.vodName,
      '电影甲',
    );
  });

  testWidgets('年份、类型筛选和排序写入偏好并可清空', (WidgetTester tester) async {
    await _pumpSearch(tester, intent: 'x', size: const Size(700, 900));
    expect(find.text('电影甲'), findsOneWidget);
    expect(find.text('老片庚'), findsOneWidget);

    await _openMenu(tester, 'search-year-filter');
    await tester.tap(find.text('2020 年代').last);
    await tester.pumpAndSettle();
    expect(find.text('年份 · 2020 年代'), findsOneWidget);
    expect(find.text('老片庚'), findsNothing);
    expect(find.text('其他己'), findsOneWidget);
    expect(find.text('电影戊'), findsOneWidget);

    await _openMenu(tester, 'search-genre-filter');
    await tester.tap(find.text('科幻').last);
    await tester.pumpAndSettle();
    expect(find.text('类型 · 科幻'), findsOneWidget);
    expect(find.text('电影戊'), findsOneWidget);
    expect(find.text('电影甲'), findsNothing);
    expect(find.text('动漫丙'), findsNothing);

    await _openMenu(tester, 'search-sort-filter');
    await tester.tap(find.text('最新年份').last);
    await tester.pumpAndSettle();
    expect(find.text('排序 · 最新年份'), findsOneWidget);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('search_year'), '2020s');
    expect(prefs.getString('search_genre'), '科幻');
    expect(prefs.getString('search_sort'), 'newest');
    expect(prefs.getString('search_keyword'), 'x');

    await tester.tap(find.byKey(const ValueKey('search-clear-filters')));
    await tester.pumpAndSettle();
    expect(find.text('年份 · 不限'), findsOneWidget);
    expect(find.text('类型 · 全部类型'), findsOneWidget);
    expect(find.text('排序 · 相关度'), findsOneWidget);
    expect(find.text('老片庚'), findsOneWidget);
    expect(find.text('电影甲'), findsOneWidget);
  });

  testWidgets('筛选、排序和关键词在新页面恢复', (WidgetTester tester) async {
    await _pumpSearch(
      tester,
      initialPrefs: <String, Object>{
        'search_keyword': 'x',
        'search_year': '2020s',
        'search_genre': '科幻',
        'search_sort': 'newest',
      },
    );
    expect(find.text('年份 · 2020 年代'), findsOneWidget);
    expect(find.text('类型 · 科幻'), findsOneWidget);
    expect(find.text('排序 · 最新年份'), findsOneWidget);
    expect(find.text('电影戊'), findsOneWidget);
    final TextField field = tester.widget<TextField>(
      find.byKey(const ValueKey('search-input')),
    );
    expect(field.controller?.text, 'x');
  });

  testWidgets('加载更多按页扩展本地结果', (WidgetTester tester) async {
    final List<AggregateHit> many = <AggregateHit>[
      for (int i = 1; i <= 30; i++)
        _hit(_siteA, 'p$i', '作品${i.toString().padLeft(2, '0')}', year: '2024'),
    ];
    await _pumpSearch(
      tester,
      intent: 'x',
      hits: many,
      size: const Size(700, 900),
    );
    expect(find.byKey(const ValueKey('search-load-more')), findsOneWidget);
    expect(find.textContaining('（24/30）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search-load-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-load-more')), findsNothing);
    await tester.drag(find.byType(GridView), const Offset(0, -1600));
    await tester.pumpAndSettle();
    expect(find.text('作品30'), findsOneWidget);
  });

  testWidgets('快速输入只保留最新请求，旧请求被取消', (WidgetTester tester) async {
    final List<String> started = <String>[];
    final List<String> cancelled = <String>[];
    Stream<SearchSession> delayed(Ref ref, String keyword) {
      started.add(keyword);
      final StreamController<SearchSession> controller =
          StreamController<SearchSession>();
      ref.onDispose(() {
        cancelled.add(keyword);
        unawaited(controller.close());
      });
      return controller.stream;
    }

    await _pumpSearch(
      tester,
      sessionStream: delayed,
      size: const Size(700, 900),
    );
    final Finder input = find.byKey(const ValueKey('search-input'));
    await tester.enterText(input, 'mat');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(started, <String>['mat']);

    await tester.enterText(input, 'matrix');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(started, <String>['mat', 'matrix']);
    expect(cancelled, contains('mat'));
  });

  testWidgets('历史记录可逐条删除并持久化', (WidgetTester tester) async {
    await _pumpSearch(
      tester,
      initialPrefs: <String, Object>{
        'search_history': <String>['dune', 'matrix'],
      },
      size: const Size(700, 900),
    );
    expect(find.text('dune'), findsOneWidget);
    expect(find.text('matrix'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('search-history-remove-dune')),
    );
    await tester.pumpAndSettle();

    expect(find.text('dune'), findsNothing);
    expect(find.text('matrix'), findsOneWidget);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('search_history'), <String>['matrix']);
  });
}
