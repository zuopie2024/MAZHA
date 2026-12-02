import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/mine/mine_row.dart';

/// 「我的」页的行尾让开浮条，且字号放大时不裁字。
Future<Rect> _pump(
  WidgetTester tester, {
  required double gutter,
  required double textScale,
  String trailing = 'JS / Py / jar',
}) async {
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: Scaffold(
          body: DockGutterScope(
            right: gutter,
            child: Center(
              child: SizedBox(
                width: 600,
                child: MineRow(
                  glyph: AppGlyphs.chevronForward,
                  label: '站源运行时诊断',
                  trailing: trailing,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.getRect(find.text('站源运行时诊断'));
}

void main() {
  testWidgets('浮条宽度会加到行尾右侧，行尾值让开浮条', (WidgetTester tester) async {
    await _pump(tester, gutter: 0, textScale: 1);
    final Rect rowBox = tester.getRect(find.byType(MineRow));
    expect(rowBox.width, closeTo(600, 0.5));

    // 行尾的 trailing 文字必须整段落在行的右内边距之内（gutter = 0 时是 16）。
    final double plainRight = tester.getRect(find.text('JS / Py / jar')).right;
    expect(plainRight, lessThanOrEqualTo(rowBox.right - 16 + 0.5));

    await _pump(tester, gutter: 96, textScale: 1);
    final Rect gutterRow = tester.getRect(find.byType(MineRow));
    final double gutterRight = tester.getRect(find.text('JS / Py / jar')).right;
    expect(gutterRight, lessThanOrEqualTo(gutterRow.right - 96 - 16 + 0.5));
    expect(gutterRight, lessThan(plainRight - 60));
  });

  testWidgets('1.5 倍字号下标题换行也不裁字（行高自己长）', (WidgetTester tester) async {
    await _pump(tester, gutter: 0, textScale: 1.5);

    final Size rowSize = tester.getSize(find.byType(MineRow));
    expect(rowSize.height, greaterThanOrEqualTo(58));

    // 标题两行都在行内：文字块的底边不超过行底边。
    final Rect labelBox = tester.getRect(find.text('站源运行时诊断'));
    final Rect rowBox = tester.getRect(find.byType(MineRow));
    expect(labelBox.bottom, lessThanOrEqualTo(rowBox.bottom + 0.5));
    expect(tester.takeException(), isNull);
  });
}
