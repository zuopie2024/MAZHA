import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';

import 'esm_transform.dart';
import 'js_host_libs.dart';
import 'js_script_cache.dart';

/// TVBox JS 蜘蛛的执行引擎（移植自 MisaTV `js_spider_worker.dart` 的执行约定）。
///
/// 上游用一个独立 isolate 承载 QuickJS：因为 `req()` 这类同步网络调用会卡 UI，
/// 且 QuickJS 原生调用无法安全打断。本文件只落地**执行约定**这一层：
///
/// 1. 站点脚本先过 `transformToCjs`（ESM 蜘蛛脚本很常见）；
/// 2. 包进 `(function(module, exports, require){ ... })` 里执行，拿到 `module.exports`；
/// 3. 之后按 `action(args...)` 调导出函数，返回值统一按字符串取出，
///    由调用方决定按 CMS JSON 解析还是按播放信息归一化。
///
/// 网络桥接（`req()`/`joinUrl()` 等宿主函数）尚未接入：本文件里 `require('net')`
/// 之类会命中一层显式桩，返回可识别错误而不是静默返回 null，便于上层判因。
class JsSpiderEngine {
  JsSpiderEngine({String? moduleName}) : _moduleName = moduleName ?? 'spider';

  final String _moduleName;
  JavascriptRuntime? _runtime;
  bool _ready = false;
  bool _hostLoaded = false;

  bool get isReady => _ready;

  /// 从站点 `api`（脚本地址）取脚本并加载：先走 [JsScriptCache] 的
  /// 内存/磁盘/回源三段，再交给 [load]。
  ///
  /// 与上游一致：脚本来源是「站点声明的 api」，不是订阅里的 `ext`；
  /// 缓存键就是 api 原文（去掉首尾空白）。
  Future<void> open(
    JsScriptCache cache,
    String api, {
    String? ext,
    int timeoutSeconds = 15,
  }) async {
    final String source = await cache.load(api, timeoutSeconds: timeoutSeconds);
    load(source, ext: ext);
  }

  /// 宿主环境是同步阻塞的，这里保持同步语义，让调用方自己决定要不要放进 isolate。
  Map<String, Object?>? load(String source, {String? ext}) {
    final String cjs = transformToCjs(source, _moduleName);
    final JavascriptRuntime js = _ensureRuntime();
    final String bootstrap = buildBootstrapScript(cjs, ext: ext);
    final JsEvalResult result = js.evaluate(bootstrap);
    if (result.isError) {
      throw JsSpiderException('脚本初始化失败：${result.stringResult}');
    }
    _ready = true;
    return null;
  }

  /// 装载宿主库（cheerio / CryptoJS / 海阔规则 DSL）。
  ///
  /// 与上游 `js_bootstrap.dart` 的差别只有装载方式：上游靠 `require('cheerio.min.js')`
  /// 走「同步回调宿主」的桥，而 flutter_js 的 `sendMessage` 没有返回值，所以这里改成
  /// **Dart 侧读源码 → base64 传入 → 在 QuickJS 里按 CJS 执行 → 挂全局名**。
  ///
  /// 幂等：重复调用只会重装一次（`_hostLoaded`）。
  Future<void> loadHostLibs({bool force = false}) async {
    if (_hostLoaded && !force) {
      return;
    }
    final JavascriptRuntime js = _ensureRuntime();
    final JsEvalResult boot = js.evaluate(kBase64BootstrapScript);
    if (boot.isError) {
      throw JsSpiderException('宿主库引导脚本失败：${boot.stringResult}');
    }
    final String cheerio = await rootBundle.loadString(
      'assets/js_lib/cheerio.min.js',
    );
    final String crypto = await rootBundle.loadString(
      'assets/js_lib/crypto-js.js',
    );
    _evalOrThrow(
      js,
      buildHostModuleScript(
        // cheerio 在 assets 里是 ESM/UMD 混合体，先过同一套 ESM→CJS 变换，
        // 否则 QuickJS 会直接报 `unsupported keyword: export`。
        source: transformToCjs(cheerio, '__CHEERIO__'),
        moduleId: '__CHEERIO__',
        globalName: '__CHEERIO__',
      ),
      '装载 cheerio 失败',
    );
    _evalOrThrow(
      js,
      buildHostModuleScript(
        source: transformToCjs(crypto, '__CRYPTOJS__'),
        moduleId: '__CRYPTOJS__',
        globalName: '__CRYPTOJS__',
      ),
      '装载 CryptoJS 失败',
    );
    _evalOrThrow(js, kHostDslScriptSource, '装载海阔规则 DSL 失败');
    _hostLoaded = true;
  }

