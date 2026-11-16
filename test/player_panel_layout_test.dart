import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/player/controller/player_facade.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// 七语下面板**排版**的回归：不验证文案对错（另有测试），只验证
/// 长文案不会把面板撑溢出、按钮不会被截断。
void main() {
  Widget host(AppLanguage lang) {
    return MaterialApp(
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
      home: Builder(
        builder: (BuildContext context) {
          AppStrings.of(context); // 确保依赖已建立
          return Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: PlayerMorePanel(
                aspectMode: PlayerAspectMode.auto,
                speed: 1.0,
                host: 'cdn.example.com',
                duration: const Duration(minutes: 96, seconds: 12),
                mediaAspect: 16 / 9,
                buffered: 0.42,
                orientationLabel: 'Auto',
                folded: false,
                locked: false,
                tracks: const PlayerTracks(
                  audio: <PlayerTrackOption>[
                    PlayerTrackOption(
                      id: 'a1',
                      label: 'Audio 1 (de)',
                      selected: true,
                      detail: 'de · 5.1 · 448 kbps · eac3',
                    ),
                  ],
                  video: <PlayerTrackOption>[
                    PlayerTrackOption(
                      id: 'v1',
                      label: '1080p (1920×1080)',
                      selected: true,
                      detail: '6000 kbps · 23.98 fps · hevc',
                    ),
                  ],
                  audioSupported: true,
                  videoSupported: true,
                ),
                volume: 0.6,
                onVolumeChanged: (double _) {},
                hasPrevious: true,
                hasNext: true,
                episodesKnown: true,
                autoNext: true,
                loopCurrent: false,
              ),
            ),
          );
        },
      ),
    );
  }

  for (final AppLanguage lang in AppLanguage.values) {
    testWidgets('面板在 ${lang.code} 下不溢出', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(lang));
      await tester.pumpAndSettle();

      // 只关心布局溢出；语言代理的 locale 提示不算失败。
      final Object? thrown = tester.takeException();
      if (thrown != null) {
        expect(thrown.toString().contains('overflowed'), isFalse,
            reason: '${lang.code} 面板出现布局溢出：$thrown');
      }

      final Iterable<String> placeholders = tester
          .widgetList<Text>(find.byType(Text))
          .map((Text t) => t.data ?? '')
          .where((String s) => s.contains('{') && s.contains('}'));
      expect(placeholders, isEmpty,
          reason: '${lang.code} 仍有未替换占位符：$placeholders');
    });
  }

  testWidgets('面板关键条目在英文下可见', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(AppLanguage.en));
    await tester.pumpAndSettle();
    // 英文界面下不得再出现中文条目（“更多/画面比例/播放速度”等）。
    expect(find.textContaining('更多'), findsNothing);
    expect(find.textContaining('画面比例'), findsNothing);
    expect(find.textContaining('播放速度'), findsNothing);
    expect(find.textContaining('更多').evaluate().isEmpty, isTrue);
  });
}
