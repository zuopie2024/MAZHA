import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:m3_catvod/catvod/secure_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WebDAV 连接配置。**密码永远不在这里落盘**，只放在 [WebdavCredentialStore]。
@immutable
class WebdavConfig {
  const WebdavConfig({
    required this.baseUrl,
    this.username = '',
    this.directory = 'mazha',
  });

  final String baseUrl;
  final String username;
  final String directory;

  bool get usable => baseUrl.trim().isNotEmpty;

  Uri? resolve(String name) {
    final Uri? base = Uri.tryParse(baseUrl.trim());
    if (base == null) {
      return null;
    }
    final String dir = directory.trim().isEmpty
        ? ''
        : '/${directory.trim().replaceAll(RegExp(r'^/+|/+$'), '')}';
    final String path =
        '${base.path.replaceAll(RegExp(r'/+$'), '')}$dir/$name';
    return base.replace(path: path);
  }

  WebdavConfig copyWith({String? baseUrl, String? username, String? directory}) =>
      WebdavConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        username: username ?? this.username,
        directory: directory ?? this.directory,
      );
}

/// 凭据存储：URL/用户名进 SharedPreferences（可导出为「不敏感配置」），
/// 密码只进安全存储（Keystore），**绝不进导出包**。
class WebdavCredentialStore {
  WebdavCredentialStore({SecureKeyValueStore? secure, SharedPreferences? prefs})
    : _secure = secure ?? KeystoreSecureStore(),
      _injected = prefs;

  static const String passwordKey = 'webdav.password';
  static const String urlKey = 'webdav.url';
  static const String userKey = 'webdav.user';
  static const String dirKey = 'webdav.dir';

  final SecureKeyValueStore _secure;
  final SharedPreferences? _injected;

  Future<SharedPreferences> _prefs() async =>
      _injected ?? await SharedPreferences.getInstance();

  Future<WebdavConfig> loadConfig() async {
    final SharedPreferences prefs = await _prefs();
    return WebdavConfig(
      baseUrl: prefs.getString(urlKey) ?? '',
      username: prefs.getString(userKey) ?? '',
      directory: prefs.getString(dirKey) ?? 'mazha',
    );
  }

  Future<void> saveConfig(WebdavConfig config) async {
    final SharedPreferences prefs = await _prefs();
    await prefs.setString(urlKey, config.baseUrl);
    await prefs.setString(userKey, config.username);
    await prefs.setString(dirKey, config.directory);
  }

  Future<String?> readPassword() => _secure.read(passwordKey);

  Future<void> writePassword(String password) =>
      _secure.write(passwordKey, password);

  Future<void> clearPassword() => _secure.delete(passwordKey);

  bool get hardwareBacked => _secure.isHardwareBacked;
}

enum WebdavFailureKind {
  network,
  auth,
  notFound,
  conflict,
  server,
  invalid;

  /// 只有这几种值得重试；认证失败与 4xx 语义错误重试只是浪费。
  bool get retryable =>
      this == WebdavFailureKind.network || this == WebdavFailureKind.server;
}

@immutable
class WebdavFailure implements Exception {
  const WebdavFailure(this.kind, this.status, this.detail);

  final WebdavFailureKind kind;
  final int status;
  final String detail;

  bool get retryable => kind.retryable;

  @override
  String toString() => 'WebdavFailure(${kind.name}, status=$status)';
}

/// 「连接测试」的结论：可达性、认证、目录是否存在是**三件事**。
///
/// 目录不存在（404）不代表连不上——同步时 `ensureDirectory()` 会建；
/// 把它报成失败会让人以为密码或地址填错了。
@immutable
class WebdavProbe {
  const WebdavProbe({
    required this.ok,
    required this.directoryExists,
    required this.detail,
  });

  final bool ok;
  final bool directoryExists;
  final String detail;
}

@immutable
class WebdavEntry {
  const WebdavEntry({required this.etag, required this.length});
  final String etag;
  final int length;
}