  /// 宿主库是否已装载（探针页据此显示「宿主库已接入」）。
  bool get hostReady => _hostLoaded;

  /// 求值一个表达式并把结果按字符串取出。
  ///
  /// 用来验证宿主库（`pdfh` / `pd` / `pdfa` 等全局函数）是否真的可用——
  /// 这些函数挂在 `globalThis` 上、不属于站点脚本的 `module.exports`，
  /// 不能走 [invoke]。
  String evaluateToString(String expression) {
    final JavascriptRuntime js = _ensureRuntime();
    final JsEvalResult result = js.evaluate(
      'JSON.stringify(String(($expression)))',
    );
    if (result.isError) {
      throw JsSpiderException('求值失败：${result.stringResult}');
    }
    final String raw = result.stringResult;
    if (raw.length >= 2 && raw.startsWith('"') && raw.endsWith('"')) {
      return raw.substring(1, raw.length - 1);
    }
    return raw;
  }

  void _evalOrThrow(JavascriptRuntime js, String script, String what) {
    final JsEvalResult result = js.evaluate(script);
    if (result.isError) {
      throw JsSpiderException('$what：${result.stringResult}');
    }
  }

  /// 调一个导出函数；`args` 会被 jsonEncode 成 JS 字面量。
  String invoke(String action, List<Object?> args) {
    if (!_ready) {
      throw JsSpiderException('脚本尚未加载');
    }
    final js = _ensureRuntime();
    final String literal = encodeArgs(args);
    // 用 `{v: ...}` 包一层再 stringify：蜘蛛既可能返回字符串（`JSON.stringify(obj)`），
    // 也可能直接返回对象；包一层才能在 Dart 侧无歧义地取出原样值，
    // 而不是把返回的字符串再转义一遍。
    final JsEvalResult result = js.evaluate(
      'JSON.stringify({v: __m3Call(${jsonQuote(action)}, $literal)})',
    );
    if (result.isError) {
      throw JsSpiderException('调用 $action 失败：${result.stringResult}');
    }
    final String raw = result.stringResult;
    if (raw == 'undefined' || raw == 'null' || raw.isEmpty) {
      return '';
    }
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      return raw;
    }
    final Object? value = decoded['v'];
    if (value == null) {
      return '';
    }
    return value is String ? value : jsonEncode(value);
  }

  /// 直接往宿主缓存里塞一条网络响应（测试与预取都用它）。
  void seedHttp(String key, String body) {
    _ensureRuntime();
    _evalOrThrow(
      _ensureRuntime(),
      '__m3HttpSeed(${jsonQuote(key)}, ${jsonQuote(body)})',
      '预置网络响应失败',
    );
  }

  /// 调一个导出函数，并在它调用 `req()` 缺数据时**真实取回再重放**。
  ///
  /// 进程内 QuickJS 没有同步网络（`flutter_js` 的 `evaluateAsync` 是
  /// `UnimplementedError`），所以 `req()` 在缺响应时抛
  /// `__M3_HTTP_MISSING__ <METHOD> <url>`；这里捕获、交给 [fetcher] 取回、
  /// 把响应塞进宿主缓存，然后重跑同一个动作。蜘蛛的 `homeContent/searchContent`
  /// 这类纯函数重跑是幂等的；超过 [maxRounds] 轮仍缺数据就如实报错，不返回假数据。
  Future<String> invokeWithHttp(
    String action,
    List<Object?> args, {
    required JsHttpFetcher fetcher,
    int maxRounds = 6,
  }) async {
    for (int round = 0; round < maxRounds; round++) {
      String? signaled;
      try {
        final String result = invoke(action, args);
        if (!result.contains(_kHttpMissingMarker)) {
          return result;
        }
        // 引导脚本的 `__m3Call` 会把异常吃成 `{__error: ...}`，所以缺口既可能
        // 以异常出现、也可能以 `__error` 文本出现，两条路都要认。
        signaled = result;
      } on JsSpiderException catch (error) {
        if (!error.message.contains(_kHttpMissingMarker)) {
          rethrow;
        }
        signaled = error.message;
      }
      final List<JsHttpRequest> missing = _takeMissingRequests(signaled);
      if (missing.isEmpty) {
        throw JsSpiderException('请求缺口无法解析：$signaled');
      }
      for (final JsHttpRequest request in missing) {
        final String body = await fetcher(request);
        seedHttp(request.key, body);
      }
    }
    throw JsSpiderException(
      '网络重放 $maxRounds 轮仍未拿到 ${action} 需要的响应（可能是蜘蛛自己死循环请求）',
    );
  }

  static const String _kHttpMissingMarker = '__M3_HTTP_MISSING__';

  /// 从失败文本（异常消息或 `{__error}` 回显）里取出缺哪些 HTTP 响应。
  List<JsHttpRequest> _takeMissingRequests(String text) {
    final List<JsHttpRequest> out = <JsHttpRequest>[];
    try {
      final String raw = evaluateToString(
        'JSON.stringify(__m3HttpTakeMissing())',
      );
      final Object? decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final Object? item in decoded) {
          if (item is String) {
            out.add(JsHttpRequest.fromKey(item));
          }
        }
      }
    } catch (_) {
      // JS 侧已经不可用：退回从错误文本里解析，至少别把真实原因吞掉。
    }
    if (out.isNotEmpty) {
      return out;
    }
    final String message = text;
    const String marker = '$_kHttpMissingMarker ';
    int index = message.indexOf(marker);
    while (index >= 0) {
      final int start = index + marker.length;
      int end = message.indexOf('"', start);
      if (end < 0) {
        end = message.length;
      }
      final String key = message.substring(start, end).trim();
      if (key.isNotEmpty) {
        out.add(JsHttpRequest.fromKey(key));
      }
      index = message.indexOf(marker, end);
    }
    return out;
  }

  void dispose() {
    _runtime?.dispose();
    _runtime = null;
    _ready = false;
    _hostLoaded = false;
  }

  JavascriptRuntime _ensureRuntime() {
    final JavascriptRuntime? existing = _runtime;
    if (existing != null) {
      return existing;
    }
    final JavascriptRuntime created = getJavascriptRuntime();
    created.evaluate(buildHostStubScript());
    _runtime = created;
    return created;
  }
}

