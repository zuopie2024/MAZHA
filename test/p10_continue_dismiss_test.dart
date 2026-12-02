import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/mine/continue_watching_card.dart';

/// 继续观看卡片：本轮给它补的「移除」出口必须真的调用 store，且取消时不许删。
///
/// 走的是真卡片 + 真 Provider，只把 `visibleWatchHistoryProvider` 换成固定一条，
/// 再把 `watchHistoryProvider` 换成会记账的假 Notifier —— 断言"点了移除就 remove 了
/// 那一条"、"点取消一条都没动"。

class _FakeHistory extends WatchHistoryNotifier {
  _FakeHistory(this.initial);

  final List<WatchRecord> initial;
  final List<WatchRecord> removed = <WatchRecord>[];

  @override
  List<WatchRecord> build() => initial;

  @override
  Future<void> remove(WatchRecord record) async {
    removed.add(record);
    state = <WatchRecord>[
      for (final WatchRecord item in state)
        if (item.key != record.key) item,
    ];
  }
}

WatchRecord _record() => const WatchRecord(
  siteKey: '玩偶',
  vodId: '7699699228624309272',
  vodName: '异界争雄录',
  vodPic: '',
  flag: '玩偶剧集',
  episodeName: '第2集',
  episodeUrl: 'https://example.invalid/2.m3u8',
  positionMs: 240000,
  durationMs: 300000,
  updatedAt: 1764730000,
);

Future<_FakeHistory> _pump(WidgetTester tester) async {
  final WatchRecord record = _record();
  final _FakeHistory history = _FakeHistory(<WatchRecord>[record]);
  await tester.binding.setSurfaceSize(const Size(420, 320));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        watchHistoryProvider.overrideWith(() => history),
        visibleWatchHistoryProvider.overrideWithValue(<WatchRecord>[record]),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: ContinueWatchingCard(onPlay: (WatchRecord _) {}),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return history;
}

void main() {
  testWidgets('卡片上有移除入口，点一下先出确认框', (WidgetTester tester) async {
    await _pump(tester);
    expect(find.text('异界争雄录'), findsOneWidget);
    expect(find.byTooltip('从继续观看移除'), findsOneWidget);

    await tester.tap(find.byTooltip('从继续观看移除'));
    await tester.pumpAndSettle();
    expect(find.text('从继续观看移除？'), findsOneWidget);
    expect(find.text('移除'), findsOneWidget);
  });

  testWidgets('确认后真的从历史里删掉那一条', (WidgetTester tester) async {
    final _FakeHistory history = await _pump(tester);
    await tester.tap(find.byTooltip('从继续观看移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();

    expect(history.removed.length, 1);
    expect(history.removed.single.vodName, '异界争雄录');
    expect(history.removed.single.episodeName, '第2集');
  });

  testWidgets('点取消什么都不删', (WidgetTester tester) async {
    final _FakeHistory history = await _pump(tester);
    await tester.tap(find.byTooltip('从继续观看移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(history.removed, isEmpty);
    expect(find.text('异界争雄录'), findsOneWidget);
  });
}
