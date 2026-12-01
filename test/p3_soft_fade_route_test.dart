import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/navigation/soft_fade_route.dart';

/// 详情页软淡入转场的回归：进入是「淡入 + 极小缩放」，返回后来源页状态不丢。
void main() {
  Widget host({required Widget child}) => MaterialApp(home: child);

  testWidgets('进入：目标页从透明淡入到不透明，结束停在 1.0', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  SoftFadeRoute<void>(
                    builder: (_) => const Scaffold(
                      body: Center(child: Text('详情页')),
                    ),
                  ),
                ),
                child: const Text('打开详情'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开详情'));
    await tester.pump(); // 起帧
    await tester.pump(const Duration(milliseconds: 40));

    final Finder fade = find.ancestor(
      of: find.text('详情页'),
      matching: find.byType(FadeTransition),
    );
    expect(fade, findsWidgets);
    final double mid = tester
        .widgetList<FadeTransition>(fade)
        .map((FadeTransition f) => f.opacity.value)
        .reduce((double a, double b) => a < b ? a : b);
    expect(mid, lessThan(1.0), reason: '转场进行中应当还没全不透明');

    await tester.pumpAndSettle();
    final double settled = tester
        .widgetList<FadeTransition>(fade)
        .map((FadeTransition f) => f.opacity.value)
        .reduce((double a, double b) => a < b ? a : b);
    expect(settled, 1.0);
  });

  testWidgets('返回：来源页回到原滚动位置（同一次 build，状态未重建）', (WidgetTester tester) async {
    final ScrollController controller = ScrollController();

    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext context) => Scaffold(
            body: ListView.builder(
              controller: controller,
              itemCount: 60,
              itemBuilder: (_, int i) => SizedBox(
                height: 80,
                child: Text('第 $i 行'),
              ),
            ),
            floatingActionButton: FloatingActionButton(
              onPressed: () => Navigator.of(context).push<void>(
                SoftFadeRoute<void>(
                  builder: (BuildContext inner) => Scaffold(
                    body: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Text('详情页'),
                          TextButton(
                            onPressed: () => Navigator.of(inner).pop(),
                            child: const Text('返回'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              child: const Icon(Icons.open_in_new),
            ),
          ),
        ),
      ),
    );

    controller.jumpTo(1200);
    await tester.pump();
    final ScrollableState before = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('详情页'), findsOneWidget);

    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();

    final ScrollableState after = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(identical(before, after), isTrue, reason: '来源页不应被重建');
    expect(after.position.pixels, 1200);
    controller.dispose();
  });
}