/// 宿主桥：`require()` 与几个常用模块名先给明确的桩实现。
/// 接入真实 net.js / crypto-js.js 之后，这里会被真正的模块表替换。
const String kHostStubScript = r'''
var __m3Modules = {};
var __m3HostMissing = function(name) {
  return { __error: '宿主模块未接入：' + name };
};
function require(name) {
  if (__m3Modules[name]) { return __m3Modules[name]; }
  var stub = __m3HostMissing(name);
  __m3Modules[name] = stub;
  return stub;
}
function joinUrl(base, path) {
  if (!path) { return base || ''; }
  if (/^https?:\/\//i.test(path)) { return path; }
  if (!base) { return path; }
  return base.replace(/\/+$/, '') + '/' + String(path).replace(/^\/+/, '');
}
// P4 收口：`req()` 在进程内 QuickJS 里没有同步网络，用「先记录缺口、Dart 取回、重放」的方式补上。
var __m3HttpCache = {};
var __m3HttpMissing = [];
function __m3HttpKey(method, url, body) {
  var m = String(method || 'GET').toUpperCase();
  return m + ' ' + String(url) + (body ? ' #' + String(body) : '');
}
function __m3HttpSeed(key, body) { __m3HttpCache[key] = String(body); return true; }
function __m3HttpTakeMissing() {
  var out = __m3HttpMissing.slice();
  __m3HttpMissing.length = 0;
  return out;
}
function req(url, options, postType) {
  if (url && typeof url === 'object') { options = url; url = options.url; }
  options = options || {};
  var method = options.method || (postType ? 'POST' : 'GET');
  var body = options.body != null ? options.body : (options.postBody || '');
  var key = __m3HttpKey(method, url, body);
  if (Object.prototype.hasOwnProperty.call(__m3HttpCache, key)) {
    return __m3HttpCache[key];
  }
  if (__m3HttpMissing.indexOf(key) < 0) { __m3HttpMissing.push(key); }
  throw new Error('__M3_HTTP_MISSING__ ' + key);
}
// 蜘蛛脚本对「网络函数」的写法不统一：海阔系的 `http()/request()` 返回响应对象，
// `req()` 返回正文串。这里把三种都指到同一条重放通道，返回对象形状照海阔给。
function __m3HttpResponse(url, options) {
  var body = req(url, options);
  return { content: body, body: body, code: 200, status: 200, ok: true, headers: {} };
}
function http(url, options) { return __m3HttpResponse(url, options); }
function request(url, options) { return __m3HttpResponse(url, options); }
function fetch(url, options) { return __m3HttpResponse(url, options); }
function __m3Exports() { return typeof module !== 'undefined' ? module.exports : {}; }
''';

