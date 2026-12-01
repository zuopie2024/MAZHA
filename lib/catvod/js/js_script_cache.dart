import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

/// JS 蜘蛛脚本的获取与磁盘缓存（移植自 MisaTV `js_spider.dart` 的
/// `_scriptFor` / `_validateScript` / `_scriptCacheFile` 三段）。
///
/// 上游为什么值得照搬：
/// - **6 小时落盘缓存**：应用重启后不用把所有 `.js` 重新下一遍；
/// - **回源失败仍用旧缓存**：断网或源站挂掉时，源不该整个不可用；
/// - **脚本校验**：蜘蛛脚本服务器经常 200 返回一张 HTML 错误页，
///   直接 eval 会得到一句莫名其妙的语法错误，所以要先挡掉；
/// - **`//bb` 是 QuickJS 字节码**，源码执行器无法跑，必须给出人话；
/// - **`assets://` / `clan://` 是应用内置脚本**，不是网络地址，不能塞给 HttpClient。
///
/// 与上游的差异：这里把「取字节」抽成可注入的 [JsScriptFetcher]，
/// 便于单测覆盖过期、回退、校验等分支；真实实现见 [HttpJsScriptFetcher]。
class JsScriptCache {
  JsScriptCache({
    required JsScriptFetcher fetcher,
    Directory? cacheDir,
    DateTime Function()? clock,
    this.ttl = const Duration(hours: 6),
  }) : _fetcher = fetcher,
       _cacheDir = cacheDir,
       _clock = clock ?? DateTime.now;

  final JsScriptFetcher _fetcher;
  final DateTime Function() _clock;
  final Duration ttl;
  Directory? _cacheDir;
  final Map<String, String> _memory = <String, String>{};

  /// 取脚本正文。命中内存 → 命中未过期磁盘 → 回源；回源失败时退回旧缓存。
  Future<String> load(String api, {int timeoutSeconds = 15}) async {
    final String key = api.trim();
    final String? memo = _memory[key];
    if (memo != null) {
      return memo;
    }

    if (_isBundledAsset(key)) {
      // 与上游同口径：本应用不随包分发第三方脚本，直接说清原因。
      throw JsScriptException(
        '这个源要读取应用内置脚本（$key），但安装包里没有它。'
        '（`assets://` / `clan://` 是 CatVod 离线包的写法，'
        '本应用不随包分发第三方脚本；换用 http(s) 的源即可。）',
      );
    }

    final File cacheFile = await _fileFor(key);
    String text = '';
    if (cacheFile.existsSync() &&
        _clock().difference(cacheFile.lastModifiedSync()) < ttl) {
      text = _tryRead(cacheFile, key);
    }
    if (text.isEmpty) {
      try {
        final String downloaded = await _fetcher.get(key, timeoutSeconds);
        text = validate(downloaded, key);
        try {
          await cacheFile.writeAsString(text, flush: true);
        } catch (_) {
          // 磁盘写失败只影响下次启动，不影响本次。
        }
      } catch (error) {
        // 回源失败：能用旧缓存就继续用，否则把原始错误抛出去。
        if (cacheFile.existsSync()) {
          text = _tryRead(cacheFile, key);
        }
        if (text.isEmpty) {
          rethrow;
        }
      }
    }

    _memory[key] = text;
    return text;
  }

  /// 校验脚本正文，返回去掉 BOM 与首尾空白后的文本。
  static String validate(String raw, String api) {
    final String text = raw.replaceFirst('\uFEFF', '').trim();
    if (text.isEmpty) {
      throw JsScriptException('JS 蜘蛛脚本为空：$api');
    }
    if (text.startsWith('//bb')) {
      throw JsScriptException('该 JS 蜘蛛是 QuickJS 字节码（//bb），当前内核无法执行');
    }
    if (text.startsWith('<') || text.toLowerCase().startsWith('not found')) {
      throw JsScriptException('JS 蜘蛛脚本返回了网页而不是脚本：$api');
    }
    return text;
  }

  /// 脚本指纹（上游用它判断「脚本换没换」，决定要不要重建站点运行时）。
  static String fingerprint(String text) =>
      crypto.md5.convert(utf8.encode(text)).toString();

  Future<File> _fileFor(String api) async {
    final Directory dir = _cacheDir ??= await _defaultDir();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final String name = crypto.md5.convert(utf8.encode(api)).toString();
    return File('${dir.path}${Platform.pathSeparator}$name.js');
  }

  static Future<Directory> _defaultDir() async {
    final String? override = Platform.environment['M3_JS_CACHE_DIR'];
    if (override != null && override.isNotEmpty) {
      return Directory(override);
    }
    // 不依赖 path_provider，保持本文件可在纯 Dart 测试里跑。
    final String home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return Directory('$home${Platform.pathSeparator}.m3catvod_js_cache');
  }

  static bool _isBundledAsset(String api) =>
      api.startsWith('assets://') ||
      api.startsWith('clan://') ||
      api.startsWith('file://');

  String _tryRead(File file, String api) {
    try {
      return validate(file.readAsStringSync(), api);
    } catch (_) {
      return '';
    }
  }

  void clearMemory() => _memory.clear();
}

/// 取脚本正文的抽象：真实实现走网络，测试里注入假实现。
abstract class JsScriptFetcher {
  Future<String> get(String url, int timeoutSeconds);
}

/// 默认网络实现：超时、非 200 都算失败（与原 `_httpGet` 语义一致）。
class HttpJsScriptFetcher implements JsScriptFetcher {
  HttpJsScriptFetcher({HttpClient? client}) : _client = client;

  final HttpClient? _client;

  @override
  Future<String> get(String url, int timeoutSeconds) async {
    final HttpClient client =
        _client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));
    try {
      final Uri uri = Uri.parse(url);
      final HttpClientRequest request = await client
          .getUrl(uri)
          .timeout(Duration(seconds: timeoutSeconds));
      request.headers.set(HttpHeaders.userAgentHeader, 'okhttp/3.15');
      final HttpClientResponse response = await request.close().timeout(
        Duration(seconds: timeoutSeconds),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw JsScriptException('脚本下载失败（HTTP ${response.statusCode}）：$url');
      }
      return await response.transform(utf8.decoder).join();
    } on JsScriptException {
      rethrow;
    } on TimeoutException {
      throw JsScriptException('脚本下载超时（${timeoutSeconds}s）：$url');
    } catch (error) {
      throw JsScriptException('脚本下载失败：$url（$error）');
    } finally {
      if (_client == null) {
        client.close(force: true);
      }
    }
  }
}

class JsScriptException implements Exception {
  JsScriptException(this.message);

  final String message;

  @override
  String toString() => message;
}
