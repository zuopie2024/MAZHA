import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:material_ui/material_ui.dart';

/// P11：浮条形态下导航栏贴在右侧，标题行尾部的按钮（分类带的「更多」）
/// 会被压在浮条下面 —— 看得见、点不到。这里量它的右边界必须让开 gutter。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpHeader(WidgetTester tester, double gutter) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: Scaffold(
          body: DockGutterScope(
            right: gutter,
            child: const SectionHeader(title: '自检分类', trailing: Text('更多')),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('没有浮条时按钮贴右；有浮条时让开 gutter', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await pumpHeader(tester, 0);
    final double plainRight = tester.getRect(find.text('更多')).right;
    expect(plainRight, lessThanOrEqualTo(600 - 16 + 1));

    await pumpHeader(tester, 96);
    final double dockedRight = tester.getRect(find.text('更多')).right;
    expect(dockedRight, lessThanOrEqualTo(600 - 96 - 16 + 1));
    // 真的让开了，不是碰巧。
    expect(dockedRight, lessThan(plainRight - 80));
  });
}
