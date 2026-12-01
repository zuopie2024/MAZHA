import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/ui/history/history_card.dart';

WatchRecord _record({int position = 300000, int duration = 600000}) {
  return WatchRecord(
    siteKey: 'Dm84',
    vodId: '1',
    vodName: '一部用来测试标题长度的影片',
    vodPic: '',
    flag: '线路1',
    episodeName: '第 3 集',
    episodeUrl: 'https://example.com/3.m3u8',
    positionMs: position,
    durationMs: duration,
    updatedAt: 1,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required WatchRecord record,
  VoidCallback? onDelete,
  VoidCallback? onTap,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: HistoryCard(
          record: record,
          onTap: onTap ?? () {},
          onDelete: onDelete ?? () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('旧的独立细进度条已经移除', (WidgetTester tester) async {
    await _pump(tester, record: _record());
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('进度以背景填充表达且宽度等于进度', (WidgetTester tester) async {
    await _pump(tester, record: _record(position: 300000, duration: 600000));
    final Iterable<FractionallySizedBox> fills = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox));
    expect(fills, isNotEmpty);
    expect(fills.first.widthFactor, closeTo(0.5, 0.001));

    await _pump(tester, record: _record(position: 0, duration: 600000));
    expect(
      tester
          .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
          .first
          .widthFactor,
      closeTo(0, 0.001),
    );
  });

  testWidgets('末端显示百分比数字', (WidgetTester tester) async {
    await _pump(tester, record: _record(position: 0, duration: 600000));
    expect(find.text('0%'), findsOneWidget);

    await _pump(tester, record: _record(position: 594000, duration: 600000));
    expect(find.text('99%'), findsOneWidget);
  });

  testWidgets('看到一半显示「看到 位置 / 总时长」', (WidgetTester tester) async {
    await _pump(tester, record: _record(position: 300000, duration: 600000));
    expect(find.text('看到 05:00 / 10:00'), findsOneWidget);
    expect(find.text('已看完'), findsNothing);
  });

  testWidgets('播到 95% 以上显示「已看完」，不再给「还能接着看」的错觉', (WidgetTester tester) async {
    await _pump(tester, record: _record(position: 594000, duration: 600000));
    expect(find.text('已看完'), findsOneWidget);
    expect(find.textContaining('看到 '), findsNothing);
  });

  testWidgets('左滑只露出删除，不直接删除', (WidgetTester tester) async {
    int deleted = 0;
    int tapped = 0;
    await _pump(
      tester,
      record: _record(),
      onDelete: () => deleted++,
      onTap: () => tapped++,
    );

    final double closedLeft = tester.getTopLeft(find.text('一部用来测试标题长度的影片')).dx;
    // 关闭状态：删除按钮被卡片盖住，点它等于点卡片本身。
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(tapped, 1, reason: '关闭时点击落在卡片上');
    expect(deleted, 0);

    await tester.drag(find.byType(HistoryCard), const Offset(-120, 0));
    await tester.pumpAndSettle();

    final double openLeft = tester.getTopLeft(find.text('一部用来测试标题长度的影片')).dx;
    expect(
      closedLeft - openLeft,
      closeTo(HistoryCard.revealWidth, 2),
      reason: '卡片应横向让出删除区宽度',
    );
    expect(deleted, 0, reason: '滑开只是露出入口，必须用户点删除');
  });

  testWidgets('点击删除按钮才真正删除一次', (WidgetTester tester) async {
    int deleted = 0;
    await _pump(tester, record: _record(), onDelete: () => deleted++);

    await tester.drag(find.byType(HistoryCard), const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(deleted, 1);
  });
}
