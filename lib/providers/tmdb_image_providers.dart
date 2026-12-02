import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_endpoint.dart';
import 'package:m3_catvod/metadata/tmdb_settings.dart';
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

/// YXI-P0-A：实际生效的图片基址（代理 / CDN）。
///
/// 两级来源，**先用户、后连接方式**：
/// 1. 用户在「图片域名」里填了就用它（与 API 基址分开存，改代理不会动元数据来源）；
/// 2. 留空则跟随连接方式：直连 → 官方 `image.tmdb.org/t/p`，
///    内置反代 / 自定义 → 该根域下的 `/t/p`。
///
/// 第 2 条是本轮补的：以前留空恒等于官方域名，选了内置反代的机器
/// 「API 通、海报灰」，诊断还看不出问题。
final tmdbImageBaseProvider = FutureProvider<String>((ref) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final String? saved = prefs.getString(kTmdbImageBasePref);
  // 偏好未写过时才看编译期默认值（验收用；正常构建为空字符串）。
  final String configured = saved ?? _envImageBaseDefault;
  final TmdbConnectionMode mode = await loadTmdbMode();
  // 自定义档的根域存在凭证的 `baseUrl` 里，这里读它来推导 `/t/p`。
  final TmdbCredentials credentials = await ref.watch(
    tmdbCredentialsProvider.future,
  );
  return normalizeTmdbImageBase(
    tmdbResolveImageBase(
      mode: mode,
      customRoot: credentials.baseUrl,
      configuredImageBase: configured,
    ),
  );
});

/// 让 `TmdbImageService.activeImageBase` 与当前连接方式保持一致。
///
/// **解析 TMDB JSON 之前必须 await 它**：卡片 / 详情的图片 URL 是在解析阶段
/// 拼好的（`TmdbImageService.active` + `activeImageBase`），基址晚到就再也改
/// 不回来 —— 现象就是「连接方式配了内置反代，发现页仍在打官方 image.tmdb.org」。
/// 发现页趋势、Hero、公司分区都要在解析前调用一次。
Future<void> ensureTmdbImageBase(Ref ref) async {
  final String base = await ref.watch(tmdbImageBaseProvider.future);
  TmdbImageService.activeImageBase = normalizeTmdbImageBase(base);
}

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

