import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/metadata/tmdb_settings.dart';
import 'package:m3_catvod/providers/tmdb_image_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/settings/tmdb_source_view.dart';

/// P6：影视资料来源页。
///
/// 修之前这里直接 `Scaffold(body: TmdbSection())` —— 整页只有一张卡片，
/// 没有标题栏也没有返回按钮，真机上看像「页面没加载出来」。
void main() {
  Widget host() {
    return ProviderScope(
      overrides: [
        tmdbCredentialsProvider.overrideWith(
          (Ref ref) async => const TmdbCredentials(),
        ),
        tmdbImageBaseProvider.overrideWith((Ref ref) async => ''),
      ],
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        initialRoute: '/tmdb',
        routes: <String, WidgetBuilder>{
          '/': (BuildContext context) => const Scaffold(),
          '/tmdb': (BuildContext context) => const TmdbSourceView(),
        },
      ),
    );
  }

  testWidgets('页面有标题栏，不再是一张孤零零的卡片', (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(find.text('影视资料来源'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('TMDB 影视资料'), findsOneWidget);
  });

  testWidgets('三档连接方式与诊断都有说明', (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(find.text('连接方式'), findsOneWidget);
    expect(find.textContaining('直连官方'), findsOneWidget);
    expect(find.textContaining('内置反代'), findsOneWidget);
    expect(find.textContaining('自定义'), findsOneWidget);
    expect(find.text('诊断'), findsOneWidget);
  });

  testWidgets('未配置凭据时如实说明不影响站源与播放', (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(find.textContaining('不影响站源资源与播放'), findsOneWidget);
  });
}
