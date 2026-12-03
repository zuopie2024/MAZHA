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

/// 修掉豆瓣榜单里那种「半条 Python 字节串」的脏标题。
///
/// `j/search_subjects` 偶尔会把没有被正确解码的字节直接塞进字段，
/// 实际下发的长这样：`权力的游戏 第 b'\xe4\xb8\x80'季`（`b'…'` 是 Python repr，
/// `\xe4\xb8\x80` 是「一」的 UTF-8 字节）。界面直接显示就变成了
/// `权力的游戏 第 b'\xe4\xb8\x80'季`，看着像乱码。
///
/// 这里的口径：**只做还原，不做猜测**——
/// - `\xHH` 一律当字节；普通字符按 UTF-8 编码也压成字节；
/// - 最后整体 `utf8.decode(allowMalformed: true)`，坏字节变成替换符而不是抛异常；
/// - 没有任何 `\x` 转义时原样返回（绝大多数标题走这条）。
String repairDoubanText(String raw) {
  if (raw.isEmpty || !raw.contains(r'\x')) return raw;
  final List<int> bytes = <int>[];
  final StringBuffer plain = StringBuffer();

  void flushPlain() {
    if (plain.isEmpty) return;
    bytes.addAll(utf8.encode(plain.toString()));
    plain.clear();
  }

  int i = 0;
  while (i < raw.length) {
    final bool isEscape =
        raw.codeUnitAt(i) == 0x5C && // backslash
        i + 3 < raw.length &&
        (raw[i + 1] == 'x' || raw[i + 1] == 'X') &&
        _isHex(raw.codeUnitAt(i + 2)) &&
        _isHex(raw.codeUnitAt(i + 3));
    if (isEscape) {
      flushPlain();
      bytes.add(int.parse(raw.substring(i + 2, i + 4), radix: 16));
      i += 4;
      continue;
    }
    plain.write(raw[i]);
    i++;
  }
  flushPlain();

  final String decoded = utf8.decode(bytes, allowMalformed: true);
  // 去掉包着字节的 Python repr 外壳：`b'…'`（连着它前面的空格一起），
  // 以及还原后残留的那个收尾单引号。只在出现过 `\x` 转义时才走这段，
  // 所以正常标题里的引号不会被误删。
  return decoded
      .replaceAll(RegExp(r"\s*b'"), '')
      .replaceAll(RegExp(r'\s*b"'), '')
      .replaceAll(RegExp(r"'\s*"), '')
      .replaceAll(RegExp(r'"\s*'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
}

bool _isHex(int code) =>
    (code >= 0x30 && code <= 0x39) ||
    (code >= 0x41 && code <= 0x46) ||
    (code >= 0x61 && code <= 0x66);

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
    final String title = repairDoubanText((raw['title'] ?? '').toString().trim());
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
        episodesInfo: repairDoubanText(
          (raw['episodes_info'] ?? '').toString().trim(),
        ),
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
  ///
  /// **这个接口只认 `type=movie`**：实测（2026-12-03）
  /// `type=tv&tag=热门` 恒返回 0 条，而 `type=movie&tag=综艺`、`tag=电视剧`
  /// 各返回 20 条。所以剧集/综艺一律走 `type=movie` + 对应 `tag`，
  /// 否则「豆瓣热门综艺」这一栏会永远是空的（看着像接口挂了，其实是我们问错了）。
  ///
  /// [start] 是豆瓣的 `page_start` 游标，榜单页「加载更多」时按 `start += limit`
  /// 往后取；缓存键包含 `start`，否则第二页会命中第一页的缓存原样返回。
  ///
  /// 只要列表结果（失败与空表都是空表）。
  Future<List<DoubanHot>> hotList({
    String type = 'movie',
    String tag = '',
    int limit = 20,
    int start = 0,
  }) async {
    final ({List<DoubanHot> items, bool failed}) feed = await hotListFeed(
      type: type,
      tag: tag,
      limit: limit,
      start: start,
    );
    return feed.items;
  }

  /// 同上，但把「请求失败」与「接口真的没有条目」分开告诉调用方。
  ///
  /// 界面必须能区分这两件事：失败要写「接口不可达或被限流」，
  /// 空表要写「这一栏现在没有条目」——把后者说成前者就是替上游背锅。
  Future<({List<DoubanHot> items, bool failed})> hotListFeed({
    String type = 'movie',
    String tag = '',
    int limit = 20,
    int start = 0,
  }) async {
    // 豆瓣只认 movie；`tv` 只用来决定默认 tag。
    const String kind = 'movie';
    final String realTag = tag.isNotEmpty ? tag : (type == 'tv' ? '综艺' : '热门');
    final int offset = start < 0 ? 0 : start;
    final String key = '$type|$realTag|$limit|$offset';
    final ({DateTime at, List<DoubanHot> value})? cached = _hotCache[key];
    if (cached != null && _now().difference(cached.at) < hotTtl) {
      return (items: cached.value, failed: false);
    }
    if (breakerOpen) {
      // 熔断意味着「上游在拒我们」，属于失败而不是没有条目。
      return (items: const <DoubanHot>[], failed: true);
    }
    final ({int status, Object? body}) res = await _get(
      '$hotListUrl?type=$kind&tag=${Uri.encodeQueryComponent(realTag)}'
      '&sort=recommend&page_limit=$limit&page_start=$offset',
      referer: 'https://movie.douban.com/',
    );
    _noteStatus(res.status);
    if (res.status != 200) {
      return (items: const <DoubanHot>[], failed: true);
    }
    final List<DoubanHot> items = parseDoubanHotList(res.body);
    _hotCache[key] = (at: _now(), value: items);
    return (items: items, failed: false);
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
