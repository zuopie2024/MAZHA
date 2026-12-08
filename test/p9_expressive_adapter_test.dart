import 'package:expressive_loading_indicator/expressive_loading_indicator.dart'
    show LoadingIndicator;
import 'package:expressive_snack/expressive_snack.dart'
    show showExpressiveSnack;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_snack.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_wavy_progress_indicator/material_wavy_progress_indicator.dart'
    show WavyLinearProgressIndicator;

Widget _host(Widget child) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  test('形状：封面在两枚 Bunpod 形状之间插值', () {
    final ShapeBorder a = ExpressiveShapes.coverBorder(0);
    final ShapeBorder b = ExpressiveShapes.coverBorder(1);
    expect(a, isNot(equals(b)));
    // 中间值与原值都不同：确认是真正的 Morph，不是二选一。
    expect(ExpressiveShapes.coverBorder(0.5), isNot(equals(a)));
  });

  testWidgets('按压容器：按下收角、松开回弹，并会触发触觉', (tester) async {
    const MethodChannel hapticsChannel = MethodChannel('m3catvod/haptics');
    final List<MethodCall> haptics = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      hapticsChannel,
      (MethodCall call) async {
        if (call.method == 'capability') {
          return <String, Object?>{
            'hasVibrator': true,
            'systemHapticsEnabled': true,
            'apiLevel': 34,
            'source': 'android',
          };
        }
        if (call.method == 'perform') haptics.add(call);
        return true;
      },
    );
    // 测试环境没有引擎，默认走 Flutter 兜底；这里显式注入通道实现，
    // 好让「语义 → 原生通道」这条链路仍然被验证。
    ExpressiveHaptics.configure(platform: MethodChannelHapticsPlatform());

    await tester.pumpWidget(
      _host(
        ExpressivePressSurface(
          onTap: () {},
          semanticsLabel: 'play',
          child: const SizedBox(width: 96, height: 96),
        ),
      ),
    );
    expect(find.bySemanticsLabel('play'), findsOneWidget);

    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(ExpressivePressSurface)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      haptics.where((MethodCall c) => c.arguments['level'] == 'press'),
      isNotEmpty,
      reason: 'press 语义必须下发到原生触觉通道',
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      hapticsChannel,
      null,
    );
  });

  testWidgets('载入：用的是 Bunpod 的形变 LoadingIndicator', (tester) async {
    await tester.pumpWidget(_host(const ExpressiveLoadingIndicator(size: 48)));
    expect(find.byType(LoadingIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
  });

  testWidgets('波浪进度：grab 让波幅归零、线宽变粗', (tester) async {
    await tester.pumpWidget(_host(const ExpressiveWavyProgress(value: 0.4)));
    WavyLinearProgressIndicator bar = tester.widget(
      find.byType(WavyLinearProgressIndicator),
    );
    expect(bar.amplitude, 3);
    expect(bar.strokeWidth, 4);

    await tester.pumpWidget(
      _host(const ExpressiveWavyProgress(value: 0.4, grab: 1)),
    );
    await tester.pump();
    bar = tester.widget(find.byType(WavyLinearProgressIndicator));
    expect(bar.amplitude, 0, reason: '拖动时不能有波浪干扰定位');
    expect(bar.strokeWidth, 6);
  });

  testWidgets('弹出层：Bunpod 的弹簧 route 能打开，并带 MAZHA 表面', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () {
              showMazhaSheet<void>(
                context: context,
                builder: (_) => const SizedBox(height: 120, child: Text('内容')),
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byType(MazhaSheetSurface), findsOneWidget);
    expect(find.text('内容'), findsOneWidget);
  });

  testWidgets('轻提示：Bunpod 的堆叠 Snack 能显示文案', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showMazhaSnack(context, message: '已保存'),
            child: const Text('提示'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('提示'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('已保存'), findsOneWidget);
    // 上游 API 仍然可达（证明我们只是薄封装，不是另写一套）。
    expect(showExpressiveSnack, isNotNull);
  });

  test('令牌：弹出层最大宽度与圆角来自 Token', () {
    expect(ExpressiveTokens.sheetMaxWidth, 520);
    expect(ExpressiveTokens.cornerSheet, 28);
    expect(ExpressiveTokens.pressedCornerOf(28), 16);
    expect(ExpressiveTokens.pressedCornerOf(16), 9.6);
  });

  testWidgets('标签与按钮在 Wrap 里不会撑满一行（回归：Center 会吃掉松约束的宽度）', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 420,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const <Widget>[
              ExpressiveChip(label: '鲜明'),
              ExpressiveChip(label: '柔和着色'),
              ExpressiveChip(label: '低饱和', selected: true),
            ],
          ),
        ),
      ),
    );
    final List<Rect> rects = <Rect>[
      for (final Element e in find.byType(ExpressiveChip).evaluate())
        tester.getRect(find.byElementPredicate((Element x) => x == e)),
    ];
    expect(rects.length, 3);
    for (final Rect r in rects) {
      expect(r.width, lessThan(200), reason: '标签不应占满整行: $r');
    }
    // 三个标签必须落在同一行（同一 y），并且左右依次排开。
    expect(rects[0].top, rects[1].top);
    expect(rects[1].top, rects[2].top);
    expect(rects[0].left, lessThan(rects[1].left));
    expect(rects[1].left, lessThan(rects[2].left));

    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 420,
          child: Wrap(
            spacing: 8,
            children: <Widget>[
              ExpressiveButton(label: '播放', onPressed: () {}),
              ExpressiveButton(
                label: '收藏',
                variant: ExpressiveButtonVariant.tonal,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );
    for (final Element e in find.byType(ExpressiveButton).evaluate()) {
      final Rect rect = tester.getRect(
        find.byElementPredicate((Element x) => x == e),
      );
      expect(rect.width, lessThan(300), reason: '按钮不应占满整行: $rect');
      expect(rect.height, greaterThanOrEqualTo(ExpressiveTokens.minTapTarget));
    }
  });
}