/// 最小 WebDAV 客户端：只需要「测连通 / 建目录 / 读 / 写 / 取 etag」。
///
/// 刻意不引入 webdav 第三方包：需求只有这五个动作，自己写反而能精确控制
/// 认证头、超时与错误分类（任务书 §6.1/§6.3 要求错误可区分）。
class WebdavClient {
  WebdavClient({
    required this.config,
    required this.password,
    Dio? dio,
    this.timeout = const Duration(seconds: 20),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 30),
               sendTimeout: const Duration(seconds: 30),
               followRedirects: true,
               validateStatus: (int? code) => code != null && code < 500,
             ),
           );

  final WebdavConfig config;
  final String password;
  final Duration timeout;
  final Dio _dio;

  Map<String, String> get _headers => <String, String>{
    if (config.username.isNotEmpty)
      'Authorization':
          'Basic ${base64Encode(utf8.encode('${config.username}:$password'))}',
  };

  Uri _require(String name) {
    final Uri? uri = config.resolve(name);
    if (uri == null) {
      throw const WebdavFailure(WebdavFailureKind.invalid, 0, 'baseUrl 无效');
    }
    return uri;
  }

  /// 探测服务器根（不含目录）时用绝对地址，避免再拼一层目录。
  Future<Response<String>> _propfindRaw(String url, {required String depth}) {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null) {
      throw const WebdavFailure(WebdavFailureKind.invalid, 0, 'baseUrl 无效');
    }
    return _propfind(uri, depth: depth);
  }

  WebdavFailure _classify(Object error) {
    if (error is WebdavFailure) {
      return error;
    }
    if (error is DioException) {
      final int status = error.response?.statusCode ?? 0;
      if (status == 401 || status == 403) {
        return WebdavFailure(WebdavFailureKind.auth, status, '认证失败');
      }
      if (status == 404) {
        return WebdavFailure(WebdavFailureKind.notFound, status, '不存在');
      }
      if (status == 409 || status == 412) {
        return WebdavFailure(WebdavFailureKind.conflict, status, '版本冲突');
      }
      if (status >= 500) {
        return WebdavFailure(WebdavFailureKind.server, status, '服务器错误');
      }
      if (status > 0) {
        return WebdavFailure(WebdavFailureKind.invalid, status, '请求被拒');
      }
      return WebdavFailure(
        WebdavFailureKind.network,
        0,
        error.type.name,
      );
    }
    return WebdavFailure(
      WebdavFailureKind.network,
      0,
      error.runtimeType.toString(),
    );
  }

  /// 连通性 + 认证 + 目录可用性，一次测完。
  ///
  /// 注意：`_dio` 的 `validateStatus` 只把 5xx 当异常，所以 401 不会自己抛，
  /// 必须在这里显式看状态码，否则「密码错了」会被误判成连接成功。
  Future<bool> testConnection() async => (await probe()).ok;

  /// 细化版连接测试：区分「目录已在」与「服务器可达但目录待创建」。
  Future<WebdavProbe> probe() async {
    try {
      final Response<String> res = await _propfind(_require(''), depth: '0');
      final int status = res.statusCode ?? 0;
      if (status == 207 || status == 200) {
        return const WebdavProbe(
          ok: true,
          directoryExists: true,
          detail: '连接成功：目录已存在',
        );
      }
      if (status == 401 || status == 403) {
        throw WebdavFailure(WebdavFailureKind.auth, status, '认证失败');
      }
      if (status == 404) {
        // 目录还没有：再看服务器根是否可达（认证已过，404 不是认证问题）。
        final Response<String> root = await _propfindRaw(
          config.baseUrl.trim(),
          depth: '0',
        );
        final int rootStatus = root.statusCode ?? 0;
        if (rootStatus == 207 || rootStatus == 200) {
          return const WebdavProbe(
            ok: true,
            directoryExists: false,
            detail: '连接成功：服务器可达，目录待创建（同步时自动建）',
          );
        }
        if (rootStatus == 401 || rootStatus == 403) {
          throw WebdavFailure(WebdavFailureKind.auth, rootStatus, '认证失败');
        }
        throw WebdavFailure(WebdavFailureKind.notFound, rootStatus, '路径不存在');
      }
      throw WebdavFailure(WebdavFailureKind.invalid, status, '服务器返回 $status');
    } on Object catch (error) {
      throw _classify(error);
    }
  }

  Future<void> ensureDirectory() async {
    try {
      await _mkcol(_require(''));
    } on WebdavFailure catch (failure) {
      // 405 = 已存在，是正常情况。
      if (failure.kind == WebdavFailureKind.invalid && failure.status == 405) {
        return;
      }
      rethrow;
    }
  }

  Future<WebdavEntry?> stat(String name) async {
    try {
      final Response<String> res = await _propfind(
        _require(name),
        depth: '0',
      );
      if (res.statusCode == 404) {
        return null;
      }
      final String body = res.data ?? '';
      final RegExpMatch? etag = RegExp(
        r'<[^>]*getetag[^>]*>([^<]*)</',
        caseSensitive: false,
      ).firstMatch(body);
      final RegExpMatch? length = RegExp(
        r'<[^>]*getcontentlength[^>]*>(\d+)</',
        caseSensitive: false,
      ).firstMatch(body);
      return WebdavEntry(
        etag: etag?.group(1)?.replaceAll('"', '') ?? '',
        length: int.tryParse(length?.group(1) ?? '') ?? 0,
      );
    } on Object catch (error) {
      throw _classify(error);
    }
  }

  Future<String?> download(String name) async {
    try {
      final Response<String> res = await _dio.get<String>(
        _require(name).toString(),
        options: Options(headers: _headers, responseType: ResponseType.plain),
      );
      if (res.statusCode == 404) {
        return null;
      }
      if (res.statusCode != null && res.statusCode! >= 400) {
        throw WebdavFailure(
          res.statusCode == 401 || res.statusCode == 403
              ? WebdavFailureKind.auth
              : WebdavFailureKind.invalid,
          res.statusCode!,
          '下载失败',
        );
      }
      return res.data ?? '';
    } on Object catch (error) {
      throw _classify(error);
    }
  }

  /// 上传；带 `ifMatch` 时是条件写（远端 etag 变了就 412，交给调用方重试）。
  Future<void> upload(
    String name,
    String content, {
    String? ifMatch,
  }) async {
    try {
      final Response<String> res = await _dio.put<String>(
        _require(name).toString(),
        data: content,
        options: Options(
          headers: <String, String>{
            ..._headers,
            'Content-Type': 'application/json; charset=utf-8',
            if (ifMatch != null && ifMatch.isNotEmpty)
              'If-Match': ifMatch.startsWith('"') ? ifMatch : '"$ifMatch"',
          },
        ),
      );
      final int status = res.statusCode ?? 0;
      if (status == 412) {
        throw const WebdavFailure(
          WebdavFailureKind.conflict,
          412,
          '远端已更新',
        );
      }
      // 409 = 父目录不存在或路径被占用，同样属于「位置冲突」，不是非法请求；
      // 归到这里，上层才能给出「先建目录/换路径」的可解释提示。
      if (status == 409) {
        throw const WebdavFailure(
          WebdavFailureKind.conflict,
          409,
          '远端路径冲突',
        );
      }
      if (status >= 400) {
        throw WebdavFailure(
          status == 401 || status == 403
              ? WebdavFailureKind.auth
              : WebdavFailureKind.invalid,
          status,
          '上传失败',
        );
      }
    } on Object catch (error) {
      throw _classify(error);
    }
  }

  Future<Response<String>> _propfind(Uri uri, {required String depth}) =>
      _dio.request<String>(
        uri.toString(),
        data:
            '<?xml version="1.0" encoding="utf-8" ?>'
            '<d:propfind xmlns:d="DAV:"><d:prop>'
            '<d:getetag/><d:getcontentlength/>'
            '</d:prop></d:propfind>',
        options: Options(
          method: 'PROPFIND',
          headers: <String, String>{
            ..._headers,
            'Depth': depth,
            'Content-Type': 'application/xml; charset=utf-8',
          },
        ),
      );

  Future<void> _mkcol(Uri uri) async {
    final Response<String> res = await _dio.request<String>(
      uri.toString(),
      options: Options(method: 'MKCOL', headers: _headers),
    );
    final int status = res.statusCode ?? 0;
    if (status == 405) {
      throw const WebdavFailure(WebdavFailureKind.invalid, 405, '已存在');
    }
    if (status >= 400 && status != 409) {
      throw WebdavFailure(
        status == 401 || status == 403
            ? WebdavFailureKind.auth
            : WebdavFailureKind.invalid,
        status,
        '建目录失败',
      );
    }
  }
}
