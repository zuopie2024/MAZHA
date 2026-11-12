import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/metadata/tmdb_settings.dart';

/// 当前保存的 TMDB 密钥（空串 = 未配置）。
final tmdbApiKeyProvider = FutureProvider<String>(
  (ref) => TmdbSettings.load(),
);

/// 按当前密钥构造客户端；保存新密钥后 `ref.invalidate(tmdbApiKeyProvider)` 即可刷新。
final tmdbClientProvider = Provider<TmdbClient>((ref) {
  final String key = ref.watch(tmdbApiKeyProvider).value ?? '';
  return TmdbClient(apiKey: key);
});

/// 统一详情页用：一次匹配，失败/未配置都得到 null（不抛错、不阻断页面）。
final tmdbInfoProvider = FutureProvider.family<TmdbInfo?, TmdbQuery>((
  ref,
  TmdbQuery query,
) async {
  if (query.title.trim().isEmpty) {
    return null;
  }
  return ref.watch(tmdbClientProvider).resolve(query);
});

/// 发现页趋势列表：`kind` ∈ {movie, tv, person}。
final tmdbTrendingProvider = FutureProvider.family<List<TmdbCard>, String>((
  ref,
  String kind,
) async {
  return ref.watch(tmdbClientProvider).trending(kind: kind);
});

/// 发现页 Hero：取趋势电影里第一张有背景图的条目。
final tmdbSpotlightProvider = FutureProvider<TmdbCard?>((ref) async {
  final List<TmdbCard> movies = await ref.watch(
    tmdbTrendingProvider('movie').future,
  );
  if (movies.isEmpty) return null;
  for (final TmdbCard card in movies) {
    if (card.backdropUrl.isNotEmpty) return card;
  }
  return movies.first;
});

/// 平台 / 公司分区：取趋势影视前若干条的真实 `networks` 与
/// `production_companies`，不额外为每张卡片发请求。
final tmdbFacetsProvider = FutureProvider<TmdbFacets>((ref) async {
  final TmdbClient client = ref.watch(tmdbClientProvider);
  if (!client.configured) return const TmdbFacets.empty();

  final List<TmdbCard> movies = await ref.watch(
    tmdbTrendingProvider('movie').future,
  );
  final List<TmdbCard> shows = await ref.watch(
    tmdbTrendingProvider('tv').future,
  );
  final List<TmdbCard> picks = <TmdbCard>[...movies.take(4), ...shows.take(4)];

  final List<TmdbInfo?> infos = await Future.wait<TmdbInfo?>(
    picks.map(
      (TmdbCard card) => client.info(
        card.id,
        card.kind == 'tv' ? TmdbKind.tv : TmdbKind.movie,
      ),
    ),
  );

  final Map<String, int> networkCount = <String, int>{};
  final Map<String, int> companyCount = <String, int>{};
  for (final TmdbInfo? info in infos) {
    if (info == null) continue;
    for (final String n in info.networks) {
      if (n.trim().isEmpty) continue;
      networkCount[n] = (networkCount[n] ?? 0) + 1;
    }
    for (final String c in info.companies) {
      if (c.trim().isEmpty) continue;
      companyCount[c] = (companyCount[c] ?? 0) + 1;
    }
  }
  return TmdbFacets(
    networks: _ranked(networkCount),
    companies: _ranked(companyCount),
  );
});

List<TmdbFacet> _ranked(Map<String, int> counts) {
  final List<MapEntry<String, int>> entries = counts.entries.toList()
    ..sort((MapEntry<String, int> a, MapEntry<String, int> b) {
      final int byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return entries
      .take(12)
      .map(
        (MapEntry<String, int> e) => TmdbFacet(name: e.key, sample: e.value),
      )
      .toList(growable: false);
}

/// 发现页的平台 + 公司聚合结果。
class TmdbFacets {
  const TmdbFacets({required this.networks, required this.companies});

  const TmdbFacets.empty() : networks = const <TmdbFacet>[], companies = const <TmdbFacet>[];

  final List<TmdbFacet> networks;
  final List<TmdbFacet> companies;

  bool get isEmpty => networks.isEmpty && companies.isEmpty;
}