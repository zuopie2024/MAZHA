/// TMDB 影视资料模型（P3-2）。
///
/// 只承载**真实**返回的字段：拿不到就是空串/空列表，不做占位、也不猜。
library;

enum TmdbKind { movie, tv }

class TmdbPerson {
  const TmdbPerson({required this.name, this.role = ''});

  final String name;

  /// 演员是角色名，编剧/导演是职务（Director / Writer / Screenplay）。
  final String role;
}

/// 一部作品在 TMDB 侧的完整资料。
class TmdbInfo {
  const TmdbInfo({
    required this.id,
    required this.kind,
    required this.title,
    this.originalTitle = '',
    this.overview = '',
    this.posterUrl = '',
    this.backdropUrl = '',
    this.year = '',
    this.genres = const <String>[],
    this.runtimeMinutes = 0,
    this.voteAverage = 0,
    this.directors = const <String>[],
    this.writers = const <String>[],
    this.cast = const <TmdbPerson>[],
    this.companies = const <String>[],
    this.networks = const <String>[],
  });

  final int id;
  final TmdbKind kind;
  final String title;
  final String originalTitle;
  final String overview;
  final String posterUrl;
  final String backdropUrl;
  final String year;
  final List<String> genres;
  final int runtimeMinutes;
  final double voteAverage;
  final List<String> directors;
  final List<String> writers;
  final List<TmdbPerson> cast;
  final List<String> companies;

  /// 播出平台：电影为空，剧集取 `networks`。
  final List<String> networks;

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
