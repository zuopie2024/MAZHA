import 'tmdb_config.dart';
import 'tmdb_image_service.dart';

/// 发现页 / 影视卡片（SOURCE-P3-3 发现页）。
///
/// 这是 TMDB 列表类接口（trending / popular）的轻量条目，只承载展示所需字段；
/// 需要完整资料（演员、平台、公司）时再用 `TmdbClient.info` 取详情。
class TmdbCard {
  const TmdbCard({
    required this.id,
    required this.kind,
    required this.title,
    this.overview = '',
    this.posterUrl = '',
    this.backdropUrl = '',
    this.year = '',
    this.voteAverage = 0,
    this.subtitle = '',
    this.profileUrl = '',
  });

  final int id;

  /// `movie` / `tv` / `person`。
  final String kind;
  final String title;
  final String overview;
  final String posterUrl;
  final String backdropUrl;
  final String year;
  final double voteAverage;

  /// 人物：known_for_department 或代表作品；影视：空。
  final String subtitle;

  /// 人物头像（w185）。
  final String profileUrl;

  bool get isPerson => kind == 'person';

  /// 从 TMDB 原始 JSON 构造（详情页的 `recommendations.results` 也走这里）。
  factory TmdbCard.fromJson(Map<String, Object?> json, String kind) {
    String pathOf(Object? value) {
      final path = '${value ?? ''}';
      return path.startsWith('/') ? tmdbImage(path) : '';
    }

    final title = '${json['title'] ?? json['name'] ?? ''}'.trim();
    final date = '${json['release_date'] ?? json['first_air_date'] ?? ''}';
    return TmdbCard(
      id: (json['id'] as num?)?.round() ?? 0,
      kind: kind,
      title: title,
      overview: '${json['overview'] ?? ''}'.trim(),
      posterUrl: pathOf(json['poster_path']),
      backdropUrl: pathOf(json['backdrop_path']),
      year: date.length >= 4 ? date.substring(0, 4) : '',
      voteAverage: (json['vote_average'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// 发现页的一个聚合分区（平台 / 公司），来自真实影视条目的关联字段。
class TmdbFacet {
  const TmdbFacet({required this.name, this.logoUrl = '', this.sample = 0});

  final String name;
  final String logoUrl;
  final int sample;
}

/// 把相对路径拼成 TMDB CDN 地址。
/// 兼容旧调用：统一走 [TmdbImageService]（默认使用 fallback 配置）。
/// 页面应优先使用 	mdbImageServiceProvider 拿到的服务，以便按接口尺寸动态选择。
String tmdbImage(String path, {TmdbImageKind kind = TmdbImageKind.poster}) {
  return TmdbImageService(TmdbImageService.active).url(path, kind) ?? '';
}