String buildHostStubScript() => kHostStubScript;

/// 生成「加载 CJS 模块 + 暴露 `__m3Call`」的引导脚本。
String buildBootstrapScript(String cjs, {String? ext}) {
  final String extLiteral = jsonQuote(ext ?? '');
  // 注：这里用字符串拼接而不是模板插值，避免脚本里的 `$` 被 Dart 解析。
  return 'var module = { exports: {} }; var exports = module.exports;\n'
      'var __m3Ext = $extLiteral;\n'
      '(function(module, exports, require) {\n'
      '$cjs\n'
      '})(module, module.exports, require);\n'
      'var __m3Rule = module.exports && module.exports.default !== undefined '
      '? module.exports.default : module.exports;\n'
      'var __m3Init = (__m3Rule && __m3Rule.init) || module.exports.init;\n'
      'if (typeof __m3Init === "function") { __m3Init.call(__m3Rule, __m3Ext); }\n'
      'function __m3Call(action, args) {\n'
      '  var fn = (__m3Rule && __m3Rule[action]) || module.exports[action];\n'
      '  if (typeof fn !== "function") { return { __error: "缺少方法：" + action }; }\n'
      '  try { return fn.apply(__m3Rule, args || []); }\n'
      '  catch (e) { return { __error: String(e) }; }\n'
      '}\n';
}

/// JSON 编码一个参数列表，作为 JS 调用的实参字面量。
String encodeArgs(List<Object?> args) {
  final StringBuffer buffer = StringBuffer('[');
  for (int i = 0; i < args.length; i++) {
    if (i > 0) {
      buffer.write(',');
    }
    buffer.write(_jsonEncodeScalar(args[i]));
  }
  buffer.write(']');
  return buffer.toString();
}

String _jsonEncodeScalar(Object? value) {
  if (value == null) {
    return 'null';
  }
  if (value is num || value is bool) {
    return '$value';
  }
  if (value is List) {
    return '[${value.map(_jsonEncodeScalar).join(',')}]';
  }
  if (value is Map) {
    final Iterable<String> parts = value.entries.map(
      (MapEntry<Object?, Object?> e) =>
          '${jsonQuote('${e.key}')}:${_jsonEncodeScalar(e.value)}',
    );
    return '{${parts.join(',')}}';
  }
  return jsonQuote('$value');
}

String jsonQuote(String raw) {
  final String escaped = raw
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');
  return '"$escaped"';
}

/// 一次被 `req()` 记下的请求缺口。
///
/// key 形如 `GET https://x/a` 或 `POST https://x/b #body`，与 JS 侧
/// `__m3HttpKey` 逐字一致——它是缓存键，不能自己重新拼。
class JsHttpRequest {
  const JsHttpRequest({
    required this.key,
    required this.method,
    required this.url,
    required this.body,
  });

  factory JsHttpRequest.fromKey(String key) {
    final int firstSpace = key.indexOf(' ');
    if (firstSpace <= 0) {
      return JsHttpRequest(key: key, method: 'GET', url: key, body: '');
    }
    final String method = key.substring(0, firstSpace);
    String rest = key.substring(firstSpace + 1);
    String body = '';
    final int hash = rest.indexOf(' #');
    if (hash >= 0) {
      body = rest.substring(hash + 2);
      rest = rest.substring(0, hash);
    }
    return JsHttpRequest(key: key, method: method, url: rest, body: body);
  }

  final String key;
  final String method;
  final String url;
  final String body;

  bool get isPost => method.toUpperCase() != 'GET';
}

/// 取回一个请求的响应正文；抛异常表示这次取失败（会如实冒泡给调用方）。
typedef JsHttpFetcher = Future<String> Function(JsHttpRequest request);

class JsSpiderException implements Exception {
  JsSpiderException(this.message);

  final String message;

  @override
  String toString() => message;
}
