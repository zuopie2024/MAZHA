import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'package:m3_catvod/common/idna.dart';
import 'package:m3_catvod/diag/diag_event.dart' hide MediaKind;
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/perf_probe.dart';
import 'package:m3_catvod/diag/playback_diag.dart';

import 'package:dio/dio.dart';
import 'package:m3_catvod/catvod/catvod_api.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/catvod/maccms.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/live/epg_parser.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_client.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/catvod/media_plan.dart';
import 'package:m3_catvod/catvod/playback_resolver.dart';
import 'package:m3_catvod/catvod/pan_account_store.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/catvod/cloud_drive_playback.dart';
import 'package:m3_catvod/catvod/cloud_drive_provider.dart';
import 'package:m3_catvod/config/subscription.dart';
import 'package:m3_catvod/config/subscription_crawl.dart';
import 'package:m3_catvod/config/subscription_envelope.dart';
import 'package:m3_catvod/catvod/runtime_capability.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/tvbox/live_source_manager.dart';
import 'package:m3_catvod/tvbox/config_source_manager.dart';
import 'package:m3_catvod/tvbox/parse_engine.dart';
import 'package:m3_catvod/tvbox/site_registry.dart';
import 'package:m3_catvod/tvbox/spider_ext_resolver.dart';
import 'package:m3_catvod/tvbox/tvbox_config_repository.dart';
import 'package:m3_catvod/tvbox/tvbox_http_runtime.dart';
import 'package:m3_catvod/tvbox/tvbox_persistent_cache.dart';

/// 一次订阅解析的结果（配置 + 耗时 + 实际使用的地址），供「订阅源」页展示。
class ParsedConfig {
  const ParsedConfig({
    required this.config,
    required this.sourceUrl,
    required this.elapsedMs,
    this.fromCache = false,
    this.stale = false,
    this.error = '',
    this.version = '',
  });

  final TvBoxConfig config;
  final String sourceUrl;
  final int elapsedMs;

  /// P11: configuration trust metadata from [ConfigLoadResult]. These are
  /// carried through parsing so a stale cache fallback is never mistaken for a
  /// freshly verified subscription.
  final bool fromCache;
  final bool stale;
  final String error;
  final String version;

  bool get hasTrustWarning => stale || error.isNotEmpty;

  int get siteCount => config.sites.length;
}

