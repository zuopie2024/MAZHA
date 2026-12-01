import 'package:flutter_js/flutter_js.dart';

import 'esm_transform.dart';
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
    final String source = await cache.load(
      api,
      timeoutSeconds: timeoutSeconds,
    );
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

  /// 调一个导出函数；`args` 会被 jsonEncode 成 JS 字面量。
  String invoke(String action, List<Object?> args) {
    if (!_ready) {
      throw JsSpiderException('脚本尚未加载');
    }
    final JavascriptRuntime js = _ensureRuntime();
    final String literal = encodeArgs(args);
    final JsEvalResult result = js.evaluate(
      'JSON.stringify(__m3Call(${jsonQuote(action)}, $literal))',
    );
    if (result.isError) {
      throw JsSpiderException('调用 $action 失败：${result.stringResult}');
    }
    final String raw = result.stringResult;
    if (raw == 'undefined' || raw == 'null' || raw.isEmpty) {
      return '';
    }
    // 上游约定：动作可以返回对象，也可以返回 JSON 字符串，这里统一成字符串。
    if (raw.startsWith('"') && raw.endsWith('"') && raw.length >= 2) {
      return raw.substring(1, raw.length - 1);
    }
    return raw;
  }

  void dispose() {
    _runtime?.dispose();
    _runtime = null;
    _ready = false;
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

class JsSpiderException implements Exception {
  JsSpiderException(this.message);

  final String message;

  @override
  String toString() => message;
}
