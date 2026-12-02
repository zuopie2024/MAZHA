import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/player/controller/player_state_mapper.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// 失败卡上的三个动作：重试 / 重新解析 / 换一条线路。
///
/// 现场（P8 线路恢复）：`RecoveryPlanner` 在预算用尽、解码器错误、
/// 或用户手动钉住线路时返回 `askUser` —— 那一刻界面上只有「重试」和
/// 「重新解析」，而文案一直写着「换一条线路试试」，用户却没有这个入口。
void main() {
  Widget host(Widget child) => MaterialApp(
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
    home: Scaffold(body: child),
  );

  testWidgets('三条都在：换一条线路 / 重新解析 / 重试', (WidgetTester tester) async {
    int retried = 0;
    int reparsed = 0;
    int switched = 0;
    await tester.pumpWidget(
      host(
        PlayerErrorView(
          message: 'HTTP 403 Forbidden',
          onBack: () {},
          dense: true,
          actionLabel: '重试',
          onAction: () => retried++,
          secondaryActionLabel: '重新解析',
          onSecondaryAction: () => reparsed++,
          tertiaryActionLabel: '换一条线路',
          onTertiaryAction: () => switched++,
        ),
      ),
    );

    expect(find.text('换一条线路'), findsOneWidget);
    expect(find.text('重新解析'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    // 分类文案仍然在：不同原因给不同说明，原文作为诊断保留。
    expect(find.textContaining('403'), findsWidgets);

    await tester.tap(find.text('换一条线路'));
    await tester.pump();
    expect(switched, 1);
    expect(retried, 0);
    expect(reparsed, 0);
  });

  testWidgets('没有其它线路时不出这个按钮', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        PlayerErrorView(
          message: 'decoder init failed',
          onBack: () {},
          dense: true,
          actionLabel: '重试',
          onAction: () {},
          secondaryActionLabel: '重新解析',
          onSecondaryAction: () {},
        ),
      ),
    );

    expect(find.text('换一条线路'), findsNothing);
    expect(find.text('重新解析'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  // 真机走的其实是这一条：竖屏播放页的失败卡由 PlayerStatusOverlay 渲染，
  // 舞台层的 PlayerErrorView 那次改动在设备上根本没被用到（APK 2312 现场）。
  testWidgets('状态层失败卡也带「换一条线路」', (WidgetTester tester) async {
    int switched = 0;
    await tester.pumpWidget(
      host(
        PlayerStatusOverlay(
          phase: PlayerPhase.failed,
          errorText: 'Video player had error iy: Source error',
          title: '自检片 A',
          onReplay: () {},
          onBack: () {},
          onRetry: () {},
          onReparse: () {},
          onSwitchLine: () => switched++,
        ),
      ),
    );

    expect(find.text('换一条线路'), findsOneWidget);
    await tester.tap(find.text('换一条线路'));
    await tester.pump();
    expect(switched, 1);
  });

  testWidgets('状态层没有其它线路时不出这个按钮', (WidgetTester tester) async {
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
        ),
      ),
    );

    expect(find.text('换一条线路'), findsNothing);
    expect(find.text('重新解析'), findsOneWidget);
  });
}
