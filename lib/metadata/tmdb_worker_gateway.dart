import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/metadata/tmdb_worker_line.dart';

/// 映匣 Yingxia Worker 的服务层。
///
/// 只负责「无 VPN 线路」这一件事：把 Worker 的真实协议
/// （`/v1/search`、`/v1/details`、`/v1/catalog`）包成与 `TmdbClient` 同形的结果，
/// 供 provider 在主线路不可达时兜底。所有解析、超时与失败分类都在
/// [TmdbWorkerLine] 里，这里只做「要不要用、怎么映射」。
/// MAZHA 的发现页模块 → 映匣 Worker `catalogFeeds` 的键。
///
/// 没有对应口径的模块（豆瓣两栏）返回 null：那两栏本来就不走 TMDB。
String? tmdbWorkerFeedFor(String moduleId) {
  return switch (moduleId) {
    'movie_trending' => 'movies',
    'tv_today' => 'television',
    'now_playing' => 'nowPlaying',
    'on_the_air' => 'onTheAir',
    'trending_week' => 'trending',
    'anime' => 'animation',
    _ => null,
  };
}
class TmdbWorkerGateway {
  TmdbWorkerGateway({TmdbWorkerLine? line}) : line = line ?? TmdbWorkerLine();

  final TmdbWorkerLine line;

  /// Worker 可达性只探测一次；失败不缓存，下次还会再试。
  Future<bool>? _health;

  Future<bool> available() {
    return _health ??= line.reachable().then((bool value) {
      if (!value) _health = null;
      return value;
    });
  }

  /// 直接按上游 `catalogFeeds` 的键取一栏（发现页各模块用它）。
  Future<TmdbFeed<TmdbCard>> feed(String feed) async {
    final ({List<TmdbCard> items, int page, int totalPages}) result =
        await line.catalog(feed: feed);
    if (result.items.isEmpty) {
      return const TmdbFeed<TmdbCard>(
        items: <TmdbCard>[],
        failure: TmdbFailureKind.network,
        message: '映匣 Worker 也没有返回内容',
      );
    }
    return TmdbFeed<TmdbCard>(
      items: result.items,
      failure: TmdbFailureKind.ok,
      message: '经映匣 Worker 取到第 ${result.page}/${result.totalPages} 页',
    );
  }
  /// 发现页榜单：`movie` → `movies`，`tv` → `television`（上游 `catalogFeeds` 的键）。
  Future<TmdbFeed<TmdbCard>> trending({required String kind, int page = 1}) {
    final String key = switch (kind) {
      'tv' => 'television',
      'movie' => 'movies',
      _ => 'trending',
    };
    return feed(key);
  }

  /// 详情：先用 `/v1/search` 找同名条目，再取 `/v1/details`。
  Future<TmdbInfo?> resolve({required String title, String year = ''}) async {
    final String keyword = title.trim();
    if (keyword.isEmpty) return null;
    final List<TmdbWorkerHit> hits = await line.search(keyword);
    if (hits.isEmpty) return null;
    final TmdbWorkerHit hit = _pick(hits, keyword, year);
    return line.details(kind: hit.card.kind, id: hit.card.id);
  }

  /// 已知 TMDB id 时直接取详情（详情页 `tmdbDetailProvider` 用）。
  Future<TmdbInfo?> details({required String kind, required int id, int? season}) {
    return line.details(kind: kind, id: id, season: season);
  }

  /// 同名片名不止一条：优先「片名完全相同且年份相符」，其次「完全同名」，最后第一条。
  TmdbWorkerHit _pick(List<TmdbWorkerHit> hits, String title, String year) {
    final String wanted = title.toLowerCase();
    final String wantedYear = year.trim();
    TmdbWorkerHit? sameName;
    for (final TmdbWorkerHit hit in hits) {
      final String name = hit.card.title.toLowerCase();
      if (wantedYear.isNotEmpty && hit.card.year == wantedYear) return hit;
      if (name == wanted) sameName ??= hit;
    }
    return sameName ?? hits.first;
  }
}
