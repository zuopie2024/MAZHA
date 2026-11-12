import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';

/// 平台 / 公司作品集合的查询键：kind + 真实筛选条件（provider / company）。
class TmdbCollectionQuery {
  const TmdbCollectionQuery({required this.kind, required this.query});

  final String kind;
  final Map<String, Object?> query;

  @override
  bool operator ==(Object other) {
    if (other is! TmdbCollectionQuery) {
      return false;
    }
    if (other.kind != kind || other.query.length != query.length) {
      return false;
    }
    for (final MapEntry<String, Object?> entry in query.entries) {
      if (other.query[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(kind, Object.hashAllUnordered(query.entries.map(
        (MapEntry<String, Object?> e) => Object.hash(e.key, e.value),
      )));
}

/// 当前地区的播出平台（真实 Watch Providers + 官方 Logo）。
final tmdbWatchProvidersProvider = FutureProvider<TmdbProviderCatalog>((ref) {
  return ref.watch(tmdbClientProvider).watchProviders();
});

/// 制作公司：从 Hero 详情里已解析的真实 company 引用聚合去重。
final tmdbCompanyRefsProvider = FutureProvider<List<TmdbRef>>((ref) async {
  final List<TmdbHeroItem> items =
      await ref.watch(tmdbHeroItemsProvider.future);
  final Map<int, TmdbRef> seen = <int, TmdbRef>{};
  for (final TmdbHeroItem item in items) {
    for (final TmdbRef ref0 in item.info?.companyRefs ?? const <TmdbRef>[]) {
      seen.putIfAbsent(ref0.id, () => ref0);
    }
  }
  final List<TmdbRef> out = seen.values.toList()
    ..sort((TmdbRef a, TmdbRef b) => a.name.compareTo(b.name));
  return out;
});

/// 集合作品：走真实 `/discover/movie|tv`。
final tmdbCollectionProvider =
    FutureProvider.family<TmdbFeed<TmdbCard>, TmdbCollectionQuery>(
  (ref, TmdbCollectionQuery key) =>
      ref.watch(tmdbClientProvider).discover(kind: key.kind, query: key.query),
);
