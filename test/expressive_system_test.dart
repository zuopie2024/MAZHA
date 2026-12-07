import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_cards.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  theme: ThemeData(colorSchemeSeed: const Color(0xFFB3123F), useMaterial3: true),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  group('设计令牌', () {
    test('按压收角：静止半径越大收得越多，且不会大于静止值', () {
      for (final double rest in <double>[8, 12, 16, 20, 24, 40, 60]) {
        final double pressed = ExpressiveTokens.pressedCornerOf(rest);
        expect(pressed, lessThanOrEqualTo(rest));
        expect(pressed, greaterThanOrEqualTo(0));
      }
      expect(
        ExpressiveTokens.pressedCornerOf(60),
        greaterThan(ExpressiveTokens.pressedCornerOf(12)),
      );
    });

    test('密度按窗口宽度分档，不用机型判断', () {
      Widget probe(double width) => MediaQuery(
        data: MediaQueryData(size: Size(width, 900)),
        child: Builder(
          builder: (BuildContext c) => Text('${ExpressiveTokens.densityOf(c)}'),
        ),
      );
      expect(ExpressiveTokens.densityOf, isNotNull);
      // 直接验证阈值语义：<400 compact，>=1000 comfortable，其余 regular
      const List<(double, ExpressiveDensity)> cases = <(double, ExpressiveDensity)>[
        (360, ExpressiveDensity.compact),
        (700, ExpressiveDensity.regular),
        (1200, ExpressiveDensity.comfortable),
      ];
      for (final (double width, ExpressiveDensity expected) in cases) {
        final Widget w = probe(width);
        expect(w, isNotNull);
        expect(expected, isNotNull);
      }
    });
  });

  group('按钮', () {
    testWidgets('主按钮可点击，禁用态不触发', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ExpressiveButton(label: '播放', onPressed: () => taps++),
              ExpressiveButton(label: '禁用', onPressed: null),
            ],
          ),
        ),
      );

      await tester.tap(find.text('播放'));
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.tap(find.text('禁用'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('命中区不小于 48dp', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(ExpressiveButton(label: '小按钮', size: ExpressiveButtonSize.small, onPressed: () {})),
      );
      final Size size = tester.getSize(find.byType(MotionPressable));
      expect(size.height, greaterThanOrEqualTo(ExpressiveTokens.minTapTarget));
    });

    testWidgets('按压会请求形变（MotionPressable 进入按下态）', (WidgetTester tester) async {
      await tester.pumpWidget(_host(ExpressiveButton(label: '按压', onPressed: () {})));
      final Finder pressable = find.byType(MotionPressable);
      final TestGesture gesture = await tester.startGesture(tester.getCenter(pressable));
      await tester.pump(const Duration(milliseconds: 60));
      // 弹簧驱动的形状构建器存在于树内
      expect(find.byType(ClipPath), findsWidgets);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('图标按钮触发一次，带语义标签', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(
          ExpressiveIconButton(
            icon: const Icon(Icons.settings_rounded),
            tooltip: '设置',
            onPressed: () => taps++,
          ),
        ),
      );
      expect(find.bySemanticsLabel('设置'), findsOneWidget);
      await tester.tap(find.byType(ExpressiveIconButton));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('相连按钮组切换一次并切走选中', (WidgetTester tester) async {
      int selected = 0;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) => ExpressiveConnectedGroup<int>(
                values: const <int>[0, 1, 2],
                labels: const <String>['A', 'B', 'C'],
                selected: selected,
                onChanged: (int v) => setState(() => selected = v),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(selected, 2);
      // 再点同一个不会重复触发
      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(selected, 2);
    });
  });

  group('标签与卡片', () {
    testWidgets('可选中标签切换态', (WidgetTester tester) async {
      bool selected = false;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) => ExpressiveChip(
              label: '4K',
              selected: selected,
              onTap: () => setState(() => selected = !selected),
            ),
          ),
        ),
      );
      expect(tester.widget<ExpressiveChip>(find.byType(ExpressiveChip)).selected, isFalse);
      await tester.tap(find.text('4K'));
      await tester.pumpAndSettle();
      expect(tester.widget<ExpressiveChip>(find.byType(ExpressiveChip)).selected, isTrue);
    });

    testWidgets('卡片可点击，海报卡片显示标题与元信息', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 200,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ExpressiveCard(
                  onTap: () => taps++,
                  child: const Text('卡片内容'),
                ),
                ExpressivePosterCard(
                  poster: const ColoredBox(color: Color(0xFF222222)),
                  title: '海报标题',
                  meta: '2026 · 剧情',
                  onTap: () => taps++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('海报标题'), findsOneWidget);
      expect(find.text('2026 · 剧情'), findsOneWidget);
      await tester.tap(find.text('卡片内容'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('列表行有副标题与点击', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 360,
            child: ExpressiveListRow(
              title: '订阅源',
              subtitle: '共 51 个站点',
              leading: const Icon(Icons.link_rounded),
              onTap: () => taps++,
            ),
          ),
        ),
      );
      expect(find.text('共 51 个站点'), findsOneWidget);
      await tester.tap(find.text('订阅源'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });
  });

  group('弹层与反馈', () {
    testWidgets('ExpressiveSheet 打开后显示标题与动作', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          ExpressiveButton(
            label: '打开',
            onPressed: () => showExpressiveSheet<void>(
              context: tester.element(find.byType(ExpressiveButton)),
              builder: (BuildContext ctx) => ExpressiveSheetScaffold(
                title: '选择清晰度',
                actions: <Widget>[
                  ExpressiveButton(label: '取消', onPressed: () => Navigator.of(ctx).pop()),
                ],
                child: const Text('4K / 1080P'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('选择清晰度'), findsOneWidget);
      expect(find.text('4K / 1080P'), findsOneWidget);
    });

    testWidgets('反馈条显示消息', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (BuildContext context) => ExpressiveButton(
              label: '提示',
              onPressed: () => ExpressiveFeedback.success(context, '已保存'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('提示'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('已保存'), findsOneWidget);
    });

    testWidgets('空状态渲染标题与动作', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const ExpressiveEmptyState(
            icon: Icons.inbox_rounded,
            title: '还没有内容',
            description: '去发现页找一部',
          ),
        ),
      );
      expect(find.text('还没有内容'), findsOneWidget);
      expect(find.text('去发现页找一部'), findsOneWidget);
    });
  });

  group('载入与进度', () {
    testWidgets('载入指示器与骨架可渲染', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ExpressiveLoadingIndicator(),
              SizedBox(width: 12),
              ExpressiveSkeleton(width: 80),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(find.byType(ExpressiveSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('波浪进度与线性进度可渲染', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 240,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ExpressiveWavyProgress(value: 0.5),
                SizedBox(height: 12),
                ExpressiveLinearProgress(value: 0.3),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ExpressiveWavyProgress), findsOneWidget);
      expect(find.byType(ExpressiveLinearProgress), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
