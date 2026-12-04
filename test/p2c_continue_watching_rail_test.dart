import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/discover/continue_watching_rail.dart';

/// P2-⑤：继续观看搬到发现页，且「我的」不再重复摆入口。
///
/// 钉住的契约：
/// 1. 有「看到一半」的记录 → 模块出现、卡片带百分比与片名；
/// 2. 没有在看记录（空 / 未开始 / 已看完）→ 整块不渲染，不留空壳；
/// 3. 点击卡片回调里拿到正确记录（宿主注入，不拉起真实播放器）；
/// 4. 只看 `inProgress`、按最近观看排序、超出上限截断（纯函数口径）；
/// 5. 「我的」源码里不再出现 ContinueWatchingCard / FavoritesEntry / WatchlistEntry。
WatchRecord rec({
  required String vodName,
  required int positionMs,
  required int durationMs,
  int updatedAt = 0,
  String episode = '第1集',
}) {
  return WatchRecord(
    siteKey: 'bfzym3u8',
    vodId: vodName,
    vodName: vodName,
    vodPic: '',
    flag: 'bfzym3u8',
    episodeName: episode,
    episodeUrl: 'https://example.test/$vodName.m3u8',
    positionMs: positionMs,
    durationMs: durationMs,
    updatedAt: updatedAt,
  );
}

Widget host({required List<WatchRecord> records, void Function(WatchRecord)? onResume}) {
  return ProviderScope(
    overrides: [
      visibleWatchHistoryProvider.overrideWithValue(records),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ContinueWatchingRail(onResume: onResume),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('有在看记录：模块出现，卡片带百分比与片名', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        records: <WatchRecord>[
          rec(vodName: '多喜一家人', positionMs: 157, durationMs: 2242, updatedAt: 20),
        ],
      ),
    );
    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('多喜一家人'), findsOneWidget);
    expect(find.text('7%'), findsOneWidget);
    expect(find.text('1 部还在看'), findsOneWidget);
  });

  testWidgets('没有在看记录：整块不渲染（不留空壳）', (WidgetTester tester) async {
    await tester.pumpWidget(host(records: const <WatchRecord>[]));
    expect(find.text('继续观看'), findsNothing);

    // 只有「没开始看」和「已看完」的记录，同样不显示。
    await tester.pumpWidget(
      host(
        records: <WatchRecord>[
          rec(vodName: '没看过', positionMs: 0, durationMs: 1000),
          rec(vodName: '看完了', positionMs: 990, durationMs: 1000),
        ],
      ),
    );
    expect(find.text('继续观看'), findsNothing);
    expect(find.text('没看过'), findsNothing);
    expect(find.text('看完了'), findsNothing);
  });

  testWidgets('点卡片：回调拿到对应记录，不自己压栈', (WidgetTester tester) async {
    WatchRecord? picked;
    await tester.pumpWidget(
      host(
        records: <WatchRecord>[
          rec(vodName: '异界争雄录', positionMs: 500, durationMs: 2000),
        ],
        onResume: (WatchRecord record) => picked = record,
      ),
    );
    await tester.tap(find.text('异界争雄录'));
    await tester.pump();
    expect(picked?.vodName, '异界争雄录');
    expect(picked?.positionMs, 500);
  });

  test('resumableRecords：只留看到一半的、按最近观看倒序、超上限截断', () {
    final List<WatchRecord> records = <WatchRecord>[
      rec(vodName: 'A', positionMs: 100, durationMs: 1000, updatedAt: 3),
      rec(vodName: 'B', positionMs: 0, durationMs: 1000, updatedAt: 9),
      rec(vodName: 'C', positionMs: 990, durationMs: 1000, updatedAt: 8),
      rec(vodName: 'D', positionMs: 200, durationMs: 1000, updatedAt: 7),
      rec(vodName: 'E', positionMs: 300, durationMs: 1000, updatedAt: 1),
    ];
    final List<WatchRecord> picked = resumableRecords(records);
    expect(picked.map((WatchRecord r) => r.vodName).toList(), <String>['D', 'A', 'E']);
    expect(resumableRecords(records, limit: 2).length, 2);
  });

  test('同一部作品出现两条记录：只留一条，进度取最近，封面借用有图的那条', () {
    final List<WatchRecord> picked = resumableRecords(<WatchRecord>[
      WatchRecord(
        siteKey: 'siteA',
        vodId: 'v1',
        vodName: '多喜一家人',
        vodPic: '',
        flag: 'siteA',
        episodeName: '第1集',
        episodeUrl: 'https://a.test/1.m3u8',
        positionMs: 100,
        durationMs: 2242,
        updatedAt: 10,
      ),
      WatchRecord(
        siteKey: 'siteB',
        vodId: 'v2',
        vodName: '多喜一家人',
        vodPic: 'https://img.test/a.jpg',
        flag: 'siteB',
        episodeName: '第2集',
        episodeUrl: 'https://b.test/2.m3u8',
        positionMs: 300,
        durationMs: 2242,
        updatedAt: 20,
      ),
    ]);
    expect(picked.length, 1);
    expect(picked.single.episodeName, '第2集'); // 最近的一条
    expect(picked.single.positionMs, 300);
    expect(picked.single.vodPic, 'https://img.test/a.jpg'); // 封面从兄弟记录借
  });

  test('「我的」页不再保留继续观看 / 收藏 / 追剧 三个重复入口', () {
    final String source =
        File('lib/ui/mine/mine_view.dart').readAsStringSync();
    expect(source.contains('ContinueWatchingCard'), isFalse);
    expect(source.contains('FavoritesEntry'), isFalse);
    expect(source.contains('WatchlistEntry'), isFalse);
    // 数据层不能被顺手删掉：store 与 provider 仍在。
    final String store = File('lib/providers/history_providers.dart')
        .readAsStringSync();
    expect(store.contains('watchHistoryProvider'), isTrue);
  });
}
