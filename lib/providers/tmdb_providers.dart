import 'package:flutter_riverpod/flutter_riverpod.dart';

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
