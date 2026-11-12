/// TMDB 客户端（P3-2）。
///
/// 设计原则：**资料层永不阻断资源层**。
/// 未配置密钥、网络失败、无候选、匹配不确定——一律返回 null，
/// 统一详情页退回站源资料继续展示与播放。
library;

import 'package:dio/dio.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';

import 'tmdb_match.dart';
import 'tmdb_models.dart';

class TmdbClient {
  TmdbClient({
    required this.apiKey,
    Dio? dio,
    this.language = 'zh-CN',
    this.timeout = const Duration(seconds: 8),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: 'https://api.themoviedb.org/3',
               connectTimeout: const Duration(seconds: 6),
               receiveTimeout: const Duration(seconds: 8),
             ),
           );

  final String apiKey;
  final String language;
  final Duration timeout;
  final Dio _dio;

  bool get configured => apiKey.trim().isNotEmpty;

  bool get _isBearer => apiKey.trim().startsWith('eyJ');

  Options get _options => Options(
    headers: _isBearer
        ? <String, Object?>{'Authorization': 'Bearer ${apiKey.trim()}'}
        : null,
  );

  Map<String, Object?> get _auth => _isBearer
      ? const <String, Object?>{}
      : <String, Object?>{'api_key': apiKey.trim()};

  /// 按标题/原名/年份/类型匹配一部作品；无把握返回 null。
  Future<TmdbInfo?> resolve(TmdbQuery query) async {
    if (!configured) {
      return null;
    }
    final candidate = await _search(query);
    if (candidate == null) {
      return null;
    }
    return _detail(candidate);
  }

  Future<TmdbCandidate?> _search(TmdbQuery query) async {
    final keywords = <String>{
      query.title.trim(),
      query.originalTitle.trim(),
    }..removeWhere((e) => e.isEmpty);
    if (keywords.isEmpty) {
      return null;
    }
    final results = <TmdbCandidate>[];
    for (final keyword in keywords) {
      try {
        final response = await _dio
            .get<Map<String, Object?>>(
              '/search/multi',
              queryParameters: <String, Object?>{
                ..._auth,
                'query': keyword,
                'language': language,
                'include_adult': 'false',
                'page': 1,
              },
              options: _options,
            )
            .timeout(timeout);
        final list = response.data?['results'];
        if (list is! List) {
          continue;
        }
        for (final raw in list) {
          final candidate = _parseCandidate(raw);
          if (candidate != null) {
            results.add(candidate);
          }
        }
      } on Object {
        // 单个关键词失败不影响另一个；整体失败最终返回 null。
        continue;
      }
      if (results.isNotEmpty) {
        // 首个关键词（站源标题）优先，避免原名搜出一堆同名结果。
        break;
      }
    }
    return pickBestCandidate(results, query);
  }

  TmdbCandidate? _parseCandidate(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final kind = switch ('${raw['media_type']}') {
      'movie' => TmdbKind.movie,
      'tv' => TmdbKind.tv,
      _ => null,
    };
    if (kind == null) {
      return null;
    }
    final id = raw['id'];
    if (id is! int) {
      return null;
    }
    final title = '${raw['title'] ?? raw['name'] ?? ''}'.trim();
    if (title.isEmpty) {
      return null;
    }
    final date = '${raw['release_date'] ?? raw['first_air_date'] ?? ''}';
    return TmdbCandidate(
      id: id,
      kind: kind,
      title: title,
      originalTitle: '${raw['original_title'] ?? raw['original_name'] ?? ''}',
      year: date.length >= 4 ? date.substring(0, 4) : '',
      popularity: (raw['popularity'] as num?)?.toDouble() ?? 0,
    );
  }

  Future<TmdbInfo?> _detail(TmdbCandidate candidate) async {
    final path = candidate.kind == TmdbKind.movie
        ? '/movie/${candidate.id}'
        : '/tv/${candidate.id}';
    try {
      final response = await _dio
          .get<Map<String, Object?>>(
            path,
            queryParameters: <String, Object?>{
              ..._auth,
              'language': language,
              'append_to_response': 'credits',
            },
            options: _options,
          )
          .timeout(timeout);
      final data = response.data;
      if (data == null) {
        return null;
      }
      return _parseDetail(data, candidate.kind);
    } on Object {
      return null;
    }
  }

