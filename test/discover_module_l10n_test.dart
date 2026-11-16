import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';
import 'package:m3_catvod/providers/discover_modules.dart';
import 'package:m3_catvod/ui/discover/discover_modules.dart';
import 'package:material_ui/material_ui.dart';

/// 发现页模块分区：七语言下标题取 `discover.module.*`，空态取 `discover.moduleEmpty`。
void main() {
  final TmdbModule module = TmdbModule.byId('movie_trending')!;

  Widget host(AppLanguage lang) {
    return ProviderScope(
      overrides: [
        tmdbModuleProvider.overrideWith(
          (Ref ref, TmdbModule m) async =>
              const TmdbFeed<TmdbCard>.empty(),
        ),
      ],
      child: MaterialApp(
        locale: AppStrings.supportedLocales.firstWhere(
          (Locale l) => l.languageCode == lang.code,
        ),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppStrings.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        home: Scaffold(
          body: DiscoverModuleSection(module: module, onOpen: (_) {}),
        ),
      ),
    );
  }

  for (final AppLanguage lang in AppLanguage.values) {
    testWidgets('模块分区 ${lang.code} 标题与空态本地化', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(lang));
      await tester.pumpAndSettle();

      final AppStrings s = AppStrings(lang);
      expect(find.text(s.id(module.labelKey)), findsOneWidget);
      expect(find.text(s.id('discover.moduleEmpty')), findsOneWidget);

      final Object? thrown = tester.takeException();
      if (thrown != null) {
        expect(thrown.toString().contains('overflowed'), isFalse,
            reason: '${lang.code} 模块分区溢出：$thrown');
      }
    });
  }
}
