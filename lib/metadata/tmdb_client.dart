/// TMDB 客户端（P3-2）。
///
/// 设计原则：**资料层永不阻断资源层**。
/// 未配置密钥、网络失败、无候选、匹配不确定——一律返回 null，
/// 统一详情页退回站源资料继续展示与播放。
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';

import 'tmdb_config.dart';
import 'tmdb_entities.dart';
import 'tmdb_line_failover.dart';
import 'tmdb_match.dart';
import 'tmdb_net_probe.dart';
import 'tmdb_retry.dart';
import 'tmdb_settings.dart';
import 'tmdb_module.dart';
import 'tmdb_models.dart';

class TmdbClient {
  TmdbClient({
    this.apiKey = '',
    this.readToken = '',
    String baseUrl = TmdbSettings.kDefaultBaseUrl,
    Dio? dio,
    this.language = 'zh-CN',
    this.region = 'CN',
    this.imageLanguage = 'zh',
    this.timeout = const Duration(seconds: 8),
    this.fallbackReadToken = '',
    this.fallbackApiKey = '',
    this.usingBuiltin = false,
    this.apiAlternates = const <String>[],
    TmdbLineFailover? lineFailover,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl,
               connectTimeout: const Duration(seconds: 6),
               receiveTimeout: const Duration(seconds: 8),
               // 由我们自己判状态码，避免 4xx 被包装成异常后丢失状态。
               validateStatus: (int? status) => status != null && status < 500,
             ),
           ),
       lineFailover =
           lineFailover ??
           TmdbLineFailover(lines: <String>[baseUrl, ...apiAlternates]) {
    _attachProbe();
    _attachLineFailover();
  }

