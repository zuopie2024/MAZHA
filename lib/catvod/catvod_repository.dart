import 'dart:async';
import 'dart:isolate';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'package:m3_catvod/common/idna.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/perf_probe.dart';
import 'package:m3_catvod/diag/playback_diag.dart';

import 'package:dio/dio.dart';
import 'package:m3_catvod/catvod/catvod_api.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/catvod/quark_web_api.dart';
import 'package:m3_catvod/catvod/maccms.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/live/epg_parser.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_client.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/catvod/media_plan.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/config/subscription.dart';
import 'package:m3_catvod/config/subscription_crawl.dart';
import 'package:m3_catvod/config/subscription_envelope.dart';
import 'package:m3_catvod/catvod/runtime_capability.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 一次订阅解析的结果（配置 + 耗时 + 实际使用的地址），供「订阅源」页展示。
class ParsedConfig {
  const ParsedConfig({
    required this.config,
    required this.sourceUrl,
    required this.elapsedMs,
  });

  final TvBoxConfig config;
  final String sourceUrl;
  final int elapsedMs;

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
  }) : _dio =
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
       _routeMode = routeMode ?? routeModeFromEnv() {
    _routeStore = routeStore;
  }

  static const _ua =
      'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  final Dio _dio;
  final CatVodApi _api;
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

  CatVodApi get api => _api;

  /// 解析用户输入，返回配置与耗时（毫秒）。
  Future<ParsedConfig> parse(String input) async {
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

  ParsedConfig _finish(TvBoxConfig config, String sourceUrl, Stopwatch watch) {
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
    );
  }

  /// 把配置交给内核，返回可用站点数。spider jar 由内核下载 + DexClassLoader 加载。
  Future<int> applyConfig(TvBoxConfig config) async {
    sourceLog(
      'SOURCE_03_B site.initialize sites=${config.sites.length} '
      'lives=${config.lives.length} parses=${config.parses.length}',
    );
    _sites
      ..clear()
      ..addEntries(config.sites.map((site) => MapEntry(site.key, site)));
    final String kernelJson = _toKernelJson(config);
    final int count = await _api.setConfig(kernelJson, spider: config.spider);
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
    if (_routeMode == RouteMode.off) {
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
    // JS 站源的 QuickJS 引擎跟着会话一起收，避免关会话后还留着运行时。
    _disposeJsClients();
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
    final String text = decodeLiveText(await _getBytes(live.url));
    final LivePlaylist playlist = parseLivePlaylist(text);
    final String format = looksLikeM3u(text)
        ? 'm3u'
        : (text.contains('#genre#') ? 'txt' : 'unknown');
    final int bytes = utf8.encode(text).length;
    final String preview = _previewOf(text);
    sourceLog(
      'SOURCE_03_C live.list name=${live.name} url=${live.url} format=$format '
      'bytes=$bytes groups=${playlist.groups.length} '
      'channels=${playlist.channelCount} epg=${playlist.epg.isEmpty ? 0 : 1} '
      'head=$preview',
    );
    return LiveLoad(
      playlist: playlist,
      bytes: bytes,
      format: format,
      preview: preview,
    );
  }

  /// 拉节目单（P4：XMLTV，可能是 `epg.xml.gz`）。
  ///
  /// 节目单是锦上添花：取不到就返回空表，直播页照旧能列频道，不把整页拖挂。
  Future<EpgTable> loadEpg(String url) async {
    if (url.isEmpty) {
      return emptyEpg;
    }
    try {
      final List<int> bytes = await _getBytes(url);
      final EpgTable table = epgFromBytes(bytes);
      sourceLog(
        'SOURCE_03_C live.epg url=$url bytes=${bytes.length} '
        'gz=${looksLikeGzip(bytes) ? 1 : 0} channels=${table.channelCount} '
        'programmes=${table.programmeCount}',
      );
      return table;
    } on Object catch (error) {
      sourceLog('SOURCE_03_C live.epg url=$url failed=$error');
      return emptyEpg;
    }
  }

  /// 认不出格式时用来判断对方给的是什么（空白折叠后取前 80 字）。
  String _previewOf(String text) {
    final String flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.length <= 80) {
      return flat;
    }
    return '${flat.substring(0, 80)}…';
  }

  /// 按字节取回（带一次重试）。直播源与订阅信封共用这条底层通路，
  /// 但解码不同：订阅走 `decodeSubscriptionBytes`（含 JSON 注释清洗），
  /// 直播清单必须走 `decodeLiveText`，否则 M3U 里的 `//host` 会被当注释吃掉。
  Future<List<int>> _getBytes(String url) async {
    Future<List<int>> once() async {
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

    try {
      return await once();
    } on DioException {
      // 移动网络下 TLS 握手/首包偶尔超时，给一次重试的机会，避免误判「源挂了」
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
      // 订阅里的 spider 通常是相对路径（"./fty.jar;md5;xxx"），要相对配置地址解析。
      final spider = resolveSpider(config.spider, baseUrl);
      // js 源（drpy 之类）的 api 可能是 `js:./libs/js/drpy2.min.js`，
      // 也可能只是 `./libs/js/drpy2.min.js`（靠 .js 后缀识别），统一解析成绝对地址。
      final sites = <TvBoxSite>[];
      for (final site in config.sites) {
        final api = site.api;
        if (api != null && api.isNotEmpty) {
          final lower = api.toLowerCase();
          final isJs =
              api.startsWith('js:') ||
              api.startsWith('js_') ||
              lower.endsWith('.js');
          if (isJs) {
            final prefixed = api.startsWith('js:');
            final raw = prefixed ? api.substring(3) : api;
            final path = raw.split(';').first;
            if (!path.startsWith('http')) {
              final resolved = Uri.parse(baseUrl).resolve(path).toString();
              // drpy 这类 JS 源是 `api`（引擎）+ `ext`（规则）成对出现的，
              // 只解析 api 会把 `ext` 留成 `./libs/js/007.js`，内核按 URL 抓
              // 规则时必然失败 —— 这是「站源看着加载成功、实际跑不起来」的
              // 典型来源。这里把相对 ext 一并按订阅地址解析。
              sites.add(
                site
                    .withApi(prefixed ? 'js:$resolved' : resolved)
                    .withExt(resolveExt(site.ext, baseUrl)),
              );
              continue;
            }
          }
        }
        sites.add(site);
      }
      return config.replacedSpider(spider).withSites(sites);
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
      return _homeWithJsSite(jsSite);
    }
    return _dispatch(siteKey, 'HOME', () async {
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
    final RegExp shareRe = RegExp(r'pan\.quark\.cn/s/([A-Za-z0-9_\-]+)');
    final RegExpMatch? hit = shareRe.firstMatch(firstUrl);
    if (hit == null) {
      return vod;
    }
    final String pwdId = hit.group(1)!;
    final String passcode =
        RegExp(r'[?&]pwd=([A-Za-z0-9]+)').firstMatch(firstUrl)?.group(1) ?? '';
    try {
      // 列目录不需要登录，但与播放共用同一个网页桥，省一套会话。
      if (QuarkWebApi.instance.ready) {
        final String stoken = await QuarkWebApi.instance.shareToken(
          pwdId,
          passcode,
        );
        final List<({String fid, String name, int size})> files =
            await QuarkWebApi.instance.listShare(pwdId, stoken);
        if (files.isNotEmpty) {
          debugPrint(
            'QUARK share $pwdId files=${files.length} first=${files.first.name}',
          );
          sourceLog(
            'SOURCE_03_B pan.share.extract src=web pwdId.len=${pwdId.length} '
            'passcode.len=${passcode.length} files=${files.length} '
            'first.name=${files.first.name}',
          );
          final List<Episode> eps = <Episode>[
            for (final ({String fid, String name, int size}) f in files)
              Episode(
                name: '[${_sizeText(f.size)}] ${f.name}',
                url: 'quark://$pwdId/${f.fid}',
              ),
          ];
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
        }
      }
      final QuarkPan pan = QuarkPan()..cookie = QuarkCredential.cookie;
      final String stoken = await pan.shareToken(pwdId, passcode);
      final List<QuarkFile> files = await pan.listShareDeep(pwdId, stoken);
      if (files.isEmpty) {
        return vod;
      }
      debugPrint(
        'QUARK share $pwdId files=${files.length} first=${files.first.name}',
      );
      final List<Episode> eps = <Episode>[
        for (final QuarkFile f in files)
          Episode(
            name: '[${f.sizeText}] ${f.name}',
            url: 'quark://$pwdId/${f.fid}',
          ),
      ];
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
    } catch (e) {
      debugPrint('QUARK share expand failed: $e');
      return vod;
    }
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
            () => Isolate.run(() => decodeKernelJson(raw)),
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

  Future<PlayerContent> player({
    required String siteKey,
    required String flag,
    required String id,
    bool forceProxy = false,
  }) => _dispatch(siteKey, 'PLAY', () async {
    // P4：JS 站源的播放地址由蜘蛛自己给（内核里这类站源根本跑不起来），
    // 先于网盘判定 —— 蜘蛛可能直接返回一条网盘分享链接，但那是它自己算好的。
    final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
    if (jsSite != null) {
      return _playerWithJsSite(jsSite, flag, id);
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
      // 站源给的就是 quark:// 时保持原有链路；分享链接形态另说（需要 stoken）。
      if (id.startsWith('quark://')) return _playQuark(id);
      throw const SourcePlayException(
        '夸克分享链接需要先解析成播放地址，MAZHA 这一版还没有接这条链路。'
        '可在「我的 → 网盘账号」用扫码登录后走站点自带的转存线路。',
      );
    }
    if (pan.provider == PanProvider.quarkTv) {
      return _playQuarkOwn(id.substring('quarkown://'.length));
    }
    if (pan.known) {
      // 百度（嘟嘟）/ UC（优汐）/ 阿里：识别得出来，但没有解析器。
      // 明确拒绝，绝不借用夸克的 token/stoken/转存接口。
      throw SourcePlayException(
        '这条线路属于${pan.providerLabel}，MAZHA 目前只接入了夸克网盘；'
        '${pan.providerLabel}的解析器还没实现，不会借用夸克接口硬播。',
      );
    }
    if (id.startsWith('http://') || id.startsWith('https://')) {
      // C3：网盘（夸克自有盘 / 阿里云盘）取到的 CDN 直链本身就是媒体地址。
      // 过去这里会把直链当成站点 id 再交给内核，内核里没有这个站点 → 必然失败。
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
    final content = PlayerContent.fromJson(
      decodeKernelJson(await _api.player(siteKey: siteKey, flag: flag, id: id)),
    );
    final url = content.url.isNotEmpty ? content.url : content.playUrl;
    sourceLog(
      'SOURCE_03_B media.resolve site=$siteKey flag=$flag parse=${content.parse} '
      'hdr=${content.header.length} url.host=${Uri.tryParse(url)?.host ?? '-'} '
      'url.len=${url.length}',
    );
    sourceLog(
      'SOURCE_03_B header.extract n=${content.header.length} '
      'keys=${content.header.keys.join('|')}',
    );
    if (content.parse == 0 || url.isEmpty) {
      return _finalizePlayback(
        content,
        url,
        refresh: MediaRefreshSource.siteSource,
        forceProxy: forceProxy,
      );
    }
    if (_looksLikeMedia(url)) {
      return _finalizePlayback(
        content,
        url,
        refresh: MediaRefreshSource.siteSource,
        forceProxy: forceProxy,
      );
    }
    // parse=1：地址是播放页，用原生 WebView 嗅探真实媒体流
    final media = await _api.sniff(url, timeoutMs: 15000);
    sourceLog(
      'SOURCE_03_B media.sniff ${media == null || media.isEmpty ? 'fail' : 'ok'} '
      'page.host=${Uri.tryParse(url)?.host ?? '-'} '
      'media.host=${media == null || media.isEmpty ? '-' : (Uri.tryParse(media)?.host ?? '-')}',
    );
    if (media == null || media.isEmpty) {
      // 解析失败时不能把「播放页地址」交给 Media3：那会让播放器去拉一个 HTML 页，
      // 最终以 `Source error` 收场，用户看不出到底是没解析还是没网。
      throw SourcePlayException(
        '这条线路需要解析，但自动解析没有取到播放地址（${Uri.tryParse(url)?.host ?? '未知站点'}），先换一条线路试试。',
      );
    }
    return _finalizePlayback(
      content.withResolvedUrl(media),
      media,
      refresh: MediaRefreshSource.siteSource,
      forceProxy: forceProxy,
    );
  });

  /// C3：直链地址（网盘 CDN / 自有盘文件）不需要经过站源内核，直接播放。
  ///
  /// 阿里云盘「取直链后播」这条链路过去会把 CDN 地址当成站点 id 再丢给内核，
  /// 内核里没有这个站点，等于必失败。这里按 scheme 拦下：http(s) 就是地址本身。
  PlayerContent _directMediaContent(String url, {bool forceProxy = false}) {
    final MediaTransportPlan plan = MediaPlanBuilder.build(
      url: url,
      refresh: MediaRefreshSource.panAuthorization,
      forceProxy: forceProxy,
    );
    sourceLog('SOURCE_03_C media.direct ${plan.summary()}');
    return PlayerContent(parse: 0, url: url, transport: plan);
  }

  /// 收口：探测一次（只为分类与记录，不作为拦截依据）→ 生成传输计划 →
  /// 需要代理时换成本地代理地址。
  ///
  /// 约定：**代理不可用不等于播放失败**。拿不到代理地址就退回直连，并把原因写进
  /// 日志（`SOURCE_03_C proxy.fallback`），由 C2 的错误分类决定后续动作。
  Future<PlayerContent> _finalizePlayback(
    PlayerContent content,
    String url, {
    bool forceProxy = false,
    required MediaRefreshSource refresh,
  }) async {
    final _MediaProbe probe = await _probeMedia(url);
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
        );
    sourceLog('SOURCE_03_C media.plan ${plan.summary()}');
    if (!plan.needsProxy) {
      return content.withTransport(plan);
    }
    final String? proxied = await _api.proxyMediaUrl(
      url,
      headers: content.header,
    );
    if (proxied == null || proxied.isEmpty) {
      sourceLog(
        'SOURCE_03_C proxy.fallback why=${plan.proxyReason} '
        'host=${Uri.tryParse(url)?.host ?? '-'}',
      );
      return content.withTransport(plan);
    }
    sourceLog(
      'SOURCE_03_C proxy.on why=${plan.proxyReason} '
      'host=${Uri.tryParse(url)?.host ?? '-'} '
      'via=${Uri.tryParse(proxied)?.host ?? '-'}',
    );
    return content.withTransport(plan).withProxiedUrl(proxied);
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
      final status = response.statusCode ?? 0;
      final type = (response.headers.value(Headers.contentTypeHeader) ?? '')
          .toLowerCase();
      final String rangeHeader = response.headers.value('content-range') ?? '';
      final int? length =
          _lengthFromRange(rangeHeader) ??
          _toInt(response.headers.value(Headers.contentLengthHeader));
      // 206 = 服务端按区间返回；200 = 忽略了 Range（整段返回）。
      final bool? supportsRange = status == 206
          ? true
          : (status == 200 ? false : null);
      debugPrint(
        'PLAY probe ${uri.host} status=$status type=$type '
        'range=${supportsRange == null ? 'unknown' : (supportsRange ? '206' : '200')} '
        'len=${length ?? -1}',
      );
      unawaited(response.data?.stream.drain<void>().catchError((_) {}));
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

  bool _looksLikeMedia(String url) {
    final lower = url.toLowerCase();
    return lower.contains('.m3u8') ||
        lower.contains('.mp4') ||
        lower.contains('.flv') ||
        lower.contains('.m4s');
  }

  // ── JS 站源（进程内 QuickJS）────────────────────────────────────
  final Map<String, JsSiteClient> _jsClients = <String, JsSiteClient>{};
  JsScriptCache? _jsScriptCache;

  JsScriptCache get _scriptCache =>
      _jsScriptCache ??= JsScriptCache(fetcher: HttpJsScriptFetcher());

  /// siteKey 是 JS 站源时返回它，否则 null（原生内核照旧走 `_api`）。
  TvBoxSite? _jsSiteOrNull(String siteKey) {
    final TvBoxSite? site = _sites[siteKey];
    if (site == null) {
      return null;
    }
    return isJsSiteApi(site.api) ? site : null;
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
    String id,
  ) async {
    try {
      final JsSiteClient client = _jsClients[site.key] ??=
          await JsSiteClient.open(site: site, cache: _scriptCache);
      final JsPlayUrl? play = await client.play(flag, id);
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
  const SourcePlayException(this.message);

  final String message;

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
    'sites': [
      for (final site in config.sites)
        {
          'key': site.key,
          'name': site.name,
          'type': site.type,
          if (site.api != null) 'api': site.api,
          if (site.ext != null) 'ext': site.ext,
          'searchable': site.searchable,
          'quickSearch': site.quickSearch,
          'filterable': site.filterable,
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
