import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('TmdbEpisodeAir', () {
    test('解析合法官方日期', () {
      const TmdbEpisodeAir episode = TmdbEpisodeAir(
        season: 2,
        episode: 7,
        airDate: '2026-12-03',
      );
      expect(episode.airDay, DateTime.utc(2026, 12, 3));
      expect(episode.hasAirDate, isTrue);
      expect(episode.code, 'S2E7');
    });

    test('日期缺失或格式异常时不给日期，也不猜', () {
      const TmdbEpisodeAir empty = TmdbEpisodeAir(season: 1, episode: 1);
      expect(empty.airDay, isNull);
      expect(empty.hasAirDate, isFalse);

      const TmdbEpisodeAir bad = TmdbEpisodeAir(airDate: '2026-13-40');
      expect(bad.airDay, isNull);

      const TmdbEpisodeAir garbage = TmdbEpisodeAir(airDate: '下周');
      expect(garbage.airDay, isNull);
    });

    test('季集缺失时不拼 S/E 码', () {
      const TmdbEpisodeAir partial = TmdbEpisodeAir(airDate: '2026-12-03');
      expect(partial.code, isEmpty);
    });

    test('isUpcoming 只按 UTC 日期比较', () {
      const TmdbEpisodeAir episode = TmdbEpisodeAir(airDate: '2026-12-03');
      expect(episode.isUpcoming(DateTime.utc(2026, 12, 1)), isTrue);
      expect(episode.isUpcoming(DateTime.utc(2026, 12, 3)), isTrue);
      expect(episode.isUpcoming(DateTime.utc(2026, 12, 4)), isFalse);
    });
  });

  group('FollowedShow', () {
    test('JSON 往返保持字段', () {
      const FollowedShow show = FollowedShow(
        tmdbId: 1399,
        title: '权力的游戏',
        posterUrl: 'https://image.tmdb.org/t/p/w500/a.jpg',
        followedAt: 1795000000000,
        airCheckedAt: 1795000001000,
        nextAirDate: '2026-12-03',
        nextSeason: 1,
        nextEpisode: 2,
        nextName: '第二集',
      );
      final FollowedShow? back = FollowedShow.fromJson(show.toJson());
      expect(back, isNotNull);
      expect(back!.tmdbId, 1399);
      expect(back.title, '权力的游戏');
      expect(back.hasAir, isTrue);
      expect(back.nextEpisode, 2);
      expect(back.airCheckedAt, 1795000001000);
    });

    test('缺 ID 或缺标题的记录直接丢弃', () {
      expect(FollowedShow.fromJson(<String, Object?>{'title': 'x'}), isNull);
      expect(FollowedShow.fromJson(<String, Object?>{'tmdbId': 5}), isNull);
      expect(FollowedShow.fromJson('nope'), isNull);
    });

    test('withAir(null) 清空日期，不保留过期播出信息', () {
      const FollowedShow show = FollowedShow(
        tmdbId: 1,
        title: 'A',
        nextAirDate: '2026-12-03',
        nextSeason: 1,
        nextEpisode: 1,
      );
      final FollowedShow cleared = show.withAir(null, checkedAt: 42);
      expect(cleared.nextAirDate, isEmpty);
      expect(cleared.hasAir, isFalse);
      expect(cleared.airCheckedAt, 42);
      expect(cleared.followedAt, show.followedAt);
    });
  });

  group('sortedFollowedShows', () {
    test('有官方日期的按日期升序排前，无日期的按关注时间排后', () {
      final List<FollowedShow> sorted = sortedFollowedShows(<FollowedShow>[
        const FollowedShow(tmdbId: 1, title: 'no-date', followedAt: 300),
        const FollowedShow(
          tmdbId: 2,
          title: 'late',
          followedAt: 1,
          nextAirDate: '2026-12-20',
        ),
        const FollowedShow(
          tmdbId: 3,
          title: 'early',
          followedAt: 2,
          nextAirDate: '2026-12-01',
        ),
      ]);
      expect(sorted.map((FollowedShow s) => s.tmdbId).toList(), <int>[3, 2, 1]);
    });
  });

  group('WatchlistStore', () {
    ProviderContainer container() {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    test('关注 → 取消关注，状态与持久化同步', () async {
      final ProviderContainer c = container();
      final WatchlistStore store = c.read(watchlistStoreProvider.notifier);

      expect(await store.toggle(tmdbId: 100, title: '剧 A'), isTrue);
      expect(c.read(watchlistStoreProvider).length, 1);
      expect(store.contains(100), isTrue);

      // 重新读取偏好设置，确认真的落盘了。
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(WatchlistStore.storeKey), isNotNull);

      expect(await store.toggle(tmdbId: 100, title: '剧 A'), isFalse);
      expect(c.read(watchlistStoreProvider), isEmpty);
    });

    test('同一 TMDB TV ID 不会重复关注', () async {
      final ProviderContainer c = container();
      final WatchlistStore store = c.read(watchlistStoreProvider.notifier);

      await store.toggle(tmdbId: 200, title: '剧 B');
      await store.remove(200);
      await store.toggle(tmdbId: 200, title: '剧 B');
      expect(c.read(watchlistStoreProvider).length, 1);
      expect(c.read(watchlistStoreProvider).single.tmdbId, 200);
    });

    test('重启后从 watchlist.v1 恢复', () async {
      final ProviderContainer first = container();
      await first
          .read(watchlistStoreProvider.notifier)
          .toggle(tmdbId: 300, title: '剧 C', posterUrl: 'p.jpg');

      // 新容器 = 冷启动：load() 必须把状态读回来。
      final ProviderContainer second = container();
      final WatchlistStore store = second.read(watchlistStoreProvider.notifier);
      await store.load();
      expect(second.read(watchlistStoreProvider).length, 1);
      expect(second.read(watchlistStoreProvider).single.title, '剧 C');
      expect(second.read(watchlistStoreProvider).single.posterUrl, 'p.jpg');
    });

    test('applyAir 写入官方下一集；未关注时忽略', () async {
      final ProviderContainer c = container();
      final WatchlistStore store = c.read(watchlistStoreProvider.notifier);

      await store.applyAir(
        400,
        const TmdbEpisodeAir(season: 3, episode: 4, airDate: '2026-12-09'),
      );
      expect(c.read(watchlistStoreProvider), isEmpty);

      await store.toggle(tmdbId: 400, title: '剧 D');
      await store.applyAir(
        400,
        const TmdbEpisodeAir(season: 3, episode: 4, airDate: '2026-12-09'),
      );
      final FollowedShow show = c.read(watchlistStoreProvider).single;
      expect(show.nextAirDate, '2026-12-09');
      expect(show.nextSeason, 3);
      expect(show.nextEpisode, 4);
      expect(show.hasAir, isTrue);

      // 再查一次发现没有下一集 → 日期被清空。
      await store.applyAir(400, null);
      expect(c.read(watchlistStoreProvider).single.nextAirDate, isEmpty);
      expect(c.read(watchlistStoreProvider).single.hasAir, isFalse);
    });

    test('ID 或标题非法时不写入', () async {
      final ProviderContainer c = container();
      final WatchlistStore store = c.read(watchlistStoreProvider.notifier);
      expect(await store.toggle(tmdbId: 0, title: 'x'), isFalse);
      expect(await store.toggle(tmdbId: 9, title: '   '), isFalse);
      expect(c.read(watchlistStoreProvider), isEmpty);
    });
  });
}