/// 订阅 → 配置 → 内核。
///
/// 这是「壳」的核心：用户填什么就解析什么，没有任何内置源。
/// 输入支持三种形态：
///   1. TVBox 配置地址（`.../tvbox.json`）
///   2. 直接粘一段 TVBox 配置 JSON
///   3. 一篇列着若干配置链接的网页（自动抽第一个能解析的链接）
class CatVodRepository {
  CatVodRepository({
    Dio? dio,
    CatVodApi? api,
    KernelRouteClient? routeClient,
    SiteRouteStore? routeStore,
    RouteMode? routeMode,
    TvBoxHttpSiteRuntime? httpSiteRuntime,
    ParseEngine? parseEngine,
    LiveSourceManager? liveSourceManager,
    SpiderExtResolver? extResolver,
    TvBoxPersistentCache? persistentCache,
    TvBoxConfigRepository? configRepository,
    CloudDriveProviderRegistry? cloudDriveRegistry,
    CloudDrivePlaybackRegistry? cloudPlaybackRegistry,
    bool? preferNativeJs,
  }) : _preferNativeJs = preferNativeJs ?? Platform.isAndroid,
       _injectedDio = dio != null,
       _persistentCache = persistentCache ?? TvBoxPersistentCache(),
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 15),
               followRedirects: true,
               headers: const {'User-Agent': _ua},
             ),
           ),
       _api = api ?? CatVodApi.instance,
       _routeClient = routeClient ?? KernelRouteClient.instance,
       _routeMode = routeMode ?? routeModeFromEnv(),
       _httpRuntime = httpSiteRuntime ?? TvBoxHttpSiteRuntime(),
       _parseEngine =
           parseEngine ?? ParseEngine(api: api ?? CatVodApi.instance),
       _providedLiveManager = liveSourceManager {
    _routeStore = routeStore;
    _configRepository = configRepository;
    _cloudDrives = cloudDriveRegistry ?? cloudDriveProviders;
    _cloudPlayback =
        cloudPlaybackRegistry ??
        (cloudDriveRegistry == null
            ? cloudDrivePlaybackRegistry
            : CloudDrivePlaybackRegistry(providers: _cloudDrives));
    _playbackResolver = PlaybackResolver(parseEngine: _parseEngine, api: _api);
    _extResolver =
        extResolver ?? SpiderExtResolver(persistentCache: _persistentCache);
    _liveManager =
        _providedLiveManager ??
        LiveSourceManager(
          spiderLoader: _loadLiveSpider,
          persistentCache: _persistentCache,
        );
  }

  static const _ua =
      'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  final Dio _dio;
  final bool _injectedDio;
  final bool _preferNativeJs;
  final CatVodApi _api;
  final PanAccountStore _panAccounts = PanAccountStore();
  final Map<String, String> _pushedGuardCookies = <String, String>{};
  final TvBoxHttpSiteRuntime _httpRuntime;
  final ParseEngine _parseEngine;
  late final PlaybackResolver _playbackResolver;
  late final CloudDriveProviderRegistry _cloudDrives;
  late final CloudDrivePlaybackRegistry _cloudPlayback;
  final TvBoxPersistentCache _persistentCache;
  late final SpiderExtResolver _extResolver;
  final SiteRegistry _siteRegistry = SiteRegistry();
  late final LiveSourceManager _liveManager;
  final LiveSourceManager? _providedLiveManager;
  List<TvBoxParse> _parsers = const <TvBoxParse>[];
  TvBoxConfigRepository? _configRepository;
  ConfigSourceManager? _configSourceManager;
  final MacCmsClient _macCms = MacCmsClient();

  // ── P2 S8/S9：统一路由（off 时完全不碰通道，行为与旧链路逐字节一致） ──
  final KernelRouteClient _routeClient;
  SiteRouteStore? _routeStore;
  RouteMode _routeMode;

  /// 当前站点上下文：详情/播放页重建后用它恢复轨道（S7 审计 C5）。
  String? _activeSiteKey;

  /// 最近一次 applyConfig 算出的路由表（页面按站点查轨道，不再自己猜）。
  final Map<String, SiteRouteInfo> _routes = <String, SiteRouteInfo>{};

  /// 会话是否打开：close 之后必须显式重开，避免「关了还在观测」。
  bool _sessionOpen = true;

  /// 正在进行的关闭动作（单飞）：并发入口共用，避免重复 ROUTECLOSE。
  Future<void>? _closing;

  /// 正在进行的重开动作（单飞）。
  Future<bool>? _reopening;

  /// 首次路由表计算：applyConfig 是异步的，首页请求可能先到；
  /// 先等这一次算完再观测，避免首个 HOME 落成 route=missing（S9 真机发现的时序坑）。
  Future<void>? _applying;

  RouteMode get routeMode => _routeMode;

  /// 站点 → 路由判定。没算过/没探过一律返回 null（调用方落 UNKNOWN），绝不猜。
  SiteRouteInfo? routeOf(String siteKey) => _routes[siteKey];

  String? get activeSiteKey => _activeSiteKey;

  bool get sessionOpen => _sessionOpen;

  /// 路由表存储器懒加载：首次真正需要落盘时才 open，off 模式一次都不碰。
  Future<SiteRouteStore?> _store() async {
    final SiteRouteStore? existing = _routeStore;
    if (existing != null) {
      return existing;
    }
    try {
      final SiteRouteStore opened = await SiteRouteStore.open();
      _routeStore = opened;
      return opened;
    } catch (error) {
      debugPrint('ROUTE store open failed: $error');
      return null;
    }
  }

  /// 上一次 applyConfig 的站点表：内核加载失败时用它查 ext 里的站点域名。
  final Map<String, TvBoxSite> _sites = <String, TvBoxSite>{};

  /// 上一次 applyConfig 下发的订阅级 VIP 标记（`flags`）。
  ///
  /// 只作为站源 `playerContent(flag, id, vipFlags)` 的输入数据；
  /// 是否可用由站点自己决定，这里不做任何会员/授权判定。
  List<String> _vipFlags = const <String>[];

  /// 当前订阅级 VIP 标记（只读副本）。
  List<String> get vipFlags => List<String>.unmodifiable(_vipFlags);

  CatVodApi get api => _api;

  /// 解析用户输入，返回配置与耗时（毫秒）。
  ///
  /// [force]/[expectedSha256]/[verifyDependencies] are forwarded to the
  /// versioned config repository; callers that cannot tolerate a stale cache
  /// can force a refresh or pin the raw body digest.
  Future<ParsedConfig> parse(
    String input, {
    bool force = false,
    String? expectedSha256,
    bool verifyDependencies = false,
  }) async {
    sourceLog(
      'SOURCE_03_B subscription.read len=${input.length} '
      'kind=${input.startsWith('http') ? 'url' : 'inline'}',
    );
    final watch = Stopwatch()..start();
    final raw = input.trim();
    if (raw.isEmpty) {
      throw const FormatException('请填写订阅地址或粘贴配置 JSON');
    }

    // ① 直接贴 JSON
    if (raw.startsWith('{')) {
      final config = TvBoxConfig.fromJson(_decode(raw));
      return _finish(config, 'inline://json', watch);
    }

    // 中文域名要先转 punycode（饭太硬.cc 这类），否则 DNS 一定失败
    final text = normalizeSubscriptionUrl(raw);

    // P10-E7：单份配置地址先走带版本缓存/条件请求/依赖解析的仓库。
    // 索引页、HTML 发现页或依赖列表仍交给下面的订阅发现层处理。
    try {
      final ConfigLoadResult cached = await (await _configRepo()).load(
        text,
        force: force,
        expectedSha256: expectedSha256,
        verifyDependencies: verifyDependencies,
      );
      if (cached.snapshot.config.isValid) {
        sourceLog(
          'SOURCE_03_C config.cache version=${cached.snapshot.version.substring(0, cached.snapshot.version.length > 12 ? 12 : cached.snapshot.version.length)} '
          'fromCache=${cached.fromCache} stale=${cached.stale} '
          'hasError=${cached.error.isNotEmpty} '
          'dependencies=${cached.snapshot.dependencies.length}',
        );
        if (cached.stale && cached.error.isNotEmpty) {
          sourceLog(
            'SOURCE_03_C config.staleFallback errorType=${cached.error.runtimeType}',
          );
        }
        return _finish(cached.snapshot.config, text, watch, load: cached);
      }
    } on Object catch (error) {
      sourceLog('SOURCE_03_C config.cache fallback=$error');
    }

    // ② 配置地址：先走「发现层」——识别格式、展开 urls/proxy 子配置、
    //    收集 spider/js/解析器依赖，最后把各层站点合并成一份。
    //    单条子配置失败只记在节点上，不影响其它分支。
    final crawl = await SubscriptionCrawler(
      fetch: _getText,
      parse: _parseConfigText,
      maxDepth: 2,
      maxNodes: 8,
      log: (message) => sourceLog('SOURCE_03_C $message'),
    ).crawl(text);
    // 汇总行**无条件**打：本轮抓了几个节点、几个索引、多少子仓库成功/失败/被截断，
    // 是判断「多仓根节点没 sites」还是「真失败」的唯一依据，不能因为最终没合并出
    // 站点就一条日志都不留。
    if (crawl.nodes.isNotEmpty) {
      sourceLog('SOURCE_03_C ${crawl.summaryLine}');
      for (final node in crawl.indexNodes) {
        sourceLog(
          'SOURCE_03_C index_node depth=${node.depth} child=${node.children.length} '
          'url=${node.url.split('?').first}',
        );
      }
    }
    if (crawl.isValid) {
      final first = crawl.nodes.firstWhere(
        (node) => node.ok && node.siteCount > 0,
        orElse: () => crawl.nodes.first,
      );
      return _finish(crawl.config, first.url, watch);
    }

    // ③ 发现层没拿到配置：退回旧路径，保留原错误信息
    //   （网页里的链接已在发现层试过一轮，这里只是再抽一次做兜底）
    final body = await _getText(text);
    final direct = _tryParseJson(body, text);
    if (direct != null) {
      return _finish(direct, text, watch);
    }
    final links = extractLinks(body, baseUrl: text);
    for (final link in links) {
      try {
        final candidate = _tryParseJson(await _getText(link), link);
        if (candidate != null && candidate.isValid) {
          return _finish(candidate, link, watch);
        }
      } on Object {
        // 换下一个链接
      }
    }
    // 「服务器返回网页」和「配置里没有 sites」是两种完全不同的故障：
    // 前者是站点挂了/被劫持，后者是拿到了配置但结构不对，提示必须分开。
    if (looksLikeHtmlPayload(body)) {
      throw const FormatException('服务器返回的是网页，不是 TVBox 配置（订阅可能已失效或被劫持）');
    }
    throw FormatException(
      links.isEmpty
          ? '内容既不是 TVBox 配置，也没有找到配置链接'
          : '找到 ${links.length} 个链接，但都不是可用的 TVBox 配置',
    );
  }

  ParsedConfig _finish(
    TvBoxConfig config,
    String sourceUrl,
    Stopwatch watch, {
    ConfigLoadResult? load,
  }) {
    watch.stop();
    if (!config.isValid) {
      throw const FormatException('配置里没有 sites（不是 TVBox 订阅）');
    }
    // 运行时能力矩阵：解析完成即算一次，日志里能直接看出「这个源有多少站点
    // 现在真的跑得起来、跑不起来是缺什么」。
    final RuntimeMatrix matrix = runtimeMatrixOf(config);
    sourceLog('SOURCE_03_D RUNTIME_MATRIX ${matrix.summaryLine()}');
    return ParsedConfig(
      config: config,
      sourceUrl: sourceUrl,
      elapsedMs: watch.elapsedMilliseconds,
      fromCache: load?.fromCache ?? false,
      stale: load?.stale ?? false,
      error: load?.error ?? '',
      version: load?.snapshot.version ?? '',
    );
  }

  /// 把配置交给内核，返回可用站点数。spider jar 由内核下载 + DexClassLoader 加载。
  Future<int> applyConfig(TvBoxConfig config) async {
    final TvBoxConfig effective = await _resolveSiteExts(config);
    sourceLog(
      'SOURCE_03_B site.initialize sites=${effective.sites.length} '
      'lives=${effective.lives.length} parses=${effective.parses.length}',
    );
    final Map<String, TvBoxSite> previousSites = Map<String, TvBoxSite>.from(
      _sites,
    );
    final List<String> previousFlags = _vipFlags;
    final List<TvBoxParse> previousParsers = _parsers;
    _sites
      ..clear()
      ..addEntries(effective.sites.map((site) => MapEntry(site.key, site)));
    _vipFlags = List<String>.unmodifiable(effective.flags);
    _parsers = List<TvBoxParse>.unmodifiable(effective.parses);
    _siteRegistry.update(effective.sites);
    final String kernelJson = _toKernelJson(effective);
    final int count;
    try {
      count = await _api.setConfig(kernelJson, spider: effective.spider);
    } on Object catch (error) {
      _sites
        ..clear()
        ..addAll(previousSites);
      _vipFlags = previousFlags;
      _parsers = previousParsers;
      _siteRegistry.update(previousSites.values.toList());
      sourceLog('SOURCE_03_B config.apply failed=$error restored=true');
      rethrow;
    }
    // P11: Dart-side JS site clients are config-scoped. Drop the old epoch
    // only after the new kernel config commits, so a failed apply keeps the
    // previous working JS clients alive.
    _disposeJsClients();
    if (_routeMode != RouteMode.off) {
      // 路由是影子能力：不阻塞订阅解析，失败只打日志；
      // 但业务入口会等这一次算完（_applying），避免首个观测落成 missing。
      final Future<void> pending = _applyRoutes(kernelJson);
      _applying = pending;
      unawaited(
        pending.whenComplete(() {
          if (identical(_applying, pending)) {
            _applying = null;
          }
        }),
      );
    }
    return count;
  }

  /// P10-E4: every site sees a normalized [TvBoxSite.ext].
  ///
  /// Config files commonly store ext as a JSON object, a base64 document, or a
  /// URL relative to the subscription. The repository resolves URL/base64 ext
  /// once before handing the config to the native kernel, so the spider never
  /// has to guess a working directory. Plain JSON and opaque strings stay
  /// byte-for-byte unchanged; a failed external read keeps the original value
  /// and leaves the site visible instead of dropping the whole config.
  Future<TvBoxConfig> _resolveSiteExts(TvBoxConfig config) async {
    if (config.sites.isEmpty) return config;
    // P11: ext resolution touches the network once per site. Keep it bounded so
    // a 49-site subscription cannot fire 49 simultaneous fetches, and preserve
    // input order for deterministic site keys.
    final List<TvBoxSite> resolved = List<TvBoxSite>.filled(
      config.sites.length,
      config.sites.first,
    );
    int next = 0;
    Future<void> worker() async {
      while (true) {
        final int index = next++;
        if (index >= config.sites.length) return;
        resolved[index] = await _resolveSiteExt(config.sites[index]);
      }
    }

    const int maxWorkers = 4;
    final int workers = config.sites.length < maxWorkers
        ? config.sites.length
        : maxWorkers;
    await Future.wait(List<Future<void>>.generate(workers, (_) => worker()));
    return config.withSites(resolved);
  }

  Future<TvBoxSite> _resolveSiteExt(TvBoxSite site) async {
    final String ext = site.ext?.trim() ?? '';
    if (ext.isEmpty) return site;
    final bool external =
        ext.startsWith('http://') ||
        ext.startsWith('https://') ||
        ext.startsWith('file://') ||
        ext.startsWith('data:') ||
        ext.startsWith('base64://') ||
        RegExp(r'^[A-Za-z0-9+/=_-]{8,}$').hasMatch(ext);
    if (!external) return site;
    try {
      final ResolvedSpiderExt value = await _extResolver
          .resolve(site)
          .timeout(const Duration(seconds: 30));
      if (value.text.isNotEmpty && value.text != ext) {
        sourceLog(
          'SOURCE_03_B ext.resolved site=${site.key} '
          'fetched=${value.fetched} deps=${value.dependencies.length} '
          'bytes=${value.text.length}',
        );
        debugPrint(
          'EXT site=${site.key} resolved fetched=${value.fetched} '
          'bytes=${value.text.length}',
        );
        return site.withExt(value.text);
      }
    } on Object catch (error) {
      sourceLog('SOURCE_03_B ext.resolve site=${site.key} failed=$error');
      debugPrint('EXT site=${site.key} resolve failed: $error');
    }
    return site;
  }

  /// 把同一份配置交给路由核心，拿回站点轨道判定并落盘。
  ///
  /// **只解析 JSON、不请求任何真实站点**，所以不会给源站增加请求或触发限流。
  Future<void> _applyRoutes(String kernelJson) async {
    try {
      final String applied = await _routeClient.setMode(_routeMode);
      if (applied != routeModeName(_routeMode)) {
        // 原生拒绝（例如 on 未获授权）→ 显式降级为 off，不静默假装成功。
        debugPrint(
          'ROUTE mode rejected want=${routeModeName(_routeMode)} got=$applied',
        );
        _routeMode = RouteMode.off;
        return;
      }
      final String summary = await _routeClient.applyConfig(kernelJson);
      final List<SiteRouteInfo> routes = await _routeClient.routes();
      _routes
        ..clear()
        ..addEntries(routes.map((route) => MapEntry(route.key, route)));
      _sessionOpen = true;
      final SiteRouteStore? store = await _store();
      await store?.saveAll(routes);
      final int loaded = store?.load().length ?? 0;
      final String probe = await _routeClient.probeAll();
      debugPrint(
        'ROUTE apply $summary routes=${routes.length} '
        'storeSaved=${routes.length} storeLoaded=$loaded probe=$probe',
      );
    } catch (error) {
      debugPrint('ROUTE apply failed: $error');
    }
  }

  /// 统一业务入口：Home / Category / Search / Detail / Play / Close 全部经过这里。
  ///
  /// S8 阶段 `probe` 的语义是**只观测不改道**：记录「本应走哪条轨」，
  /// 然后把请求原样交给现有链路；`on` 未获授权，原生桥会拒绝并把模式退回 off。
  /// 永远不会因为观测失败而吞掉业务异常（[run] 的异常原样向上抛）。
  Future<T> _dispatch<T>(
    String siteKey,
    String stage,
    Future<T> Function() run,
  ) {
    if (_siteRegistry.of(siteKey) == null) {
      return _dispatchObserved(siteKey, stage, run);
    }
    return _siteRegistry.run(
      siteKey,
      (_) => _dispatchObserved(siteKey, stage, run),
    );
  }

  Future<T> _runWithSite<T>(String siteKey, Future<T> Function() action) {
    if (_siteRegistry.of(siteKey) == null) {
      return action();
    }
    return _siteRegistry.run(siteKey, (_) => action());
  }

  Future<T> _dispatchObserved<T>(
    String siteKey,
    String stage,
    Future<T> Function() run,
  ) async {
    if (_routeMode == RouteMode.off) {
      return run();
    }
    if (!await _ensureSession()) {
      return run();
    }
    final Future<void>? applying = _applying;
    if (applying != null) {
      // 首次进入：等路由表算完再观测（只等这一次，之后 _applying 为 null）。
      await applying;
    }
    final String? previous = _activeSiteKey;
    if (siteKey.isNotEmpty && previous != null && previous != siteKey) {
      // 换站 = 旧会话结束：先 CLOSE 再开新会话（S9 的 CLOSE 真实触发点之一）。
      await closeSession('switch:$previous');
      if (!await _ensureSession()) {
        return run();
      }
    }
    if (siteKey.isNotEmpty) {
      _activeSiteKey = siteKey;
      unawaited(_store().then((SiteRouteStore? s) => s?.saveSelected(siteKey)));
    }
    sourceLog('SOURCE_03_B site.${stage.toLowerCase()} site=$siteKey');
    try {
      final SiteRouteInfo? route = await _routeClient.observe(siteKey, stage);
      if (route != null) {
        if (route.track == 'UNKNOWN') {
          debugPrint('ROUTEOBS warn key=$siteKey stage=$stage track=UNKNOWN');
        }
        final SiteRouteStore? store = await _store();
        await store?.remember(route);
      }
    } catch (error) {
      // 观测失败不影响业务：旧链路照常执行。
      debugPrint('ROUTE observe failed key=$siteKey stage=$stage: $error');
    }
    return run();
  }

  /// 会话重开：close 之后下一次业务调用显式重开，绝不「关了还当开着」。
  Future<bool> _ensureSession() async {
    if (_routeMode == RouteMode.off) {
      return false;
    }
    if (_sessionOpen) {
      return true;
    }
    // 并发入口共用同一次重开，避免 6 条 ROUTEREOPEN 同时打同一件事。
    final Future<bool>? inflight = _reopening;
    if (inflight != null) {
      return inflight;
    }
    final Future<bool> pending = _doReopen();
    _reopening = pending;
    try {
      return await pending;
    } finally {
      _reopening = null;
    }
  }

  Future<bool> _doReopen() async {
    try {
      final String applied = await _routeClient.setMode(_routeMode);
      _sessionOpen = applied == routeModeName(_routeMode);
      debugPrint(
        'ROUTE reopen want=${routeModeName(_routeMode)} got=$applied ok=$_sessionOpen',
      );
    } catch (error) {
      debugPrint('ROUTE reopen failed: $error');
      _sessionOpen = false;
    }
    return _sessionOpen;
  }

  /// 显式关闭一次路由会话（S9 的 CLOSE 生命周期）。
  ///
  /// 触发点只有三种真实事件：换站（旧站会话结束）、App 退到后台/销毁、显式关停。
  /// 页面返回不算会话关闭（页面退出 ≠ 会话关闭），所以 PlayerView 不做这个动作。
  Future<void> closeSession(String reason) async {
    // JS clients are owned by this session regardless of the route-observation
    // mode. Release them before either early return, otherwise route=off or a
    // second close leaks the QuickJS/JS client epoch.
    _disposeJsClients();
    if (_routeMode == RouteMode.off) {
      _sessionOpen = false;
      return;
    }
    if (!_sessionOpen) {
      // 幂等：已经关过就直接返回（重复 close 不重复计数）。
      debugPrint('ROUTE close skipped reason=$reason alreadyClosed=true');
      return;
    }
    // 并发入口（首页+分类+详情同一帧触发）会同时走到这里：
    // 单飞，只有第一个真正执行 close，其余并入同一个 future，避免多次 ROUTECLOSE。
    final Future<void>? inflight = _closing;
    if (inflight != null) {
      debugPrint('ROUTE close joined reason=$reason');
      return inflight;
    }
    final Future<void> pending = _doClose(reason);
    _closing = pending;
    try {
      await pending;
    } finally {
      _closing = null;
    }
  }

  Future<void> _doClose(String reason) async {
    // 先置位再 await：任何后续请求都必须先重开会话，不能「关了还当开着」。
    _sessionOpen = false;
    final String? key = _activeSiteKey;
    try {
      if (key != null && key.isNotEmpty) {
        await _routeClient.observe(key, 'CLOSE');
      }
      final int epoch = await _routeClient.close(reason: reason);
      debugPrint('ROUTE close reason=$reason key=${key ?? '-'} epoch=$epoch');
    } on PlatformException catch (error) {
      // 并发下桥侧可能已被另一条链路关掉：幂等处理，不当作失败。
      if (error.code == 'session_closed') {
        debugPrint('ROUTE close already closed reason=$reason');
      } else {
        debugPrint('ROUTE close failed reason=$reason: $error');
      }
    } catch (error) {
      debugPrint('ROUTE close failed reason=$reason: $error');
    }
  }

  /// 兼容旧调用点（app 退出时的收尾）。
  Future<void> closeRouting() => closeSession('app_exit');

  /// 会话重开（App 回到前台时用）：与 [closeSession] 对称，不重开就没法观测。
  Future<void> openSession(String reason) async {
    if (_routeMode == RouteMode.off) {
      return;
    }
    final bool ok = await _ensureSession();
    debugPrint('ROUTE open reason=$reason ok=$ok');
  }

  /// 拉一份直播源并解析成频道清单（P4：M3U / TXT 两种形态）。
  ///
  /// 只做「取文本 + 解析」，不解码、不播放：诊断页用它给出真实频道数，
  /// 免得「直播源加载成功」变成一句没有内容的空话。
  Future<LiveLoad> loadLive(TvBoxLive live) async {
    final LiveLoadResult loaded = await _liveManager.load(live);
    final LivePlaylist playlist = loaded.playlist;
    sourceLog(
      'SOURCE_03_C live.list name=${live.name} url=${live.url} format=${loaded.format} '
      'bytes=${loaded.bytes} groups=${playlist.groups.length} '
      'channels=${playlist.channelCount} epg=${loaded.epg.isEmpty ? 0 : 1} '
      'fromCache=${loaded.fromCache} hasError=${loaded.error.isNotEmpty} '
      'head=${loaded.preview}',
    );
    return LiveLoad(
      playlist: playlist,
      bytes: loaded.bytes,
      format: loaded.format,
      preview: loaded.preview,
      epg: loaded.epg,
      fromCache: loaded.fromCache,
      error: loaded.error.isEmpty ? null : loaded.error,
    );
  }

  Future<String> _loadLiveSpider(String api, String ext, String flag) async {
    String siteKey = api;
    if (!_sites.containsKey(siteKey)) {
      for (final TvBoxSite site in _sites.values) {
        if (site.api?.trim() == api) {
          siteKey = site.key;
          break;
        }
      }
    }
    return _api.liveContent(siteKey: siteKey, flag: flag);
  }

  /// 拉节目单（P4：XMLTV，可能是 `epg.xml.gz`）。
  ///
  /// 节目单是锦上添花：取不到就返回空表，直播页照旧能列频道，不把整页拖挂。
  /// 依次探测直播频道的备用地址，返回第一条可达且不是 HTML 页面的流。
  ///
  /// 直播源经常给多条线路，第一条失效时只报播放错误很浪费。这里用受保护的
  /// HTTP 客户端发一个小范围请求，跳过 4xx/5xx 与网页占位；全部失败时回退到
  /// 第一条，交给播放器展示真实错误，不在仓库层吞掉。
  Future<String> selectLiveUrl(
    LiveChannel channel, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final List<String> urls = channel.urls
        .map((String url) => url.trim())
        .where((String url) => url.isNotEmpty)
        .toList();
    if (urls.isEmpty) {
      return '';
    }
    for (final String url in urls) {
      final Uri? uri = Uri.tryParse(url);
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        continue;
      }
      final Map<String, String> headers = <String, String>{
        ...LiveHeaderRegistry.of(url),
        ...channel.headers,
        if (channel.userAgent.trim().isNotEmpty)
          'User-Agent': channel.userAgent.trim(),
        'Accept': '*/*',
        'Range': 'bytes=0-0',
      };
      try {
        final HttpResponseData response = await _httpRuntime.client.get(
          uri,
          siteKey: 'live:${channel.name}',
          headers: headers,
          timeout: timeout,
          maxBytes: 2048,
        );
        final int status = response.statusCode;
        final String contentType =
            (response.headers.value(HttpHeaders.contentTypeHeader) ?? '')
                .toLowerCase();
        final bool reachable =
            ((status >= 200 && status < 400) || status == 416) &&
            !contentType.startsWith('text/html');
        sourceLog(
          'LIVE probe channel=${channel.name} status=$status '
          'type=$contentType ok=$reachable url=$url',
        );
        if (reachable) {
          return url;
        }
      } on Object catch (error) {
        sourceLog('LIVE probe channel=${channel.name} failed=$error url=$url');
      }
    }
    sourceLog(
      'LIVE probe fallback channel=${channel.name} urls=${urls.length}',
    );
    return urls.first;
  }

  Future<EpgTable> loadEpg(String url) async {
    if (url.isEmpty) {
      return emptyEpg;
    }
    try {
      final EpgTable table = await _liveManager.fetchEpg(url);
      sourceLog(
        'SOURCE_03_C live.epg url=$url channels=${table.channelCount} '
        'programmes=${table.programmeCount}',
      );
      return table;
    } on Object catch (error) {
      sourceLog('SOURCE_03_C live.epg url=$url failed=$error');
      return emptyEpg;
    }
  }

  /// P10-E7 composition root: one cache-backed repository per app repository.
  Future<TvBoxConfigRepository> _configRepo() async {
    final TvBoxConfigRepository? existing = _configRepository;
    if (existing != null) return existing;
    ConfigCacheStore cache;
    try {
      final Directory support = await getApplicationSupportDirectory();
      cache = FileConfigCacheStore(
        Directory('${support.path}${Platform.pathSeparator}tvbox_config'),
      );
    } on Object {
      // Widget tests and headless hosts have no path_provider channel; the
      // same cache semantics are kept in memory for that lifetime.
      cache = MemoryConfigCacheStore();
    }
    final TvBoxConfigRepository created = TvBoxConfigRepository(cache: cache);
    _configRepository = created;
    return created;
  }

  /// P10-F F1: shared config-source manager (primary/backup/mirror, status,
  /// diagnostics, dependency verification and rollback).
  Future<ConfigSourceManager> configSourceManager() async {
    final ConfigSourceManager? existing = _configSourceManager;
    if (existing != null) return existing;
    final ConfigSourceManager created = ConfigSourceManager(
      repository: await _configRepo(),
    );
    _configSourceManager = created;
    return created;
  }

  /// 按字节取回（带一次重试）。直播源与订阅信封共用这条底层通路，
  /// 但解码不同：订阅走 `decodeSubscriptionBytes`（含 JSON 注释清洗），
  /// 直播清单必须走 `decodeLiveText`，否则 M3U 里的 `//host` 会被当注释吃掉。
  Future<List<int>> _getBytes(String url) async {
    Future<List<int>> once() async {
      if (_injectedDio) {
        final response = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: const {
              // 饭太硬这类站会看 UA：浏览器 UA 会被 301 到导航页，
              // 播放器 UA 才拿到真正的配置（配置还常被塞进图片末尾）。
              'User-Agent': 'okhttp/3.15',
              'Accept': '*/*',
            },
          ),
        );
        return response.data ?? const <int>[];
      }
      // P11 P2: 生产路径统一走受 guard 保护的传输；Dio 只在测试显式注入时
      // 继续作为兼容替身，避免订阅发现/直播清单绕过 SSRF 与可信代理策略。
      final HttpResponseData response = await _httpRuntime.client.get(
        Uri.parse(url),
        siteKey: 'subscription',
        headers: const {'User-Agent': 'okhttp/3.15', 'Accept': '*/*'},
        timeout: const Duration(seconds: 15),
        maxBytes: 16 * 1024 * 1024,
      );
      return response.bytes;
    }

    try {
      return await once();
    } on DioException {
      // 移动网络下 TLS 握手/首包偶尔超时，给一次重试的机会，避免误判「源挂了」
      return await once();
    } on TimeoutException {
      return await once();
    } on SocketException {
      return await once();
    } on HttpException {
      return await once();
    }
  }

  Future<String> _getText(String url) async {
    final bytes = await _getBytes(url);
    try {
      return decodeSubscriptionBytes(bytes);
    } on SubscriptionEnvelopeException catch (error) {
      // HTML 错误页与空正文交回上层：发现层还要从网页里抽配置链接，
      // 这里直接抛会把「导航页」这条路堵死。其余两种（信封损坏、2423 解不开）
      // 属于确定性失败，带错误码上抛，节点日志里能看清是哪一类。
      if (error.code == 'htmlPayload' || error.code == 'emptyPayload') {
        return utf8.decode(bytes, allowMalformed: true);
      }
      rethrow;
    }
  }

  TvBoxConfig? _tryParseJson(String body, String baseUrl) {
    final direct = _parseConfigText(body, baseUrl);
    if (direct != null) {
      return direct;
    }
    // 「图片马」：配置被 base64 藏进图片末尾（饭太硬、部分导航站都这么干）
    for (final blob in _base64Blobs(body)) {
      try {
        final decoded = utf8.decode(
          base64Decode(blob.replaceAll(RegExp(r'\s'), '')),
          allowMalformed: true,
        );
        if (!decoded.contains('{')) {
          continue;
        }
        final config = _parseConfigText(decoded, baseUrl);
        if (config != null) {
          return config;
        }
      } on Object {
        // 这段不是配置，试下一段
      }
    }
    return null;
  }

  /// 从正文里挖出足够长的 base64 串（越长越可能是配置）。
  List<String> _base64Blobs(String body) {
    final blobs = <String>[];
    for (final match in RegExp(r'[A-Za-z0-9+/=\s]{400,}').allMatches(body)) {
      final value = match.group(0)!;
      if (value.length > 400) {
        blobs.add(value);
      }
    }
    blobs.sort((a, b) => b.length.compareTo(a.length));
    return blobs.take(3).toList(growable: false);
  }

  TvBoxConfig? _parseConfigText(String body, String baseUrl) {
    var text = body.trim();
    final start = text.indexOf('{');
    if (start < 0) {
      return null;
    }
    text = text.substring(start);
    final end = text.lastIndexOf('}');
    if (end > 0) {
      text = text.substring(0, end + 1);
    }
    text = _stripJsonComments(text);
    try {
      final config = TvBoxConfig.fromJson(_decode(text));
      if (!config.isValid) {
        return null;
      }
      // 与 TvBoxConfigRepository 共用同一套相对路径归一化（spider/jar/site/ext/live/parse）。
      return TvBoxConfigRepository.normalizeConfig(config, baseUrl);
    } on Object {
      return null;
    }
  }

  Map<String, dynamic> _decode(String text) {
    final decoded = jsonDecode(_stripJsonComments(text));
    if (decoded is! Map) {
      throw const FormatException('配置 JSON 顶层不是对象');
    }
    return decoded.cast<String, dynamic>();
  }

  /// 有些订阅在 JSON 前面塞 `//` 注释行（TVBox 自己也容忍），先剥掉再解析。
  String _stripJsonComments(String raw) {
    final buffer = StringBuffer();
    for (final line in raw.replaceFirst('\uFEFF', '').split('\n')) {
      if (line.trimLeft().startsWith('//')) {
        continue;
      }
      buffer.writeln(line);
    }
    return buffer.toString().trim();
  }

  /// 从网页里抽候选配置链接：先按「像不像配置」打分，再逐个试。
  ///
  /// 导航页（饭太硬那种）里既有配置，也有网盘、Github、图片、统计脚本，
  /// 直接按页面顺序试很容易卡在打不开的链接上。
  List<String> extractLinks(String body, {String? baseUrl}) {
    final base = baseUrl == null ? null : Uri.tryParse(baseUrl);
    final seen = <String>{};
    final scored = <({String url, int score, int order})>[];
    var order = 0;
    for (final match in subscriptionLinkPattern.allMatches(body)) {
      var link = (match.group(0) ?? '').replaceAll('&amp;', '&').trim();
      if (link.isEmpty) {
        continue;
      }
      if (link.startsWith('//')) {
        link = '${base?.scheme ?? 'http'}:$link';
      } else if (!link.startsWith('http')) {
        continue;
      }
      final lower = link.toLowerCase();
      if (kSubscriptionLinkBlocklist.any(lower.contains)) {
        continue;
      }
      if (!seen.add(link)) {
        continue;
      }
      scored.add((url: link, score: _configScore(lower), order: order++));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.order.compareTo(b.order);
    });
    return [for (final item in scored) item.url];
  }

  /// 越像 TVBox 配置分越高；图片、网盘、脚本一律负分。
  int _configScore(String lower) {
    var score = 0;
    if (RegExp(r'\.(json|txt|bmp|ya?ml|conf|cfg)(\?|$)').hasMatch(lower)) {
      score += 4;
    }
    if (lower.contains('tvbox') || lower.contains('config')) {
      score += 3;
    }
    if (RegExp(r'/(tv|index|box)(\?|/|$)').hasMatch(lower)) {
      score += 2;
    }
    if (RegExp(r'\.(png|jpe?g|webp|gif|svg|ico|css|js)(\?|$)')
        .hasMatch(lower)) {
      score -= 6;
    }
    if (lower.contains('pan.quark') ||
        lower.contains('github.com') ||
        lower.contains('googletagmanager') ||
        lower.contains('baidu.com') ||
        lower.contains('imagehub') ||
        lower.contains('aliyundrive')) {
      score -= 8;
    }
    return score;
  }

  /// 相对 `ext`（`./libs/js/007.js`、`libs/js/007.js`、`/x/y.json`）按订阅地址
  /// 解析成绝对地址；内联 JSON（`{…}`）与已带 scheme 的保持原样。
  ///
  /// 只认「像路径」的形状，避免把 `ext` 里塞的规整 JSON 误当 URL 处理。
  String? resolveExt(String? ext, String baseUrl) {
    final String value = (ext ?? '').trim();
    if (value.isEmpty || value.startsWith('{') || value.startsWith('[')) {
      return ext;
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) {
      return ext;
    }
    final String head = value.split(';').first;
    final bool looksLikePath =
        head.startsWith('./') ||
        head.startsWith('/') ||
        head.endsWith('.js') ||
        head.endsWith('.json');
    if (!looksLikePath) {
      return ext;
    }
    return Uri.parse(baseUrl).resolve(head).toString();
  }

  /// `spider` 字段可能是 `url`、`url;md5;hash`、`a.jar|b.jar`，也可能是相对路径。
  ///
  /// `;md5;<hash>` 必须原样带给内核：内核据此校验 jar，避免拿到旧包/被篡改包后
  /// 以「类找不到」的形式把真实原因掩盖掉。
  String? resolveSpider(Object? raw, String baseUrl) {
    if (raw is! String || raw.trim().isEmpty) {
      return null;
    }
    final parts = raw.trim().split(';');
    final first = parts.first.split('|').first.trim();
    if (first.isEmpty) {
      return null;
    }
    String? md5;
    for (var i = 1; i + 1 < parts.length; i++) {
      if (parts[i].trim().toLowerCase() == 'md5') {
        md5 = parts[i + 1].trim();
        break;
      }
    }
    final uri = Uri.tryParse(first);
    final resolved = (uri != null && uri.hasScheme)
        ? first
        : Uri.parse(baseUrl).resolve(first).toString();
    return (md5 == null || md5.isEmpty) ? resolved : '$resolved;md5;$md5';
  }

  /// 内核只认 `sites`（spider jar 走单独参数），这里保持原样输出。
  ///
  /// 顶级 `headers` / `doh` / `rules` / `ads` 必须一起下发：内核拿到配置后
  /// 才可能把它们用于请求头、DNS、嗅探规则与广告过滤；此前只发 `spider`/`hosts`，
  /// 这四段等于在边界上被再次丢弃（字段保留 ≠ 字段生效）。
  String _toKernelJson(TvBoxConfig config) => kernelConfigJson(config);

  Future<HomeContent> home(String siteKey) {
    // JS 站源必须先走进程内 QuickJS：内核通道跑不动脚本，落回去只会得到空首页
    // （真机上就是「点进站源一片空白」）。这条分流与搜索/分类/详情/播放同口径。
    final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
    if (jsSite != null) {
      return _runWithSite(siteKey, () => _homeWithJsSite(jsSite));
    }
    return _dispatch(siteKey, 'HOME', () async {
      final TvBoxSite? httpSite = _httpSiteOrNull(siteKey);
      if (httpSite != null) {
        return _httpRuntime.home(httpSite);
      }
      final root = _macCmsRoot(siteKey);
      if (root != null && _guardBroken(siteKey)) {
        final viaMac = await _tryMacCms(() => _macCms.home(root));
        if (viaMac != null) {
          return viaMac;
        }
      }
      final raw = await _api.home(siteKey);
      final map = decodeKernelJson(raw);
      // 诊断：class 是缺键，还是类型不对（列表 / 字符串）
      final classValue = map['class'];
      debugPrint(
        'HOME[$siteKey] rawLen=${raw.length} '
        'keys=${map.keys.toList()} '
        'classType=${classValue.runtimeType} '
        'classLen=${classValue is List ? classValue.length : -1}',
      );
      return HomeContent.fromJson(map);
    });
  }

  Future<CategoryContent> category({
    required String siteKey,
    required String tid,
    required int page,
    bool quick = false,
    Map<String, String> filters = const {},
  }) => _dispatch(siteKey, 'CATEGORY', () async {
    final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
    if (jsSite != null) {
      return _categoryWithJsSite(jsSite, tid, page, filters: filters);
    }
    final TvBoxSite? httpSite = _httpSiteOrNull(siteKey);
    if (httpSite != null) {
      return _httpRuntime.category(
        httpSite,
        typeId: tid,
        page: page,
        filters: filters,
      );
    }
    final CategoryContent content = CategoryContent.fromJson(
      decodeKernelJson(
        await _api.category(
          siteKey: siteKey,
          tid: tid,
          page: page,
          quick: quick,
          filters: filters,
        ),
      ),
    );
    // 内核站源（Java/CMS）此前**一条 category 日志都没有**：分类页到底翻了
    // 第几页、这一页回来多少条，只能靠肉眼截图数格子。这里对齐 JS 站源的
    // `js.category` 口径（不记 tid 原文，只记长度）。
    sourceLog(
      'SOURCE_03_C category site=$siteKey tid.len=${tid.length} page=$page '
      'hits=${content.list.length} pages=${content.pageCount}',
    );
    return content;
  });

  Future<Vod?> detail(String siteKey, String vodId) =>
      _dispatch(siteKey, 'DETAIL', () async {
        // P2-08B1：详情阶段只记耗时/选集数，不记 vodId 原文。
        final DateTime diagStartedAt = DateTime.now();
        final PlaybackDiag diag = PlaybackDiag.instance;
        bool diagOk = false;
        diag.emit(
          DiagEvent.detailStarted,
          stage: DiagStage.detail,
          outcome: DiagOutcome.success,
          site: siteKey,
          payload: <String, Object?>{
            'id_kind': 'vod',
            'id_len': vodId.length,
            'ms': 0,
          },
        );
        try {
          // P4：JS 站源在内核里没有通道（KERNEL 0/51），详情走 Dart 侧蜘蛛。
          final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
          if (jsSite != null) {
            final Vod? viaJs = await _detailWithJsSite(jsSite, vodId);
            diagOk = viaJs != null;
            return viaJs;
          }
          final TvBoxSite? httpSite = _httpSiteOrNull(siteKey);
          if (httpSite != null) {
            final List<Vod> vods = await _httpRuntime.detail(httpSite, vodId);
            if (vods.isEmpty) {
              return null;
            }
            diagOk = true;
            return await _expandPanShare(vods.first);
          }
          final root = _macCmsRoot(siteKey);
          if (root != null && _guardBroken(siteKey)) {
            final viaMac = await _tryMacCms(() async {
              final result = await _macCms.detail(root, vodId);
              return result.vod;
            });
            if (viaMac != null) {
              diagOk = true;
              return viaMac;
            }
          }
          // P10-H：部分网盘搜索源的 vod_id 本身就是分享链接；让站源 spider 再
          // detail 一次时，第三方 guard 在遇到无权限/失效分享时会直接 finish
          // Activity（实测 pan 站关闭整个应用，且无异常可捕获）。此时分享链接
          // 已包含全部需要的信息，直接合成一个单集 Vod 交给通用网盘展开逻辑。
          // 仅对“明确的网盘分享 URL”生效，普通点播详情仍走站源 spider。
          final PanDetection panId = detectPanProvider(id: vodId);
          if (panId.known && panId.evidence == PanEvidence.shareUrl) {
            sourceLog(
              'SOURCE_03_D pan.share.detail_bypass site=$siteKey '
              'provider=${panId.provider.name} id.len=${vodId.length}',
            );
            final Vod synthetic = Vod(
              vodId: vodId,
              vodName: '网盘分享',
              vodPlayFrom: '网盘',
              vodPlayUrl: r'第1集$' + vodId,
            );
            final Vod expanded = await _expandPanShare(synthetic);
            diagOk = true;
            return expanded;
          }
          final json = decodeKernelJson(await _api.detail(siteKey, [vodId]));
          final list = json['list'];
          if (list is! List || list.isEmpty) {
            return null;
          }
          final first = list.first;
          if (first is! Map) {
            return null;
          }
          final Vod vod = Vod.fromJson(first.cast<String, dynamic>());
          final Vod expanded = await _expandPanShare(vod);
          diagOk = true;
          return expanded;
        } finally {
          // 选集/线路数量当前未采集：宁可不写，也不写 0 冒充真实值。
          diag.emit(
            DiagEvent.detailCompleted,
            stage: DiagStage.detail,
            outcome: diagOk ? DiagOutcome.success : DiagOutcome.failed,
            site: siteKey,
            payload: <String, Object?>{
              'ms': DateTime.now().difference(diagStartedAt).inMilliseconds,
            },
          );
        }
      });

  /// 云盘源：详情里的选集其实是「一条分享链接」占位，这里换成分享里的真实文件。
  /// 公开分享列目录不需要登录态，所以没登录也能看到 `[771.4MB] 中字EP1.mp4`。
  Future<Vod> _expandPanShare(Vod vod) async {
    final List<EpisodeGroup> groups = vod.episodeGroups;
    if (groups.isEmpty) {
      return vod;
    }
    final String firstUrl = groups.first.episodes.isEmpty
        ? ''
        : groups.first.episodes.first.url;
    final PanDetection detection = detectPanProvider(id: firstUrl);
    if (detection.evidence != PanEvidence.shareUrl) {
      return vod;
    }
    final CloudDriveProvider? provider = _cloudDrives[detection.providerId];
    if (provider == null) {
      return vod;
    }
    try {
      final CloudDriveShare share = await provider.resolveShare(firstUrl);
      final List<CloudDriveFile> files = await _listPanFilesDeep(
        provider,
        share,
      );
      if (files.isEmpty) {
        return vod;
      }
      final List<Episode> eps = <Episode>[
        for (final CloudDriveFile f in files)
          Episode(
            name: '[${_sizeText(f.size)}] ${f.name}',
            url: _episodeUrlForPanFile(provider.providerId, share, f),
          ),
      ];
      sourceLog(
        'SOURCE_03_B pan.share.expand provider=${provider.providerId} '
        'files=${files.length}',
      );
      return vod.withEpisodes(<EpisodeGroup>[
        for (final EpisodeGroup g in groups)
          EpisodeGroup(
            flag: g.flag,
            label: g.label,
            sourceName: g.sourceName,
            lineName: g.lineName,
            slot: g.slot,
            mode: g.mode,
            quality: g.quality,
            episodes: eps,
          ),
      ]);
    } on CloudDriveException catch (error) {
      sourceLog(
        'SOURCE_03_B pan.share.expand_failed '
        'provider=${provider.providerId} code=${error.code}',
      );
      return vod;
    } on Object catch (error) {
      sourceLog(
        'SOURCE_03_B pan.share.expand_failed '
        'provider=${provider.providerId} err=${error.runtimeType}',
      );
      return vod;
    }
  }

  String _episodeUrlForPanFile(
    String providerId,
    CloudDriveShare share,
    CloudDriveFile file,
  ) {
    if (providerId == 'quark') {
      return 'quark://${share.shareId}/${file.id}';
    }
    return _cloudPlayback.register(
      providerId: providerId,
      share: share,
      file: file,
    );
  }

  Future<List<CloudDriveFile>> _listPanFilesDeep(
    CloudDriveProvider provider,
    CloudDriveShare share, {
    int maxDepth = 3,
    int maxFiles = 200,
  }) async {
    final List<CloudDriveFile> out = <CloudDriveFile>[];
    final Set<String> visited = <String>{'root'};
    Future<void> walk(String parentId, int depth) async {
      if (depth > maxDepth || out.length >= maxFiles) return;
      for (int page = 1; page <= 5; page++) {
        final List<CloudDriveFile> batch = await provider.listFiles(
          share,
          parentId: parentId,
          page: page,
          pageSize: 100,
        );
        for (final CloudDriveFile f in batch) {
          if (out.length >= maxFiles) return;
          if (f.isDir) {
            if (visited.add(f.id)) await walk(f.id, depth + 1);
          } else {
            out.add(f);
          }
        }
        if (batch.length < 100) break;
      }
    }

    await walk('root', 0);
    return out;
  }

  Future<List<Vod>> search({
    required String siteKey,
    required String keyword,
    bool quick = false,
    String? taskId,
  }) => _dispatch(siteKey, 'SEARCH', () async {
    final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
    if (jsSite != null) {
      return _searchWithJsSite(jsSite, keyword);
    }
    final TvBoxSite? httpSite = _httpSiteOrNull(siteKey);
    if (httpSite != null) {
      return _httpRuntime.search(httpSite, keyword);
    }
    final String raw = await _api.search(
      siteKey: siteKey,
      keyword: keyword,
      quick: quick,
      taskId: taskId,
    );
    // B2：搜索结果动辄上百 KB，`jsonDecode` 是纯 CPU 且原先跑在主 Isolate 上，
    // 一轮 130+ 源会把事件循环压住几十秒（真机实测点击延迟 ~52 s）。
    // 大载荷改到后台 isolate 解码；小载荷保持内联，避免 isolate 启动开销。
    final Map<String, dynamic> json = raw.length > 64 * 1024
        ? await PerfProbe.instance.measure(
            'search.decode.isolate',
            () => compute(decodeKernelJson, raw),
          )
        : PerfProbe.instance.measureSync(
            'search.decode.inline',
            () => decodeKernelJson(raw),
          );
    final list = json['list'];
    if (list is! List) {
      return const <Vod>[];
    }
    return PerfProbe.instance.measureSync(
      'search.vodFromJson',
      () => <Vod>[
        for (final item in list)
          if (item is Map) Vod.fromJson(item.cast<String, dynamic>()),
      ],
    );
  });

  /// P13：识别真实 Guard 为玩偶等插件生成的家族线路。
  ///
  /// 只在 Guard 返回的 episode JSON 上使用；不改变通用 PanDetection 对
  /// 「夸父/优汐/嘟嘟」等插件家族名不作品牌强证据的原则。
  String? _guardPanProviderForEpisode(String siteKey, String id, String flag) {
    if (!id.trimLeft().startsWith('{') && !siteKey.contains('玩偶')) {
      return null;
    }
    if (flag.contains('夸父')) {
      return 'quark';
    }
    if (flag.contains('优汐')) {
      return 'uc';
    }
    if (flag.contains('嘟嘟')) {
      return 'baidu';
    }
    return null;
  }

  String _guardPanLabel(String providerId) => switch (providerId) {
    'quark' => '夸克网盘',
    'uc' => 'UC 网盘',
    'baidu' => '百度网盘',
    _ => '网盘',
  };

  /// P13：把指定网盘的 P12 会话同步给原生真实 Guard spider。
  ///
  /// 凭据只从多账号安全索引读取，不落日志；相同值不重复跨通道发送。
  Future<bool> _syncGuardPanSession(String providerId, String cookie) async {
    if (cookie == _pushedGuardCookies[providerId]) {
      return true;
    }
    try {
      await _api.setPanCookie(providerId, cookie);
      _pushedGuardCookies[providerId] = cookie;
      return true;
    } on Object catch (error) {
      debugPrint(
        'GUARD $providerId credential push failed: ${error.runtimeType}',
      );
      return false;
    }
  }

  /// P13：进入通用 player 前确认 Guard 线路的 P12 会话。
  ///
  /// 缺登录时抛出带 `needsAuth` 的 CloudDriveException，由播放页现有
  /// `_panAuthProviderFor` → P12 二维码 → 原请求重放链路接管；绝不把
  /// 未登录请求送进 Guard 的 native AlertDialog。
  Future<void> _prepareGuardPanSession(
    String siteKey,
    String id,
    String flag,
  ) async {
    final String? providerId = _guardPanProviderForEpisode(siteKey, id, flag);
    if (providerId == null) {
      // 兼容：尚未识别到家族名的 Guard episode 仍同步夸克会话，保持既有行为。
      if (id.trimLeft().startsWith('{')) {
        try {
          final String quark =
              await _panAccounts.readActiveCredential('quark') ?? '';
          if (quark.isNotEmpty) {
            await _syncGuardPanSession('quark', quark);
          }
        } on Object catch (error) {
          debugPrint(
            'GUARD quark credential read failed: ${error.runtimeType}',
          );
        }
      }
      return;
    }
    String cookie;
    try {
      cookie = await _panAccounts.readActiveCredential(providerId) ?? '';
    } on Object catch (error) {
      debugPrint(
        'GUARD $providerId credential read failed: ${error.runtimeType}',
      );
      cookie = '';
    }
    if (cookie.trim().isEmpty) {
      final String message = '需要扫码登录${_guardPanLabel(providerId)}后才能播放这条线路。';
      throw SourcePlayException(
        message,
        code: 'auth_required',
        stage: 'prepare',
        cause: CloudDriveException(
          providerId,
          'auth_required',
          message,
          needsAuth: true,
        ),
      );
    }
    final bool synced = await _syncGuardPanSession(providerId, cookie);
    if (!synced) {
      throw SourcePlayException(
        '无法把${_guardPanLabel(providerId)}登录态交给插件内核，请重试。',
        code: 'guard_session_sync_failed',
        stage: 'prepare',
      );
    }
  }

  Future<PlayerContent> player({
    required String siteKey,
    required String flag,
    required String id,
    bool forceProxy = false,
    List<String>? vipFlags,
  }) => _dispatch(siteKey, 'PLAY', () async {
    // null/缺省 → 用订阅级 flags；显式传入（包括空列表）→ 以调用方为准。
    final List<String> effectiveVipFlags = vipFlags ?? _vipFlags;
    // P10-E6: 直播频道 URL 的 Header 来自 LiveSourceManager 的注册表，
    // 必须回灌到统一播放链路（代理、Range、Cookie 策略继续生效）。
    if (siteKey == 'live') {
      return _resolvePlaybackContent(
        PlayerContent(parse: 0, url: id, header: LiveHeaderRegistry.of(id)),
        flag: flag,
        siteKey: siteKey,
        forceProxy: forceProxy,
      );
    }
    // P4：JS 站源的播放地址由蜘蛛自己给（内核里这类站源根本跑不起来），
    // 先于网盘判定 —— 蜘蛛可能直接返回一条网盘分享链接，但那是它自己算好的。
    final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
    if (jsSite != null) {
      final PlayerContent content = await _playerWithJsSite(
        jsSite,
        flag,
        id,
        effectiveVipFlags,
      );
      return _resolvePlaybackContent(
        content,
        flag: flag,
        siteKey: jsSite.key,
        forceProxy: forceProxy,
      );
    }
    final TvBoxSite? httpSite = _httpSiteOrNull(siteKey);
    if (httpSite != null) {
      final PlayerContent content = _httpRuntime.play(httpSite, id);
      return _resolvePlaybackContent(
        content,
        flag: flag,
        siteKey: siteKey,
        forceProxy: forceProxy,
      );
    }
    // P10-F F3: unified cloud-drive playback handles. Resolve before pan/URL
    // detection; the handle contains no token or signed URL.
    if (id.startsWith('clouddrive://')) {
      return _playCloudDrive(id, forceProxy: forceProxy);
    }
    // E-W1：先认网盘，再决定用哪个解析器。
    // 顺序很关键 —— 分享链接（`https://pan.baidu.com/s/…`、
    // `https://drive.uc.cn/s/…`）同样是 http(s)，如果先走直链分支就会被当成
    // 媒体地址直接播放，永远到不了 provider 判定。
    final PanDetection pan = detectPanProvider(id: id, lineName: flag);
    if (pan.evidence == PanEvidence.scheme ||
        pan.evidence == PanEvidence.shareUrl) {
      sourceLog(
        'SOURCE_03_C pan.detect site=$siteKey line=$flag ${pan.summary}',
      );
    }
    if (pan.provider == PanProvider.quark) {
      // 站源给的就是 quark:// 时保持原有扫码授权 + TV 转存链路；完整分享
      // URL 走统一 Share Resolver，内部的目录结果仍映射回 quark:// 选集。
      if (id.startsWith('quark://')) {
        final PlayerContent content = await _playQuark(id);
        return _finalizePlayback(
          content,
          content.url,
          refresh: MediaRefreshSource.panAuthorization,
          forceProxy: forceProxy,
        );
      }
      if (pan.evidence == PanEvidence.shareUrl) {
        return _playPanShare(id, flag: flag, forceProxy: forceProxy);
      }
      throw const SourcePlayException(
        '这条夸克线路缺少可识别的分享或文件信息，暂时无法解析播放地址。',
        code: 'pan_scheme_unsupported',
        stage: 'resolve',
      );
    }
    if (pan.provider == PanProvider.quarkTv) {
      final PlayerContent content = await _playQuarkOwn(
        id.substring('quarkown://'.length),
      );
      return _finalizePlayback(
        content,
        content.url,
        refresh: MediaRefreshSource.panAuthorization,
        forceProxy: forceProxy,
      );
    }
    if (pan.known) {
      if (pan.evidence == PanEvidence.shareUrl &&
          _cloudDrives[pan.providerId] != null) {
        return _playPanShare(id, flag: flag, forceProxy: forceProxy);
      }
      throw SourcePlayException(
        '这条线路属于${pan.providerLabel}，但当前地址缺少可直接解析的分享信息。',
        code: 'pan_scheme_unsupported',
        stage: 'resolve',
      );
    }
    if (!_sites.containsKey(siteKey) &&
        (id.startsWith('http://') || id.startsWith('https://'))) {
      // C3：网盘（夸克自有盘 / 阿里云盘）取到的 CDN 直链本身就是媒体地址。
      // 过去这里会把直链当成站点 id 再交给内核，内核里没有这个站点 → 必然失败。
      // P10-E：配置里已声明的站源（JAR / 原生 JS / 其它内核 Spider）即便
      // 选集 id 形如 http(s)，也可能只是待解析页；必须由 Spider 的
      // playerContent 决定 parse/直链，不能绕过内核直接当成媒体地址。
      return _directMediaContent(id, forceProxy: forceProxy);
    }
    if (_looksLikeUnsupportedPan(id)) {
      // 第 7 项归位：这些网盘的扫码/解析只存在于第三方 jar 内部，MAZHA 未接入。
      // 一旦交给 jar 的 pan 代理，它会弹出原生「夸克/优汐/嘟嘟 三选一」对话框，
      // 既不是 MAZHA 的界面，也无法把凭据交回 MAZHA。因此在入口处拦下。
      throw const SourcePlayException(
        '这个网盘 MAZHA 还没有接入，播放不会继续（也不会弹出旧式三选一对话框）。'
        '可到「我的 → 网盘账号」查看当前支持范围。',
      );
    }
    await _prepareGuardPanSession(siteKey, id, flag);
    final content = PlayerContent.fromJson(
      decodeKernelJson(
        await _api.player(
          siteKey: siteKey,
          flag: flag,
          id: id,
          vipFlags: effectiveVipFlags,
        ),
      ),
    );
    return _resolvePlaybackContent(
      content,
      flag: flag,
      siteKey: siteKey,
      forceProxy: forceProxy,
    );
  });

  /// Shared playback hand-off for HTTP/JS/kernel sites.
  ///
  /// P11 P3: address resolution is delegated to [PlaybackResolver], which owns
  /// TVBox `parse` semantics and preserves parser/header/error information.
  /// ProxyDecision/SSRF and Media3 transport remain in `_finalizePlayback`.
  Future<PlayerContent> _resolvePlaybackContent(
    PlayerContent content, {
    required String flag,
    required String siteKey,
    required bool forceProxy,
  }) async {
    final String url = content.url.isNotEmpty ? content.url : content.playUrl;
    if (url.startsWith('clouddrive://')) {
      return _playCloudDrive(url, forceProxy: forceProxy);
    }
    final PanDetection pan = detectPanProvider(id: url, lineName: flag);
    if (pan.evidence == PanEvidence.shareUrl &&
        _cloudDrives[pan.providerId] != null) {
      return _playPanShare(url, flag: flag, forceProxy: forceProxy);
    }
    sourceLog(
      'SOURCE_03_B media.resolve site=$siteKey flag=$flag parse=${content.parse} '
      'hdr=${content.header.length} url.host=${Uri.tryParse(url)?.host ?? '-'} '
      'url.len=${url.length}',
    );
    if (url.trim().isEmpty) {
      // Preserve the kernel-source contract: an empty result is handed to the
      // playback sink, which reports the real "no playable URL" failure.
      return _finalizePlayback(
        content,
        url,
        refresh: MediaRefreshSource.siteSource,
        forceProxy: forceProxy,
      );
    }
    try {
      final PlaybackResolution resolution = await _playbackResolver.resolve(
        content: content,
        flag: flag,
        parsers: _parsers,
      );
      sourceLog(
        'SOURCE_03_B media.resolved ${resolution.summary()} site=$siteKey',
      );
      final PlayerContent resolved = content
          .withResolvedUrl(resolution.url)
          .withHeaders(resolution.headers);
      return await _finalizePlayback(
        resolved,
        resolution.url,
        refresh: MediaRefreshSource.siteSource,
        forceProxy: forceProxy,
      );
    } on PlaybackResolutionException catch (error) {
      sourceLog(
        'SOURCE_03_B media.resolve failed code=${error.code} '
        'retryable=${error.retryable} cause=${error.cause?.runtimeType ?? '-'}',
      );
      throw SourcePlayException(
        '${error.message}（${Uri.tryParse(url)?.host ?? '未知站点'}）',
        code: error.code,
        stage: 'resolve',
        cause: error.cause ?? error,
      );
    }
  }

  /// P11: one entry for any provider-owned share URL. Detail pages expand the
  /// share into episodes; this path also covers a Spider that returns a share
  /// URL directly from `player()`. P12 routes every provider, including
  /// Quark's PC share cookie flow, through the unified provider and opaque
  /// playback handle so authorization and retries stay in one place.
  Future<PlayerContent> _playPanShare(
    String id, {
    String flag = '',
    bool forceProxy = false,
  }) async {
    final PanDetection pan = detectPanProvider(id: id, lineName: flag);
    final CloudDriveProvider? provider = _cloudDrives[pan.providerId];
    if (pan.evidence != PanEvidence.shareUrl || provider == null) {
      throw const SourcePlayException(
        '无法识别该网盘分享地址',
        code: 'pan_unsupported',
        stage: 'resolve',
      );
    }
    try {
      final CloudDriveShare share = await provider.resolveShare(id);
      final List<CloudDriveFile> files = await _listPanFilesDeep(
        provider,
        share,
      );
      if (files.isEmpty) {
        throw const SourcePlayException(
          '分享里没有可播放的文件',
          code: 'pan_empty',
          stage: 'resolve',
        );
      }
      final CloudDriveFile file = files.firstWhere(
        (CloudDriveFile f) => f.isVideo,
        orElse: () => files.first,
      );
      final String handle = _cloudPlayback.register(
        providerId: provider.providerId,
        share: share,
        file: file,
      );
      return await _playCloudDrive(handle, forceProxy: forceProxy);
    } on CloudDriveException catch (error) {
      sourceLog(
        'SOURCE_03_C pan.share.play_failed '
        'provider=${provider.providerId} code=${error.code}',
      );
      throw SourcePlayException(
        '网盘播放失败：${error.message}',
        code: error.code,
        stage: 'resolve',
        cause: error,
      );
    }
  }

  /// P10-F F3/F4: resolve a cloud-drive playback handle through the unified
  /// provider registry, then hand it to the same proxy/security pipeline as
  /// every other media address. PlayerView reparse calls this again, which
  /// refreshes the signed URL without copying the file a second time.
  Future<PlayerContent> _playCloudDrive(
    String id, {
    bool forceProxy = false,
  }) async {
    try {
      final CloudDriveDownload download = await _cloudPlayback.resolveDownload(
        id,
      );
      sourceLog(
        'SOURCE_03_C clouddrive.play provider=${download.providerId} '
        'hdr=${download.headers.length} url.host=${Uri.tryParse(download.url)?.host ?? '-'} '
        'url.len=${download.url.length}',
      );
      final PlayerContent content = PlayerContent(
        parse: 0,
        url: download.url,
        header: download.headers,
      );
      return await _finalizePlayback(
        content,
        download.url,
        refresh: MediaRefreshSource.panAuthorization,
        forceProxy: forceProxy,
      );
    } on CloudDriveException catch (error) {
      sourceLog(
        'SOURCE_03_C clouddrive.failed provider=${error.providerId} code=${error.code}',
      );
      throw SourcePlayException(
        '网盘播放失败：${error.message}',
        code: error.code,
        stage: 'resolve',
        cause: error,
      );
    }
  }

  /// C3：直链地址（网盘 CDN / 自有盘文件）不需要经过站源内核，直接播放。
  ///
  /// 阿里云盘「取直链后播」这条链路过去会把 CDN 地址当成站点 id 再丢给内核，
  /// 内核里没有这个站点，等于必失败。这里按 scheme 拦下：http(s) 就是地址本身。
  ///
  /// B3：直链同样经过 `_attachProxy`，避免 HLS / 强制代理场景下
  /// 「计划写着 needsProxy，实际 URL 仍是直链」的不一致。
  Future<PlayerContent> _directMediaContent(
    String url, {
    bool forceProxy = false,
  }) async {
    final MediaTransportPlan plan = MediaPlanBuilder.build(
      url: url,
      refresh: MediaRefreshSource.panAuthorization,
      forceProxy: forceProxy,
    );
    sourceLog('SOURCE_03_C media.direct ${plan.summary()}');
    return _attachProxy(PlayerContent(parse: 0, url: url), url, plan);
  }

  /// 收口：探测一次（只为分类与记录，不作为拦截依据）→ 生成传输计划 →
  /// 需要代理时换成本地代理地址。
  ///
  /// 安全边界：原生决策为 `BLOCKED_BY_SECURITY` 时立即停止，绝不退回直连。
  /// 只有当决策显式允许 `fallbackAllowed`（例如代理暂不可用）时才可记录
  /// `SOURCE_03_C proxy.fallback` 并直连降级；否则按不可播放处理。
  Future<PlayerContent> _finalizePlayback(
    PlayerContent content,
    String url, {
    bool forceProxy = false,
    required MediaRefreshSource refresh,
  }) async {
    final MediaTransportPlan prePlan = MediaPlanBuilder.build(
      url: url,
      headers: content.header,
      refresh: refresh,
      forceProxy: forceProxy,
    );
    if (url.trim().isEmpty) {
      // 空地址没有可校验/可代理的目标，保留旧行为交给上层给出播放失败提示。
      sourceLog('SOURCE_03_C media.plan ${prePlan.summary()}');
      return content.withTransport(prePlan);
    }
    // P10-G：TVBox/FongMi 系 Spider 交给宿主的本地代理交接地址。
    // 例如 `http://127.0.0.1:<ProxyRuntime port>/proxy?do=m3u8&url=<清单>`：
    // 它是内核自己的代理入口，不是需要再做 SSRF 决策的外部媒体地址；
    // 上游地址的校验由原生清单代理（HlsProxy/DashProxy → UpstreamTransport）负责。
    // 仅接受「回环地址 + 当前运行端口 + /proxy + 已注册清单路由」的精确匹配，
    // 其它回环地址仍走 ProxyDecision（继续被拦截）。
    final MediaTransportPlan? handoff = await _localProxyHandoffPlan(
      url,
      headers: content.header,
      refresh: refresh,
    );
    if (handoff != null) {
      sourceLog('SOURCE_03_C media.handoff ${handoff.summary()}');
      return content.withTransport(handoff);
    }
    // P13：真实 Guard spider 自带的本机媒体代理（ProxyOrigin，端口由内核分配）。
    // 它和上面的 M3 清单代理一样是「内核 → 播放器」的交接地址；只有原生侧确认
    // 该回环地址确实等于当前 Guard 的 ProxyOrigin.getUrl() 才放行。
    final MediaTransportPlan? guardHandoff = await _guardProxyHandoffPlan(
      url,
      headers: content.header,
      refresh: refresh,
    );
    if (guardHandoff != null) {
      sourceLog('SOURCE_03_C media.guard_handoff ${guardHandoff.summary()}');
      return content.withTransport(guardHandoff);
    }
    // P10-D：在任何直连探测之前先走统一决策（含 SSRF 校验）。
    final ProxyDecision? preDecision = await _api.proxyDecision(
      url,
      headers: content.header,
      kind: prePlan.kind.name,
      forceProxy: forceProxy,
    );
    _logProxyDecision(preDecision, prePlan, url);
    if (preDecision != null && preDecision.isBlocked) {
      throw SourcePlayException('媒体地址未通过安全校验（${preDecision.reason}），已停止加载。');
    }
    // 需要代理的地址（header/HLS/DASH/forceProxy）不做 Dart 直连探测，
    // 避免绕过代理层的 SSRF 检查；探测只服务于无头直链的格式判定。
    final _MediaProbe probe = prePlan.needsProxy
        ? const _MediaProbe()
        : await _probeMedia(url);
    final MediaTransportPlan plan =
        MediaPlanBuilder.build(
          url: url,
          headers: content.header,
          refresh: refresh,
          contentLength: probe.contentLength,
          mimeHint: probe.mime,
          forceProxy: forceProxy,
        ).withProbe(
          supportsRange: probe.supportsRange,
          contentLength: probe.contentLength,
          probeStatusCode: probe.reached ? probe.statusCode : null,
        );
    sourceLog('SOURCE_03_C media.plan ${plan.summary()}');
    final ProxyDecision? decision =
        preDecision != null &&
            preDecision.kind.toLowerCase() == plan.kind.name.toLowerCase()
        ? preDecision
        : null;
    return _attachProxy(content, url, plan, decision: decision);
  }

  /// P10-G：识别「站源 → 内核本地代理」交接地址，并生成不再二次代理的传输计划。
  ///
  /// TVBox/FongMi 兼容 Spider 通过 `com.github.catvod.Proxy.getUrl()` 得到
  /// `http://127.0.0.1:<port>/proxy?...`，再由播放器向它取清单/分片。它只能匹配
  /// 当前正在运行的本机代理（回环主机 + 实际端口 + `/proxy` + 已注册的清单路由），
  /// 不允许任意回环端口或其它路径搭便车；上游目标的 SSRF 校验仍由原生代理执行。
  Future<MediaTransportPlan?> _localProxyHandoffPlan(
    String url, {
    required Map<String, String> headers,
    required MediaRefreshSource refresh,
  }) async {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'http' ||
        uri.path != '/proxy') {
      return null;
    }
    final String host = uri.host.toLowerCase();
    if (host != '127.0.0.1' && host != 'localhost') {
      return null;
    }
    final Map<String, String> query = _firstQueryParameters(uri.query);
    final MediaKind? kind = switch (query['do'] ?? '') {
      'm3u8' => MediaKind.hls,
      'mpd' => MediaKind.dash,
      _ => null,
    };
    if (kind == null || (query['url'] ?? '').trim().isEmpty) {
      return null;
    }
    final ProxyStatus? status = await _api.proxyStatus();
    if (status == null || !status.ready || status.port <= 0) {
      return null;
    }
    if (status.port != uri.port) {
      return null;
    }
    final bool routeReady = kind == MediaKind.hls
        ? status.hasHls && status.hasSegment
        : status.hasDash && status.hasSegment;
    if (!routeReady) {
      return null;
    }
    return MediaTransportPlan(
      kind: kind,
      url: url,
      headers: Map<String, String>.unmodifiable(headers),
      needsProxy: false,
      proxyReason: '',
      refresh: refresh,
    );
  }

  /// P13：真实 Guard 自己的本机媒体代理交接地址（ProxyOrigin）。
  ///
  /// 只接受原生侧确认归属当前 Guard 的回环地址；M3 自己的 `/proxy` 仍由上一个
  /// 函数处理。上游访问校验由 Guard 代理自身负责，Dart 侧不再二次代理。
  Future<MediaTransportPlan?> _guardProxyHandoffPlan(
    String url, {
    required Map<String, String> headers,
    required MediaRefreshSource refresh,
  }) async {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'http') {
      return null;
    }
    final String host = uri.host.toLowerCase();
    if (host != '127.0.0.1' && host != 'localhost') {
      return null;
    }
    if (!await _api.isGuardProxyUrl(url)) {
      return null;
    }
    final String path = uri.path.toLowerCase();
    final MediaKind kind;
    if (path.endsWith('.m3u8')) {
      kind = MediaKind.hls;
    } else if (path.endsWith('.mpd')) {
      kind = MediaKind.dash;
    } else if (path.endsWith('.mp4') ||
        path.endsWith('.mkv') ||
        path.endsWith('.flv') ||
        path.endsWith('.ts') ||
        path.endsWith('.mov') ||
        path.endsWith('.avi') ||
        path.endsWith('.m4v')) {
      kind = MediaKind.directFile;
    } else {
      kind = MediaKind.unknown;
    }
    return MediaTransportPlan(
      kind: kind,
      url: url,
      headers: Map<String, String>.unmodifiable(headers),
      needsProxy: false,
      proxyReason: '',
      refresh: refresh,
    );
  }

  /// 与 `ProxyServer.parseQuery` 对齐：key 解码一次、重复 key 只取第一个。
  static Map<String, String> _firstQueryParameters(String query) {
    final Map<String, String> out = <String, String>{};
    if (query.isEmpty) {
      return out;
    }
    for (final String pair in query.split('&')) {
      if (pair.isEmpty) {
        continue;
      }
      final int eq = pair.indexOf('=');
      final String rawKey = eq < 0 ? pair : pair.substring(0, eq);
      final String rawValue = eq < 0 ? '' : pair.substring(eq + 1);
      final String key = _decodeQueryComponent(rawKey);
      final String value = key == 'url' || key == 'h' || key == 'headers'
          ? rawValue
          : _decodeQueryComponent(rawValue);
      out.putIfAbsent(key, () => value);
    }
    return out;
  }

  static String _decodeQueryComponent(String raw) {
    try {
      return Uri.decodeQueryComponent(raw);
    } on ArgumentError {
      return raw;
    }
  }

  /// 需要代理时的唯一出口：成功换成本地代理 URL；仅在安全决策允许时标注降级。
  ///
  /// 计划与实际传输保持一致：降级时 transport.needsProxy 仍为 true（确实需要），
  /// 但 `proxyActive == false` 且 `proxyFallbackReason == 'proxy-unavailable'`。
  Future<PlayerContent> _attachProxy(
    PlayerContent content,
    String url,
    MediaTransportPlan plan, {
    ProxyDecision? decision,
  }) async {
    final String host = Uri.tryParse(url)?.host ?? '-';
    final ProxyDecision effective =
        decision ??
        await _api.proxyDecision(
          url,
          headers: content.header,
          kind: plan.kind.name,
          forceProxy: plan.proxyReason == 'direct-low-speed',
        ) ??
        _localProxyDecision(plan);
    _logProxyDecision(effective, plan, url);
    if (effective.isBlocked) {
      // 安全阻断：绝不走直连降级。
      throw SourcePlayException('媒体地址未通过安全校验（${effective.reason}），已停止加载。');
    }
    if (effective.isDirect) {
      if (!plan.needsProxy) {
        return content.withTransport(plan);
      }
      // 原生决策为 DIRECT 但本地计划仍认为需要代理时，以本地计划继续评估，
      // 避免出现“计划 needsProxy=true、实际 URL=直链且无说明”的不一致。
      sourceLog(
        'SOURCE_03_C proxy.decision.mismatch action=${effective.action} '
        'plan=${plan.summary()}',
      );
    }
    if (effective.isUnavailable && !effective.fallbackAllowed) {
      throw SourcePlayException('代理暂不可用（${effective.reason}），当前线路要求代理加载。');
    }
    if (!plan.needsProxy &&
        (effective.isProxyRequired || effective.isProxyPreferred)) {
      // 原生侧按 kind/headers 判定需要代理（例如扩展名缺失但 URL 查询提示格式）。
      // 用同一份 builder 生成“需要代理”的计划，保持两条记录一致。
      sourceLog(
        'SOURCE_03_C proxy.decision.elevate action=${effective.action} '
        'reason=${effective.reason} kind=${effective.kind}',
      );
    }
    String? proxied;
    try {
      proxied = await _api.proxyMediaUrlForDecision(
        url,
        headers: content.header,
        kind: effective.kind.isNotEmpty ? effective.kind : plan.kind.name,
        parentRequestId: effective.requestId,
      );
    } catch (_) {
      proxied = null;
    }
    if (proxied == null || proxied.isEmpty) {
      final MediaTransportPlan degraded = plan.withProxyUnavailable(
        effective.reason.isEmpty ? 'proxy-unavailable' : effective.reason,
      );
      sourceLog(
        'SOURCE_03_C proxy.fallback why=${plan.proxyReason} '
        'reason=${degraded.proxyFallbackReason} host=$host '
        'fallback_allowed=${effective.fallbackAllowed}',
      );
      if (!effective.fallbackAllowed) {
        throw SourcePlayException('代理暂不可用（${effective.reason}），已停止加载。');
      }
      return content.withTransport(degraded);
    }
    sourceLog(
      'SOURCE_03_C proxy.on why=${plan.proxyReason} '
      'host=$host via=${Uri.tryParse(proxied)?.host ?? '-'} '
      'decision=${effective.action}',
    );
    return content.withTransport(plan).withProxiedUrl(proxied);
  }

  ProxyDecision _localProxyDecision(MediaTransportPlan plan) {
    if (!plan.needsProxy) {
      return ProxyDecision(
        action: ProxyDecision.direct,
        reason: 'direct',
        kind: plan.kind.name,
        fallbackAllowed: true,
        host: '',
      );
    }
    // 原生决策通道不可用时不能判断目标地址是否安全，也不确定代理能力：
    // 对“确实需要代理”的地址按 fail-closed 处理，禁止静默直连。
    return ProxyDecision(
      action: ProxyDecision.unavailable,
      reason: 'proxy_decision_unavailable',
      kind: plan.kind.name,
      fallbackAllowed: false,
      host: '',
    );
  }

  void _logProxyDecision(
    ProxyDecision? decision,
    MediaTransportPlan plan,
    String url,
  ) {
    if (decision == null) {
      sourceLog(
        'SOURCE_03_C proxy.decision unavailable kind=${plan.kind.name} '
        'host=${Uri.tryParse(url)?.host ?? '-'}',
      );
      return;
    }
    sourceLog(
      'SOURCE_03_C proxy.decision action=${decision.action} '
      'reason=${decision.reason} kind=${decision.kind} '
      'host=${Uri.tryParse(url)?.host ?? '-'} '
      'fallback=${decision.fallbackAllowed}',
    );
  }

  /// 播放地址探测（P3 / C1）。
  ///
  /// 只认**确定**的坏信号：HTTP ≥ 400，或返回 `text/html`（拿到的是网页）。
  /// 408/416 与超时、CORS 一律不拦（避免误伤本来能播的源），但会把
  /// 「是否吃 Range」记下来给传输计划用：206 说明支持，200 说明忽略 Range。
  Future<_MediaProbe> _probeMedia(String url) async {
    if (url.isEmpty) {
      return const _MediaProbe();
    }
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const _MediaProbe();
    }
    try {
      int status;
      String type;
      String rangeHeader;
      int? length;
      if (_injectedDio) {
        final response = await _dio.get<ResponseBody>(
          uri.toString(),
          options: Options(
            responseType: ResponseType.stream,
            headers: const {'Range': 'bytes=0-1'},
            followRedirects: true,
            validateStatus: (_) => true,
            sendTimeout: const Duration(seconds: 6),
            receiveTimeout: const Duration(seconds: 6),
          ),
        );
        status = response.statusCode ?? 0;
        type = (response.headers.value(Headers.contentTypeHeader) ?? '')
            .toLowerCase();
        rangeHeader = response.headers.value('content-range') ?? '';
        length =
            _lengthFromRange(rangeHeader) ??
            _toInt(response.headers.value(Headers.contentLengthHeader));
        unawaited(response.data?.stream.drain<void>().catchError((_) {}));
      } else {
        // P11 P2: 媒体探测同样走受保护传输，逐跳校验重定向，不绕过代理安全层。
        final HttpResponseData response = await _httpRuntime.client.request(
          uri,
          siteKey: 'media-probe',
          method: 'GET',
          headers: const {'Range': 'bytes=0-1'},
          timeout: const Duration(seconds: 6),
          maxBytes: 1024 * 1024,
        );
        status = response.statusCode;
        type = (response.headers.value('content-type') ?? '').toLowerCase();
        rangeHeader = response.headers.value('content-range') ?? '';
        length =
            _lengthFromRange(rangeHeader) ??
            _toInt(response.headers.value('content-length'));
      }
      // 206 = 服务端按区间返回；200 = 忽略了 Range（整段返回）。
      final bool? supportsRange = status == 206
          ? true
          : (status == 200 ? false : null);
      debugPrint(
        'PLAY probe ${uri.host} status=$status type=$type '
        'range=${supportsRange == null ? 'unknown' : (supportsRange ? '206' : '200')} '
        'len=${length ?? -1}',
      );
      if (status >= 400) {
        debugPrint('PLAY probe BLOCKED ${uri.host}: 源站返回 HTTP $status');
      } else if (type.startsWith('text/html')) {
        debugPrint('PLAY probe BLOCKED ${uri.host}: 返回网页而不是视频');
      }
      return _MediaProbe(
        statusCode: status,
        mime: type,
        contentLength: length,
        supportsRange: supportsRange,
        contentRange: rangeHeader,
      );
    } on Object catch (error) {
      // 探测失败但不确定原因 → 交给播放器自己试，别在仓库层挡掉。
      debugPrint('PLAY probe skip ${uri.host}: $error');
      return const _MediaProbe();
    }
  }

  /// `bytes 100-200/12345` → 12345；`bytes 100-200/*` → null。
  static int? _lengthFromRange(String raw) {
    final int slash = raw.lastIndexOf('/');
    if (slash < 0) {
      return null;
    }
    return _toInt(raw.substring(slash + 1).trim());
  }

  static int? _toInt(String? raw) {
    if (raw == null) {
      return null;
    }
    final String text = raw.trim();
    if (text.isEmpty || text == '*') {
      return null;
    }
    return int.tryParse(text);
  }

  /// 原生网盘通道在未登录时抛 `PlatformException(code: quark_error, message: not logged in)`。
  ///
  /// 这是「需要一次授权」而不是「地址坏了」：只有它才翻译成 [QuarkAuthRequired]，
  /// 播放页据此弹原生扫码；其它 quark_error（容量不足、分享失效…）照原样上抛，
  /// 不能被说成登录问题。
  static bool _isPanAuthError(Object error) {
    if (error is! PlatformException) {
      return false;
    }
    final String text = (error.message ?? '').toLowerCase();
    return text.contains('not logged in') ||
        text.contains('login required') ||
        text.contains('未登录') ||
        text.contains('需要登录');
  }

  /// `quark://<pwdId>/<fid>`：转存到自己的盘 → 取直链 → 交给播放器。
  /// 转存失败时把网盘原话透传（典型是「夸克盘容量不足,请购买会员扩容或清理空间」）。
  Future<PlayerContent> _playQuark(String id) async {
    final String body = id.substring('quark://'.length);
    final int slash = body.indexOf('/');
    if (slash <= 0) {
      throw StateError('夸克选集地址不合法: $id');
    }
    final String pwdId = body.substring(0, slash);
    final String fid = body.substring(slash + 1);
    // P12：网页扫码写入的是 QuarkCredential（PC Cookie）。先走统一的 PC
    // 分享链路，避免用户在「网盘账号」完成扫码后仍被旧的 TV token 路径挡住。
    await QuarkCredential.load();
    if (QuarkCredential.isLoggedIn) {
      final PlayerContent? web = await _playQuarkWebShare(pwdId, fid);
      if (web != null) return web;
    }
    debugPrint(
      'QUARK play begin pwdId=$pwdId fid=$fid tv=${QuarkCredential.isLoggedIn}',
    );
    sourceLog(
      'SOURCE_03_B pan.play.begin pwdId.len=${pwdId.length} fid.len=${fid.length} '
      'tv=${QuarkCredential.isLoggedIn}',
    );
    try {
      // 1) 先用原生 TV token 直取播放地址（文件若已在本人网盘，这一步就够了）。
      Map<dynamic, dynamic>? direct;
      try {
        direct = await quarkTvApi.playUrl(fid);
      } on PlatformException catch (error) {
        if (!_isPanAuthError(error)) {
          rethrow;
        }
        sourceLog(
          'SOURCE_03_B pan.auth.required step=tv-direct '
          'pwdId.len=${pwdId.length} fid.len=${fid.length}',
        );
        throw QuarkAuthRequired(pwdId: pwdId, fid: fid, detail: '需要一次夸克网盘授权');
      }
      final String url0 = (direct?['url'] as String?) ?? '';
      debugPrint(
        'QUARK play tv-direct src=${direct?['src']} ok=${direct?['ok']} '
        'url.len=${url0.length} msg=${direct?['message']}',
      );
      // 网页会话是否具备取直链的前提（cookie 里有 __puus）。没有的话，转存也拿不到直链。
      final bool pcReady = await quarkTvApi.pcReady();
      debugPrint('QUARK play pc.ready=$pcReady');
      if (url0.isNotEmpty) {
        return PlayerContent(
          parse: 0,
          url: url0,
          header: <String, String>{
            'User-Agent': _quarkUa,
            'Referer': 'https://pan.quark.cn/',
          },
        );
      }
      // 1.5) 直取不到但网页会话可用：按分享内 fid 精确转存那一集，再取直链。
      //      站点给的 fid 就是真实 episodeId，比「关键字 + 序号」稳。
      final Stopwatch saveWatch = Stopwatch()..start();
      Map<dynamic, dynamic>? saved;
      try {
        saved = await quarkTvApi.saveSharePlayByFid(pwdId, fid);
      } on PlatformException catch (error) {
        if (!_isPanAuthError(error)) {
          rethrow;
        }
        sourceLog(
          'SOURCE_03_B pan.auth.required step=share-save '
          'pwdId.len=${pwdId.length} fid.len=${fid.length}',
        );
        throw QuarkAuthRequired(pwdId: pwdId, fid: fid, detail: '需要一次夸克网盘授权');
      }
      saveWatch.stop();
      final String url1 = (saved?['url'] as String?) ?? '';
      sourceLog(
        'SOURCE_03_B pan.url.result ok=${saved?['ok']} url.len=${url1.length} '
        'elapsedMs=${saveWatch.elapsedMilliseconds} '
        'host=${Uri.tryParse(url1)?.host ?? ''}',
      );
      debugPrint(
        'QUARK play fid-save ok=${saved?['ok']} '
        'needLogin=${saved?['needLogin']} url.len=${url1.length} '
        'name=${saved?['name']} msg=${saved?['message']}',
      );
      sourceLog(
        'SOURCE_03_B pan.share.save.status ok=${saved?['ok']} '
        'needLogin=${saved?['needLogin']} url.len=${url1.length} '
        'name=${saved?['name']} msg=${saved?['message']}',
      );
      if (url1.isNotEmpty) {
        return PlayerContent(
          parse: 0,
          url: url1,
          header: <String, String>{
            'User-Agent': (saved?['ua'] as String?) ?? _quarkUa,
            'Referer': 'https://pan.quark.cn/',
          },
        );
      }
      if (saved?['needLogin'] == true) {
        throw QuarkAuthRequired(
          pwdId: pwdId,
          fid: fid,
          detail: (saved?['message'] as String?) ?? '需要一次夸克网盘授权',
        );
      }
      // 2) 直取不到：把 TV 接口上的分享能力探测结果写进日志（只读），并原样透传网盘原话。
      final String probe = await quarkTvApi.probeShare(pwdId);
      debugPrint('QUARK play probe:\n$probe');
      final String msg = (direct?['message'] as String?) ?? '';
      final String saveMsg = (saved?['message'] as String?) ?? '';
      // 转存没成功时，用户的处境不是「文件找不到」，而是「这集需要先转存，但夸克没收下」。
      // 把转存环节的原话带上，否则错误页只会误导人去重新登录。
      final String text = saveMsg.isNotEmpty
          ? (saveMsg.startsWith('夸克网盘空间不足')
                ? '$saveMsg，这集暂时播不了'
                : '分享文件没能转存到你的网盘（$saveMsg），这集暂时播不了')
          : (msg.isEmpty ? '这个分享文件还没转存到你的网盘，无法取直链' : '夸克返回：$msg');
      if (!QuarkCredential.isLoggedIn && saveMsg.isEmpty) {
        // 没登录时不要只甩一句「文件找不到」——把待播放的意图带出去，
        // 播放页据此弹原生扫码，授权完成后按 pwdId/fid 原样重放。
        debugPrint('QUARK play need-auth pwdId=$pwdId fid=$fid msg=$msg');
        throw QuarkAuthRequired(pwdId: pwdId, fid: fid, detail: text);
      }
      throw SourcePlayException(text);
    } catch (e, st) {
      debugPrint('QUARK play failed: $e');
      debugPrint(
        'QUARK play at ${st.toString().split('\n').take(3).join(' | ')}',
      );
      rethrow;
    }
  }

  /// P12：用 PC Cookie 走统一 QuarkCloudDriveProvider 转存并取分享直链。
  ///
  /// 返回 null 表示该分享未能通过 PC 链路解析（例如需要提取码），调用方
  /// 再回落到旧 TV 链路；`needsAuth` 必须显式抛出，播放页据此打开原生二维码
  /// 并在授权后重放同一条请求。
  Future<PlayerContent?> _playQuarkWebShare(String pwdId, String fid) async {
    final CloudDriveProvider? provider = _cloudDrives['quark'];
    if (provider == null) return null;
    try {
      final CloudDriveShare share = await provider.resolveShare(
        'https://pan.quark.cn/s/$pwdId',
      );
      final CloudDriveDownload download = await provider.resolveDownload(
        share,
        CloudDriveFile(providerId: 'quark', id: fid, name: '', isDir: false),
        persistToDrive: true,
      );
      if (download.url.trim().isEmpty) return null;
      sourceLog(
        'SOURCE_03_B pan.quark.web provider=quark hdr=${download.headers.length} '
        'url.host=${Uri.tryParse(download.url)?.host ?? '-'} '
        'url.len=${download.url.length}',
      );
      return PlayerContent(
        parse: 0,
        url: download.url,
        header: download.headers,
      );
    } on CloudDriveException catch (error) {
      sourceLog(
        'SOURCE_03_B pan.quark.web_failed code=${error.code} '
        'needsAuth=${error.needsAuth}',
      );
      if (error.needsAuth) {
        throw QuarkAuthRequired(pwdId: pwdId, fid: fid, detail: error.message);
      }
      return null;
    }
  }

  /// `quarkown://<fid>`：直接播自己网盘里的文件（原生 TV token 取直链）。
  Future<PlayerContent> _playQuarkOwn(String fid) async {
    final Map<dynamic, dynamic>? r = await quarkTvApi.playUrl(fid);
    final String url = (r?['url'] as String?) ?? '';
    debugPrint(
      'QUARK own play fid=$fid src=${r?['src']} ok=${r?['ok']} '
      'url.len=${url.length} msg=${r?['message']}',
    );
    if (url.isEmpty) {
      throw StateError((r?['message'] as String?) ?? '夸克没有返回播放地址');
    }
    return PlayerContent(
      parse: 0,
      url: url,
      header: <String, String>{
        'User-Agent': _quarkUa,
        'Referer': 'https://pan.quark.cn/',
      },
    );
  }

  String _sizeText(int bytes) {
    if (bytes <= 0) return '未知大小';
    const List<String> units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
    double v = bytes.toDouble();
    int i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(v >= 100 || i == 0 ? 0 : 1)}${units[i]}';
  }

  static const String _quarkUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  // ── JS 站源（进程内 QuickJS）────────────────────────────────────
  final Map<String, JsSiteClient> _jsClients = <String, JsSiteClient>{};
  JsScriptCache? _jsScriptCache;

  JsScriptCache get _scriptCache => _jsScriptCache ??= JsScriptCache(
    fetcher: HttpJsScriptFetcher(),
    persistentCache: _persistentCache,
  );

  /// siteKey 是 JS 站源时返回它，否则 null（原生内核照旧走 `_api`）。
  TvBoxSite? _jsSiteOrNull(String siteKey) {
    final TvBoxSite? site = _sites[siteKey];
    if (site == null) {
      return null;
    }
    if (!isJsSiteApi(site.api)) return null;
    // Android uses the bundled FongMi QuickJS runtime first so ES modules,
    // default-export Spider classes and Promise-returning methods work. Other
    // platforms (and non-HTTP JS references) keep the Dart compatibility path.
    if (_preferNativeJs && _isNativeJsSite(site)) return null;
    return site;
  }

  bool _isNativeJsSite(TvBoxSite site) {
    final String api = site.api?.trim() ?? '';
    if (!api.endsWith('.js') &&
        !api.startsWith('js:http://') &&
        !api.startsWith('js:https://')) {
      return false;
    }
    final String raw = api.startsWith('js:') ? api.substring(3).trim() : api;
    final Uri? uri = Uri.tryParse(raw);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  /// P10-E2/E3: type 0/1/4 HTTP 站点走 Dart 侧采集器，补齐内核缺失的
  /// 实际执行通道。JS 站点仍优先走 `_jsSiteOrNull`，不会被这里截走。
  TvBoxSite? _httpSiteOrNull(String siteKey) {
    final TvBoxSite? site = _sites[siteKey];
    if (site == null) return null;
    if (site.type != 0 && site.type != 1 && site.type != 4) return null;
    if (isJsSiteApi(site.api)) return null;
    final String api = site.api?.trim() ?? '';
    if (api.isEmpty) return null;
    final Uri? uri = Uri.tryParse(api);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return null;
    }
    return site;
  }

  /// 用 [JsSiteClient] 走真实蜘蛛搜索（`req()` 缺响应由 Dart 补取后重放）。
  Future<List<Vod>> _searchWithJsSite(TvBoxSite site, String keyword) async {
    try {
      final JsSiteClient client = _jsClients[site.key] ??=
          await JsSiteClient.open(site: site, cache: _scriptCache);
      final List<Vod> hits = await client.search(keyword);
      sourceLog(
        'SOURCE_03_C js.search site=${site.key} kw.len=${keyword.length} '
        'hits=${hits.length} fetches=${client.fetches}',
      );
      return hits;
    } on Object catch (error) {
      // 不静默：内核拿不到的东西，JS 侧也拿不到时要说清是谁的问题。
      sourceLog('SOURCE_03_C js.search site=${site.key} failed=$error');
      rethrow;
    }
  }

  /// JS 站源详情：内核没有这条通道（KERNEL 0/51），走 Dart 侧蜘蛛。
  Future<Vod?> _detailWithJsSite(TvBoxSite site, String vodId) async {
    try {
      final JsSiteClient client = _jsClients[site.key] ??=
          await JsSiteClient.open(site: site, cache: _scriptCache);
      final Vod? vod = await client.detail(vodId);
      final int lines = vod == null || vod.vodPlayFrom.isEmpty
          ? 0
          : vod.vodPlayFrom.split(r'$$$').length;
      sourceLog(
        'SOURCE_03_C js.detail site=${site.key} has=${vod != null} '
        'lines=$lines fetches=${client.fetches}',
      );
      return vod;
    } on Object catch (error) {
      sourceLog('SOURCE_03_C js.detail site=${site.key} failed=$error');
      rethrow;
    }
  }

  /// JS 站源播放地址：蜘蛛的 `playerContent` 直接给最终地址与请求头。
  Future<PlayerContent> _playerWithJsSite(
    TvBoxSite site,
    String flag,
    String id, [
    List<String> vipFlags = const <String>[],
  ]) async {
    try {
      final JsSiteClient client = _jsClients[site.key] ??=
          await JsSiteClient.open(site: site, cache: _scriptCache);
      final JsPlayUrl? play = await client.play(flag, id, vipFlags);
      if (play == null) {
        throw JsSpiderException('站源 ${site.key} 没有返回播放地址');
      }
      sourceLog(
        'SOURCE_03_C js.play site=${site.key} parse=${play.parse} '
        'url.host=${Uri.tryParse(play.url)?.host ?? ""} '
        'header=${play.header.length} fetches=${client.fetches}',
      );
      return PlayerContent(
        parse: play.parse,
        url: play.url,
        header: play.header,
      );
    } on Object catch (error) {
      sourceLog('SOURCE_03_C js.play site=${site.key} failed=$error');
      rethrow;
    }
  }

  /// JS 站源分类：与搜索共用同一个客户端缓存与脚本缓存。
  Future<HomeContent> _homeWithJsSite(TvBoxSite site) async {
    try {
      final JsSiteClient client = _jsClients[site.key] ??=
          await JsSiteClient.open(site: site, cache: _scriptCache);
      final HomeContent home = await client.home();
      sourceLog(
        'SOURCE_03_C js.home site=${site.key} '
        'categories=${home.categories.length} list=${home.list.length} '
        'fetches=${client.fetches}',
      );
      return home;
    } on Object catch (error) {
      sourceLog('SOURCE_03_C js.home site=${site.key} failed=$error');
      rethrow;
    }
  }

  Future<CategoryContent> _categoryWithJsSite(
    TvBoxSite site,
    String tid,
    int page, {
    Map<String, String> filters = const <String, String>{},
  }) async {
    try {
      final JsSiteClient client = _jsClients[site.key] ??=
          await JsSiteClient.open(site: site, cache: _scriptCache);
      final List<Vod> items = await client.category(
        tid,
        page: page,
        filters: filters,
      );
      sourceLog(
        'SOURCE_03_C js.category site=${site.key} tid.len=${tid.length} '
        'page=$page filters=${filters.length} hits=${items.length} '
        'fetches=${client.fetches}',
      );
      return CategoryContent(
        page: page,
        pageCount: items.isEmpty ? 1 : page + 1,
        total: items.length,
        limit: items.length,
        list: items,
      );
    } on Object catch (error) {
      sourceLog('SOURCE_03_C js.category site=${site.key} failed=$error');
      rethrow;
    }
  }

  void _disposeJsClients() {
    for (final JsSiteClient client in _jsClients.values) {
      client.dispose();
    }
    _jsClients.clear();
  }

  // ── 加固源兜底（MacCMS） ────────────────────────────────────────
  /// 这个站点的 api 是不是加固类（`csp_XXXGuard`）。
  bool _guardBroken(String siteKey) {
    final api = _sites[siteKey]?.api ?? '';
    return api.contains('Guard');
  }

  /// 从 ext 里拿站点根地址；拿不到返回 null。
  String? _macCmsRoot(String siteKey) =>
      MacCmsClient.siteUrlOf(_sites[siteKey]?.ext);

  Future<T?> _tryMacCms<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (error) {
      debugPrint('MACCMS fallback failed: $error');
      return null;
    }
  }
}

