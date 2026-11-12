import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';

import 'package:m3_catvod/providers/tmdb_providers.dart';

/// 单个发现页模块的列表数据。
///
/// 每个模块独立 FutureProvider：一个模块失败不会影响其它模块，
/// 重试只需 `ref.invalidate(tmdbModuleProvider(module))`。
final tmdbModuleProvider =
    FutureProvider.family<TmdbFeed<TmdbCard>, TmdbModule>((ref, module) {
  return ref.watch(tmdbClientProvider).module(module);
});