  /// 诊断探针（YXI-P0 补充验收第二阶段）。
  ///
  /// 只在 [TmdbNetProbe.enabled] 时记录：**不新增请求头、不改超时、不改重试、
  /// 不改缓存策略、不碰 validateStatus**，纯粹旁路观测。
  void _attachProbe() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
          if (TmdbNetProbe.enabled) {
            options.extra['tmdbProbeStart'] =
                DateTime.now().microsecondsSinceEpoch;
          }
          handler.next(options);
        },
        onResponse:
            (Response<dynamic> response, ResponseInterceptorHandler handler) {
              _probe(
                response.requestOptions,
                response.statusCode,
                response.realUri?.toString(),
                null,
              );
              handler.next(response);
            },
        onError: (DioException error, ErrorInterceptorHandler handler) {
          _probe(
            error.requestOptions,
            error.response?.statusCode,
            error.requestOptions.uri.toString(),
            error,
          );
          handler.next(error);
        },
      ),
    );
  }

  /// 线路自动切换（P6「不依赖 VPN 的备用线路」）。
  ///
  /// 只在**网络层失败**（拿不到任何响应）时换线：4xx/5xx 是上游明确答复，
  /// 换一条线路也不会变好，反而会掩盖真实的鉴权/参数问题。
  /// 同一次请求里换过的线路记在 `options.extra['tmdbLineTried']`，
  /// 避免来回弹跳；候选用尽就把原始错误抛回上层，由 [_failureFeed] 归类。
  void _attachLineFailover() {
    if (lineFailover.lines.length < 2) return;
    _dio.interceptors.add(
      InterceptorsWrapper(
        onResponse:
            (Response<dynamic> response, ResponseInterceptorHandler handler) {
              lineFailover.reportSuccess(response.requestOptions.baseUrl);
              handler.next(response);
            },
        onError: (DioException error, ErrorInterceptorHandler handler) async {
          final RequestOptions options = error.requestOptions;
          final String line = options.baseUrl;
          if (error.response != null) {
            handler.next(error);
            return;
          }
          lineFailover.reportFailure(line);
          final List<String> tried = <String>[
            ..._triedLines(options),
            line,
          ];
          final List<String> alternates = lineFailover
              .usableExcept(line)
              .where((String candidate) => !tried.contains(candidate))
              .toList(growable: false);
          if (alternates.isEmpty) {
            handler.next(error);
            return;
          }
          final RequestOptions retry = options.copyWith(
            baseUrl: alternates.first,
            extra: <String, dynamic>{
              ...options.extra,
              'tmdbLineTried': tried,
            },
          );
          try {
            final Response<dynamic> response = await _dio.fetch<dynamic>(retry);
            handler.resolve(response);
          } on Object {
            handler.next(error);
          }
        },
      ),
    );
  }

  static List<String> _triedLines(RequestOptions options) {
    final Object? raw = options.extra['tmdbLineTried'];
    if (raw is List<String>) return raw;
    if (raw is List) return raw.whereType<String>().toList(growable: false);
    return const <String>[];
  }

  void _probe(
    RequestOptions options,
    int? status,
    String? finalUrl,
    DioException? error,
  ) {
    if (!TmdbNetProbe.enabled) return;
    final Object? start = options.extra['tmdbProbeStart'];
    final int elapsedMs = start is int
        ? (DateTime.now().microsecondsSinceEpoch - start) ~/ 1000
        : 0;
    final Object? cause = error?.error ?? error;
    TmdbNetProbe.record(
      channel: TmdbProbeChannel.api,
      url: options.uri.toString(),
      finalUrl: finalUrl,
      status: status,
      elapsedMs: elapsedMs,
      layer: cause == null
          ? TmdbNetProbe.layerFor(status: status)
          : TmdbNetProbe.layerFor(error: cause),
      error: cause,
    );
  }

  /// v3 API Key（走 `api_key` 查询参数）。
  final String apiKey;

  /// v4 Read Access Token（走 `Authorization: Bearer`）。
  final String readToken;

  /// 用户凭据被 TMDB 判 401 时用来兜底的凭据（内置默认 Token）；空则不兜底。
  final String fallbackReadToken;
  final String fallbackApiKey;

  final String language;

  /// Watch Providers / 上映信息用的地区；与界面语言解耦。
  final String region;

  /// include_image_language 用的语言简码（zh / en / ja …）。
  final String imageLanguage;
  final Duration timeout;
  final Dio _dio;

  /// 备用线路的基址（不含主线路），顺序即优先级。
  final List<String> apiAlternates;

  /// 线路轮换记账：主线路连续失败到阈值就冷却，期间请求改走备用线路。
  final TmdbLineFailover lineFailover;

  /// 搜索结果短期缓存：同一部作品在 10 分钟内只查一次 TMDB。
  final TmdbTtlCache<String, TmdbCandidate?> _searchCache =
      TmdbTtlCache<String, TmdbCandidate?>(
        ttl: const Duration(minutes: 10),
        maxEntries: 200,
      );

  bool get configured =>
      apiKey.trim().isNotEmpty || readToken.trim().isNotEmpty;

  /// token 优先；两者都存在时**只用** token，绝不把 key 和 token 同时拼上。
  String get authMode {
    if (readToken.trim().isNotEmpty) return 'bearer';
    if (apiKey.trim().isNotEmpty) return 'api_key';
    return 'none';
  }

  bool get _isBearer => authMode == 'bearer';

  /// 兜底客户端：仅当自定义凭据返回 401 时使用。
  TmdbClient? get _fallback {
    if (usingBuiltin) return null;
    if (fallbackReadToken.trim().isEmpty && fallbackApiKey.trim().isEmpty) {
      return null;
    }
    return TmdbClient(
      apiKey: fallbackApiKey,
      readToken: fallbackReadToken,
      baseUrl: _dio.options.baseUrl,
      language: language,
      region: region,
      imageLanguage: imageLanguage,
      timeout: timeout,
      usingBuiltin: true,
    );
  }

  /// true 表示当前实例用的就是内置默认凭据。
  final bool usingBuiltin;

  /// 本轮是否已经用过「内置凭据兜底」。
  ///
  /// 为什么放在客户端：401 换凭据可能发生在 Hero、栏目、详情任何一条请求上，
  /// 有的路径不经过 `tmdbFeedProvider`。界面只订阅这一个信号，才不会漏报。
  /// 客户端随凭据/语言重建，所以它是「本轮」而不是「永久」。
  final ValueNotifier<bool> fallbackSignal = ValueNotifier<bool>(false);

  Options get _options => Options(
    headers: _isBearer
        ? <String, Object?>{'Authorization': 'Bearer ${readToken.trim()}'}
        : null,
  );

  Map<String, Object?> get _auth => _isBearer
      ? const <String, Object?>{}
      : (apiKey.trim().isEmpty
            ? const <String, Object?>{}
            : <String, Object?>{'api_key': apiKey.trim()});

  /// 把 Dio 异常/状态码归到 AUTH / NETWORK / HTTP / PARSE。
  TmdbFailureKind _classifyStatus(int status) {
    if (status >= 200 && status < 300) return TmdbFailureKind.ok;
    if (status == 401) return TmdbFailureKind.auth;
    return TmdbFailureKind.http;
  }

  TmdbFailureKind _classifyError(Object error) {
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.connectionError:
        case DioExceptionType.badCertificate:
        case DioExceptionType.unknown:
          return TmdbFailureKind.network;
        case DioExceptionType.badResponse:
          return _classifyStatus(error.response?.statusCode ?? 0);
        case DioExceptionType.cancel:
        case DioExceptionType.transformTimeout:
          return TmdbFailureKind.network;
      }
    }
    // `.timeout(timeout)` 抛的是 dart:async 的 `TimeoutException`，不是 DioException；
    // 弱网真机实测（P6 §9）里它以前落到 `unknown`，界面就显示了原始异常串。
    if (error is TimeoutException) return TmdbFailureKind.network;
    if (error is FormatException) return TmdbFailureKind.parse;
    return TmdbFailureKind.unknown;
  }

  /// 把任意异常收成一条对用户友好、且**不含原始异常字符串**的失败结果。
  ///
  /// 弱网真机实测（`docs/yxi/UPSTREAM_P6_WEAK_NETWORK.md` §9）把夹具响应压到 12 s：
  /// `.timeout(8 s)` 抛的是 dart:async 的 `TimeoutException`，它**不是** `DioException`；
  /// 以前只有 `discover()` 认得它，`module()` 与 `trendingFeed()` 走 generic catch，
  /// 把 `TimeoutException after 0:00:08.000000: Future not completed` 原样贴到界面上，
  /// 显示成「TMDB 请求异常 · TimeoutException …」。这里统一映射：界面只给一句人话，
  /// 原始异常仍能从「网络诊断日志」里看。
  TmdbFeed<T> _failureFeed<T>(Object error) {
    final TmdbFailureKind failure = _classifyError(error);
    String message = 'TMDB 请求失败，请稍后重试';
    if (error is TimeoutException) {
      message = '连接 TMDB 超时，请稍后重试';
    } else if (error is DioException) {
      final bool timedOut =
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.transformTimeout;
      message = timedOut
          ? '连接 TMDB 超时，请稍后重试'
          : (error.response != null
                ? 'TMDB 返回 ${error.response!.statusCode}，请稍后重试'
                : '网络不可达，请稍后重试');
    } else if (failure == TmdbFailureKind.parse) {
      message = 'TMDB 返回内容无法解析';
    }
    return TmdbFeed<T>(
      items: <T>[],
      failure: failure,
      message: message,
    );
  }

  /// /3/configuration：图片基址与尺寸档，失败返回 null（调用方用缓存/默认值）。
  Future<TmdbImageConfig?> configuration() async {
    if (!configured) return null;
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/configuration',
            queryParameters: <String, Object?>{..._auth, 'language': language},
            options: _options,
          )
          .timeout(timeout);
      final int status = response.statusCode ?? 0;
      if (status != 200) {
        final TmdbClient? fallback = _fallback;
        if (status == 401 && fallback != null) {
          return fallback.configuration();
        }
        return null;
      }
      final Object? data = response.data;
      if (data is! Map) return null;
      final Object? images = data['images'];
      if (images is! Map) return null;
      final Object? keys = data['change_keys'];
      return TmdbImageConfig.fromImages(
        images,
        changeKeys: keys is List
            ? keys.map((Object? e) => '$e').toList(growable: false)
            : const <String>[],
        fetchedAt: DateTime.now(),
      );
    } on Object {
      final TmdbClient? fallback = _fallback;
      return await fallback?.configuration();
    }
  }

  Future<TmdbProbeReport> probe() async {
    final List<TmdbProbeStep> steps = <TmdbProbeStep>[];
    Future<void> run(String path) async {
      final Stopwatch watch = Stopwatch()..start();
      try {
        final Response<dynamic> response = await _dio
            .get<dynamic>(
              path,
              queryParameters: <String, Object?>{
                ..._auth,
                'language': language,
              },
              options: _options,
            )
            .timeout(timeout);
        watch.stop();
        final int status = response.statusCode ?? 0;
        final TmdbFailureKind kind = _classifyStatus(status);
        String message = '';
        if (kind != TmdbFailureKind.ok) {
          message = tmdbRedact(
            response.data is Map
                ? (response.data as Map)['status_message']
                : response.data,
          );
        } else if (response.data is! Map) {
          steps.add(
            TmdbProbeStep(
              path: path,
              kind: TmdbFailureKind.parse,
              ms: watch.elapsedMilliseconds,
              status: status,
              message: '响应不是 JSON 对象',
            ),
          );
          return;
        }
        steps.add(
          TmdbProbeStep(
            path: path,
            kind: kind,
            ms: watch.elapsedMilliseconds,
            status: status,
            message: message,
          ),
        );
      } on Object catch (error) {
        watch.stop();
        steps.add(
          TmdbProbeStep(
            path: path,
            kind: _classifyError(error),
            ms: watch.elapsedMilliseconds,
            message: tmdbRedact(error is DioException ? error.message : error),
          ),
        );
      }
    }

    if (!configured) {
      return const TmdbProbeReport(
        authMode: 'none',
        credentialsMasked: '',
        steps: const <TmdbProbeStep>[
          TmdbProbeStep(
            path: '配置',
            kind: TmdbFailureKind.notConfigured,
            ms: 0,
            message: '尚未填写 API Key / Read Access Token',
          ),
        ],
      );
    }

    await run('/configuration');
    await run('/trending/movie/day');
    await run('/trending/tv/day');
    await run('/movie/550');
    return TmdbProbeReport(
      authMode: authMode,
      credentialsMasked: authMode == 'bearer'
          ? 'Token ${readToken.substring(0, readToken.length >= 4 ? 4 : readToken.length)}••••'
          : 'Key ${apiKey.substring(0, apiKey.length >= 4 ? 4 : apiKey.length)}••••',
      steps: steps,
    );
  }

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
    final keywords = <String>{query.title.trim(), query.originalTitle.trim()}
      ..removeWhere((e) => e.isEmpty);
    if (keywords.isEmpty) {
      return null;
    }
    // 同一部作品会在详情页 + 推荐位 + 历史卡片里反复 resolve；10 分钟内同 key 只打一次网络。
    final String cacheKey =
        '${keywords.join('\u0001')}\u0002$language';
    return _searchCache.memoize(cacheKey, () => _searchUncached(query, keywords));
  }

  Future<TmdbCandidate?> _searchUncached(
    TmdbQuery query,
    Set<String> keywords,
  ) async {
    final results = <TmdbCandidate>[];
    bool sawAuth = false;
    for (final keyword in keywords) {
      final ({List<TmdbCandidate> items, bool auth}) one = await _searchKeyword(
        keyword,
      );
      sawAuth = sawAuth || one.auth;
      results.addAll(one.items);
      if (results.isNotEmpty) {
        // 首个关键词（站源标题）优先，避免原名搜出一堆同名结果。
        break;
      }
    }
    if (results.isEmpty && sawAuth) {
      // 自定义凭据被判 401：和 discover/trending 一致，换内置凭据再找一次。
      // 不加这一步的话，用户密钥失效时「首页推荐有片、点进详情却查不到资料」，
      // 看起来像数据缺失，其实是凭据问题。
      final TmdbClient? fallback = _fallback;
      if (fallback != null) {
        return fallback._searchUncached(query, keywords);
      }
    }
    return pickBestCandidate(results, query);
  }

  /// 单个关键词的一次检索；`auth` 为真表示这一次是被 401 拒掉的（区别于「就是没结果」）。
  Future<({List<TmdbCandidate> items, bool auth})> _searchKeyword(
    String keyword,
  ) async {
    final results = <TmdbCandidate>[];
    try {
      final response = await retryTmdb(
        () => _dio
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
            .timeout(timeout),
        retryIf: _retryable,
        base: const Duration(milliseconds: 220),
      );
      final bool auth = response.statusCode == 401;
      final list = response.data?['results'];
      if (list is List) {
        for (final raw in list) {
          final candidate = _parseCandidate(raw);
          if (candidate != null) {
            results.add(candidate);
          }
        }
      }
      return (items: results, auth: auth);
    } on Object catch (error) {
      final bool auth = error is DioException &&
          error.response?.statusCode == 401;
      return (items: results, auth: auth);
    }
  }

  /// 只有网络抖动与服务端 5xx/429 值得重试；凭据错(401)与解析失败重试也没意义。
  bool _retryable(Object error) {
    final TmdbFailureKind kind = _classifyError(error);
    if (kind == TmdbFailureKind.network) {
      return true;
    }
    if (error is DioException) {
      final int status = error.response?.statusCode ?? 0;
      return status == 429 || status >= 500;
    }
    return false;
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
      final response = await retryTmdb(
        () => _dio
            .get<Map<String, Object?>>(
              path,
              queryParameters: <String, Object?>{
                ..._auth,
                'language': language,
                'append_to_response':
                    'credits,images,watch/providers,recommendations,videos',
                'include_image_language': '$imageLanguage,en,null',
                'watch_region': region,
              },
              options: _options,
            )
            .timeout(timeout),
        retryIf: _retryable,
        base: const Duration(milliseconds: 220),
      );
      final data = response.data;
      if (response.statusCode == 401) {
        // Dio 默认把 401 当"正常响应"返回（validateStatus < 500），所以状态码
        // 这一支才是真机上最常见的入口：换内置凭据再取一次，避免出现
        // 「搜索靠兜底找到了片子、详情却还是空的」这种半截状态。
        final TmdbClient? fallback = _fallback;
        if (fallback != null) {
          return fallback._detail(candidate);
        }
        return null;
      }
      if (data == null) {
        return null;
      }
      return _parseDetail(data, candidate.kind);
    } on DioException catch (error) {
      // 详情页也一样：自定义凭据 401 时换内置凭据再取一次，
      // 否则会出现「搜索靠兜底找到了片子、详情却还是空的」这种半截状态。
      if (error.response?.statusCode == 401) {
        final TmdbClient? fallback = _fallback;
        if (fallback != null) {
          return fallback._detail(candidate);
        }
      }
      return null;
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
      people.add(
        TmdbPerson(
          name: name,
          role: '${member['character'] ?? ''}',
          profilePath: '${member['profile_path'] ?? ''}',
          id: (member['id'] as num?)?.round() ?? 0,
        ),
      );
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

    List<TmdbImage> imagesOf(String key) {
      final images = raw['images'];
      if (images is! Map) {
        return const <TmdbImage>[];
      }
      final list = images[key];
      if (list is! List) {
        return const <TmdbImage>[];
      }
      return <TmdbImage>[
        for (final item in list)
          if (item is Map && '${item['file_path'] ?? ''}'.startsWith('/'))
            TmdbImage(
              path: '${item['file_path']}',
              language: '${item['iso_639_1'] ?? ''}',
              width: (item['width'] as num?)?.round() ?? 0,
              height: (item['height'] as num?)?.round() ?? 0,
              vote: (item['vote_average'] as num?)?.toDouble() ?? 0,
            ),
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

    final posters = imagesOf('posters');
    final backdrops = imagesOf('backdrops');
    final logos = imagesOf('logos');
    final stills = imagesOf('stills');

    String urlFor(TmdbImage? image, TmdbImageKind kind) =>
        image == null ? '' : tmdbImage(image.path, kind: kind);

    final rawPoster = '${raw['poster_path'] ?? ''}';
    final rawBackdrop = '${raw['backdrop_path'] ?? ''}';
    final localizedPoster = urlFor(
      pickLocalizedImage(posters, imageLanguage),
      TmdbImageKind.poster,
    );
    final localizedBackdrop = urlFor(
      pickLocalizedImage(backdrops, imageLanguage),
      TmdbImageKind.backdrop,
    );
    // 标题 Logo 走「zh-CN → zh → en → 其它」的专用优先级（见 pickTitleLogo）。
    final localizedLogo = urlFor(pickTitleLogo(logos), TmdbImageKind.logo);

    // Watch Providers：按地区取，平台名字与 Logo 都来自 TMDB 的真实返回。
    final providers = <TmdbProvider>[];
    final watch = raw['watch/providers'];
    if (watch is Map && watch['results'] is Map) {
      final results = watch['results'] as Map;
      final regional = results[region] ?? results[region.toUpperCase()];
      if (regional is Map && regional['flatrate'] is List) {
        for (final item in regional['flatrate'] as List) {
          if (item is! Map) continue;
          final name = '${item['provider_name'] ?? ''}'.trim();
          if (name.isEmpty) continue;
          final logoPath = '${item['logo_path'] ?? ''}';
          providers.add(
            TmdbProvider(
              name: name,
              logoUrl: logoPath.startsWith('/')
                  ? tmdbImage(logoPath, kind: TmdbImageKind.logo)
                  : '',
            ),
          );
        }
      }
    }

    final recommendations = <TmdbCard>[];
    final rec = raw['recommendations'];
    if (rec is Map && rec['results'] is List) {
      for (final item in (rec['results'] as List).take(12)) {
        if (item is! Map) continue;
        final card = TmdbCard.fromJson(
          Map<String, Object?>.from(item),
          kind == TmdbKind.tv ? 'tv' : 'movie',
        );
        if (card.title.isNotEmpty) {
          recommendations.add(card);
        }
      }
    }

    final countries = <String>[
      for (final item
          in (raw['production_countries'] is List
              ? raw['production_countries'] as List
              : const <Object?>[]))
        if (item is Map && '${item['name'] ?? ''}'.trim().isNotEmpty)
          '${item['name']}'.trim(),
    ];

    return TmdbInfo(
      id: raw['id'] is int ? raw['id'] as int : 0,
      kind: kind,
      title: title,
      originalTitle: '${raw['original_title'] ?? raw['original_name'] ?? ''}',
      overview: '${raw['overview'] ?? ''}'.trim(),
      tagline: '${raw['tagline'] ?? ''}'.trim(),
      posterUrl: localizedPoster.isNotEmpty
          ? localizedPoster
          : (rawPoster.startsWith('/')
                ? tmdbImage(rawPoster, kind: TmdbImageKind.poster)
                : ''),
      backdropUrl: localizedBackdrop.isNotEmpty
          ? localizedBackdrop
          : (rawBackdrop.startsWith('/')
                ? tmdbImage(rawBackdrop, kind: TmdbImageKind.backdrop)
                : ''),
      logoUrl: localizedLogo,
      year: date.length >= 4 ? date.substring(0, 4) : '',
      releaseDate: date,
      status: '${raw['status'] ?? ''}',
      originalLanguage: '${raw['original_language'] ?? ''}',
      countries: countries,
      genres: namesOf('genres'),
      runtimeMinutes: runtime,
      episodeCount: (raw['number_of_episodes'] as num?)?.round() ?? 0,
      seasonCount: (raw['number_of_seasons'] as num?)?.round() ?? 0,
      voteAverage: (raw['vote_average'] as num?)?.toDouble() ?? 0,
      directors: directors,
      writers: writers,
      cast: people,
      companies: namesOf('production_companies'),
      companyRefs: TmdbRef.listOf(raw['production_companies']),
      networkRefs: TmdbRef.listOf(raw['networks']),
      networks: namesOf('networks'),
      providers: providers,
      stills: stills.take(12).toList(growable: false),
      recommendations: recommendations,
      videos: TmdbVideo.listOf(
        raw['videos'] is Map ? (raw['videos'] as Map)['results'] : null,
      ),
      nextEpisode: _episodeAir(raw['next_episode_to_air']),
      lastEpisode: _episodeAir(raw['last_episode_to_air']),
    );
  }

  /// TMDB 官方单集播出信息（YXI-P2）：解析失败一律返回 null，不做任何推断。
  TmdbEpisodeAir? _episodeAir(Object? raw) {
    if (raw is! Map) return null;
    final int season = (raw['season_number'] as num?)?.round() ?? 0;
    final int episode = (raw['episode_number'] as num?)?.round() ?? 0;
    final String name = '${raw['name'] ?? ''}'.trim();
    final String airDate = '${raw['air_date'] ?? ''}'.trim();
    final String still = '${raw['still_path'] ?? ''}'.trim();
    if (season <= 0 && episode <= 0 && name.isEmpty && airDate.isEmpty) {
      return null;
    }
    return TmdbEpisodeAir(
      season: season,
      episode: episode,
      name: name,
      airDate: airDate,
      stillUrl: still.startsWith('/')
          ? tmdbImage(still, kind: TmdbImageKind.still)
          : '',
      overview: '${raw['overview'] ?? ''}'.trim(),
    );
  }
  // ── 发现页（SOURCE-P3-3）：趋势列表与单条详情 ───────────────────────

  /// 发现页模块：按 `TmdbModule` 里的真实 path/query 取列表。
  ///
  /// 复用 trendingFeed 同一套失败分类与内置凭据兜底；豆瓣类模块直接返回阻断说明。
  /// 发现页「按平台 / 按公司」的作品集合：真实 /discover 接口，分页由调用方给 page。
  Future<TmdbFeed<TmdbCard>> discover({
    required String kind,
    required Map<String, Object?> query,
    int page = 1,
    String sortBy = 'popularity.desc',
  }) async {
    if (!configured) {
      return const TmdbFeed<TmdbCard>(
        items: <TmdbCard>[],
        failure: TmdbFailureKind.notConfigured,
        message: '未配置 TMDB 凭据',
      );
    }
    final String type = kind == 'tv' ? 'tv' : 'movie';
    final Map<String, Object?> params = <String, Object?>{
      // 这行曾经漏了：`discover()` 是唯一一条不带凭据的请求，
      // 用 api_key 的用户在真机上永远 401（页面显示「TMDB 网络不可达」），
      // 而首页 trending 却正常——同一份配置两种结果。
      ..._auth,
      'language': language,
      'sort_by': sortBy,
      'page': page,
      ...query,
    };
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/discover/$type',
            queryParameters: params,
            options: _options,
          )
          .timeout(timeout);
      final int status = response.statusCode ?? 0;
      final TmdbFailureKind result = _classifyStatus(status);
      if (result == TmdbFailureKind.auth) {
        // 和 `trendingFeed`（:1109）同一条规矩：自定义凭据 401 就换内置凭据再打一次。
        // 之前只有 trending 有这段，于是「发现页」在用户密钥失效时直接空白，
        // 而首页横滑条却出得来——同一份配置两种结果，说不通。
        final TmdbClient? fallback = _fallback;
        if (fallback != null) {
          final TmdbFeed<TmdbCard> retry = await fallback.discover(
            kind: kind,
            query: query,
            page: page,
            sortBy: sortBy,
          );
          if (retry.failure == TmdbFailureKind.ok) {
            fallbackSignal.value = true;
            return TmdbFeed<TmdbCard>(
              items: retry.items,
              failure: TmdbFailureKind.ok,
              message: '自定义凭据已失效，本次使用内置凭据',
              usedFallback: true,
            );
          }
        }
      }
      if (result != TmdbFailureKind.ok) {
        return TmdbFeed<TmdbCard>(
          items: const <TmdbCard>[],
          failure: result,
          message: 'TMDB 返回 $status，请稍后重试',
        );
      }
      final Object? raw = response.data;
      final List<Object?> rows = raw is Map && raw['results'] is List
          ? raw['results'] as List
          : const [];
      final List<TmdbCard> items = <TmdbCard>[];
      for (final Object? row in rows) {
        if (row is! Map) {
          continue;
        }
        final TmdbCard card = TmdbCard.fromJson(
          row.cast<String, Object?>(),
          type,
        );
        if (card.title.trim().isNotEmpty) {
          items.add(card);
        }
      }
      return TmdbFeed<TmdbCard>(
        items: items,
        failure: items.isEmpty ? TmdbFailureKind.match : TmdbFailureKind.ok,
        message: items.isEmpty ? '没有更多内容了' : '',
      );
    } on DioException catch (error) {
      final bool timedOut =
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout;
      final TmdbFailureKind failureKind = error.response != null
          ? _classifyStatus(error.response!.statusCode ?? 0)
          : TmdbFailureKind.network;
      if (failureKind == TmdbFailureKind.auth) {
        // Dio 默认把 401 当异常抛，所以「换凭据再试」必须放在这里，
        // 而不是放在上面根据 `statusCode` 判断成功的那条路上。
        final TmdbFeed<TmdbCard>? retry = await _discoverWithFallback(
          kind: kind,
          query: query,
          page: page,
          sortBy: sortBy,
        );
        if (retry != null) {
          return retry;
        }
      }
      return TmdbFeed<TmdbCard>(
        items: const <TmdbCard>[],
        failure: failureKind,
        message: timedOut ? '连接 TMDB 超时，请稍后重试' : '网络不可达，请稍后重试',
      );
    } on Object catch (error) {
      // `.timeout(timeout)` 那一刀抛的是 dart:async 的 TimeoutException，**不是**
      // DioException（P6 弱网夹具实测：上游挂死 12 s 时整页拿到的是一句
      // `TimeoutException after 0:00:08`，而不是一条 NETWORK 结果）。
      // 这里把它和别的非 Dio 异常一起归类，保证「资料层永不阻断资源层」仍然成立。
      return TmdbFeed<TmdbCard>(
        items: const <TmdbCard>[],
        failure: error is TimeoutException
            ? TmdbFailureKind.network
            : _classifyError(error),
        message: error is TimeoutException
            ? '连接 TMDB 超时，请稍后重试'
            : 'TMDB 请求失败，请稍后重试',
      );
    }
  }

  /// 401 时用内置凭据把同一次 `discover` 再打一遍；拿到结果就返回，否则 null 让调用方按原样降级。
  Future<TmdbFeed<TmdbCard>?> _discoverWithFallback({
    required String kind,
    required Map<String, Object?> query,
    required int page,
    required String sortBy,
  }) async {
    final TmdbClient? fallback = _fallback;
    if (fallback == null) {
      return null;
    }
    final TmdbFeed<TmdbCard> retry = await fallback.discover(
      kind: kind,
      query: query,
      page: page,
      sortBy: sortBy,
    );
    if (retry.failure != TmdbFailureKind.ok) {
      return null;
    }
    fallbackSignal.value = true;
    return TmdbFeed<TmdbCard>(
      items: retry.items,
      failure: TmdbFailureKind.ok,
      message: '自定义凭据已失效，本次使用内置凭据',
      usedFallback: true,
    );
  }

  /// 当前地区的播出平台（Watch Providers），带官方 Logo 路径。
  Future<TmdbProviderCatalog> watchProviders() async {
    if (!configured) {
      return const TmdbProviderCatalog(region: '', items: <TmdbRef>[]);
    }
    for (final String want in <String>[region, 'US']) {
      final TmdbProviderCatalog catalog = await _providersOf(want);
      if (catalog.items.isNotEmpty) {
        return catalog;
      }
    }
    return TmdbProviderCatalog(region: region, items: const <TmdbRef>[]);
  }

  Future<TmdbProviderCatalog> _providersOf(String want) async {
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/watch/providers/movie',
            queryParameters: <String, Object?>{'watch_region': want},
            options: _options,
          )
          .timeout(timeout);
      if ((response.statusCode ?? 0) != 200) {
        return TmdbProviderCatalog(region: want, items: const <TmdbRef>[]);
      }
      final Object? raw = response.data;
      final List<Object?> rows = raw is Map && raw['results'] is List
          ? raw['results'] as List
          : const [];
      final List<TmdbRef> out = <TmdbRef>[];
      for (final Object? row in rows) {
        if (row is! Map) {
          continue;
        }
        final Object? id = row['provider_id'];
        if (id is! int) {
          continue;
        }
        final Object? priorities = row['display_priorities'];
        final int? order = priorities is Map
            ? (priorities[want] as num?)?.round()
            : null;
        if (order == null || order > 40) {
          continue;
        }
        out.add(
          TmdbRef(
            id: id,
            name: '${row['provider_name'] ?? ''}'.trim(),
            logoPath: '${row['logo_path'] ?? ''}',
          ),
        );
      }
      out.sort((TmdbRef a, TmdbRef b) => a.name.compareTo(b.name));
      return TmdbProviderCatalog(region: want, items: out.take(14).toList());
    } catch (_) {
      return TmdbProviderCatalog(region: want, items: const <TmdbRef>[]);
    }
  }

  /// 人物详情：基础资料 + `combined_credits`（演员与剧组都算作品）。
  Future<TmdbPersonDetail?> person(int id) async {
    final Map<String, Object?>? json = await _entityJson(
      '/person/$id',
      <String, Object?>{
        'language': language,
        'append_to_response': 'combined_credits',
      },
    );
    if (json == null) {
      return null;
    }
    final TmdbPersonDetail detail = TmdbPersonDetail.fromJson(json);
    return detail.isEmpty ? null : detail;
  }

  /// TMDB **资料季**（P1-D1）：只取季名、简介、首播日、集数与季海报。
  ///
  /// 与站源线路/选集无关——调用方只用于展示资料，**不得**据此重排、裁剪或
  /// 改名站源选集。
  Future<TmdbSeasonInfo?> tvSeason(int id, int season) async {
    final Map<String, Object?>? json = await _entityJson(
      '/tv/$id/season/$season',
      <String, Object?>{'language': language},
    );
    if (json == null) {
      return null;
    }
    final String name = '${json['name'] ?? ''}'.trim();
    final String overview = '${json['overview'] ?? ''}'.trim();
    final String airDate = '${json['air_date'] ?? ''}'.trim();
    final List<Object?> rawEpisodes = json['episodes'] is List
        ? (json['episodes'] as List).cast<Object?>()
        : const <Object?>[];
    final int episodes = rawEpisodes.length;
    final List<TmdbEpisodeAir> episodeList = <TmdbEpisodeAir>[];
    for (final Object? raw in rawEpisodes) {
      if (raw is! Map) continue;
      final TmdbEpisodeAir air = _episodeAir(raw) ?? const TmdbEpisodeAir();
      if (air.episode <= 0 && air.name.isEmpty && air.airDate.isEmpty) continue;
      episodeList.add(
        TmdbEpisodeAir(
          season: air.season > 0 ? air.season : season,
          episode: air.episode,
          name: air.name,
          airDate: air.airDate,
          stillUrl: air.stillUrl,
          overview: air.overview,
          runtimeMinutes: (raw['runtime'] as num?)?.round() ?? 0,
        ),
      );
    }
    episodeList.sort((TmdbEpisodeAir a, TmdbEpisodeAir b) => a.episode.compareTo(b.episode));
    final String posterPath = '${json['poster_path'] ?? ''}';
    final String posterUrl = posterPath.startsWith('/')
        ? tmdbImage(posterPath, kind: TmdbImageKind.poster)
        : '';
    final TmdbSeasonInfo info = TmdbSeasonInfo(
      seasonNumber: season,
      name: name,
      overview: overview,
      airDate: airDate,
      episodeCount: episodes,
      posterUrl: posterUrl,
      episodes: episodeList,
    );
    return info.isEmpty && posterUrl.isEmpty ? null : info;
  }

  /// 公司详情：名称、简介、总部、Logo。
  Future<TmdbCompanyDetail?> company(int id) async {
    final Map<String, Object?>? json = await _entityJson(
      '/company/$id',
      <String, Object?>{'language': language},
    );
    if (json == null) {
      return null;
    }
    final TmdbCompanyDetail detail = TmdbCompanyDetail.fromJson(json);
    return detail.isEmpty ? null : detail;
  }

  /// 实体页统一的单对象请求：内置凭据 401 兜底一次，失败返回 null。
  Future<Map<String, Object?>?> _entityJson(
    String path,
    Map<String, Object?> params,
  ) async {
    if (!configured) {
      return null;
    }
    Future<Map<String, Object?>?> once(TmdbClient client) async {
      try {
        final Response<dynamic> response = await client._dio
            .get<dynamic>(
              path,
              queryParameters: <String, Object?>{...client._auth, ...params},
              options: client._options,
            )
            .timeout(client.timeout);
        final int status = response.statusCode ?? 0;
        if (status == 401 && client._fallback != null) {
          return once(client._fallback!);
        }
        final Object? raw = response.data;
        if (status < 200 || status >= 300 || raw is! Map) {
          return null;
        }
        return raw.cast<String, Object?>();
      } on DioException {
        return null;
      }
    }

    return once(this);
  }

  Future<TmdbFeed<TmdbCard>> module(TmdbModule module) async {
    if (module.isBlocked) {
      return TmdbFeed<TmdbCard>(
        items: const <TmdbCard>[],
        failure: TmdbFailureKind.unknown,
        message: '',
      );
    }
    if (!configured) {
      return const TmdbFeed<TmdbCard>(
        items: <TmdbCard>[],
        failure: TmdbFailureKind.notConfigured,
        message: '未配置 TMDB 凭据',
      );
    }
    final Map<String, Object?> query = <String, Object?>{
      ..._auth,
      'language': language,
      if (module.kind != 'person') 'region': region,
      ...module.query,
    };
    if (module.id == 'tv_today') {
      final DateTime today = DateTime.now();
      final String iso = today.toIso8601String().split('T').first;
      query['air_date.gte'] = iso;
      query['air_date.lte'] = iso;
    }
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(module.path, queryParameters: query, options: _options)
          .timeout(timeout);
      final int status = response.statusCode ?? 0;
      final TmdbFailureKind result = _classifyStatus(status);
      if (result != TmdbFailureKind.ok) {
        return TmdbFeed<TmdbCard>(
          items: const <TmdbCard>[],
          failure: result,
          message: tmdbRedact(
            response.data is Map
                ? (response.data as Map)['status_message']
                : response.data,
          ),
        );
      }
      final Object? raw = response.data;
      final List<Object?> rows = raw is Map && raw['results'] is List
          ? raw['results'] as List
          : const [];
      final List<TmdbCard> items = <TmdbCard>[];
      for (final Object? row in rows) {
        if (row is! Map) {
          continue;
        }
        final Map<String, Object?> json = row.cast<String, Object?>();
        final String kind = module.kind == 'mixed'
            ? ('${json['media_type'] ?? 'movie'}' == 'tv' ? 'tv' : 'movie')
            : module.kind;
        if (kind == 'person') {
          continue;
        }
        final TmdbCard card = TmdbCard.fromJson(json, kind);
        if (card.title.trim().isEmpty) {
          continue;
        }
        items.add(card);
      }
      return TmdbFeed<TmdbCard>(
        items: items,
        failure: items.isEmpty ? TmdbFailureKind.match : TmdbFailureKind.ok,
        message: items.isEmpty ? '没有返回可用条目' : '',
      );
    } on DioException catch (error) {
      final bool timedOut =
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout;
      return TmdbFeed<TmdbCard>(
        items: const <TmdbCard>[],
        failure: error.response != null
            ? _classifyStatus(error.response!.statusCode ?? 0)
            : TmdbFailureKind.network,
        message: timedOut
            ? '连接 TMDB 超时，请检查网络后重试'
            : (error.response != null
                  ? 'TMDB 返回 ${error.response!.statusCode}，请稍后重试'
                  : '网络不可达，请检查网络后重试'),
      );
    } catch (error) {
      return _failureFeed<TmdbCard>(error);
    }
  }

  /// `kind` ∈ {movie, tv, person}，`window` ∈ {day, week}。
  /// 返回结果同时带失败分类，发现页据此区分「未配置 / 认证失败 / 网络 / HTTP / 空结果」。
  Future<TmdbFeed<TmdbCard>> trendingFeed({
    required String kind,
    String window = 'week',
  }) async {
    if (!configured) {
      return const TmdbFeed<TmdbCard>(
        items: <TmdbCard>[],
        failure: TmdbFailureKind.notConfigured,
        message: '未配置 TMDB 凭据',
      );
    }
    final Stopwatch watch = Stopwatch()..start();
    try {
      final Response<dynamic> response = await _dio
          .get<dynamic>(
            '/trending/$kind/$window',
            queryParameters: <String, Object?>{..._auth, 'language': language},
            options: _options,
          )
          .timeout(timeout);
      watch.stop();
      final int status = response.statusCode ?? 0;
      final TmdbFailureKind result = _classifyStatus(status);
      if (result == TmdbFailureKind.auth) {
        final TmdbClient? fallback = _fallback;
        if (fallback != null) {
          final TmdbFeed<TmdbCard> retry = await fallback.trendingFeed(
            kind: kind,
            window: window,
          );
          if (retry.failure == TmdbFailureKind.ok) {
            fallbackSignal.value = true;
            return TmdbFeed<TmdbCard>(
              items: retry.items,
              failure: TmdbFailureKind.ok,
              message: '自定义凭据已失效，本次使用内置凭据',
              usedFallback: true,
            );
          }
        }
      }
      if (result != TmdbFailureKind.ok) {
        return TmdbFeed<TmdbCard>(
          items: const <TmdbCard>[],
          failure: result,
          message: tmdbRedact(
            response.data is Map
                ? (response.data as Map)['status_message']
                : response.data,
          ),
        );
      }
      final Object? results = response.data is Map
          ? (response.data as Map)['results']
          : null;
      if (results is! List) {
        return const TmdbFeed<TmdbCard>(
          items: <TmdbCard>[],
          failure: TmdbFailureKind.parse,
          message: '响应缺少 results 数组',
        );
      }
      final List<TmdbCard> cards = results
          .whereType<Map<dynamic, dynamic>>()
          .map(_cardOf)
          .where((TmdbCard card) => card.id > 0 && card.title.isNotEmpty)
          .toList(growable: false);
      return TmdbFeed<TmdbCard>(
        items: cards,
        failure: cards.isEmpty ? TmdbFailureKind.match : TmdbFailureKind.ok,
        message: cards.isEmpty ? 'TMDB 返回 0 条' : '',
      );
    } on Object catch (error) {
      watch.stop();
      return _failureFeed<TmdbCard>(error);
    }
  }

  /// 兼容旧调用：只要列表。
  Future<List<TmdbCard>> trending({
    required String kind,
    String window = 'week',
  }) async => (await trendingFeed(kind: kind, window: window)).items;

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
    final String title = ((json['title'] ?? json['name']) as String? ?? '')
        .trim();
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
        kind: TmdbImageKind.backdrop,
      ),
      year: date.length >= 4 ? date.substring(0, 4) : '',
      voteAverage: vote is num ? vote.toDouble() : 0,
      subtitle: ((json['known_for_department'] as String?) ?? '').trim(),
      profileUrl: tmdbImage(
        (json['profile_path'] as String?) ?? '',
        kind: TmdbImageKind.profile,
      ),
    );
  }
}
