import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/detail/episode_selection.dart';

/// B1 选集能力测试。
///
/// 全部走**真实** `Vod`（`vodPlayFrom`/`vodPlayUrl` 字符串 → `episodeGroups`）
/// 与真实 `EpisodeSelectionPanel`，不手搓 `EpisodeGroup` 对象绕过解析。

Vod _vod({int episodes = 3, String from = '轉存原畫#01\u0024\u0024\u0024分享原畫#01'}) {
  final List<String> names = <String>[
    for (int i = 1; i <= episodes; i++) '第$i集',
  ];
  final String line1 = <String>[
    for (final String name in names) '$name\$https://cdn.example.com/a/$name.m3u8',
  ].join('#');
  final String line2 = <String>[
    for (final String name in names) '$name\$https://cdn.example.com/b/$name.m3u8',
  ].join('#');
  return Vod(
    vodId: 'vod-1',
    vodName: '测试影片',
    vodPic: '',
    vodRemarks: '',
    vodYear: '2024',
    vodArea: 'CN',
    typeName: '剧集',
    vodContent: '',
    vodActor: '',
    vodDirector: '',
    vodPlayFrom: from,
    vodPlayUrl: '$line1\u0024\u0024\u0024$line2',
  );
}

void main() {
  group('分页数学（每 50 集，MM MobileDetailScreen.java:1492）', () {
    test('页数：0/1/50/51/163', () {
      expect(episodePageCount(0), 1);
      expect(episodePageCount(1), 1);
      expect(episodePageCount(50), 1);
      expect(episodePageCount(51), 2);
      expect(episodePageCount(163), 4);
    });

    test('边界：第 0 页固定 0..50，末页收到总数', () {
      expect(episodePageBounds(163, 0), (0, 50));
      expect(episodePageBounds(163, 3), (150, 163));
      expect(episodePageBounds(163, 99), (150, 163));
      expect(episodePageBounds(10, 0), (0, 10));
    });

    test('分组标签', () {
      expect(episodePageLabel(163, 0), '1-50');
      expect(episodePageLabel(163, 3), '151-163');
      expect(episodePageLabel(0, 0), '0');
    });
  });

  group('正序 / 倒序切片', () {
    final Vod vod = _vod(episodes: 120);
    final List<Episode> episodes = vod.episodeGroups.first.episodes;

    test('正序第 0 页是 1..50', () {
      final List<Episode> page = episodePageSlice(
        episodes,
        0,
        EpisodeOrder.ascending,
      );
      expect(page.length, 50);
      expect(page.first.name, '第1集');
      expect(page.last.name, '第50集');
    });

    test('倒序第 0 页是最后一组的倒排', () {
      final List<Episode> page = episodePageSlice(
        episodes,
        0,
        EpisodeOrder.descending,
      );
      expect(page.length, 20); // 120 = 50 + 50 + 20
      expect(page.first.name, '第120集');
      expect(page.last.name, '第101集');
    });

    test('倒序第 2 页落到最前面一组且仍倒排', () {
      final List<Episode> page = episodePageSlice(
        episodes,
        2,
        EpisodeOrder.descending,
      );
      expect(page.first.name, '第50集');
      expect(page.last.name, '第1集');
    });

    test('空列表不崩', () {
      expect(episodePageSlice(const <Episode>[], 0, EpisodeOrder.ascending), isEmpty);
      expect(episodePageSlice(const <Episode>[], 0, EpisodeOrder.descending), isEmpty);
    });
  });

  group('换线集数对应', () {
    final Vod vod = _vod(episodes: 5);
    final List<EpisodeGroup> groups = vod.episodeGroups;

    test('同 url 精确命中', () {
      final Episode first = groups[0].episodes[2];
      final EpisodeSelection next = resolveSelectionOnLineChange(
        previous: EpisodeSelection(
          lineIndex: 0,
          episodeKey: EpisodeSelection.keyOf(first),
        ),
        lineIndex: 1,
        episodes: groups[1].episodes,
      );
      expect(next.lineIndex, 1);
      expect(next.episodeKey, EpisodeSelection.keyOf(groups[1].episodes[2]));
    });

    test('换源后 url 变了：按集名对上同一集', () {
      final EpisodeSelection next = resolveSelectionOnLineChange(
        previous: const EpisodeSelection(
          lineIndex: 0,
          episodeKey: '第4集|https://old.example.com/第4集.m3u8',
        ),
        lineIndex: 1,
        episodes: groups[1].episodes,
      );
      expect(next.episodeKey, contains('第4集'));
      expect(next.lineIndex, 1);
    });

    test('对不上就落第 0 集，不会越界', () {
      final EpisodeSelection next = resolveSelectionOnLineChange(
        previous: const EpisodeSelection(
          lineIndex: 0,
          episodeKey: '完全无关的集',
        ),
        lineIndex: 1,
        episodes: groups[1].episodes,
      );
      expect(next.episodeKey, EpisodeSelection.keyOf(groups[1].episodes.first));
    });

    test('空线路返回空 key，不抛异常', () {
      final EpisodeSelection next = resolveSelectionOnLineChange(
        previous: const EpisodeSelection(lineIndex: 0, episodeKey: 'x'),
        lineIndex: 2,
        episodes: const <Episode>[],
      );
      expect(next.episodeKey, '');
      expect(next.lineIndex, 2);
    });
  });

  group('选集记忆', () {
    test('键按源隔离（同影片不同源不串）', () {
      expect(episodeMemoryKey('玩偶', 'vod-1'), isNot(episodeMemoryKey('盘搜', 'vod-1')));
    });

    test('内存实现可读可写', () async {
      final InMemoryEpisodeMemory store = InMemoryEpisodeMemory();
      expect(await store.read('k'), isNull);
      await store.write('k', 'v');
      expect(await store.read('k'), 'v');
    });

    test('Prefs 实现按影片键存 JSON 且互不覆盖', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final PrefsEpisodeMemory store = PrefsEpisodeMemory();
      await store.write('玩偶|vod-1', 'e1');
      await store.write('盘搜|vod-2', 'e2');
      expect(await store.read('玩偶|vod-1'), 'e1');
      expect(await store.read('盘搜|vod-2'), 'e2');
      expect(await store.read('不存在|vod-9'), isNull);
    });
  });

  group('集标签', () {
    test('空名/文件名为空 → 用序号', () {
      expect(episodeLabel(const Episode(name: '', url: 'u'), 6), '7');
      expect(episodeLabel(const Episode(name: 'movie.mp4', url: 'u'), 0), '1');
    });

    test('正常中文名保留，超长截断', () {
      expect(episodeLabel(const Episode(name: '第3集', url: 'u'), 2), '第3集');
      expect(
        episodeLabel(const Episode(name: '第十二集大结局特别篇', url: 'u'), 0),
        '第十二集大结局特别篇',
      );
      expect(
        episodeLabel(const Episode(name: '这是一个非常非常长的集标题名称', url: 'u'), 0),
        endsWith('…'),
      );
    });
  });

  group('EpisodeSelectionPanel（真实 Vod + 真实面板）', () {
    Widget _app(Vod vod, void Function(EpisodeGroup, Episode) onPlay) {
      return ProviderScope(
        overrides: [
          episodeMemoryStoreProvider.overrideWithValue(InMemoryEpisodeMemory()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EpisodeSelectionPanel(
                siteKey: '玩偶',
                vod: vod,
                onPlay: onPlay,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('点集进入真实播放回调，身份是那一集', (WidgetTester tester) async {
      final Vod vod = _vod(episodes: 3);
      final List<String> played = <String>[];
      await tester.pumpWidget(_app(vod, (g, e) => played.add('${g.flag}|${e.url}')));
      await tester.pumpAndSettle();

      expect(find.text('共 3 集'), findsOneWidget);
      await tester.tap(find.text('第2集'));
      await tester.pumpAndSettle();
      expect(played.single, '轉存原畫#01|https://cdn.example.com/a/第2集.m3u8');
    });

    testWidgets('倒序后首格变成最后一集', (WidgetTester tester) async {
      final Vod vod = _vod(episodes: 3);
      await tester.pumpWidget(_app(vod, (g, e) {}));
      await tester.pumpAndSettle();
      expect(find.text('正序'), findsOneWidget);

      await tester.tap(find.text('正序'));
      await tester.pumpAndSettle();

      expect(find.text('倒序'), findsOneWidget);
      final Offset firstCell = tester.getTopLeft(find.text('第1集'));
      final Offset lastCell = tester.getTopLeft(find.text('第3集'));
      // 倒序：第 3 集排在第 1 集左侧。
      expect(find.text('第3集'), findsOneWidget);
      expect(firstCell.dx, greaterThan(lastCell.dx));
    });

    testWidgets('超过 50 集出现分组，翻到第 3 页看到 101 起', (WidgetTester tester) async {
      final Vod vod = _vod(episodes: 120);
      await tester.pumpWidget(_app(vod, (g, e) {}));
      await tester.pumpAndSettle();

      expect(find.text('1-50'), findsOneWidget);
      expect(find.text('51-100'), findsOneWidget);
      expect(find.text('101-120'), findsOneWidget);

      await tester.tap(find.text('101-120'));
      await tester.pumpAndSettle();
      expect(find.text('第101集'), findsOneWidget);
      expect(find.text('第1集'), findsNothing);
    });

    testWidgets('换线保留同一集（按 url 对应）', (WidgetTester tester) async {
      final Vod vod = _vod(episodes: 3);
      final List<String> played = <String>[];
      await tester.pumpWidget(_app(vod, (g, e) => played.add('${g.flag}|${e.url}')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('第2集'));
      await tester.pumpAndSettle();
      expect(played.single, contains('/a/第2集.m3u8'));

      // 切到第二条线，再点同一集名，应落在 b/ 线。
      await tester.tap(find.textContaining('夸父智'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('第2集'));
      await tester.pumpAndSettle();
      expect(played.last, contains('/b/第2集.m3u8'));
    });
  });
}