/// 播放地址在仓库层就已经判定不可播（HTTP 4xx/5xx、返回网页而非媒体）。
///
/// 带上人话原因，播放页直接显示，不再只给一个黑屏或「播放失败」。
class SourcePlayException implements Exception {
  const SourcePlayException(
    this.message, {
    this.code = 'playback_failed',
    this.stage = 'playback',
    this.cause,
  });

  final String message;

  /// Stable machine-readable failure code (for diagnostics/UI branching).
  final String code;

  /// Pipeline stage where the failure happened (resolve/proxy/transport...).
  final String stage;

  /// Original low-level cause, kept for crash/diagnostic logs.
  final Object? cause;

  @override
  String toString() => message;
}

/// 夸克线路需要先完成授权（TV 扫码）才能取直链。
///
/// 播放页拿到它以后弹原生二维码；登录成功后按 [pwdId]/[fid] 重放同一次播放请求，
/// 不需要用户回到列表再点一遍。
class QuarkAuthRequired implements Exception {
  const QuarkAuthRequired({
    required this.pwdId,
    required this.fid,
    required this.detail,
  });

  final String pwdId;
  final String fid;

  /// 网盘原话（例如「视频文件找不到」）——登录后仍然可能失败，所以要一起带出来。
  final String detail;

  @override
  String toString() => '需要登录夸克网盘：$detail';
}

