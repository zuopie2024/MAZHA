/// TMDB 影视资料模型（P3-2 / P3-4）。
///
/// 只承载**真实**返回的字段：拿不到就是空串/空列表，不做占位、也不猜。
library;

import 'package:m3_catvod/metadata/tmdb_card.dart';

enum TmdbKind { movie, tv }

class TmdbPerson {
  const TmdbPerson({
    required this.name,
    this.role = '',
    this.profilePath = '',
    this.id = 0,
  });

  final String name;

  /// 演员是角色名，编剧/导演是职务（Director / Writer / Screenplay）。
  final String role;

  /// TMDB `profile_path`（形如 `/abc.jpg`）；为空表示 TMDB 没有人物照片。
  ///
  /// P1-B6：头像用真实资料图，拿不到才退回姓名首字，不用假图。
  final String profilePath;

  /// TMDB 人物 ID（点开人物详情用；0 表示未知）。
  final int id;
}

/// 一张 TMDB 图片。`language` 为空串表示「无语言」（null 标记），
/// 任何界面语言下都可以作为回退。
class TmdbImage {
  const TmdbImage({
    required this.path,
    this.language = '',
    this.width = 0,
    this.height = 0,
    this.vote = 0,
  });

  final String path;
  final String language;
  final int width;
  final int height;
  final double vote;
}

/// 地区可用的观看平台（Watch Providers）。
/// 官方预告片（TMDB `/videos`）。
///
/// 只收 YouTube 源：TMDB 只给 key，不给直链；没有直链就不播，
/// 不用第三方解析去「凑」一个能播的地址。
class TmdbVideo {
  const TmdbVideo({
    required this.key,
    required this.site,
    required this.type,
    this.name = "",
    this.official = false,
    this.language = "",
  });

  final String key;
  final String site;
  final String type;
  final String name;
  final bool official;
  final String language;

  bool get playable => site == "YouTube" && key.isNotEmpty;

  String get watchUrl => "https://www.youtube.com/watch?v=$key";

  static List<TmdbVideo> listOf(Object? raw) {
    if (raw is! List) {
      return const <TmdbVideo>[];
    }
    final out = <TmdbVideo>[];
    for (final Object? item in raw) {
      if (item is! Map) {
        continue;
      }
      final String key = "${item["key"] ?? ""}".trim();
      if (key.isEmpty) {
        continue;
      }
      out.add(
        TmdbVideo(
          key: key,
          site: "${item["site"] ?? ""}",
          type: "${item["type"] ?? ""}",
          name: "${item["name"] ?? ""}".trim(),
          official: item["official"] == true,
          language: "${item["iso_639_1"] ?? ""}",
        ),
      );
    }
    return out;
  }
}

class TmdbProvider {
  const TmdbProvider({required this.name, this.logoUrl = ''});

  final String name;
  final String logoUrl;
}

/// 按界面语言挑图：优先同语言 → 无语言标记 → 英语 → 票数最高的任意一张。
/// 永远不会因为「该语言没有图」而返回空。
/// 平台 / 制作公司在 TMDB 里的引用：真实 id + 官方 Logo 路径。
class TmdbRef {
  const TmdbRef({required this.id, required this.name, this.logoPath = ''});

  final int id;
  final String name;
  final String logoPath;

  bool get hasLogo => logoPath.isNotEmpty;

  static List<TmdbRef> listOf(Object? raw, {String titleKey = 'name'}) {
    if (raw is! List) {
      return const <TmdbRef>[];
    }
    final List<TmdbRef> out = <TmdbRef>[];
    for (final Object? row in raw) {
      if (row is! Map) {
        continue;
      }
      final Object? id = row['id'];
      if (id is! int) {
        continue;
      }
      out.add(
        TmdbRef(
          id: id,
          name: '${row[titleKey] ?? ''}'.trim(),
          logoPath: '${row['logo_path'] ?? ''}',
        ),
      );
    }
    return out;
  }
}

TmdbImage? pickLocalizedImage(List<TmdbImage> images, String language) {
  if (images.isEmpty) {
    return null;
  }
  bool sameLang(TmdbImage image) =>
      image.language.toLowerCase() == language.toLowerCase();
  final matches = images.where(sameLang).toList()
    ..sort((a, b) => b.vote.compareTo(a.vote));
  if (matches.isNotEmpty) {
    return matches.first;
  }
  final neutral = images.where((image) => image.language.isEmpty).toList()
    ..sort((a, b) => b.vote.compareTo(a.vote));
  if (neutral.isNotEmpty) {
    return neutral.first;
  }
  final english = images.where((image) => image.language == 'en').toList()
    ..sort((a, b) => b.vote.compareTo(a.vote));
  if (english.isNotEmpty) {
    return english.first;
  }
  final all = List<TmdbImage>.of(images)
    ..sort((a, b) => b.vote.compareTo(a.vote));
  return all.first;
}

