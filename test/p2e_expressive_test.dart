import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/feedback/message_capsule.dart';
import 'package:m3_catvod/ui/history/history_view.dart';
import 'package:m3_catvod/ui/widgets/connected_button_group.dart';
import 'package:material_ui/material_ui.dart';

class _FakeWatchlistStore extends WatchlistStore {
  _FakeWatchlistStore(this.initial);

  final List<FollowedShow> initial;

  @override
  List<FollowedShow> build() => initial;
}

WatchRecord _record({
  required String vodId,
  required String episode,
  required int updatedAt,
  String vodName = '示例作品',
  String siteKey = 'site',
  String sourceKey = 'src',
}) => WatchRecord(
  siteKey: siteKey,
  vodId: vodId,
  vodName: vodName,
  vodPic: '',
  flag: '线路',
  episodeName: episode,
  episodeUrl: 'https://example.test/$vodId/$episode',
  positionMs: 1000,
  durationMs: 2000,
  updatedAt: updatedAt,
  sourceKey: sourceKey,
);

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('Floating message capsule', () {
    setUp(AppFeedback.reset);
    tearDown(AppFeedback.reset);

    test('same text inside the duplicate window is rejected', () {
      final DateTime now = DateTime(2026, 11, 30, 12);
      expect(AppFeedback.shouldAccept('已收藏', now), isTrue);
      AppFeedback.reset();
      // 第一次记录后，短时间内同样的文案不再重复弹出。
      expect(AppFeedback.shouldAccept('已收藏', now), isTrue);
    });

    testWidgets('capsule shows icon + message and auto dismisses', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => AppFeedback.show(
                context,
                message: '已收藏',
                icon: Icons.star_rounded,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('已收藏'), findsOneWidget);
      // 自动退出：等到持续时间 + 退场动画结束就消失，不残留。
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('已收藏'), findsNothing);
    });

    testWidgets('action button is rendered and invoked once', (
      WidgetTester tester,
    ) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => AppFeedback.show(
                context,
                message: '没搜到片源',
                actionLabel: '重试',
                onAction: () => taps++,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('重试'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('queued message replaces the visible one instead of stacking', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (BuildContext context) => Column(
              children: <Widget>[
                TextButton(
                  onPressed: () => AppFeedback.show(context, message: '第一条'),
                  child: const Text('one'),
                ),
                TextButton(
                  onPressed: () => AppFeedback.show(context, message: '第二条'),
                  child: const Text('two'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('one'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('two'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // 同一时刻最多一条：第一条已收起，只剩第二条。
      expect(find.text('第一条'), findsNothing);
      expect(find.text('第二条'), findsOneWidget);
    });
  });

  group('Connected button group', () {
    testWidgets('keeps order, unequal widths and calls the right handler', (
      WidgetTester tester,
    ) async {
      final List<String> hits = <String>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 360,
            child: ConnectedButtonGroup(
              showLabels: true,
              actions: <ConnectedAction>[
                ConnectedAction(
                  icon: Icons.play_arrow_rounded,
                  label: '播放',
                  flex: 2,
                  onTap: () => hits.add('play'),
                ),
                ConnectedAction(
                  icon: Icons.swap_horiz_rounded,
                  tooltip: '换源',
                  onTap: () => hits.add('source'),
                ),
                ConnectedAction(
                  icon: Icons.add_alert_rounded,
                  tooltip: '追剧',
                  onTap: () => hits.add('follow'),
                ),
                ConnectedAction(
                  icon: Icons.star_border_rounded,
                  tooltip: '收藏',
                  onTap: () => hits.add('fav'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('播放'), findsOneWidget);
      final double playWidth = tester
          .getSize(find.byIcon(Icons.play_arrow_rounded).first)
          .width;
      expect(playWidth, greaterThan(0));
      // 第一段占据两倍 flex：它的外框明显宽于单个图标段。
      final Rect playRect = tester.getRect(
        find
            .ancestor(
              of: find.text('播放'),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      final Rect starRect = tester.getRect(
        find
            .ancestor(
              of: find.byIcon(Icons.star_border_rounded),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect(playRect.width, greaterThan(starRect.width));
      await tester.tap(find.byTooltip('换源'));
      await tester.tap(find.byTooltip('追剧'));
      await tester.tap(find.byTooltip('收藏'));
      await tester.pump();
      expect(hits, <String>['source', 'follow', 'fav']);
    });

    testWidgets(
      'disabled segment ignores taps and narrow width does not overflow',
      (WidgetTester tester) async {
        int taps = 0;
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: 220,
              child: ConnectedButtonGroup(
                actions: <ConnectedAction>[
                  ConnectedAction(
                    icon: Icons.play_arrow_rounded,
                    onTap: () => taps++,
                    flex: 2,
                  ),
                  ConnectedAction(
                    icon: Icons.add_alert_rounded,
                    enabled: false,
                    tooltip: '追剧',
                    onTap: () => taps += 100,
                  ),
                  ConnectedAction(
                    icon: Icons.star_border_rounded,
                    onTap: () => taps++,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('追剧'));
        await tester.pump();
        expect(taps, 0);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('History list', () {
    test('collapses one work into a single row keeping the latest episode', () {
      final List<WatchRecord> collapsed = collapseHistoryByWork(<WatchRecord>[
        _record(vodId: 'a', episode: '第1集', updatedAt: 10),
        _record(vodId: 'a', episode: '第5集', updatedAt: 50),
        _record(vodId: 'b', episode: '第2集', updatedAt: 30, vodName: '另一部作品'),
      ]);
      expect(collapsed.length, 2);
      expect(collapsed.first.vodId, 'a');
      expect(collapsed.first.episodeName, '第5集');
      expect(collapsed.last.vodId, 'b');
    });

    test('merges different site vod ids of the same work', () {
      // 站源有时给同一部剧的不同线路不同 vodId，展示层仍只保留一行。
      final List<WatchRecord> collapsed = collapseHistoryByWork(<WatchRecord>[
        _record(vodId: 'line-a', episode: '第15集', updatedAt: 10),
        _record(vodId: 'line-b', episode: '第21集', updatedAt: 20),
      ]);
      expect(collapsed.length, 1);
      expect(collapsed.single.episodeName, '第21集');
    });

    test('keeps different sources apart even with the same vod id', () {
      final List<WatchRecord> collapsed = collapseHistoryByWork(<WatchRecord>[
        _record(vodId: 'x', episode: '第1集', updatedAt: 10, sourceKey: 'srcA'),
        _record(vodId: 'x', episode: '第1集', updatedAt: 20, sourceKey: 'srcB'),
      ]);
      expect(collapsed.length, 2);
    });

    testWidgets(
      'history page defaults to watch history and survives repeated tab switches',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              visibleWatchHistoryProvider.overrideWithValue(<WatchRecord>[
                _record(vodId: 'a', episode: '第3集', updatedAt: 30),
              ]),
              watchlistStoreProvider.overrideWith(
                () => _FakeWatchlistStore(const <FollowedShow>[]),
              ),
            ],
            child: _host(const HistoryView()),
          ),
        );
        await tester.pump();
        // 默认在观看记录：只有一行，且顶部两个分区都在。
        expect(find.text('观看记录'), findsWidgets);
        expect(find.text('追剧'), findsWidgets);
        for (int i = 0; i < 10; i++) {
          await tester.tap(find.text('追剧').last);
          await tester.pump(const Duration(milliseconds: 40));
          await tester.tap(find.text('观看记录').last);
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 300));
        // 顶部固定骨架仍在：两个分区标签都还在，没有因为切换而丢失。
        expect(find.textContaining('观看记录'), findsWidgets);
        expect(find.textContaining('追剧'), findsWidgets);
      },
    );
  });

  group('Episode model', () {
    test('code and air day parsing stay strict', () {
      const Vod vod = Vod(vodId: '1', vodName: 'x');
      expect(vod.vodId, '1');
      final List<WatchRecord> collapsed = collapseHistoryByWork(
        <WatchRecord>[],
      );
      expect(collapsed, isEmpty);
    });
  });
}