  TmdbInfo? _parseDetail(Map<String, Object?> raw, TmdbKind kind) {
    final title = '${raw['title'] ?? raw['name'] ?? ''}'.trim();
    if (title.isEmpty) {
      return null;
    }
    final date = '${raw['release_date'] ?? raw['first_air_date'] ?? ''}';
    final credits = raw['credits'];
    final crew = credits is Map && credits['crew'] is List
        ? credits['crew'] as List
        : const <Object?>[];
    final cast = credits is Map && credits['cast'] is List
        ? credits['cast'] as List
        : const <Object?>[];

    final directors = <String>[];
    final writers = <String>[];
    for (final member in crew) {
      if (member is! Map) {
        continue;
      }
      final job = '${member['job'] ?? ''}';
      final name = '${member['name'] ?? ''}'.trim();
      if (name.isEmpty) {
        continue;
      }
      if (job == 'Director' && !directors.contains(name)) {
        directors.add(name);
      } else if ((job == 'Writer' || job == 'Screenplay' || job == 'Story') &&
          !writers.contains(name)) {
        writers.add(name);
      }
    }

    final people = <TmdbPerson>[];
    for (final member in cast.take(12)) {
      if (member is! Map) {
        continue;
      }
      final name = '${member['name'] ?? ''}'.trim();
      if (name.isEmpty) {
        continue;
      }
      people.add(TmdbPerson(name: name, role: '${member['character'] ?? ''}'));
    }

    List<String> namesOf(String key) {
      final list = raw[key];
      if (list is! List) {
        return const <String>[];
      }
      return <String>[
        for (final item in list)
          if (item is Map && '${item['name'] ?? ''}'.trim().isNotEmpty)
            '${item['name']}'.trim(),
      ];
    }

    final runtime = switch (raw['runtime']) {
      final int value => value,
      _ =>
        (raw['episode_run_time'] is List &&
                (raw['episode_run_time'] as List).isNotEmpty)
            ? ((raw['episode_run_time'] as List).first as num?)?.round() ?? 0
            : 0,
    };

    final posterPath = '${raw['poster_path'] ?? ''}';
    final backdropPath = '${raw['backdrop_path'] ?? ''}';

    return TmdbInfo(
      id: raw['id'] is int ? raw['id'] as int : 0,
      kind: kind,
      title: title,
      originalTitle: '${raw['original_title'] ?? raw['original_name'] ?? ''}',
      overview: '${raw['overview'] ?? ''}'.trim(),
      posterUrl: posterPath.startsWith('/')
          ? 'https://image.tmdb.org/t/p/w500$posterPath'
          : '',
      backdropUrl: backdropPath.startsWith('/')
          ? 'https://image.tmdb.org/t/p/w780$backdropPath'
          : '',
      year: date.length >= 4 ? date.substring(0, 4) : '',
      genres: namesOf('genres'),
      runtimeMinutes: runtime,
      voteAverage: (raw['vote_average'] as num?)?.toDouble() ?? 0,
      directors: directors,
      writers: writers,
      cast: people,
      companies: namesOf('production_companies'),
      networks: namesOf('networks'),
    );
  }
  // ── 发现页（SOURCE-P3-3）：趋势列表与单条详情 ───────────────────────

  /// `kind` ∈ {movie, tv, person}，`window` ∈ {day, week}。
  /// 未配置或请求失败返回空列表，调用方按空态处理。
  Future<List<TmdbCard>> trending({
    required String kind,
    String window = 'week',
  }) async {
    if (!configured) return const <TmdbCard>[];
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/trending/$kind/$window',
            queryParameters: <String, Object?>{..._auth, 'language': language},
            options: _options,
          )
          .timeout(timeout);
      final Object? results =
          (response.data as Map<dynamic, dynamic>?)?['results'];
      if (results is! List) return const <TmdbCard>[];
      return results
          .whereType<Map<dynamic, dynamic>>()
          .map(_cardOf)
          .where((TmdbCard card) => card.id > 0 && card.title.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <TmdbCard>[];
    }
  }

  /// 取单条完整资料（发现页聚合平台/公司用）。
  Future<TmdbInfo?> info(int id, TmdbKind kind) async {
    if (!configured || id <= 0) return null;
    return _detail(
      TmdbCandidate(
        id: id,
        kind: kind,
        title: '',
        originalTitle: '',
        year: '',
        popularity: 0,
      ),
    );
  }

  TmdbCard _cardOf(Map<dynamic, dynamic> json) {
    final String mediaType = (json['media_type'] as String?) ?? '';
    final String kind = mediaType == 'person'
        ? 'person'
        : (mediaType == 'tv' ? 'tv' : 'movie');
    final String title =
        ((json['title'] ?? json['name']) as String? ?? '').trim();
    final String date =
        ((json['release_date'] ?? json['first_air_date']) as String? ?? '');
    final Object? vote = json['vote_average'];
    return TmdbCard(
      id: (json['id'] as num?)?.toInt() ?? 0,
      kind: kind,
      title: title,
      overview: ((json['overview'] as String?) ?? '').trim(),
      posterUrl: tmdbImage((json['poster_path'] as String?) ?? ''),
      backdropUrl: tmdbImage(
        (json['backdrop_path'] as String?) ?? '',
        size: 'w780',
      ),
      year: date.length >= 4 ? date.substring(0, 4) : '',
      voteAverage: vote is num ? vote.toDouble() : 0,
      subtitle: ((json['known_for_department'] as String?) ?? '').trim(),
      profileUrl: tmdbImage(
        (json['profile_path'] as String?) ?? '',
        size: 'w185',
      ),
    );
  }
}
