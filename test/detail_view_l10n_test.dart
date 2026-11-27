import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// 统一详情页的**组件级**七语言测试：
/// 用真实 `UnifiedDetailView` + 假命中数据，隔离 TMDB 与站源网络。
void main() {
  final AggregateHit hit = AggregateHit(
    site: const TvBoxSite(
      key: 'demo',
      name: 'Demo Site',
      type: 1,
      api: 'http://example.invalid/api',
    ),
    vod: const Vod(
      vodId: '42',
      vodName: 'Demo Title',
      vodYear: '2024',
      vodArea: 'US',
      typeName: '电影',
      vodRemarks: 'HD',
      vodContent: '',
    ),
    configVersion: 'test',
  );

  Widget host(AppLanguage lang) {
    return ProviderScope(
      overrides: [
        tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
        tmdbInfoProvider.overrideWith((Ref ref, Object? query) async => null),
        detailProvider.overrideWith((Ref ref, Object? query) async => null),
      ],
      child: MaterialApp(
        locale: AppStrings.supportedLocales.firstWhere(
          (Locale l) => l.languageCode == lang.code,
          orElse: () => const Locale('zh', 'CN'),
        ),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppStrings.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        home: UnifiedDetailView(
          title: 'Demo Title',
          year: '2024',
          hits: <AggregateHit>[hit],
        ),
      ),
    );
  }

  for (final AppLanguage lang in AppLanguage.values) {
    testWidgets('详情页 ${lang.code} 渲染不溢出且不留占位', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(lang));
      await tester.pump(const Duration(milliseconds: 50));

      final Object? thrown = tester.takeException();
      if (thrown != null) {
        expect(
          thrown.toString().contains('overflowed'),
          isFalse,
          reason: '${lang.code} 详情页布局溢出：$thrown',
        );
      }

      final Iterable<String> bad = tester
          .widgetList<Text>(find.byType(Text))
          .map((Text t) => t.data ?? '')
          .where(
            (String s) =>
                (s.contains('{') && s.contains('}')) || s.trim().isEmpty,
          );
      expect(bad, isEmpty, reason: '${lang.code} 存在未替换占位或空文案：$bad');
    });
  }

  testWidgets('详情页英文不出现中文分区标题', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(AppLanguage.en));
    await tester.pump(const Duration(milliseconds: 50));

    // P1 目标图改造后，「线路与选集」收进「选集」分类页；先切页再断言。
    final Finder episodesTab = find.text(AppStrings(AppLanguage.en).id('选集'));
    if (episodesTab.evaluate().isNotEmpty) {
      await tester.tap(episodesTab.first);
      await tester.pump(const Duration(milliseconds: 50));
    }

    for (final String zh in <String>[
      '线路与选集',
      '演员及人物',
      '制作公司',
      '资源中心',
      '详细信息',
    ]) {
      expect(find.textContaining(zh), findsNothing, reason: '英文页面仍有「$zh」');
    }
    expect(
      find.textContaining(
        AppStrings(AppLanguage.en).id('detail.linesAndEpisodes'),
      ),
      findsWidgets,
    );
  });

  testWidgets('详情页俄语长文案不溢出', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(AppLanguage.ru));
    await tester.pump(const Duration(milliseconds: 50));
    final Object? thrown = tester.takeException();
    if (thrown != null) {
      expect(
        thrown.toString().contains('overflowed'),
        isFalse,
        reason: '俄语详情页溢出：$thrown',
      );
    }
  });
}
