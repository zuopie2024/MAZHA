import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/pan/pan_accounts_view.dart';
import 'package:material_ui/material_ui.dart';

/// 网盘账号页的入口完整性（P9）。
///
/// 这条测试守的是一件容易被写漏的事：`PanQrRegistry` 里登记了四家，
/// 但页面如果只画了其中两家，另外两家就是**点了也到不了的死代码**。
/// 所以断言按「页面真的出现这几行」来写，而不是按注册表。
void main() {
  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: const PanAccountsView(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('四家网盘都在页面上：夸克 / 阿里 / 百度 / UC', (WidgetTester tester) async {
    await pump(tester);
    for (final String name in <String>['夸克网盘', '阿里云盘', '百度网盘', 'UC 网盘']) {
      expect(find.text(name), findsOneWidget, reason: '缺少 $name 这一行');
    }
  });

  testWidgets('百度与 UC 有自己的扫码登录按钮，不是只显示状态', (WidgetTester tester) async {
    await pump(tester);
    // 夸克 + 阿里 + 百度 + UC 各有一个「扫码登录」入口。
    expect(find.text('扫码登录'), findsNWidgets(4));
  });

  testWidgets('尚未接入的两家仍然如实标注未接入', (WidgetTester tester) async {
    await pump(tester);
    await tester.scrollUntilVisible(
      find.text('嘟嘟网盘'),
      240,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 20,
    );
    expect(find.text('优汐网盘'), findsOneWidget);
    expect(find.text('嘟嘟网盘'), findsOneWidget);
    // 未接入的两张卡不出按钮，避免给出点了没反应的入口。
    expect(find.text('未接入'), findsNWidgets(2));
  });
}
