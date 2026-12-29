import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/position_key.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/ui_localizations.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

const TvBoxSite _site = TvBoxSite(
  key: 'site-a',
  name: 'Site A',
  type: 1,
  api: 'https://a.invalid/api',
);
const String _episodeUrl = 'https://cdn.invalid/a1.m3u8';

Vod _vod() => const Vod(
  vodId: 'probe-1',
  vodName: '详情从头播放测试',
  vodYear: '2026',
  vodPlayFrom: '线路A',
  vodPlayUrl: r'第1集$https://cdn.invalid/a1.m3u8',
);

Future<void> _pump(WidgetTester tester, {int savedMs = 0}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  final String key = playbackPositionKey(
    siteKey: _site.key,
    flag: '线路A',
    episodeUrl: _episodeUrl,
  );
  SharedPreferences.setMockInitialValues(<String, Object>{
    if (savedMs > 0) 'play_position_$key': savedMs,
  });
  final ProviderContainer container = ProviderContainer(
    overrides: [
      detailProvider.overrideWith((Ref ref, Object? query) async => _vod()),
      tmdbInfoProvider.overrideWith((Ref ref, Object? query) async => null),
      tmdbApiKeyProvider.overrideWith((Ref ref) async => ''),
    ],
  );
  addTearDown(container.dispose);
  await container.read(playbackSettingsProvider.notifier).load();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppStrings.delegate,
          M3UiLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: UnifiedDetailView(
          title: '详情从头播放测试',
          year: '2026',
          hits: <AggregateHit>[
            AggregateHit(site: _site, vod: _vod(), configVersion: 'test'),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('有续播进度时显示从头播放，无进度时不显示', (WidgetTester tester) async {
    await _pump(tester, savedMs: 1200000);
    expect(
      find.byKey(const ValueKey<String>('detail-start-over')),
      findsOneWidget,
    );
    expect(find.text('继续观看 · 第1集'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester);
    expect(
      find.byKey(const ValueKey<String>('detail-start-over')),
      findsNothing,
    );
  });
}
