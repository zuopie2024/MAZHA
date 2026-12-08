import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// P9.1-D：抽屉只能有一个抓手。
///
/// 背景：`MazhaSheetSurface` 自带 32×4 抓手，但集数抽屉在 body 里又画了一根
/// 40×4 —— 真机上就是「双抓手」，而且两根宽度、间距都不一样。这里把
/// 「表面负责抓手、内容不再画」固化下来，避免以后再长回去。
void main() {
  testWidgets('MazhaSheetSurface 默认只画一根抓手', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MazhaSheetSurface(
            child: SizedBox(height: 200, child: Text('内容')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 抓手是宽 32、高 4 的圆角条。
    final Finder handle = find.byWidgetPredicate((Widget w) {
      if (w is! Container) return false;
      final BoxConstraints? c = w.constraints;
      return c != null && c.maxWidth == 32 && c.maxHeight == 4;
    });
    expect(handle, findsOneWidget);
  });

  testWidgets('handle: false 时不画抓手（内容自己负责）', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MazhaSheetSurface(
            handle: false,
            child: SizedBox(height: 200, child: Text('内容')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Finder handle = find.byWidgetPredicate((Widget w) {
      if (w is! Container) return false;
      final BoxConstraints? c = w.constraints;
      return c != null && c.maxWidth == 32 && c.maxHeight == 4;
    });
    expect(handle, findsNothing);
  });
}
