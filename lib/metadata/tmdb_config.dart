/// TMDB `/3/configuration` 图片配置模型（SOURCE-P3-3-FIX-3）。
///
/// 设计要点：
/// - 只描述「图片基址 + 各用途可用尺寸 + change_keys」，不在 UI 里解析原始 JSON；
/// - 任何字段缺失都回落到安全默认值，保证发现页不会因配置接口失败而空白；
/// - 尺寸列表按接口返回动态使用，不假设固定。
library;

/// 图片用途（决定「期望宽度」与默认尺寸档）。
enum TmdbImageKind {
  /// 发现页/详情页背景大图。
  backdrop,

  /// 电影/剧集海报。
  poster,

  /// 演员/导演头像。
  profile,

  /// 影视 Logo。
  logo,

  /// 剧照、剧集缩略图。
  still,
}

class TmdbImageConfig {
  const TmdbImageConfig({
    required this.secureBaseUrl,
    required this.backdropSizes,
    required this.posterSizes,
    required this.logoSizes,
    required this.profileSizes,
    required this.stillSizes,
    this.changeKeys = const <String>[],
    this.fetchedAt,
  });

  /// 官方默认值：接口失败且无缓存时使用（尺寸取自 TMDB 公开文档的常见档位）。
  ///
  /// `secureBaseUrl` 用 `images.tmdb.org`：上游 PR #268 实测 `image.tmdb.org`
  /// 在中国移动等网络里 TLS 会被按 SNI 重置，而两者是同一份 CDN。
  static const TmdbImageConfig fallback = TmdbImageConfig(
    secureBaseUrl: 'https://images.tmdb.org/t/p/',
    backdropSizes: <String>['w300', 'w780', 'w1280', 'original'],
    posterSizes: <String>['w92', 'w154', 'w185', 'w342', 'w500', 'w780', 'original'],
    logoSizes: <String>['w45', 'w92', 'w154', 'w185', 'w300', 'w500', 'original'],
    profileSizes: <String>['w45', 'w185', 'h632', 'original'],
    stillSizes: <String>['w92', 'w185', 'w300', 'original'],
  );

  final String secureBaseUrl;
  final List<String> backdropSizes;
  final List<String> posterSizes;
  final List<String> logoSizes;
  final List<String> profileSizes;
  final List<String> stillSizes;

  /// 后续增量同步用；本阶段只保存，不驱动任何加载逻辑。
  final List<String> changeKeys;

  /// 拉取时间（本地缓存新鲜度判断）。
  final DateTime? fetchedAt;

  bool get isValid => secureBaseUrl.startsWith('https://');

  List<String> sizesOf(TmdbImageKind kind) {
    switch (kind) {
      case TmdbImageKind.backdrop:
        return backdropSizes;
      case TmdbImageKind.poster:
        return posterSizes;
      case TmdbImageKind.profile:
        return profileSizes;
      case TmdbImageKind.logo:
        return logoSizes;
      case TmdbImageKind.still:
        return stillSizes;
    }
  }

  /// 该用途「期望宽度」：服务据此挑不小于需求的最近档位。
  static int desiredWidth(TmdbImageKind kind) {
    switch (kind) {
      case TmdbImageKind.backdrop:
        return 1280;
      case TmdbImageKind.poster:
        return 500;
      case TmdbImageKind.profile:
        return 185;
      case TmdbImageKind.logo:
        return 300;
      case TmdbImageKind.still:
        return 300;
    }
  }

  /// 从接口返回的 `images` 节点构造；缺失字段回落到 fallback 的对应项。
  static TmdbImageConfig fromImages(
    Map<dynamic, dynamic> images, {
    List<String> changeKeys = const <String>[],
    DateTime? fetchedAt,
  }) {
    List<String> read(String key, List<String> fallbackSizes) {
      final Object? raw = images[key];
      if (raw is! List) return fallbackSizes;
      final List<String> sizes = raw
          .map((Object? e) => '$e'.trim())
          .where((String e) => e.isNotEmpty)
          .toList(growable: false);
      return sizes.isEmpty ? fallbackSizes : sizes;
    }

    final Object? base = images['secure_base_url'];
    final String secureBase = (base is String && base.trim().startsWith('http'))
        ? base.trim()
        : fallback.secureBaseUrl;

    return TmdbImageConfig(
      secureBaseUrl: secureBase.endsWith('/') ? secureBase : '$secureBase/',
      backdropSizes: read('backdrop_sizes', fallback.backdropSizes),
      posterSizes: read('poster_sizes', fallback.posterSizes),
      logoSizes: read('logo_sizes', fallback.logoSizes),
      profileSizes: read('profile_sizes', fallback.profileSizes),
      stillSizes: read('still_sizes', fallback.stillSizes),
      changeKeys: changeKeys,
      fetchedAt: fetchedAt,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'secure_base_url': secureBaseUrl,
    'backdrop_sizes': backdropSizes,
    'poster_sizes': posterSizes,
    'logo_sizes': logoSizes,
    'profile_sizes': profileSizes,
    'still_sizes': stillSizes,
    'change_keys': changeKeys,
    'fetched_at': fetchedAt?.toIso8601String(),
  };

  static TmdbImageConfig? fromJson(Map<String, dynamic> json) {
    if (json['secure_base_url'] is! String) return null;
    final Object? keys = json['change_keys'];
    return TmdbImageConfig(
      secureBaseUrl: '${json['secure_base_url']}',
      backdropSizes: _strings(json['backdrop_sizes'], fallback.backdropSizes),
      posterSizes: _strings(json['poster_sizes'], fallback.posterSizes),
      logoSizes: _strings(json['logo_sizes'], fallback.logoSizes),
      profileSizes: _strings(json['profile_sizes'], fallback.profileSizes),
      stillSizes: _strings(json['still_sizes'], fallback.stillSizes),
      changeKeys: keys is List
          ? keys.map((Object? e) => '$e').toList(growable: false)
          : const <String>[],
      fetchedAt: DateTime.tryParse('${json['fetched_at'] ?? ''}'),
    );
  }

  static List<String> _strings(Object? raw, List<String> fallbackSizes) {
    if (raw is! List) return fallbackSizes;
    final List<String> list = raw
        .map((Object? e) => '$e')
        .where((String e) => e.isNotEmpty)
        .toList(growable: false);
    return list.isEmpty ? fallbackSizes : list;
  }

  bool isFresh({DateTime? now, Duration ttl = const Duration(days: 7)}) {
    final DateTime? at = fetchedAt;
    if (at == null) return false;
    return (now ?? DateTime.now()).difference(at) < ttl;
  }
}
