import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/history/history_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P10：「清空观看记录」必须二次确认。
///
/// 以前那是一个裸 `notifier.clear()`：一次误触就把所有作品的进度删光，而且没有撤销。
/// 单条删除还有左滑这一步缓冲，批量清空反而没有 —— 现在点「清空」先问一句，
/// 取消就一条不动。
class _FakeHistory extends WatchHistoryNotifier {
  _FakeHistory(this.initial);

  final List<WatchRecord> initial;
  int clearCalls = 0;

  @override
  List<WatchRecord> build() => initial;

  @override
  Future<void> clear() async {
    clearCalls++;
    state = const <WatchRecord>[];
  }
}

WatchRecord _record({
  required String vodName,
  required String episodeName,
  required String episodeUrl,
  required int updatedAt,
}) {
  return WatchRecord(
    siteKey: '玩偶',
    vodId: vodName,
    vodName: vodName,
    vodPic: '',
    flag: '玩偶剧集',
    episodeName: episodeName,
    episodeUrl: episodeUrl,
    positionMs: 60000,
    durationMs: 600000,
    updatedAt: updatedAt,
  );
}

Future<_FakeHistory> _pump(
  WidgetTester tester, {
  List<WatchRecord>? records,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final List<WatchRecord> seed =
      records ??
      <WatchRecord>[
        _record(
          vodName: '异界争雄录',
          episodeName: '第1集',
          episodeUrl: 'https://example.invalid/a1.m3u8',
          updatedAt: 1764730000,
        ),
        _record(
          vodName: '异界争雄录',
          episodeName: '第2集',
          episodeUrl: 'https://example.invalid/a2.m3u8',
          updatedAt: 1764730600,
        ),
        _record(
          vodName: '两京十五日',
          episodeName: '第1集',
          episodeUrl: 'https://example.invalid/b1.m3u8',
          updatedAt: 1764730100,
        ),
      ];
  final _FakeHistory history = _FakeHistory(seed);
  await tester.binding.setSurfaceSize(const Size(400, 720));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        watchHistoryProvider.overrideWith(() => history),
        visibleWatchHistoryProvider.overrideWithValue(seed),
      ],
      child: const MaterialApp(home: Scaffold(body: HistoryView())),
    ),
  );
  await tester.pumpAndSettle();
  return history;
}

void main() {
  testWidgets('点「清空」先弹确认，并写清会删掉多少条 / 多少部', (WidgetTester tester) async {
    final _FakeHistory history = await _pump(tester);

    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();

    expect(find.text('清空观看记录？'), findsOneWidget);
    // 3 条原始记录，按作品折叠成 2 部。
    expect(find.textContaining('3 条观看记录'), findsOneWidget);
    expect(find.textContaining('2 部'), findsOneWidget);
    expect(find.textContaining('收藏和追剧不受影响'), findsOneWidget);
    expect(history.clearCalls, 0);
  });

  testWidgets('点取消什么都不删', (WidgetTester tester) async {
    final _FakeHistory history = await _pump(tester);

    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(history.clearCalls, 0);
    expect(find.text('异界争雄录'), findsOneWidget);
  });

  testWidgets('确认后只清一次', (WidgetTester tester) async {
    final _FakeHistory history = await _pump(tester);

    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    // 对话框里的确认按钮也叫「清空」，取第二个（第一个是 AppBar 上那个）。
    await tester.tap(find.text('清空').last);
    await tester.pumpAndSettle();

    expect(history.clearCalls, 1);
  });
}
