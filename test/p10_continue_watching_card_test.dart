import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/mine/continue_watching_card.dart';

WatchRecord _record({
  required String name,
  required int position,
  required int duration,
  required int updatedAt,
  String episode = '第 3 集',
}) {
  return WatchRecord(
    siteKey: 'Dm84',
    vodId: name,
    vodName: name,
    vodPic: '',
    flag: '线路1',
    episodeName: episode,
    episodeUrl: 'https://example.invalid/$name.m3u8',
    positionMs: position,
    durationMs: duration,
    updatedAt: updatedAt,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required List<WatchRecord> records,
  void Function(WatchRecord)? onPlay,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [visibleWatchHistoryProvider.overrideWith((ref) => records)],
      child: MaterialApp(
        home: Scaffold(body: ContinueWatchingCard(onPlay: onPlay)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('latestResumable', () {
    test('只看「在看」的记录：已看完和没进度的都不算', () {
      final WatchRecord? picked = latestResumable(<WatchRecord>[
        _record(name: '看完的', position: 590000, duration: 600000, updatedAt: 9),
        _record(name: '没进度的', position: 0, duration: 600000, updatedAt: 8),
        _record(name: '在看老的', position: 100000, duration: 600000, updatedAt: 1),
      ]);
      expect(picked?.vodName, '在看老的');
    });

    test('多条都在看时取最近更新的那条', () {
      final WatchRecord? picked = latestResumable(<WatchRecord>[
        _record(name: '旧的', position: 100000, duration: 600000, updatedAt: 1),
        _record(name: '新的', position: 200000, duration: 600000, updatedAt: 5),
      ]);
      expect(picked?.vodName, '新的');
    });

    test('时长未知的记录不参与（没有分母就没有「还剩」）', () {
      expect(
        latestResumable(<WatchRecord>[
          _record(name: '未知时长', position: 1000, duration: 0, updatedAt: 3),
        ]),
        isNull,
      );
    });
  });

  group('formatRemaining', () {
    test('不到 1 分钟 / 分钟 / 小时', () {
      expect(formatRemaining(0), '不到 1 分钟');
      expect(formatRemaining(45000), '1 分钟');
      expect(formatRemaining(12 * 60000), '12 分钟');
      expect(formatRemaining(65 * 60000), '1 小时 5 分');
      expect(formatRemaining(120 * 60000), '2 小时');
    });
  });

  group('ContinueWatchingCard', () {
    testWidgets('有在看记录：显示作品名、集名、还剩时长与进度', (WidgetTester tester) async {
      await _pump(
        tester,
        records: <WatchRecord>[
          _record(
            name: '多喜一家人',
            position: 300000,
            duration: 900000,
            updatedAt: 2,
            episode: '第01集',
          ),
        ],
      );
      expect(find.text('多喜一家人'), findsOneWidget);
      expect(find.text('第01集 · 还剩 10 分钟'), findsOneWidget);
      final FractionallySizedBox bar = tester.widget<FractionallySizedBox>(
        find.byType(FractionallySizedBox),
      );
      expect(bar.widthFactor, closeTo(1 / 3, 0.01));
    });

    testWidgets('没有在看记录：整块不占位，也不给空态文案', (WidgetTester tester) async {
      await _pump(tester, records: const <WatchRecord>[]);
      expect(find.byType(ContinueWatchingCard), findsOneWidget);
      expect(find.byType(SizedBox), findsWidgets);
      expect(find.textContaining('继续'), findsNothing);
      expect(find.textContaining('还剩'), findsNothing);
    });

    testWidgets('点击把真实记录交给回调（测试里不拉起播放器）', (WidgetTester tester) async {
      WatchRecord? tapped;
      await _pump(
        tester,
        records: <WatchRecord>[
          _record(
            name: '在看的剧',
            position: 60000,
            duration: 600000,
            updatedAt: 1,
          ),
        ],
        onPlay: (WatchRecord record) => tapped = record,
      );
      await tester.tap(find.text('在看的剧'));
      await tester.pumpAndSettle();
      expect(tapped?.vodName, '在看的剧');
      expect(tapped?.episodeUrl, 'https://example.invalid/在看的剧.m3u8');
    });
  });
}
