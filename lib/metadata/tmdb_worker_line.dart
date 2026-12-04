/// 上游 Worker（`yingxia-tmdb`）线路的客户端。
///
/// 为什么需要它：官方 `api.themoviedb.org` 在国内网络会被 DNS 劫持/阻断，
/// MAZHA 现在内置的反代服务端也可能挂掉 —— 换 Base URL 这条路走不通时，
/// 只剩「找一台可达的中转」这一条路。上游 `jo32/tvbox-silicon` 的答案就是
/// 自家 Cloudflare Worker：客户端只打 Worker，TMDB 的 key 与缓存都在服务端。
///
/// 它**不是** TMDB v3 的透传（`/v1/configuration` 实测 404），所以不能当
/// Base URL 用，必须按它自己的协议说：
///
///   GET /v1/search?q=&language=zh-CN
///   GET /v1/details?type=movie|tv&id=&language=zh-CN[&season=N]
///
/// 契约来源：`Services/tmdb-match/src/index.ts`（路由）与
/// `details.ts` 的 `brief()` / `Details` 接口，逐字段对齐，不凭印象。
///
/// 设计纪律与 `TmdbClient` 一致：**资料层永不阻断资源层** —— 失败返回空列表 /
/// null，不抛异常、不重试到天荒地老；调用方拿不到就退回站源资料。
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';

/// 上游 Worker 的默认基址（与 `TMDBMatch.endpoint` 去掉 `/v1/` 的部分一致）。
const String kTmdbWorkerBase = 'https://yingxia-tmdb.getmegaportal.com';

/// `GET /v1/search` 的一条结果。
class TmdbWorkerHit {
  const TmdbWorkerHit({
    required this.card,
    this.sources = 0,
  });

  final TmdbCard card;

  /// 站源里关联到这部作品的条数（Worker 自己统计的，可能为 0）。
  final int sources;
}

class TmdbWorkerLine {
  TmdbWorkerLine({
    Dio? dio,
    this.baseUrl = kTmdbWorkerBase,
    this.language = 'zh-CN',
    this.timeout = const Duration(seconds: 20),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl,
               connectTimeout: const Duration(seconds: 6),
               receiveTimeout: const Duration(seconds: 20),
               validateStatus: (int? status) => status != null && status < 500,
             ),
           );

  final String baseUrl;
  final String language;
  final Duration timeout;
  final Dio _dio;

