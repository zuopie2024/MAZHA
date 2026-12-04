import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';

/// P2 全局布局：底部避让只能有一个来源。
///
/// 外壳把「系统手势区 + 导航条占位」合成一个 [BottomInsetScope]（见
/// `NavigationDock.insetOf` 与 `shellBottomInset`，两者都已经用
/// `max(edgeMargin, padding.bottom)` 带过一次安全区）。页面若再叠
/// `MediaQuery.paddingOf(context).bottom`，同一块手势区被算两遍，末尾就会
/// 多出一条没有依据的空白 —— 这条用例把它钉住。
void main() {
  const double sysBottom = 24;

  Widget host({required Widget child, double? scopeInset, double paddingBottom = sysBottom}) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(368.8, 905.1),
          padding: EdgeInsets.only(top: 24, bottom: paddingBottom),
        ),
        child: scopeInset == null
            ? child
            : BottomInsetScope(inset: scopeInset, child: child),
      ),
    );
  }

  testWidgets('有外壳占位时：只透传 scope，不再叠一次系统安全区', (WidgetTester tester) async {
    late double seen;
    await tester.pumpWidget(
      host(
        scopeInset: 86,
        child: Builder(
          builder: (BuildContext context) {
            seen = context.bottomInset;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(seen, 86, reason: '旧实现会给出 86 + $sysBottom = 110');
  });

  testWidgets('没有外壳占位时：页面拿到 0，由页面自己负责（路由内的页面）', (
    WidgetTester tester,
  ) async {
    late double seen;
    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext context) {
            seen = context.bottomInset;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(seen, 0);
  });

  testWidgets('外壳装的就是导航条自己算出来的那个数，装上后不被放大', (
    WidgetTester tester,
  ) async {
    late double barInset;
    late double scoped;
    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext outer) {
            barInset = NavigationDock.insetOf(outer);
            return BottomInsetScope(
              inset: barInset,
              child: Builder(
                builder: (BuildContext inner) {
                  scoped = inner.bottomInset;
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );
    // 导航条高 62（字体缩放 1.0 时 heightOf 就回落到栏厚）＋ max(21, 24)。
    expect(barInset, greaterThan(0));
    expect(scoped, barInset);
  });

  testWidgets('竖挂浮条：让位=浮条厚度+角落间距，且与横栏那套 barInset 无关', (
    WidgetTester tester,
  ) async {
    late double floating;
    late double bar;
    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext context) {
            final double thickness = NavigationDock.heightOf(context);
            final double corner = NavigationDock.cornerMarginOf(context);
            bar = NavigationDock.insetOf(context);
            floating = shellBottomInset(
              floating: true,
              dockHeight: thickness,
              cornerMargin: corner,
              barInset: bar,
            );
            return SizedBox(height: floating);
          },
        ),
      ),
    );
    expect(floating, greaterThan(0));
    // 横栏走 insetOf（厚度 + max(边距, 安全区)），浮条走「厚度 + 角落间距」：
    // 两条路都能算出正数，但浮条那条不会把横栏的底边距重复带进来。
    expect(bar, greaterThan(0));
    expect(floating, lessThan(bar + 1));
  });
}
