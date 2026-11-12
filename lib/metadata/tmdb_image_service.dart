/// TMDB 图片 URL 统一服务（SOURCE-P3-3-FIX-3）。
///
/// 全项目只在这里拼 TMDB 图片地址：页面不得再硬编码 `image.tmdb.org/t/p/w500`。
library;

import 'tmdb_config.dart';

class TmdbImageService {
  const TmdbImageService(this.config);

  final TmdbImageConfig config;

  /// 全局生效的配置：由 provider 在 /configuration 拉取/缓存命中后写入，	mdbImage() 用它。
  static TmdbImageConfig active = TmdbImageConfig.fallback;

  /// 生成图片 URL。
  ///
  /// - `path` 为空 → null（不拼无效地址）；
  /// - `path` 已是完整 http(s) URL → 原样返回（不重复拼接）；
  /// - 统一去掉/补齐前导 `/`，避免双斜杠；
  /// - 尺寸按用途从接口返回的列表里选：优先不小于期望宽度的最小档，
  ///   没有更大的就取最大一档；列表异常时用默认档。
  String? url(String? path, TmdbImageKind kind) {
    final String raw = (path ?? '').trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;

    final String size = pickSize(kind);
    final String base = config.secureBaseUrl.endsWith('/')
        ? config.secureBaseUrl
        : '${config.secureBaseUrl}/';
    final String clean = raw.startsWith('/') ? raw.substring(1) : raw;
    return '$base$size/$clean';
  }

  /// 按用途挑尺寸档。
  String pickSize(TmdbImageKind kind) {
    final List<String> sizes = config.sizesOf(kind);
    final int desired = TmdbImageConfig.desiredWidth(kind);
    final List<String> normalized = sizes
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);
    if (normalized.isEmpty) return _defaultSize(kind);

    String? best;
    int bestWidth = 1 << 30;
    String? largest;
    int largestWidth = 0;
    for (final String size in normalized) {
      final int width = _widthOf(size);
      if (width <= 0) {
        // 无法解析（例如 original）时兜底当作「最大」。
        largest ??= size;
        continue;
      }
      if (width >= desired && width < bestWidth) {
        best = size;
        bestWidth = width;
      }
      if (width > largestWidth) {
        largest = size;
        largestWidth = width;
      }
    }
    return best ?? largest ?? _defaultSize(kind);
  }

  static int _widthOf(String size) {
    final RegExpMatch? match = RegExp(r'^w(\d+)$').firstMatch(size);
    if (match == null) return 0;
    return int.tryParse(match.group(1) ?? '') ?? 0;
  }

  static String _defaultSize(TmdbImageKind kind) {
    switch (kind) {
      case TmdbImageKind.backdrop:
        return 'w1280';
      case TmdbImageKind.poster:
        return 'w500';
      case TmdbImageKind.profile:
        return 'w185';
      case TmdbImageKind.logo:
        return 'w300';
      case TmdbImageKind.still:
        return 'w300';
    }
  }
}
