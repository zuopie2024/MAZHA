/// TMDB 影视资料模型（P3-2 / P3-4）。
///
/// 只承载**真实**返回的字段：拿不到就是空串/空列表，不做占位、也不猜。
library;

import 'package:m3_catvod/metadata/tmdb_card.dart';

enum TmdbKind { movie, tv }

class TmdbPerson {
  const TmdbPerson({required this.name, this.role = ''});

  final String name;

  /// 演员是角色名，编剧/导演是职务（Director / Writer / Screenplay）。
  final String role;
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
class TmdbProvider {
  const TmdbProvider({required this.name, this.logoUrl = ''});

  final String name;
  final String logoUrl;
}

/// 按界面语言挑图：优先同语言 → 无语言标记 → 英语 → 票数最高的任意一张。
/// 永远不会因为「该语言没有图」而返回空。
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
    this.stills = const <TmdbImage>[],
    this.recommendations = const <TmdbCard>[],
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

  /// 剧照（可能为空）。
  final List<TmdbImage> stills;

  /// TMDB 的推荐作品，点击后仍进入同一套统一详情页。
  final List<TmdbCard> recommendations;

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