  /// 这条线路现在能不能用（Worker 根路径会 404，所以用能返回 400 的搜索接口探活：
  /// 400 说明 Worker 在、只是参数不合法）。
  Future<bool> reachable() async {
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>('/v1/search', queryParameters: <String, Object?>{})
          .timeout(const Duration(seconds: 8));
      return response.statusCode == 400 || response.statusCode == 200;
    } on Object {
      return false;
    }
  }

  /// 按片名搜索，返回可直接展示的卡片。
  Future<List<TmdbWorkerHit>> search(String query) async {
    final String keyword = query.trim();
    if (keyword.isEmpty) return const <TmdbWorkerHit>[];
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/v1/search',
            queryParameters: <String, Object?>{
              'q': keyword,
              'language': language,
            },
          )
          .timeout(timeout);
      final Object? body = response.data;
      if (body is! List) return const <TmdbWorkerHit>[];
      final List<TmdbWorkerHit> hits = <TmdbWorkerHit>[];
      for (final Object? item in body) {
        if (item is! Map) continue;
        final TmdbWorkerHit? hit = _hitFromJson(item);
        if (hit != null) hits.add(hit);
      }
      return hits;
    } on Object {
      return const <TmdbWorkerHit>[];
    }
  }

  /// 单片详情；拿不到就返回 null，绝不让详情页因为资料层抛错。
  Future<TmdbInfo?> details({
    required String kind,
    required int id,
    int? season,
  }) async {
    final String type = kind == 'tv' ? 'tv' : 'movie';
    if (id <= 0) return null;
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/v1/details',
            queryParameters: <String, Object?>{
              'type': type,
              'id': id,
              'language': language,
              if (season != null) 'season': season,
            },
          )
          .timeout(timeout);
      final Object? body = response.data;
      if (body is! Map) return null;
      return _infoFromJson(body, type);
    } on Object {
      return null;
    }
  }

  /// `GET /v1/catalog?feed=&page=` —— 发现页的榜单/热门。
  ///
  /// `feed` 取上游 `catalog.ts` 的 `catalogFeeds` 键（`trending` / `movies` /
  /// `television` / `onTheAir` / `nowPlaying` / `topMovies` / `animation` …）。
  Future<({List<TmdbCard> items, int page, int totalPages})> catalog({
    String feed = 'trending',
    int page = 1,
  }) async {
    final int wanted = page < 1 ? 1 : page;
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/v1/catalog',
            queryParameters: <String, Object?>{
              'feed': feed,
              'language': language,
              'page': wanted,
            },
          )
          .timeout(timeout);
      final Object? body = response.data;
      if (body is! Map) {
        return (items: const <TmdbCard>[], page: wanted, totalPages: wanted);
      }
      final Object? rawItems = body['items'];
      final List<TmdbCard?> mapped = <TmdbCard?>[
        if (rawItems is List)
          for (final Object? item in rawItems)
            if (item is Map) _catalogCard(item),
      ];
      final int total = _intOf(body['totalPages']);
      return (
        items: mapped.whereType<TmdbCard>().toList(growable: false),
        page: _intOf(body['page']) == 0 ? wanted : _intOf(body['page']),
        totalPages: total < wanted ? wanted : total,
      );
    } on Object {
      return (items: const <TmdbCard>[], page: wanted, totalPages: wanted);
    }
  }

  /// `POST /v1/match` —— 上游的「站源条目 → TMDB 候选」**流式**匹配。
  ///
  /// 请求体：`{source: {...站源条目字段}, language}`；响应是 NDJSON，一行一个事件
  /// （`progress` / `candidate` / `verdict` …，见 `index.ts` 的 `send()`）。
  /// MAZHA 目前按「片名搜索 + 详情」匹配，没有接这套流；协议本身在这里实现并测过，
  /// 不接的原因是它依赖上游 D1 里的站源关联表，MAZHA 没有这张表。
  Future<List<Map<String, Object?>>> matchStream(
    Map<String, Object?> source,
  ) async {
    if (source.isEmpty) return const <Map<String, Object?>>[];
    final List<Map<String, Object?>> events = <Map<String, Object?>>[];
    try {
      final Response<ResponseBody> response = await _dio
          .post<ResponseBody>(
            '/v1/match',
            data: <String, Object?>{'source': source, 'language': language},
            options: Options(responseType: ResponseType.stream),
          )
          .timeout(timeout);
      final ResponseBody? body = response.data;
      if (body == null) return const <Map<String, Object?>>[];
      final StringBuffer buffer = StringBuffer();
      await for (final List<int> chunk in body.stream) {
        buffer.write(utf8.decode(chunk, allowMalformed: true));
        int index = buffer.toString().indexOf('\n');
        String text = buffer.toString();
        while (index >= 0) {
          final String line = text.substring(0, index).trim();
          text = text.substring(index + 1);
          final Map<String, Object?>? event = _eventOf(line);
          if (event != null) events.add(event);
          index = text.indexOf('\n');
        }
        buffer
          ..clear()
          ..write(text);
      }
      final Map<String, Object?>? tail = _eventOf(buffer.toString().trim());
      if (tail != null) events.add(tail);
      return events;
    } on Object {
      return const <Map<String, Object?>>[];
    }
  }

  static Map<String, Object?>? _eventOf(String line) {
    if (line.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(line);
      if (decoded is Map) return decoded.map((Object? k, Object? v) => MapEntry('$k', v));
    } on Object {
      return null;
    }
    return null;
  }

  TmdbCard? _catalogCard(Map<dynamic, dynamic> json) {
    final int id = _intOf(json['id']);
    final String mediaType = '${json['mediaType'] ?? ''}';
    final String name = '${json['name'] ?? ''}'.trim();
    if (id <= 0 || name.isEmpty) return null;
    if (mediaType != 'movie' && mediaType != 'tv') return null;
    return TmdbCard(
      id: id,
      kind: mediaType,
      title: name,
      overview: '${json['overview'] ?? ''}'.trim(),
      posterUrl: _urlOf(json['poster']),
      backdropUrl: _urlOf(json['backdrop']),
      year: _yearOf(json['year']),
      voteAverage: _doubleOf(json['rating']),
    );
  }
  TmdbWorkerHit? _hitFromJson(Map<dynamic, dynamic> json) {
    final int id = _intOf(json['id']);
    final String mediaType = '${json['mediaType'] ?? ''}';
    if (id <= 0 || (mediaType != 'movie' && mediaType != 'tv')) return null;
    final String name = '${json['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    return TmdbWorkerHit(
      card: TmdbCard(
        id: id,
        kind: mediaType,
        title: name,
        overview: '${json['overview'] ?? ''}'.trim(),
        posterUrl: _urlOf(json['poster']),
        backdropUrl: _urlOf(json['backdrop']),
        year: _yearOf(json['year']),
      ),
      sources: _intOf(json['sources']),
    );
  }

  TmdbInfo _infoFromJson(Map<dynamic, dynamic> json, String type) {
    final List<Object?> cast = json['cast'] is List ? json['cast']! as List : const <Object?>[];
    final List<Object?> crew = json['crew'] is List ? json['crew']! as List : const <Object?>[];
    final List<Object?> stills = json['stills'] is List ? json['stills']! as List : const <Object?>[];
    final List<Object?> recommendations =
        json['recommendations'] is List ? json['recommendations']! as List : const <Object?>[];
    final List<Object?> studios =
        json['studios'] is List ? json['studios']! as List : const <Object?>[];
    return TmdbInfo(
      id: _intOf(json['id']),
      kind: type == 'tv' ? TmdbKind.tv : TmdbKind.movie,
      title: '${json['name'] ?? ''}'.trim(),
      originalTitle: '${json['originalName'] ?? ''}'.trim(),
      overview: '${json['overview'] ?? ''}'.trim(),
      tagline: '${json['tagline'] ?? ''}'.trim(),
      posterUrl: _urlOf(json['poster']),
      backdropUrl: _urlOf(json['backdrop']),
      logoUrl: _urlOf(json['logo']),
      year: _yearOf(json['year']),
      releaseDate: '${json['date'] ?? ''}',
      status: '${json['status'] ?? ''}',
      countries: _strings(json['countries']),
      genres: _strings(json['genres']),
      runtimeMinutes: _intOf(json['runtime']),
      voteAverage: _doubleOf(json['rating']),
      // Worker 的 crew 用 `role`（movie 是 `Director`，tv 是 `Creator`），
      // 直连 TMDB 的 `job` 字段在 Worker 响应里不存在 —— 以前只认 `job`，
      // 于是 Worker 线路下导演永远为空。
      directors: <String>[
        for (final Object? person in crew)
          if (person is Map &&
              ('${person['role'] ?? person['job'] ?? ''}'.contains('Director') ||
                  '${person['role'] ?? person['job'] ?? ''}'.contains('Creator')))
            '${person['name'] ?? ''}'.trim(),
      ].where((String name) => name.isNotEmpty).toList(growable: false),
      cast: <TmdbPerson>[
        for (final Object? person in cast)
          if (person is Map)
            TmdbPerson(
              name: '${person['name'] ?? ''}'.trim(),
              role: '${person['character'] ?? person['role'] ?? ''}'.trim(),
              // Worker 直接给 `profile`（https://images.tmdb.org/t/p/w185/…），
              // 直连 TMDB 给 `profile_path`；两个都要接，否则演员只有首字占位。
              profilePath: _urlOf(person['profile'] ?? person['profile_path']),
              id: _intOf(person['id']),
            ),
      ].where((TmdbPerson person) => person.name.isNotEmpty).toList(growable: false),
      // `studios` 是 Worker 唯一带 Logo 的来源：movie 是 production_companies、
      // tv 是 networks，kind 区分两者。以前整个字段没读，制作公司与电视台
      // 连同 Logo 一起丢了。
      companies: <String>[
        for (final Object? studio in studios)
          if (studio is Map && '${studio['kind'] ?? ''}' == 'company')
            '${studio['name'] ?? ''}'.trim(),
      ].where((String name) => name.isNotEmpty).toList(growable: false),
      companyRefs: <TmdbRef>[
        for (final Object? studio in studios)
          if (studio is Map && '${studio['kind'] ?? ''}' == 'company')
            TmdbRef(
              id: _intOf(studio['id']),
              name: '${studio['name'] ?? ''}'.trim(),
              logoPath: _urlOf(studio['logo']) ?? '',
            ),
      ].where((TmdbRef ref) => ref.name.isNotEmpty).toList(growable: false),
      networkRefs: <TmdbRef>[
        for (final Object? studio in studios)
          if (studio is Map && '${studio['kind'] ?? ''}' == 'network')
            TmdbRef(
              id: _intOf(studio['id']),
              name: '${studio['name'] ?? ''}'.trim(),
              logoPath: _urlOf(studio['logo']) ?? '',
            ),
      ].where((TmdbRef ref) => ref.name.isNotEmpty).toList(growable: false),
      networks: <String>[
        for (final Object? studio in studios)
          if (studio is Map && '${studio['kind'] ?? ''}' == 'network')
            '${studio['name'] ?? ''}'.trim(),
      ].where((String name) => name.isNotEmpty).toList(growable: false).isEmpty
          ? _strings(json['networks'])
          : <String>[
              for (final Object? studio in studios)
                if (studio is Map && '${studio['kind'] ?? ''}' == 'network')
                  '${studio['name'] ?? ''}'.trim(),
            ].where((String name) => name.isNotEmpty).toList(growable: false),
      stills: <TmdbImage>[
        for (final Object? still in stills)
          if (still is String && still.trim().isNotEmpty)
            TmdbImage(path: still.trim()),
      ],
      recommendations: <TmdbCard?>[
        for (final Object? item in recommendations)
          if (item is Map) _cardOf(item),
      ].whereType<TmdbCard>().toList(growable: false),
    );
  }

  TmdbCard? _cardOf(Map<dynamic, dynamic> json) {
    final int id = _intOf(json['id']);
    final String name = '${json['name'] ?? ''}'.trim();
    if (id <= 0 || name.isEmpty) return null;
    final String mediaType = '${json['mediaType'] ?? ''}';
    return TmdbCard(
      id: id,
      kind: mediaType == 'tv' ? 'tv' : 'movie',
      title: name,
      overview: '${json['overview'] ?? ''}'.trim(),
      posterUrl: _urlOf(json['poster']),
      backdropUrl: _urlOf(json['backdrop']),
      year: _yearOf(json['year']),
    );
  }

  static int _intOf(Object? value) {
    if (value is num) return value.round();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  static double _doubleOf(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}') ?? 0;
  }

  /// Worker 给的是**绝对地址**（`image()` 已经拼好域名）；只接受 http(s)，
  /// 相对路径宁可空着也不猜域名 —— 猜错就是一片灰块。
  static String _urlOf(Object? value) {
    final String url = '${value ?? ''}'.trim();
    if (url.startsWith('https://') || url.startsWith('http://')) return url;
    return '';
  }

  static String _yearOf(Object? value) {
    if (value is num) return value.round().toString();
    final String text = '${value ?? ''}'.trim();
    return RegExp(r'^\d{4}$').hasMatch(text) ? text : '';
  }

  static List<String> _strings(Object? value) {
    if (value is! List) return const <String>[];
    return <String>[
      for (final Object? item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }
}
