/// TMDB 人物 / 公司实体模型（P6-C）。
///
/// 只做「接口 JSON → 不可变模型」的映射，不在这里发请求、不拼图片地址：
/// 图片统一走 `TmdbImageService`，页面不要硬编码 `image.tmdb.org`。
library;

import 'package:m3_catvod/metadata/tmdb_card.dart';

/// 人物作品里的一条：卡片 + 年份 + 角色/部门 + 类型（movie / tv）。
class TmdbCredit {
  const TmdbCredit({
    required this.card,
    required this.kind,
    required this.year,
    this.role = '',
  });

  final TmdbCard card;

  /// `movie` 或 `tv`。
  final String kind;

  /// 上映 / 首播年份；无日期时为空串。
  final String year;

  /// 演员显示角色名，剧组显示部门名；缺省为空。
  final String role;

  String get key => '$kind:${card.id}';

  static TmdbCredit? fromRow(Map<String, Object?> row, {required bool cast}) {
    final String kind = '${row['media_type'] ?? ''}' == 'tv' ? 'tv' : 'movie';
    final TmdbCard card = TmdbCard.fromJson(row, kind);
    if (card.id <= 0 || card.title.trim().isEmpty) {
      return null;
    }
    final String date =
        '${row['release_date'] ?? row['first_air_date'] ?? ''}'.trim();
    final String role = cast
        ? '${row['character'] ?? ''}'.trim()
        : '${row['department'] ?? row['job'] ?? ''}'.trim();
    return TmdbCredit(
      card: card,
      kind: kind,
      year: date.length >= 4 ? date.substring(0, 4) : '',
      role: role,
    );
  }
}

/// 人物详情：基础资料 + 去重后的全部作品（按年份倒序）。
class TmdbPersonDetail {
  const TmdbPersonDetail({
    required this.id,
    required this.name,
    this.biography = '',
    this.birthday = '',
    this.deathday = '',
    this.placeOfBirth = '',
    this.knownFor = '',
    this.profilePath = '',
    this.alsoKnownAs = const <String>[],
    this.credits = const <TmdbCredit>[],
  });

  final int id;
  final String name;
  final String biography;
  final String birthday;
  final String deathday;
  final String placeOfBirth;
  final String knownFor;
  final String profilePath;

  /// 其它语言的姓名（TMDB `also_known_as`），用于「本地化姓名」。
  final List<String> alsoKnownAs;

  final List<TmdbCredit> credits;

  bool get isEmpty => name.trim().isEmpty;

  /// 本地化姓名：优先取与当前语言相近的别名，否则回退原名。
  String localizedName(String language) {
    final String base = language.split(RegExp('[-_]')).first.toLowerCase();
    // 英文直接用 TMDB 原名，别名里可能混着各语言译名。
    if (base.isEmpty || base == 'en') {
      return name;
    }
    for (final String alias in alsoKnownAs) {
      // 简单判定：别名的首字符落在该语言的常见 Unicode 区间即视为本地化姓名。
      if (_looksLike(alias, base)) {
        return alias;
      }
    }
    return name;
  }

  static bool _looksLike(String text, String language) {
    if (text.trim().isEmpty) {
      return false;
    }
    final int code = text.runes.first;
    switch (language) {
      case 'zh':
        return code >= 0x3400 && code <= 0x9FFF;
      case 'ja':
        return (code >= 0x3040 && code <= 0x30FF) || (code >= 0x3400 && code <= 0x9FFF);
      case 'ko':
        return code >= 0xAC00 && code <= 0xD7A3;
      case 'ru':
        return code >= 0x0400 && code <= 0x04FF;
      default:
        return false;
    }
  }

  factory TmdbPersonDetail.fromJson(Map<String, Object?> json) {
    final Object? credits = json['combined_credits'];
    final List<TmdbCredit> merged = <TmdbCredit>[];
    final Set<String> seen = <String>{};
    void take(Object? raw, {required bool cast}) {
      if (raw is! List) {
        return;
      }
      for (final Object? item in raw) {
        if (item is! Map) {
          continue;
        }
        final TmdbCredit? credit =
            TmdbCredit.fromRow(item.cast<String, Object?>(), cast: cast);
        if (credit != null && seen.add(credit.key)) {
          merged.add(credit);
        }
      }
    }

    if (credits is Map) {
      take(credits['cast'], cast: true);
      take(credits['crew'], cast: false);
    }
    merged.sort((TmdbCredit a, TmdbCredit b) {
      final int byYear = b.year.compareTo(a.year);
      if (byYear != 0) {
        return byYear;
      }
      return b.card.voteAverage.compareTo(a.card.voteAverage);
    });

    final List<String> aliases = <String>[];
    final Object? also = json['also_known_as'];
    if (also is List) {
      for (final Object? name in also) {
        final String text = '$name'.trim();
        if (text.isNotEmpty && !aliases.contains(text)) {
          aliases.add(text);
        }
      }
    }

    return TmdbPersonDetail(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: '${json['name'] ?? ''}'.trim(),
      biography: '${json['biography'] ?? ''}'.trim(),
      birthday: '${json['birthday'] ?? ''}'.trim(),
      deathday: '${json['deathday'] ?? ''}'.trim(),
      placeOfBirth: '${json['place_of_birth'] ?? ''}'.trim(),
      knownFor: '${json['known_for_department'] ?? ''}'.trim(),
      profilePath: '${json['profile_path'] ?? ''}'.trim(),
      alsoKnownAs: aliases,
      credits: merged,
    );
  }
}

/// 制作公司详情。
class TmdbCompanyDetail {
  const TmdbCompanyDetail({
    required this.id,
    required this.name,
    this.description = '',
    this.headquarters = '',
    this.originCountry = '',
    this.logoPath = '',
  });

  final int id;
  final String name;
  final String description;
  final String headquarters;
  final String originCountry;
  final String logoPath;

  bool get isEmpty => name.trim().isEmpty;

  factory TmdbCompanyDetail.fromJson(Map<String, Object?> json) {
    return TmdbCompanyDetail(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: '${json['name'] ?? ''}'.trim(),
      description: '${json['description'] ?? ''}'.trim(),
      headquarters: '${json['headquarters'] ?? ''}'.trim(),
      originCountry: '${json['origin_country'] ?? ''}'.trim(),
      logoPath: '${json['logo_path'] ?? ''}'.trim(),
    );
  }
}
