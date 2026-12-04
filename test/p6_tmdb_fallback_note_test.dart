import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/discover/tmdb_fallback_note.dart';

/// P6 §9.1 的已知缺口：401 之后客户端静默换成内置凭据，界面看起来一切正常，
/// 用户不知道这次数据不是自己那把 Key 取到的。这条提示必须「只在真的兜底时出现」，
/// 并且是一句如实说明，而不是报错。
void main() {
  const AppStrings s = AppStrings(AppLanguage.zhHans);

  testWidgets('没有发生兜底：零尺寸，不占位也不留空白', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TmdbFallbackNote(signal: ValueNotifier<bool>(false)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Text), findsNothing);
    expect(find.byIcon(Icons.info_outline), findsNothing);
  });

  testWidgets('发生兜底：说明这次用的是内置凭据，且不写成错误', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TmdbFallbackNote(signal: ValueNotifier<bool>(true)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    final String expected = s.id('discover.tmdbFallbackNote');
    expect(find.text(expected), findsOneWidget);
    for (final String word in <String>['失败', '异常', '错误']) {
      expect(expected.contains(word), isFalse, reason: '提示条不应写成错误文案：$expected');
    }
    expect(expected.contains('eyJ'), isFalse);
  });

  testWidgets('兜底发生在页面建好之后：信号一变就出现，不用重进页面', (WidgetTester tester) async {
    final ValueNotifier<bool> signal = ValueNotifier<bool>(false);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TmdbFallbackNote(signal: signal))),
    );
    await tester.pump();
    expect(find.text(s.id('discover.tmdbFallbackNote')), findsNothing);

    signal.value = true;
    await tester.pump();
    expect(find.text(s.id('discover.tmdbFallbackNote')), findsOneWidget);
  });

  testWidgets('切语言：提示条跟着 AppStrings 走，不是硬编码中文', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<Object>>[
          AppStrings.delegate,
        ],
        home: Scaffold(
          body: TmdbFallbackNote(signal: ValueNotifier<bool>(true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(s.id('discover.tmdbFallbackNote')), findsNothing);
    expect(
      find.text(
        const AppStrings(AppLanguage.en).id('discover.tmdbFallbackNote'),
      ),
      findsOneWidget,
    );
  });
}
