import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/player/controller/player_state_mapper.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// 直播失败卡上的第三个动作：点播是「换一条线路」，直播是「下一个频道」。
///
/// 现场（APK 2316）：直播打不开时文案已经改成「换个频道或稍后再试」，
/// 但卡上没有任何能换频道的入口 —— 用户只能自己返回列表再挑。
void main() {
  Widget host(Widget child) => MaterialApp(
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
    home: Scaffold(body: child),
  );

  testWidgets('直播：文案是「下一个频道」，点了只触发它', (WidgetTester tester) async {
    int next = 0;
    await tester.pumpWidget(
      host(
        PlayerStatusOverlay(
          phase: PlayerPhase.failed,
          errorText: 'Video player had error iy: Source error',
          title: '晴彩广场舞',
          onReplay: () {},
          onBack: () {},
          onRetry: () {},
          onReparse: () {},
          onSwitchLine: () => next++,
          switchLineLabel: '下一个频道',
          isLive: true,
        ),
      ),
    );

    expect(find.text('下一个频道'), findsOneWidget);
    expect(find.text('换一条线路'), findsNothing);
    await tester.tap(find.text('下一个频道'));
    await tester.pump();
    expect(next, 1);
  });

  testWidgets('点播：默认文案仍是「换一条线路」', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        PlayerStatusOverlay(
          phase: PlayerPhase.failed,
          errorText: 'Source error',
          title: '自检片 A',
          onReplay: () {},
          onBack: () {},
          onRetry: () {},
          onReparse: () {},
          onSwitchLine: () {},
        ),
      ),
    );

    expect(find.text('换一条线路'), findsOneWidget);
    expect(find.text('下一个频道'), findsNothing);
  });
}
