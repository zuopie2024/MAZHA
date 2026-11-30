import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/detail/detail_episode_media.dart';
import 'package:m3_catvod/ui/history/history_view.dart';
import 'package:m3_catvod/ui/watchlist/watchlist_pane.dart';
import 'package:material_ui/material_ui.dart';

/// P2D：剧集封面映射、图片三态占位、观看记录/追剧分区与数据隔离。
void main() {
  const TmdbEpisodeAir e1 = TmdbEpisodeAir(
    season: 1,
    episode: 1,
    name: '第一集',
    airDate: '2026-01-01',
    stillUrl: 'https://image.example/a.jpg',
  );
  const TmdbEpisodeAir e2 = TmdbEpisodeAir(
    season: 1,
    episode: 2,
    name: '第二集',
    airDate: '2026-01-08',
    stillUrl: '',
  );
  const TmdbSeasonInfo season1 = TmdbSeasonInfo(
    seasonNumber: 1,
    name: '第 1 季',
    overview: '',
    airDate: '',
    episodeCount: 2,
    posterUrl: '',
    episodes: <TmdbEpisodeAir>[e1, e2],
  );

  group('剧集封面映射', () {
    test('按集号取官方剧照，缺集返回空串（不乱套图）', () {
      expect(stillForEpisode(season1, 1), 'https://image.example/a.jpg');
      // 第 2 集本身没有 still_path：必须返回空串交给占位，不能复用第 1 集的图。
      expect(stillForEpisode(season1, 2), '');
      expect(stillForEpisode(season1, 9), '');
      expect(stillForEpisode(null, 1), '');
    });
  });

  group('EpisodeThumb 三态', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('无图：显示集号占位，不出现图片', (WidgetTester tester) async {
      await tester.pumpWidget(host(const EpisodeThumb(episodeNumber: 7)));
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
      expect(find.text('集'), findsOneWidget);
    });

    testWidgets('有图：渲染图片并保留集号角标', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const EpisodeThumb(
            episodeNumber: 3,
            url: 'https://image.example/x.jpg',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
    });
  });

  group('观看记录 / 追剧 分区', () {
    Widget host({List<FollowedShow> followed = const <FollowedShow>[]}) {
      return ProviderScope(
        overrides: [
          visibleWatchHistoryProvider.overrideWithValue(const <WatchRecord>[]),
          watchlistStoreProvider.overrideWith(
            () => _FakeWatchlistStore(followed),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: HistoryView())),
      );
    }

    testWidgets('默认落在观看记录分区，两个分区都在且计数独立', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          followed: const <FollowedShow>[
            FollowedShow(tmdbId: 1, title: '甲', followedAt: 1),
            FollowedShow(tmdbId: 2, title: '乙', followedAt: 2),
          ],
        ),
      );
      await tester.pump();
      // 默认分区是观看记录：空态文案出现，追剧内容不出现。
      expect(find.text('还没有观看记录'), findsOneWidget);
      expect(find.byType(WatchlistPane), findsNothing);
      // 两个切换项都在，且追剧计数独立显示。
      expect(find.text('观看记录'), findsWidgets);
      expect(find.text('追剧 2'), findsOneWidget);
    });

    testWidgets('切到追剧分区只渲染追剧，切回不丢历史空态', (WidgetTester tester) async {
      await tester.pumpWidget(host());
      await tester.pump();
      await tester.tap(find.text('追剧').last);
      await tester.pump();
      expect(find.byType(WatchlistPane), findsOneWidget);
      expect(find.text('还没有观看记录'), findsNothing);
      await tester.tap(find.text('观看记录').last);
      await tester.pump();
      expect(find.byType(WatchlistPane), findsNothing);
      expect(find.text('还没有观看记录'), findsOneWidget);
    });
  });
}

/// 只实现测试需要的读取能力：固定返回给定追剧列表，写入仍走内存。
class _FakeWatchlistStore extends WatchlistStore {
  _FakeWatchlistStore(this._initial);

  final List<FollowedShow> _initial;

  @override
  List<FollowedShow> build() => _initial;
}
