import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_base.dart';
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
  final String imageBase = ref.watch(tmdbImageBaseProvider).value ?? '';
  final TmdbImageService service = TmdbImageService(config, imageBase: imageBase);
  // 客户端解析 TMDB JSON 时用的是 `TmdbImageService.active`（配置）
  // 与 `activeImageBase`（自定义基址），两者都要同步，
  // 否则列表页 / 详情页在解析阶段拼出的仍是官方域名。
  TmdbImageService.active = config;
  TmdbImageService.activeImageBase = normalizeTmdbImageBase(imageBase);
  return service;
});

/// YXI-P0-A：自定义图片基址（代理 / CDN）。
///
/// 与 API 基址分开存储：改代理不会动元数据来源，反之亦然。
final tmdbImageBaseProvider = FutureProvider<String>((ref) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final String? saved = prefs.getString(kTmdbImageBasePref);
  if (saved != null) return normalizeTmdbImageBase(saved);
  // 偏好未写过时才看编译期默认值（验收用；正常构建为空字符串）。
  return normalizeTmdbImageBase(_envImageBaseDefault);
});

/// 编译期图片基址默认值：`--dart-define=TMDB_IMAGE_BASE=https://…/t/p/`。
///
/// 仅供验收构建注入三态（错误 / 清空 / 正常），不写偏好、不改官方逻辑；
/// 正常构建没有这个 define，取值即空字符串 → 行为与之前完全一致。
const String _envImageBaseDefault = String.fromEnvironment('TMDB_IMAGE_BASE');

/// 保存图片基址（空字符串 = 回到官方域名）。
///
/// 保存后调用方需要 `ref.invalidate(tmdbImageBaseProvider)` 让服务重建。
Future<void> saveTmdbImageBase(String raw) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final String normalized = normalizeTmdbImageBase(raw);
  if (normalized.isEmpty) {
    await prefs.remove(kTmdbImageBasePref);
  } else {
    await prefs.setString(kTmdbImageBasePref, normalized);
  }
}