/// 一部作品在 TMDB 侧的完整资料。
/// 播出平台目录：带上实际生效的地区（当前地区没有数据时回退 US）。
class TmdbProviderCatalog {
  const TmdbProviderCatalog({required this.region, required this.items});

  final String region;
  final List<TmdbRef> items;

  bool get isEmpty => items.isEmpty;
}

class TmdbInfo {
  const TmdbInfo({
    required this.id,
    required this.kind,
    required this.title,
    this.originalTitle = '',
    this.overview = '',
    this.tagline = '',
    this.posterUrl = '',
    this.backdropUrl = '',
    this.logoUrl = '',
    this.year = '',
    this.releaseDate = '',
    this.status = '',
    this.originalLanguage = '',
    this.countries = const <String>[],
    this.genres = const <String>[],
    this.runtimeMinutes = 0,
    this.episodeCount = 0,
    this.seasonCount = 0,
    this.voteAverage = 0,
    this.directors = const <String>[],
    this.writers = const <String>[],
    this.cast = const <TmdbPerson>[],
    this.companies = const <String>[],
    this.networks = const <String>[],
    this.providers = const <TmdbProvider>[],
    this.companyRefs = const <TmdbRef>[],
    this.stills = const <TmdbImage>[],
    this.recommendations = const <TmdbCard>[],
    this.videos = const <TmdbVideo>[],
  });

  final int id;
  final TmdbKind kind;
  final String title;
  final String originalTitle;
  final String overview;
  final String tagline;

  /// 已按界面语言挑选过的图片地址。
  final String posterUrl;
  final String backdropUrl;
  final String logoUrl;

  final String year;
  final String releaseDate;
  final String status;
  final String originalLanguage;
  final List<String> countries;
  final List<String> genres;
  final int runtimeMinutes;
  final int episodeCount;
  final int seasonCount;
  final double voteAverage;
  final List<String> directors;
  final List<String> writers;
  final List<TmdbPerson> cast;
  final List<String> companies;

  /// 播出平台：电影为空，剧集取 `networks`。
  final List<String> networks;

  /// 该地区真实可用的观看平台（Watch Providers），与站源资源无关。
  final List<TmdbProvider> providers;

  /// 制作公司（真实 id + Logo），发现页公司与公司作品集用。
  final List<TmdbRef> companyRefs;

  /// 剧照（可能为空）。
  final List<TmdbImage> stills;

  /// TMDB 的推荐作品，点击后仍进入同一套统一详情页。
  final List<TmdbCard> recommendations;

  /// 官方预告片列表（已按语言/官方优先排好）。
  final List<TmdbVideo> videos;

  /// 最合适的预告片：官方 + 当前语言优先，其次任意官方，最后第一条。
  TmdbVideo? bestTrailer(String language) {
    final playable = videos.where((TmdbVideo v) => v.playable).toList();
    if (playable.isEmpty) {
      return null;
    }
    final exact = playable.where(
      (TmdbVideo v) => v.official && v.language == language,
    );
    if (exact.isNotEmpty) return exact.first;
    final official = playable.where((TmdbVideo v) => v.official);
    if (official.isNotEmpty) return official.first;
    final sameLang = playable.where((TmdbVideo v) => v.language == language);
    if (sameLang.isNotEmpty) return sameLang.first;
    return playable.first;
  }

  bool get isEmpty => title.isEmpty;
}

/// 搜索结果里的一条候选（只保留匹配需要的字段）。
class TmdbCandidate {
  const TmdbCandidate({
    required this.id,
    required this.kind,
    required this.title,
    this.originalTitle = '',
    this.year = '',
    this.popularity = 0,
  });

  final int id;
  final TmdbKind kind;
  final String title;
  final String originalTitle;
  final String year;
  final double popularity;
}

/// TMDB **资料季**（P1-D1）。
///
/// 只描述 TMDB 侧的季信息，与站源线路/选集**没有映射关系**：
/// 切季只改这里的展示，站源的线路、集名、顺序、播放索引一律不动。
class TmdbSeasonInfo {
  const TmdbSeasonInfo({
    required this.seasonNumber,
    required this.name,
    required this.overview,
    required this.airDate,
    required this.episodeCount,
    required this.posterUrl,
  });

  final int seasonNumber;
  final String name;
  final String overview;
  final String airDate;
  final int episodeCount;
  final String posterUrl;

  bool get isEmpty =>
      name.isEmpty && overview.isEmpty && episodeCount == 0;
}