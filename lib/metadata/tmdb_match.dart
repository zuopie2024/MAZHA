/// 统一详情页的 TMDB 匹配规则（纯函数，可单测）。
///
/// 目标：**宁可匹配不到，也不张冠李戴**。
/// - 片名必须对得上（归一化后完全相等，或用原名）；
/// - 年份能确认时，差 1 年以内才算；差更多直接排除；
/// - 类型能判断时，电影只匹配 movie，剧集/动漫只匹配 tv；
/// - 最高分与次高分差距不够大 → 视为不确定，返回 null。
library;

import 'tmdb_models.dart';

/// 站源侧用来发起匹配的信息。
class TmdbQuery {
  const TmdbQuery({
    required this.title,
    this.originalTitle = '',
    this.year = '',
    this.typeName = '',
  });

  final String title;
  final String originalTitle;
  final String year;
  final String typeName;

  /// 从站源 `typeName` / 备注推断 TMDB 侧类型；判断不出来返回 null。
  TmdbKind? get kindHint {
    final text = typeName;
    const tvMarkers = <String>['剧', '动漫', '动画', '番', '综艺', '纪录', 'TV', 'tv'];
    const movieMarkers = <String>['电影', '影片', '剧场版', 'MOVIE', 'movie'];
    for (final marker in movieMarkers) {
      if (text.contains(marker)) {
        return TmdbKind.movie;
      }
    }
    for (final marker in tvMarkers) {
      if (text.contains(marker)) {
        return TmdbKind.tv;
      }
    }
    return null;
  }

  int get yearValue => int.tryParse(year.trim().replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  @override
  bool operator ==(Object other) =>
      other is TmdbQuery &&
      other.title == title &&
      other.originalTitle == originalTitle &&
      other.year == year &&
      other.typeName == typeName;

  @override
  int get hashCode => Object.hash(title, originalTitle, year, typeName);
}

/// 归一化片名：去空白、标点、繁简不处理（TMDB 中文名通常一致），转小写。
String normalizeWorkTitle(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[\s\u3000]+'), '')
    .replaceAll(RegExp(r'[·・:：\-—_/\\|,.，。!！?？"“”' r"'‘’()（）\[\]【】《》<>]"), '');

/// 给候选打分；返回 null 表示明确不匹配。
int? scoreCandidate(TmdbCandidate candidate, TmdbQuery query) {
  final wanted = <String>{
    normalizeWorkTitle(query.title),
    if (query.originalTitle.trim().isNotEmpty)
      normalizeWorkTitle(query.originalTitle),
  }..removeWhere((e) => e.isEmpty);
  if (wanted.isEmpty) {
    return null;
  }
  final titleKey = normalizeWorkTitle(candidate.title);
  final originalKey = normalizeWorkTitle(candidate.originalTitle);
  final titleHit = wanted.contains(titleKey) || wanted.contains(originalKey);
  if (!titleHit) {
    return null;
  }

  final kindHint = query.kindHint;
  if (kindHint != null && candidate.kind != kindHint) {
    return null;
  }

  final wantedYear = query.yearValue;
  final candidateYear = int.tryParse(candidate.year) ?? 0;
  var score = 10;
  if (titleKey == normalizeWorkTitle(query.title)) {
    score += 2;
  }
  if (wantedYear > 0 && candidateYear > 0) {
    final diff = (wantedYear - candidateYear).abs();
    if (diff == 0) {
      score += 6;
    } else if (diff == 1) {
      score += 2;
    } else {
      return null;
    }
  }
  if (kindHint != null) {
    score += 1;
  }
  return score;
}

/// 从候选里挑出唯一可信的一条；不确定就返回 null。
TmdbCandidate? pickBestCandidate(
  List<TmdbCandidate> candidates,
  TmdbQuery query, {
  int minScore = 12,
  int minMargin = 2,
}) {
  TmdbCandidate? best;
  var bestScore = -1;
  var secondScore = -1;
  for (final candidate in candidates) {
    final score = scoreCandidate(candidate, query);
    if (score == null) {
      continue;
    }
    if (score > bestScore) {
      secondScore = bestScore;
      bestScore = score;
      best = candidate;
    } else if (score > secondScore) {
      secondScore = score;
    }
  }
  if (best == null || bestScore < minScore) {
    return null;
  }
  // 两条候选打分接近（同年同名不同版本）→ 不强行关联。
  if (secondScore >= 0 && bestScore - secondScore < minMargin) {
    return null;
  }
  return best;
}
