import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/metadata/tmdb_entities.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';

/// 人物详情（含 `combined_credits`）。缓存键 = 人物 id + 当前语言（client 由语言/地区重建）。
final tmdbPersonProvider = FutureProvider.family<TmdbPersonDetail?, int>(
  (ref, int id) => ref.watch(tmdbClientProvider).person(id),
);

/// 公司详情。缓存键 = 公司 id + 当前语言。
final tmdbCompanyProvider = FutureProvider.family<TmdbCompanyDetail?, int>(
  (ref, int id) => ref.watch(tmdbClientProvider).company(id),
);
