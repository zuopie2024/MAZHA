import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';
import 'package:m3_catvod/ui/player/widgets/subtitle_overlay.dart';

/// P8g：字幕图层（纯展示，位置外部注入）。
void main() {
  const List<SubtitleCue> cues = <SubtitleCue>[
    SubtitleCue(start: 1, end: 3, text: '第一句'),
    SubtitleCue(start: 3, end: 5, text: '第二句\n第二行'),
    SubtitleCue(start: 10, end: 12, text: '很长的第三句，用来验证超过行数会省略而不是把画面撑开'),
  ];

  Widget host(Widget child) => MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: <Widget>[child]),
    ),
  );

  testWidgets('位置落在 cue 内就显示文本', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const SubtitleOverlay(cues: cues, positionMs: 1500, bottomInset: 24),
      ),
    );
    expect(find.text('第一句'), findsOneWidget);
  });

  testWidgets('位置落在空档不显示任何文字', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const SubtitleOverlay(cues: cues, positionMs: 7000, bottomInset: 24),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('subtitle-overlay-text')),
      findsNothing,
    );
  });

  testWidgets('交界处左闭右开：3000ms 显示第二句而不是第一句', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const SubtitleOverlay(cues: cues, positionMs: 3000, bottomInset: 24),
      ),
    );
    expect(find.text('第二句\n第二行'), findsOneWidget);
    expect(find.text('第一句'), findsNothing);
  });

  testWidgets('没有字幕轨时什么都不画（不影响画面）', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(const SubtitleOverlay(cues: <SubtitleCue>[], positionMs: 1500)),
    );
    expect(find.byKey(const ValueKey<String>('subtitle-overlay-text')),
        findsNothing);
    expect(find.byType(SubtitleOverlay), findsOneWidget);
  });

  testWidgets('maxLines 生效：长句被限制行数而不是无限撑高', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const SubtitleOverlay(
          cues: cues,
          positionMs: 10500,
          maxLines: 1,
          bottomInset: 24,
        ),
      ),
    );
    final Text text = tester.widget<Text>(
      find.byKey(const ValueKey<String>('subtitle-overlay-text')),
    );
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('字体倍率与系统缩放共同作用，但有上下限保护', (WidgetTester tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      host(
        const SubtitleOverlay(
          cues: cues,
          positionMs: 1500,
          fontScale: 1.5,
          bottomInset: 24,
        ),
      ),
    );
    final Text text = tester.widget<Text>(
      find.byKey(const ValueKey<String>('subtitle-overlay-text')),
    );
    expect(text.style?.fontSize, 30, reason: '20 × 1.5');
    // 系统 3.0 倍被钳到 1.6，避免把画面挡满。
    expect(text.textScaler!.scale(20), closeTo(32, 0.01));
  });
}