/// 明确不属于 MAZHA 已接入范围的网盘地址（夸克另有专门链路，不在此列）。
bool _looksLikeUnsupportedPan(String id) {
  final String v = id.toLowerCase();
  if (v.startsWith('yx://') ||
      v.startsWith('dudu://') ||
      v.startsWith('dd://')) {
    return true;
  }
  const List<String> hosts = <String>[
    'alipan.com',
    'aliyundrive.com',
    'drive.uc.cn',
    '115.com',
    '115cdn.com',
    'xunlei.com',
    'pikpak',
  ];
  for (final String h in hosts) {
    if (v.contains(h)) {
      return true;
    }
  }
  return false;
}

/// 交给 Java 内核的配置 JSON。
///
/// 顶层字段全部透传：`spider`（jar/js）、`hosts`（换域）、`headers`（请求头）、
/// `doh`（DNS）、`rules`（嗅探/点击）、`ads`（广告过滤），以及 `sites`。
/// 站点的 `ext` 保持原文（JSON 形态已在上游 `_extToText` 保住引号）。
///
/// 公开成顶层函数是为了让测试能直接断言「字段有没有过边界」——
/// 这一步比在 UI 里看效果更能证伪「保留但没传」。
String kernelConfigJson(TvBoxConfig config) {
  return jsonEncode({
    if (config.spider != null) 'spider': config.spider,
    if (config.hosts.isNotEmpty) 'hosts': config.hosts,
    if (config.headers != null && config.headers!.isNotEmpty)
      'headers': config.headers,
    if (config.doh.isNotEmpty) 'doh': config.doh,
    if (config.rules.isNotEmpty) 'rules': config.rules,
    if (config.ads.isNotEmpty) 'ads': config.ads,
    if (config.flags.isNotEmpty) 'flags': config.flags,
    'sites': [
      for (final site in config.sites)
        {
          'key': site.key,
          'name': site.name,
          'type': site.type,
          if (site.api != null) 'api': site.api,
          if (site.ext != null) 'ext': site.ext,
          if (site.jar != null && site.jar!.isNotEmpty) 'jar': site.jar,
          if (site.header != null) 'header': site.header,
          if (site.timeout > 0) 'timeout': site.timeout,
          'searchable': site.searchable,
          'quickSearch': site.quickSearch,
          'filterable': site.filterable,
          'changeable': site.changeable,
          if (site.click != null) 'click': site.click,
          if (site.playUrl != null) 'playUrl': site.playUrl,
          if (site.style != null) 'style': site.style,
          if (site.hide != 0) 'hide': site.hide,
          if (site.categories.isNotEmpty) 'categories': site.categories,
          if (site.playerType != 0) 'playerType': site.playerType,
        },
    ],
  });
}

/// 播放地址探测结果（C1）：只描述观察到的事实，不做判定。
class _MediaProbe {
  const _MediaProbe({
    this.statusCode = 0,
    this.mime = '',
    this.contentLength,
    this.supportsRange,
    this.contentRange = '',
  });

  final int statusCode;
  final String mime;
  final int? contentLength;

  /// true = 服务端返回 206（认 Range）；false = 返回 200（忽略 Range）；null = 未知。
  final bool? supportsRange;
  final String contentRange;

  bool get reached => statusCode > 0;
}
