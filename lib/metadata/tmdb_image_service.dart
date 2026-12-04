/// TMDB 图片 URL 统一服务（SOURCE-P3-3-FIX-3）。
///
/// 全项目只在这里拼 TMDB 图片地址：页面不得再硬编码 `image.tmdb.org/t/p/w500`。
library;

import 'tmdb_config.dart';
import 'tmdb_image_base.dart';

class TmdbImageService {
  const TmdbImageService(this.config, {this.imageBase = ''});

  final TmdbImageConfig config;

  /// YXI-P0-A：自定义图片基址（代理 / CDN），空字符串表示使用官方域名。
  final String imageBase;

  /// 全局生效的配置：由 provider 在 /configuration 拉取/缓存命中后写入，
  /// 客户端解析 TMDB JSON 时用它拼地址。
  static TmdbImageConfig active = TmdbImageConfig.fallback;

  /// 全局生效的自定义图片基址（YXI-P0-A）：provider 写入后，
  /// 客户端在解析阶段拼出的 URL 也会走代理 / CDN。
  static String activeImageBase = '';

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

    return urlAt(raw, pickSize(kind));
  }

  /// 指定尺寸档生成 URL（失败回退链会用到 `original` 档）。
  String? urlAt(String? path, String size) {
    final String raw = (path ?? '').trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    final String base = resolveTmdbImageBase(
      configured: imageBase.isNotEmpty ? imageBase : activeImageBase,
      secureBaseUrl: config.secureBaseUrl,
    );
    return applyTmdbImageBase(base: base, size: size, file: raw);
  }

  /// YXI-P0-A：失败回退链（先按用途档，再 `original`）。
  ///
  /// 只返回去重后的候选地址，是否真的降级由加载组件决定；
  /// 这里不做探测，避免一次渲染打两次网络。
  List<String> candidates(String? path, TmdbImageKind kind) {
    final String? sized = url(path, kind);
    if (sized == null) return const <String>[];
    final List<String> chain = <String>[sized];
    final String? original = urlAt(path, 'original');
    if (original != null && original != sized) chain.add(original);
    // 官方域名的第二条命：`images.tmdb.org` 与 `image.tmdb.org` 是同源 CDN 的两个域名，
    // 其中一个被按 SNI 阻断时（上游 PR #268 / issue #237，中国移动实测 TLS 被重置），
    // 换另一个域名往往还能出图。自定义代理/CDN 地址不参与改写。
    for (final String url in List<String>.of(chain)) {
      final String? alternate = tmdbImageAlternateHost(url);
      if (alternate != null && !chain.contains(alternate)) chain.add(alternate);
    }
    return chain;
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
