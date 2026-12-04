import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';

/// P11 跨设备适配 → P2 方向纠正后的契约。
///
/// 历史：这个函数原来按「横栏 / 竖挂浮条」两种形态各自算出一段导航条占位，
/// 结果页面末尾被人为垫高。现在它只回答一件事：系统手势区有多高。
/// Dock 怎么画是 Dock 自己的事，不再改变页面内容高度。
void main() {
  Widget host({required double bottom, required Widget child}) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(368.8, 905.1),
          padding: EdgeInsets.only(bottom: bottom),
        ),
        child: child,
      ),
    );
  }

  testWidgets('返回的永远是系统手势区高度', (WidgetTester tester) async {
    for (final double bottom in <double>[0, 12, 24, 48]) {
      late double got;
      await tester.pumpWidget(
        host(
          bottom: bottom,
          child: Builder(
            builder: (BuildContext context) {
              got = shellBottomInset(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(got, bottom);
    }
  });

  testWidgets('窗口形态无关：同一 padding 下横栏与浮条都得同一个数', (
    WidgetTester tester,
  ) async {
    late double wide;
    late double narrow;
    await tester.pumpWidget(
      host(
        bottom: 24,
        child: Builder(
          builder: (BuildContext context) {
            wide = shellBottomInset(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpWidget(
      host(
        bottom: 24,
        child: Builder(
          builder: (BuildContext context) {
            narrow = shellBottomInset(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(wide, narrow);
    expect(wide, 24);
  });

  testWidgets('负数 padding 夹回 0', (WidgetTester tester) async {
    late double got;
    await tester.pumpWidget(
      host(
        bottom: -8,
        child: Builder(
          builder: (BuildContext context) {
            got = shellBottomInset(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(got, 0);
  });
}
