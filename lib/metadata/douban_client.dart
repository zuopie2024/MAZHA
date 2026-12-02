// 移植自 MisaTV lib/services/discover/discover_service.dart 的豆瓣检索链路
// （GPL-3.0，与本项目同协议）。原实现 1357 行覆盖发现页整套；这里只取「按片名
// 找到条目 → 取评分」这一段，并保留上游三条硬规则：
//   1. 联想接口对无 Cookie 请求经常空数组/403，不能当唯一路径；
//   2. 连续 3 次 403/429 才熔断 10 分钟，单次失败不封；
//   3. 任何失败都返回 null，绝不编造分数。
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';

/// 豆瓣条目（只保留对齐评分需要的字段）。
class DoubanSubject {
  const DoubanSubject({
    required this.id,
    required this.title,
    required this.type,
    this.year = '',
    this.subTitle = '',
    this.coverUrl = '',
    this.url = '',
  });

  final String id;
  final String title;
  final String type;
  final String year;
  final String subTitle;
  final String coverUrl;
  final String url;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'type': type,
    'year': year,
    'sub_title': subTitle,
    'img': coverUrl,
    'url': url,
  };

  static DoubanSubject? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final String id = (raw['id'] ?? '').toString().trim();
    final String title = (raw['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) {
      return null;
    }
    final String type = (raw['type'] ?? 'movie').toString().trim();
    return DoubanSubject(
      id: id,
      title: title,
      type: type.isEmpty ? 'movie' : type,
      year: (raw['year'] ?? '').toString().trim(),
      subTitle: (raw['sub_title'] ?? '').toString().trim(),
      coverUrl: (raw['img'] ?? '').toString().trim(),
      url: (raw['url'] ?? '').toString().trim(),
    );
  }
}

/// 一条真实豆瓣评分。`value` 为空表示「条目存在但暂无评分」，不当 0 分用。
class DoubanRating {
  const DoubanRating({
    required this.subjectId,
    required this.title,
    required this.value,
    required this.votes,
    required this.max,
    required this.fetchedAt,
    required this.expiresAt,
    this.coverUrl = '',
    this.url = '',
    this.mediaType = 'movie',
  });

  final String subjectId;
  final String title;
  final double? value;
  final int votes;
  final int max;
  final DateTime fetchedAt;
  final DateTime expiresAt;
  final String coverUrl;
  final String url;
  final String mediaType;

  /// 没有分数（豆瓣未评分）时不可渲染，交给调用方决定是否展示「暂无」。
  bool get hasScore => value != null && value! > 0;
}

/// 从 `subject_suggest` 的列表里挑出最可能是「这部片」的那一条。
///
/// 候选打分规则（与上游一致）：
/// * 片名完全相等且年份相等 → 直接命中；
/// * 片名互为包含 + 长度比 ≥ 0.62（同年放宽到 0.5），按「比例 × 100 + 同年 20」取最高。
DoubanSubject? pickDoubanSubject(
  Object? rows,
  String wantTitle, {
  String wantYear = '',
}) {
  if (rows is! List) {
    return null;
  }
  final String want = wantTitle.trim();
  final String year = wantYear.trim();
  if (want.isEmpty) {
    return null;
  }
  final List<DoubanSubject> subjects = <DoubanSubject>[
    for (final Object? row in rows)
      if (DoubanSubject.fromJson(row) case final DoubanSubject s) s,
  ];
  for (final DoubanSubject s in subjects) {
    if (s.title == want && (year.isEmpty || s.year == year)) {
      return s;
    }
  }
  DoubanSubject? best;
  double bestScore = 0;
  for (final DoubanSubject s in subjects) {
    final String key = s.title;
    if (!key.contains(want) && !want.contains(key)) {
      continue;
    }
    final int shorter = key.length < want.length ? key.length : want.length;
    final int longer = key.length < want.length ? want.length : key.length;
    final double ratio = longer == 0 ? 0 : shorter / longer;
    final bool sameYear = year.isNotEmpty && s.year == year;
    final double minRatio = sameYear ? 0.5 : 0.62;
    if (ratio < minRatio) {
      continue;
    }
    final double score = ratio * 100 + (sameYear ? 20 : 0);
    if (score > bestScore) {
      bestScore = score;
      best = s;
    }
  }
  return best;
}

