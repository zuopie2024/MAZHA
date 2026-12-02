import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/ui/history/history_card.dart';
import 'package:m3_catvod/ui/inherited.dart';

/// P11 宽窗口：记录卡最右边的大号百分比不能被竖挂浮条压住。
///
/// 浮条用 [DockGutterScope] 告诉页面它占了多少右侧宽度，卡片据此把
/// 内边距加宽 —— 断言方式就是量百分比数字的右边界。
void main() {
  WatchRecord record() => const WatchRecord(
    siteKey: 'demo',
    vodId: '1',
    vodName: '示例作品',
    vodPic: '',
    flag: '线路一',
    episodeName: '第1集',
    episodeUrl: 'http://video.local/1.m3u8',
    positionMs: 30000,
    durationMs: 100000,
    updatedAt: 0,
  );

  Future<Rect> pumpAndMeasure(WidgetTester tester, double gutter) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 420,
              height: 120,
              child: DockGutterScope(
                right: gutter,
                child: HistoryCard(
                  record: record(),
                  onTap: () {},
                  onDelete: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Finder percent = find.text('30%');
    expect(percent, findsOneWidget);
    return tester.getRect(percent);
  }

  testWidgets('没有浮条（gutter 0）时百分比贴着卡片右边', (WidgetTester tester) async {
    final Rect rect = await pumpAndMeasure(tester, 0);
    // 卡片宽 420 居中于 800 宽屏：左右各 190，右边线 = 610，留 10 内边距。
    expect(rect.right, greaterThan(600 - 12));
  });

  testWidgets('浮条占 96 时百分比整体左移，不再压到浮条下面', (WidgetTester tester) async {
    final Rect withGutter = await pumpAndMeasure(tester, 96);
    expect(withGutter.right, lessThanOrEqualTo(600 - 96 + 1));
  });
}
