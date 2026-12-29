import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/ui_localizations.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/providers/home_preferences.dart';
import 'package:m3_catvod/ui/home/lumora_home_logic.dart';
import 'package:m3_catvod/ui/home/lumora_home_view.dart';

const TvBoxSite _site = TvBoxSite(
  key: 'fixture-home',
  name: '测试源',
  type: 3,
  api: 'fixture-home',
  searchable: 1,
);

const Vod _action = Vod(
  vodId: 'movie-a',
  vodName: '动作电影',
  vodYear: '2024',
  typeName: '动作片',
  vodTag: '紧张, 经典',
  vodRemarks: '正片',
);

const Vod _drama = Vod(
  vodId: 'tv-a',
  vodName: '城市剧集',
  vodYear: '2025',
  typeName: '国产剧',
  vodTag: '城市',
);

Widget _app(Widget home) {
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

void main() {
  test('心情标签只从真实类型和标签提取，并严格匹配当前筛选', () {
    final List<String> moods = lumoraMoods(const <Vod>[_action, _drama]);
    expect(moods, containsAll(<String>['动作片', '国产剧', '紧张', '经典', '城市']));
    expect(lumoraVodMatchesMood(_action, '动作片'), isTrue);
    expect(lumoraVodMatchesMood(_action, '国产剧'), isFalse);
    expect(lumoraVodMatchesMood(_action, null), isTrue);
    expect(lumoraVodMeta(_action), '正片 · 2024 · 动作片');
  });

  test('首页偏好落盘后重新创建容器仍恢复', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer first = ProviderContainer();
    addTearDown(first.dispose);
    final HomePreferencesNotifier notifier = first.read(
      homePreferencesProvider.notifier,
    );
    await notifier.setLayout(HomeLayout.classic);
    await notifier.setHeroEnabled(false);
    await notifier.setContinueWatchingEnabled(false);
    await notifier.setMoodChipsEnabled(false);
    await notifier.setCategoryRows(2);

    final ProviderContainer second = ProviderContainer();
    addTearDown(second.dispose);
    second.read(homePreferencesProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final HomePreferences restored = second.read(homePreferencesProvider);
    expect(restored.layout, HomeLayout.classic);
    expect(restored.heroEnabled, isFalse);
    expect(restored.continueWatchingEnabled, isFalse);
    expect(restored.moodChipsEnabled, isFalse);
    expect(restored.categoryRows, 2);
  });

  testWidgets('首页用真实源内容渲染 Hero、分类并打开首页设置', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (Ref ref) async => const TvBoxConfig(sites: <TvBoxSite>[_site]),
          ),
          homeContentProvider.overrideWith(
            (Ref ref, String siteKey) async => const HomeContent(
              categories: <VodCategory>[
                VodCategory(typeId: 'movie', typeName: '电影'),
              ],
              list: <Vod>[_action, _drama],
            ),
          ),
          categoryProvider.overrideWith(
            (Ref ref, CategoryQuery query) async => const CategoryContent(
              page: 1,
              pageCount: 1,
              limit: 1,
              total: 2,
              list: <Vod>[_action, _drama],
            ),
          ),
          visibleWatchHistoryProvider.overrideWithValue(const <WatchRecord>[]),
        ],
        child: _app(const Scaffold(body: LumoraHomeView())),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(find.text('MAZHA'), findsOneWidget);
    expect(find.textContaining('测试源'), findsWidgets);
    expect(find.text('动作电影'), findsWidgets);
    expect(find.text('动作片'), findsWidgets);
    expect(find.byKey(const ValueKey('home-hero')), findsOneWidget);

    await tester.tap(find.byTooltip('首页与布局'));
    await tester.pumpAndSettle();
    expect(find.text('首页与布局'), findsWidgets);
    expect(find.text('首页布局'), findsOneWidget);
    expect(find.text('沉浸式（Lumora）'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-hero-switch')));
    await tester.pump(const Duration(milliseconds: 100));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-hero')), findsNothing);
  });

  testWidgets('首页随窗口宽度重排，并在折叠式改尺寸后保留滚动状态', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (Ref ref) async => const TvBoxConfig(sites: <TvBoxSite>[_site]),
          ),
          homeContentProvider.overrideWith(
            (Ref ref, String siteKey) async => const HomeContent(
              categories: <VodCategory>[
                VodCategory(typeId: 'movie', typeName: '电影'),
              ],
              list: <Vod>[_action, _drama],
            ),
          ),
          categoryProvider.overrideWith(
            (Ref ref, CategoryQuery query) async => const CategoryContent(
              page: 1,
              pageCount: 1,
              limit: 2,
              total: 2,
              list: <Vod>[_action, _drama],
            ),
          ),
          visibleWatchHistoryProvider.overrideWithValue(const <WatchRecord>[]),
        ],
        child: _app(const Scaffold(body: LumoraHomeView())),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(tester.takeException(), isNull);
    final Size narrowHero = tester.getSize(
      find.byKey(const ValueKey('home-hero')),
    );
    expect(narrowHero.width, lessThanOrEqualTo(320));
    expect(find.byKey(const ValueKey('home-mood-all')), findsOneWidget);

    final ScrollableState page = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    page.position.jumpTo(160);
    await tester.pump();
    final double offsetBefore = page.position.pixels;

    // 外屏→内屏：只改可用宽度，页面不重建、不丢滚动偏移。
    tester.view.physicalSize = const Size(1000, 500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    final Size wideHero = tester.getSize(
      find.byKey(const ValueKey('home-hero')),
    );
    expect(wideHero.width, lessThanOrEqualTo(705));
    expect(wideHero.height, greaterThan(narrowHero.height));
    expect(page.position.pixels, closeTo(offsetBefore, 1));

    // 宽+矮窗口叠加 200% 字号仍需可滚动且不溢出。
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(1000, 360);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    expect(find.byType(LumoraHomeView), findsOneWidget);
  });
}