/// `{movie|tv}/{id}?for_mobile=1` 响应 → 评分。
DoubanRating? parseDoubanRating(
  Object? json,
  String mediaType, {
  required DateTime now,
  Duration ttl = const Duration(hours: 6),
}) {
  if (json is! Map) {
    return null;
  }
  final String id = (json['id'] ?? '').toString().trim();
  final String title = (json['title'] ?? '').toString().trim();
  if (id.isEmpty || title.isEmpty) {
    return null;
  }
  double? value;
  int votes = 0;
  int max = 10;
  final Object? rating = json['rating'];
  if (rating is Map) {
    final Object? raw = rating['value'];
    if (raw is num && raw > 0) {
      value = raw.toDouble();
    } else if (raw is String && double.tryParse(raw) != null) {
      final double parsed = double.parse(raw);
      if (parsed > 0) {
        value = parsed;
      }
    }
    final Object? count = rating['count'];
    if (count is num) {
      votes = count.toInt();
    } else if (count is String) {
      votes = int.tryParse(count) ?? 0;
    }
    final Object? rawMax = rating['max'];
    if (rawMax is num && rawMax > 0) {
      max = rawMax.toInt();
    }
  }
  String cover = '';
  final Object? pic = json['pic'];
  if (pic is Map) {
    cover = (pic['large'] ?? pic['normal'] ?? '').toString().trim();
  }
  return DoubanRating(
    subjectId: id,
    title: title,
    value: value,
    votes: votes,
    max: max,
    fetchedAt: now,
    expiresAt: now.add(ttl),
    coverUrl: cover,
    url: (json['url'] ?? '').toString().trim(),
    mediaType: mediaType,
  );
}

/// 豆瓣榜单条目（`j/search_subjects` 一行）。
///
/// 只有片名/评分/海报/条目 id，没有简介与演员——榜单只用来「发现」，
/// 点进去仍然走站源搜索拿真实线路，不在豆瓣数据上编造剧集。
class DoubanHot {
  const DoubanHot({
    required this.id,
    required this.title,
    this.rate = '',
    this.coverUrl = '',
    this.url = '',
    this.episodesInfo = '',
  });

  final String id;
  final String title;

  /// 可能是空串（豆瓣对未开分条目返回 `rate: ""`）。
  final String rate;
  final String coverUrl;
  final String url;
  final String episodesInfo;

  bool get hasScore {
    final double? value = double.tryParse(rate);
    return value != null && value > 0;
  }
}

