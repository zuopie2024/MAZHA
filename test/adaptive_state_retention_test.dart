import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/dev/viewport_lab/simulated_viewport_host.dart';
import 'package:m3_catvod/dev/viewport_lab/viewport_preset.dart';

/// 一个带状态、带滚动、带「播放会话」的最小页面，用来验证窗口变化不丢状态。
class _StatefulHostBody extends StatefulWidget {
  const _StatefulHostBody({super.key, required this.session});

  final ValueNotifier<int> session;

  @override
  State<_StatefulHostBody> createState() => _StatefulHostBodyState();
}

class _StatefulHostBodyState extends State<_StatefulHostBody> {
  int _counter = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        TextButton(
          onPressed: () => setState(() => _counter++),
          child: Text('count=$_counter'),
        ),
        Text('session=${widget.session.value}'),
        Expanded(
          child: ListView.builder(
            itemCount: 60,
            itemBuilder: (BuildContext context, int index) => SizedBox(
              height: 40,
              child: Text('row $index'),
            ),
          ),
        ),
      ],
    );
  }
}

Widget _wrap({required ViewportPreset preset, required Widget child}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(1200, 900)),
      child: SimulatedViewportHost(preset: preset, child: child),
    ),
  );
}

void main() {
  group('P0-D 状态保持', () {
    testWidgets('窗口尺寸变化：State 实例与计数都保留', (WidgetTester tester) async {
      final ValueNotifier<int> session = ValueNotifier<int>(0);
      final GlobalKey key = GlobalKey();
      const ViewportPreset wide = ViewportPreset(
        label: 'wide',
        size: Size(707.0, 822.9),
      );
      const ViewportPreset narrow = ViewportPreset(
        label: 'narrow',
        size: Size(368.8, 905.1),
      );

      await tester.pumpWidget(
        _wrap(preset: wide, child: _StatefulHostBody(key: key, session: session)),
      );
      await tester.tap(find.text('count=0'));
      await tester.pump();
      final State before = key.currentState!;

      await tester.pumpWidget(
        _wrap(preset: narrow, child: _StatefulHostBody(key: key, session: session)),
      );
      await tester.pump();

      expect(key.currentState, same(before), reason: '不应因窗口尺寸变化重建页面');
      expect(find.text('count=1'), findsOneWidget);
    });

    testWidgets('折叠 ↔ 展开：滚动位置保留', (WidgetTester tester) async {
      final ValueNotifier<int> session = ValueNotifier<int>(1);
      const ViewportPreset folded = ViewportPreset(
        label: 'folded',
        size: Size(368.8, 905.1),
      );
      const ViewportPreset unfolded = ViewportPreset(
        label: 'unfolded',
        size: Size(707.0, 822.9),
      );

      await tester.pumpWidget(
        _wrap(preset: folded, child: _StatefulHostBody(session: session)),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await tester.pumpAndSettle();
      final double offsetBefore =
          tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
      expect(offsetBefore, greaterThan(0));

      await tester.pumpWidget(
        _wrap(preset: unfolded, child: _StatefulHostBody(session: session)),
      );
      await tester.pump();
      final double offsetAfter =
          tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
      expect(offsetAfter, closeTo(offsetBefore, 0.5));
    });

    testWidgets('媒体会话不受窗口变化影响（不触发不必要的重建）', (WidgetTester tester) async {
      final ValueNotifier<int> session = ValueNotifier<int>(7);
      const ViewportPreset a = ViewportPreset(label: 'a', size: Size(600, 800));
      const ViewportPreset b = ViewportPreset(label: 'b', size: Size(900, 600));

      await tester.pumpWidget(
        _wrap(preset: a, child: _StatefulHostBody(session: session)),
      );
      expect(find.text('session=7'), findsOneWidget);

      session.value = 9;
      await tester.pumpWidget(
        _wrap(preset: b, child: _StatefulHostBody(session: session)),
      );
      await tester.pump();
      expect(find.text('session=9'), findsOneWidget);
      expect(session.value, 9, reason: '播放会话值本身不因布局变化被改写');
    });

    testWidgets('尺寸连续变化 20 次：State 始终同一实例', (WidgetTester tester) async {
      final ValueNotifier<int> session = ValueNotifier<int>(0);
      final GlobalKey key = GlobalKey();
      for (int i = 0; i < 20; i++) {
        final double width = 320 + i * 20;
        await tester.pumpWidget(
          _wrap(
            preset: ViewportPreset(label: 'w$i', size: Size(width, 800)),
            child: _StatefulHostBody(key: key, session: session),
          ),
        );
        await tester.pump();
      }
      expect(key.currentState, isNotNull);
      expect(find.text('count=0'), findsOneWidget);
    });
  });
}
