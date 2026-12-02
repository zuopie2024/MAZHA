/// JS 站源的「真能跑吗」探针（P4 收口第二片）。
///
/// 背景：原生内核侧的路由探针（`lib/ui/settings/site_runtime_view.dart`）给出的是
/// **内核**结论 —— 真机实测 51 个站源里 KERNEL 0 条，也就是没有一个 JS 源被内核接管；
/// 内核要接管 JS 必须宿主另装 `com.fongmi.runtime.quickjs`。于是「JS 源到底能不能跑」
/// 只能由 Dart 侧的 [JsSpiderEngine]（进程内 QuickJS）来回答。
///
/// 这个探针做三件事，且只做这三件：
/// 1. 取脚本（走 [JsScriptCache] 的 6h 缓存，失败会回源，回源失败退旧缓存）；
/// 2. 加进 [JsSpiderEngine] 并 `init(ext)`（由 `load` 内部完成）；
/// 3. 依次尝试约定的首页动作，命中第一个非空返回就判成功。
///
/// 它**不**伪造成功：动作全都抛错/返回空，就如实给出失败原因与最后一个动作名。
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/catvod/js/js_vod_parse.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 一次 JS 探针的结论。
class JsSiteProbeResult {
  const JsSiteProbeResult({
    required this.siteKey,
    required this.ok,
    required this.detail,
    this.action = '',
    this.scriptBytes = 0,
    this.preview = '',
    this.hostReady = false,
    this.httpFetches = 0,
  });

  /// 站源 key（`TvBoxSite.key`）。
  final String siteKey;

  /// 是否真的拿到非空返回。
  final bool ok;

  /// 人话结论（成功时含动作名，失败时含原因）。
  final String detail;

  /// 命中的动作名（失败时是最后尝试过的动作）。
  final String action;

  /// 脚本字节数（取脚本成功时才有意义）。
  final int scriptBytes;

  /// 返回值前若干字符，便于判断「返回了但不是数据」。
  final String preview;

  /// 探针跑到结论时，宿主库（cheerio / CryptoJS / 海阔 DSL）是否已装载。
  final bool hostReady;

  /// 真实 HTTP 取回次数（脚本调 req 时由 Dart 侧补取，
  /// 见 JsSpiderEngine.invokeWithHttp）。
  final int httpFetches;

  /// 页面直接显示的一行。
  String get summaryLine {
    if (ok) {
      return '$siteKey · ${action} 返回 ${preview.length >= 80 ? 80 : preview.length} 字符预览';
    }
    return '$siteKey · $detail';
  }
}

/// 引擎构造器（测试注入用；生产默认 [JsSpiderEngine.new]）。
typedef JsEngineFactory = JsSpiderEngine Function();

/// 依次尝试的首页动作：drpy 系列常见 `homeContent`，也有写 `home` / `homeVod` 的。
const List<String> kJsHomeActions = <String>['homeContent', 'home', 'homeVod'];