/// 解析 `j/search_subjects` 的响应体：`{"subjects":[{...}]}`。
///
/// 认不出结构就返回空表——榜单宁可空着，也不编造条目。
List<DoubanHot> parseDoubanHotList(Object? body) {
  Object? list;
  if (body is Map) {
    list = body['subjects'] ?? body['data'];
  } else if (body is List) {
    list = body;
  }
  if (list is! List) {
    return const <DoubanHot>[];
  }
  final List<DoubanHot> out = <DoubanHot>[];
  for (final Object? raw in list) {
    if (raw is! Map) {
      continue;
    }
    final String id = (raw['id'] ?? '').toString().trim();
    final String title = (raw['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) {
      continue;
    }
    out.add(
      DoubanHot(
        id: id,
        title: title,
        rate: (raw['rate'] ?? '').toString().trim(),
        coverUrl: (raw['cover'] ?? '').toString().trim(),
        url: (raw['url'] ?? '').toString().trim(),
        episodesInfo: (raw['episodes_info'] ?? '').toString().trim(),
      ),
    );
  }
  return out;
}

/// 取一个 URL 的 JSON（测试可注入）。
typedef DoubanJsonFetcher = Future<({int status, Object? body})> Function(
  String url,
);

/// 豆瓣评分客户端：联想 → 详情，带 24h/6h 缓存与 10 分钟熔断。
///
/// **没有 Key、没有官方 API**，用的就是豆瓣网页自己在用的免登接口；
/// 因此任何失败都只返回 null，界面显示「豆瓣暂无」而不是假分数。
class DoubanClient {
  DoubanClient({DoubanJsonFetcher? fetcher, DateTime Function()? clock})
    : _fetcher = fetcher,
      _now = clock ?? DateTime.now;

  static final DoubanClient instance = DoubanClient();

  /// widget 测试里不联网：lutter test 会带 FLUTTER_TEST 环境变量。
  /// 这样详情页的评分行在单测里只渲染已有数据，不会留下 Dio 的超时定时器。
  static bool get networkEnabled =>
      !Platform.environment.containsKey('FLUTTER_TEST');

  static const String rexxarBase = 'https://m.douban.com/rexxar/api/v2';
  static const String suggestUrl = 'https://movie.douban.com/j/subject_suggest';
  static const String hotListUrl = 'https://movie.douban.com/j/search_subjects';
  static const Duration subjectTtl = Duration(hours: 24);
  static const Duration ratingTtl = Duration(hours: 6);
  static const Duration hotTtl = Duration(minutes: 30);
  static const Duration breakerCooldown = Duration(minutes: 10);
  static const int breakerThreshold = 3;

  static const Map<String, String> headers = <String, String>{
    'Accept': 'application/json',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
    'Referer': 'https://m.douban.com/',
  };

  final DoubanJsonFetcher? _fetcher;
  final DateTime Function() _now;

  final Map<String, ({DateTime at, DoubanSubject? value})> _subjectCache =
      <String, ({DateTime at, DoubanSubject? value})>{};
  final Map<String, ({DateTime at, DoubanRating? value})> _ratingCache =
      <String, ({DateTime at, DoubanRating? value})>{};
  final Map<String, ({DateTime at, List<DoubanHot> value})> _hotCache =
      <String, ({DateTime at, List<DoubanHot> value})>{};

  int _blockedStreak = 0;
  DateTime? _breakerUntil;
  DateTime? _suggestBlockedUntil;

  bool get breakerOpen {
    final DateTime? until = _breakerUntil;
    return until != null && _now().isBefore(until);
  }

  void _noteStatus(int status) {
    if (status == 200) {
      _blockedStreak = 0;
      _breakerUntil = null;
      return;
    }
    if (status != 403 && status != 429) {
      return;
    }
    _blockedStreak++;
    if (_blockedStreak >= breakerThreshold) {
      _breakerUntil = _now().add(breakerCooldown);
    }
  }

  Future<({int status, Object? body})> _get(
    String url, {
    String? referer,
  }) async {
    final DoubanJsonFetcher? fetcher = _fetcher;
    if (fetcher != null) {
      return fetcher(url);
    }
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
        validateStatus: (int? _) => true,
      ),
    );
    try {
      final Response<String> res = await dio.get<String>(
        url,
        options: Options(
          headers: <String, String>{
            ...headers,
            if (referer != null) 'Referer': referer,
          },
          responseType: ResponseType.plain,
        ),
      );
      Object? body;
      final String? text = res.data;
      if (text != null && text.isNotEmpty) {
        try {
          body = jsonDecode(text);
        } on FormatException {
          body = null;
        }
      }
      return (status: res.statusCode ?? 0, body: body);
    } on Object {
      return (status: 0, body: null);
    } finally {
      dio.close(force: true);
    }
  }

  /// 按片名找条目：联想接口优先，被限流/风控时 10 分钟内跳过它。
  Future<DoubanSubject?> findSubject(String name, {String year = ''}) async {
    final String want = name.trim();
    if (want.isEmpty) {
      return null;
    }
    final String key = '$want|$year';
    final ({DateTime at, DoubanSubject? value})? cached = _subjectCache[key];
    if (cached != null && _now().difference(cached.at) < subjectTtl) {
      return cached.value;
    }
    final bool skipSuggest =
        _suggestBlockedUntil != null && _now().isBefore(_suggestBlockedUntil!);
    if (skipSuggest || breakerOpen) {
      return null;
    }
    final ({int status, Object? body}) res = await _get(
      '$suggestUrl?q=${Uri.encodeQueryComponent(want)}',
    );
    if (res.status == 403 || res.status == 429) {
      // 联想接口的 403 是固定风控，不参与 Rexxar 熔断。
      _suggestBlockedUntil = _now().add(breakerCooldown);
      return null;
    }
    if (res.status != 200) {
      return null;
    }
    final DoubanSubject? picked = pickDoubanSubject(
      res.body,
      want,
      wantYear: year,
    );
    _subjectCache[key] = (at: _now(), value: picked);
    return picked;
  }

  /// 取评分：条目 → `{type}/{id}?for_mobile=1`。
  Future<DoubanRating?> ratingFor(String name, {String year = ''}) async {
    final String want = name.trim();
    if (want.isEmpty || breakerOpen) {
      return null;
    }
    final String key = '$want|$year';
    final ({DateTime at, DoubanRating? value})? cached = _ratingCache[key];
    if (cached != null &&
        _now().isBefore(cached.value?.expiresAt ?? cached.at)) {
      return cached.value;
    }
    final DoubanSubject? subject = await findSubject(want, year: year);
    if (subject == null) {
      return null;
    }
    final String type = subject.type == 'tv' ? 'tv' : 'movie';
    final ({int status, Object? body}) res = await _get(
      '$rexxarBase/$type/${subject.id}?for_mobile=1',
    );
    _noteStatus(res.status);
    if (res.status != 200) {
      return null;
    }
    final DoubanRating? rating = parseDoubanRating(
      res.body,
      type,
      now: _now(),
      ttl: ratingTtl,
    );
    if (rating != null) {
      _ratingCache[key] = (at: _now(), value: rating);
    }
    return rating;
  }

  /// 榜单：`j/search_subjects`，豆瓣网页「热门」列表自己在用的免登接口。
  ///
  /// 与评分链路共用熔断与缓存纪律：403/429 连续 3 次熔断 10 分钟；
  /// 任何失败都返回空表，界面显示「暂无」而不是编造榜单。
  Future<List<DoubanHot>> hotList({
    String type = 'movie',
    String tag = '热门',
    int limit = 20,
  }) async {
    final String kind = type == 'tv' ? 'tv' : 'movie';
    final String key = '$kind|$tag|$limit';
    final ({DateTime at, List<DoubanHot> value})? cached = _hotCache[key];
    if (cached != null && _now().difference(cached.at) < hotTtl) {
      return cached.value;
    }
    if (breakerOpen) {
      return const <DoubanHot>[];
    }
    final ({int status, Object? body}) res = await _get(
      '$hotListUrl?type=$kind&tag=${Uri.encodeQueryComponent(tag)}'
      '&sort=recommend&page_limit=$limit&page_start=0',
      referer: 'https://movie.douban.com/',
    );
    _noteStatus(res.status);
    if (res.status != 200) {
      return const <DoubanHot>[];
    }
    final List<DoubanHot> items = parseDoubanHotList(res.body);
    _hotCache[key] = (at: _now(), value: items);
    return items;
  }

  /// 测试用：清空缓存与熔断状态。
  void resetForTest() {
    _subjectCache.clear();
    _ratingCache.clear();
    _hotCache.clear();
    _blockedStreak = 0;
    _breakerUntil = null;
    _suggestBlockedUntil = null;
  }
}
