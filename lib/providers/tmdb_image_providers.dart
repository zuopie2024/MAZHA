import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';

/// 图片配置本地缓存键（含时间戳，用于新鲜度判断）。
const String kTmdbImageConfigPref = 'tmdb_image_config_v1';

/// 图片配置：先用本地缓存（有则立刻可用），再后台刷新；失败保持缓存/默认值。
final tmdbImageConfigProvider = FutureProvider<TmdbImageConfig>((ref) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  TmdbImageConfig? cached;
  final String? raw = prefs.getString(kTmdbImageConfigPref);
  if (raw != null) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        cached = TmdbImageConfig.fromJson(decoded);
      }
    } on Object {
      cached = null;
    }
  }
  if (cached != null && cached.isFresh()) {
    TmdbImageService.active = cached;
    unawaited(_refreshInBackground(ref, prefs));
    return cached;
  }
  final TmdbImageConfig? fresh = await _fetch(ref, prefs);
  final TmdbImageConfig result = fresh ?? cached ?? TmdbImageConfig.fallback;
  TmdbImageService.active = result;
  return result;
});

Future<void> _refreshInBackground(Ref ref, SharedPreferences prefs) async {
  await _fetch(ref, prefs);
}

Future<TmdbImageConfig?> _fetch(Ref ref, SharedPreferences prefs) async {
  final TmdbImageConfig? config = await ref
      .read(tmdbClientProvider)
      .configuration();
  if (config == null) return null;
  await prefs.setString(
    kTmdbImageConfigPref,
    jsonEncode(config.toJson()),
  );
  return config;
}

/// 统一的图片服务（页面全部通过它生成 URL）。
final tmdbImageServiceProvider = Provider<TmdbImageService>((ref) {
  final TmdbImageConfig config = ref.watch(tmdbImageConfigProvider).value ??
      TmdbImageConfig.fallback;
  return TmdbImageService(config);
});
