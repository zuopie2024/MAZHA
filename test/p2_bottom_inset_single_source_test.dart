import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';

/// P2 方向纠正：底部避让只能等于「系统手势区」，导航条不参与内容高度。
///
/// 旧实现把「导航条高度 + 角落间距」也加进 [BottomInsetScope]，页面末尾凭空
/// 多出 40–120dp 空白（实测我的页 235.8dp → 125.0dp，仍偏高）。本轮把来源
/// 收敛成 `MediaQuery.padding.bottom` 一条，这几条用例把它钉住：
/// 导航条多高都不影响页面拿到的数。
void main() {
  const double sysBottom = 24;

  Widget host({required Widget child, double paddingBottom = sysBottom}) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(368.8, 905.1),
          padding: EdgeInsets.only(top: 24, bottom: paddingBottom),
        ),
        child: child,
      ),
    );
  }

  testWidgets('外壳装的数就是系统手势区：24，不是「导航条 + 安全区」', (
    WidgetTester tester,
  ) async {
    late double shell;
    late double page;
    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext context) {
            shell = shellBottomInset(context);
            return BottomInsetScope(
              inset: shell,
              child: Builder(
                builder: (BuildContext inner) {
                  page = inner.bottomInset;
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(shell, sysBottom);
    expect(page, sysBottom, reason: '页面只透传 scope，不再相加系统安全区');
  });

  testWidgets('导航条再高也不改变页面拿到的底部空间', (WidgetTester tester) async {
    late double dockBand;
    late double content;
    await tester.pumpWidget(
      host(
        child: Builder(
          builder: (BuildContext context) {
            dockBand = NavigationDock.insetOf(context);
            content = shellBottomInset(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    // 导航条自己的占位仍是「栏高 + 边距」，但它只描述 Dock 画在哪，
    // 不再进内容高度。
    expect(dockBand, greaterThan(40));
    expect(content, sysBottom);
    expect(content, lessThan(dockBand));
  });

  testWidgets('没有系统手势区时就是 0：不为 Dock 凭空留白', (WidgetTester tester) async {
    late double content;
    await tester.pumpWidget(
      host(
        paddingBottom: 0,
        child: Builder(
          builder: (BuildContext context) {
            content = shellBottomInset(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(content, 0);
  });

  testWidgets('没有外壳 scope 的路由页拿到 0，靠自己的 padding 收尾', (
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

  testWidgets('异常 padding（负数）被夹回 0，不会把内容顶出屏幕', (
    WidgetTester tester,
  ) async {
    late double content;
    await tester.pumpWidget(
      host(
        paddingBottom: -12,
        child: Builder(
          builder: (BuildContext context) {
            content = shellBottomInset(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(content, 0);
  });
}