/// 对一个 JS 站源跑一次首页探针。
///
/// [ext] 是站源 `ext` 原文（drpy 的规则常放在这里，脚本 `init(ext)` 会读它）。
///
/// [loadHostLibs] 决定是否先装载宿主库（cheerio / CryptoJS / 海阔规则 DSL）。
/// 真实蜘蛛脚本基本都依赖它们（`pdfh` 等），所以默认开；关掉可用于定位
/// 「到底是宿主库缺失，还是脚本自身有问题」。
Future<JsSiteProbeResult> probeJsSite({
  required TvBoxSite site,
  required JsScriptCache cache,
  JsEngineFactory? engineFactory,
  List<String> actions = kJsHomeActions,
  int timeoutSeconds = 15,
  bool loadHostLibs = true,
  JsHttpFetcher? httpFetcher,
}) async {
  final String siteKey = site.key;
  final String api = _scriptUrlOf(site);
  if (api.isEmpty) {
    return JsSiteProbeResult(
      siteKey: siteKey,
      ok: false,
      detail: '没有可执行的脚本地址（api 为空）',
    );
  }

  final JsSpiderEngine engine = (engineFactory ?? JsSpiderEngine.new)();
  try {
    if (loadHostLibs) {
      // 宿主库是「运行环境」，必须先于站点脚本装载：脚本在 init 阶段就会调 pdfh。
      await engine.loadHostLibs();
    }
    await engine.open(
      cache,
      api,
      ext: site.ext,
      timeoutSeconds: timeoutSeconds,
    );
  } on JsScriptException catch (error) {
    return JsSiteProbeResult(
      siteKey: siteKey,
      ok: false,
      detail: '取脚本失败：${error.message}',
    );
  } on JsSpiderException catch (error) {
    return JsSiteProbeResult(
      siteKey: siteKey,
      ok: false,
      hostReady: engine.hostReady,
      detail: '脚本加载失败：${error.message}',
    );
  } on Object catch (error) {
    return JsSiteProbeResult(
      siteKey: siteKey,
      ok: false,
      hostReady: engine.hostReady,
      detail: '脚本加载异常：$error',
    );
  }

  String lastAction = '';
  String lastError = '';
  int fetches = 0;
  // `req()` 缺响应时由 Dart 侧补取：这里数清补了几次，页面据此显示「真跑过网络」。
  final JsHttpFetcher base = httpFetcher ?? dioJsHttpFetch;
  Future<String> fetch(JsHttpRequest request) {
    fetches++;
    return base(request);
  }

  // 「返回空」不是原因，脚本自己报的 __error / 抛错才是；保留第一条真原因给上层看。
  String firstRealError = '';
  for (final String action in actions) {
    lastAction = action;
    try {
      final String raw = await engine.invokeWithHttp(
        action,
        const <Object?>[],
        fetcher: fetch,
      );
      final String text = raw.trim();
      if (text.isEmpty) {
        lastError = '$action 返回空';
        continue;
      }
      if (text.startsWith('{__error') || text.contains('"__error"')) {
        lastError = '$action 报错：${_truncate(text)}';
        if (firstRealError.isEmpty) {
          firstRealError = lastError;
        }
        continue;
      }
      // 首页本来就可能是静态分类表（不碰网络）。这时再打一次搜索：
      // 搜索必然要走 `req()`，能把「Dart 补取 + 重放」这段路真跑一遍。
      if (fetches == 0) {
        final JsSiteProbeResult? searched = await _probeSearchStage(
          engine: engine,
          siteKey: siteKey,
          fetch: fetch,
          fetchCount: () => fetches,
          scriptChars: api.length,
        );
        if (searched != null) {
          return searched;
        }
      }
      // 分类探针：首页只给分类表（`{"class":[…]}`）时，再按第一个 tid 打一次
      // `categoryContent` —— 真实蜘蛛大多在分类里才吐内容，这也是「能不能
      // 真的用起来」的唯一硬证据（列表条数）。
      final _CategoryProbe cat = await _probeCategoryStage(
        engine: engine,
        fetch: fetch,
        homeRaw: text,
      );
      final String catNote = cat.hits > 0
          ? ' · 分类 ${cat.tid} ${cat.hits} 条'
          : (cat.tid.isEmpty ? '' : ' · 分类 ${cat.tid} 无内容');
      return JsSiteProbeResult(
        siteKey: siteKey,
        ok: true,
        action: action,
        detail: '$action 有返回$catNote',
        scriptBytes: api.length,
        preview: _truncate(text),
        hostReady: engine.hostReady,
        httpFetches: fetches,
      );
    } on JsSpiderException catch (error) {
      lastError = '$action 抛错：${error.message}';
      if (firstRealError.isEmpty) {
        firstRealError = lastError;
      }
    } on Object catch (error) {
      lastError = '$action 异常：$error';
      if (firstRealError.isEmpty) {
        firstRealError = lastError;
      }
    }
  }

  final String detail = firstRealError.isNotEmpty
      ? firstRealError
      : (lastError.isEmpty ? '没有任何可调用的首页动作' : lastError);
  return JsSiteProbeResult(
    siteKey: siteKey,
    ok: false,
    action: lastAction,
    detail: detail,
    httpFetches: fetches,
  );
}

