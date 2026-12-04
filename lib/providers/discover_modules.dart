import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_worker_gateway.dart';

import 'package:m3_catvod/providers/tmdb_providers.dart';

/// 单个发现页模块的列表数据。
///
/// 每个模块独立 FutureProvider：一个模块失败不会影响其它模块，
/// 重试只需 `ref.invalidate(tmdbModuleProvider(module))`。
final tmdbModuleProvider =
    FutureProvider.family<TmdbFeed<TmdbCard>, TmdbModule>((ref, module) async {
  final TmdbFeed<TmdbCard> feed = await ref
      .watch(tmdbClientProvider)
      .module(module);
  if (feed.items.isNotEmpty) return feed;
  // 官方 `/3` 走不通时问映匣 Worker：`catalogFeeds` 里有对应口径的榜单
  // （见 `tmdbWorkerFeedFor`），返回的仍是 TMDB 数据。
  final String? workerFeed = tmdbWorkerFeedFor(module.id);
  if (workerFeed == null) return feed;
  final TmdbFeed<TmdbCard> viaWorker = await ref
      .watch(tmdbWorkerGatewayProvider)
      .feed(workerFeed);
  return viaWorker.items.isEmpty ? feed : viaWorker;
});
