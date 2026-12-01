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

import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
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
  // 「返回空」不是原因，脚本自己报的 __error / 抛错才是；保留第一条真原因给上层看。
  String firstRealError = '';
  for (final String action in actions) {
    lastAction = action;
    try {
      final String raw = engine.invoke(action, const <Object?>[]);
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
      return JsSiteProbeResult(
        siteKey: siteKey,
        ok: true,
        action: action,
        detail: '$action 有返回',
        scriptBytes: api.length,
        preview: _truncate(text),
        hostReady: engine.hostReady,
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
  );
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