/// 首页是静态分类表时再打一次搜索：搜索必然过 `req()`，
/// 能把「Dart 补取 + 重放」这段路真跑一遍。跑不通就返回 null（首页结论照旧）。
Future<JsSiteProbeResult?> _probeSearchStage({
  required JsSpiderEngine engine,
  required String siteKey,
  required JsHttpFetcher fetch,
  required int Function() fetchCount,
  required int scriptChars,
}) async {
  try {
    final String raw = await engine.invokeWithHttp('searchContent', <Object?>[
      '测试',
    ], fetcher: fetch);
    final String text = raw.trim();
    if (fetchCount() == 0) {
      // 搜索也没走网络：说明脚本自己带了数据，重放这条路今天没机会验证。
      return null;
    }
    return JsSiteProbeResult(
      siteKey: siteKey,
      ok: true,
      action: 'searchContent',
      detail: 'searchContent 有返回',
      scriptBytes: scriptChars,
      preview: _truncate(text.isEmpty ? '（返回空）' : text),
      hostReady: engine.hostReady,
      httpFetches: fetchCount(),
    );
  } on Object {
    // 搜索失败不影响首页结论：这条第二段只是「顺带验证网络重放」。
    return null;
  }
}

/// 从一个配置里挑出第一个 JS 站源（没有就返回 null）。
TvBoxSite? firstJsSite(TvBoxConfig config) {
  for (final TvBoxSite site in config.sites) {
    if (_scriptUrlOf(site).isNotEmpty) {
      return site;
    }
  }
  return null;
}

/// 配置里**所有**可执行的 JS 站源（探针会逐个试，避免只盯第一个）。
///
/// [limit] 防止订阅里 JS 站源过多时探针拖太久：默认最多 8 个。
List<TvBoxSite> jsSites(TvBoxConfig config, {int limit = 8}) {
  final List<TvBoxSite> out = <TvBoxSite>[];
  for (final TvBoxSite site in config.sites) {
    if (_scriptUrlOf(site).isEmpty) {
      continue;
    }
    out.add(site);
    if (out.length >= limit) {
      break;
    }
  }
  return out;
}

/// 批量探针结论：逐个 JS 站源跑一遍，挑一个最能说明问题的结果给页面。
class JsProbeBatch {
  const JsProbeBatch(this.results);

  final List<JsSiteProbeResult> results;

  int get total => results.length;
  int get okCount => results.where((JsSiteProbeResult r) => r.ok).length;
  int get fetchTotal =>
      results.fold(0, (int sum, JsSiteProbeResult r) => sum + r.httpFetches);

  /// 展示优先级：跑通且真取过网络 > 跑通 > 第一条失败。
  JsSiteProbeResult? get best {
    if (results.isEmpty) {
      return null;
    }
    for (final JsSiteProbeResult r in results) {
      if (r.ok && r.httpFetches > 0) {
        return r;
      }
    }
    for (final JsSiteProbeResult r in results) {
      if (r.ok) {
        return r;
      }
    }
    return results.first;
  }
}

/// 遍历 [jsSites] 里的每个站源跑探针（每个都独立装载宿主库与脚本）。
Future<JsProbeBatch> probeJsSites({
  required List<TvBoxSite> sites,
  required JsScriptCache cache,
  JsEngineFactory? engineFactory,
  int timeoutSeconds = 15,
  bool loadHostLibs = true,
  JsHttpFetcher? httpFetcher,
}) async {
  final List<JsSiteProbeResult> results = <JsSiteProbeResult>[];
  for (final TvBoxSite site in sites) {
    results.add(
      await probeJsSite(
        site: site,
        cache: cache,
        engineFactory: engineFactory,
        timeoutSeconds: timeoutSeconds,
        loadHostLibs: loadHostLibs,
        httpFetcher: httpFetcher,
      ),
    );
  }
  return JsProbeBatch(results);
}

/// `js:./x.js` / `js_xxx` / `./libs/js/drpy2.min.js` 三种写法统一取出脚本地址。
String _scriptUrlOf(TvBoxSite site) {
  final String api = (site.api ?? '').trim();
  if (api.isEmpty) {
    return '';
  }
  final String lower = api.toLowerCase();
  final bool isJs =
      api.startsWith('js:') || api.startsWith('js_') || lower.endsWith('.js');
  if (!isJs) {
    return '';
  }
  final String raw = api.startsWith('js:') ? api.substring(3) : api;
  return raw.split(';').first.trim();
}

String _truncate(String text, {int limit = 120}) {
  final String oneLine = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (oneLine.length <= limit) {
    return oneLine;
  }
  return '${oneLine.substring(0, limit)}…';
}

/// 生产用的同步取回器：脚本的 req() 缺响应时由它真去拉一次。
///
/// 只取正文、不解码业务语义；4xx/5xx 也照样返回正文（蜘蛛自己会判断），
/// 网络异常则如实抛出，让上层看到失败。
Future<String> dioJsHttpFetch(JsHttpRequest request) async {
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 18),
      sendTimeout: const Duration(seconds: 12),
      followRedirects: true,
      maxRedirects: 4,
      responseType: ResponseType.bytes,
      validateStatus: (int? _) => true,
    ),
  );
  final Response<List<int>> response = await dio.request<List<int>>(
    request.url,
    data: request.isPost ? request.body : null,
    options: Options(method: request.method),
  );
  final List<int> bytes = response.data ?? const <int>[];
  return utf8.decode(bytes, allowMalformed: true);
}

/// 一次分类探针的结果（`tid` 为空表示首页没给分类表）。
class _CategoryProbe {
  const _CategoryProbe({required this.tid, required this.hits});

  final String tid;
  final int hits;
}

/// 从首页返回里取第一个分类 tid，再打一次 `categoryContent`，数出真实条数。
///
/// 这条链是「JS 站源能不能用」的硬证据：有 tid + 有列表 = 蜘蛛真的通了；
/// 取不到 tid 或跑不通都只是「没有证据」，不冒充成功。
Future<_CategoryProbe> _probeCategoryStage({
  required JsSpiderEngine engine,
  required JsHttpFetcher fetch,
  required String homeRaw,
}) async {
  final String tid = _firstCategoryTid(homeRaw);
  if (tid.isEmpty) {
    return const _CategoryProbe(tid: '', hits: 0);
  }
  try {
    final String raw = await engine.invokeWithHttp('categoryContent', <Object?>[
      tid,
      1,
      false,
      const <String, String>{},
    ], fetcher: fetch);
    return _CategoryProbe(tid: tid, hits: parseVodList(raw).length);
  } on Object {
    return _CategoryProbe(tid: tid, hits: 0);
  }
}

/// 首页 JSON 里第一个 `type_id` / `tid`（上游蜘蛛两种字段名都有）。
String _firstCategoryTid(String homeRaw) {
  try {
    final Object? decoded = jsonDecode(homeRaw);
    if (decoded is! Map) {
      return '';
    }
    final Object? classes = decoded['class'] ?? decoded['classes'];
    if (classes is! List) {
      return '';
    }
    for (final Object? item in classes) {
      if (item is Map) {
        final Object? id = item['type_id'] ?? item['tid'] ?? item['id'];
        if (id != null && '$id'.trim().isNotEmpty) {
          return '$id'.trim();
        }
      }
    }
  } on Object {
    return '';
  }
  return '';
}
