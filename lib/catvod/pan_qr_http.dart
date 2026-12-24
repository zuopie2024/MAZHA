import 'dart:convert';

import 'package:m3_catvod/tvbox/tvbox_http_runtime.dart';

/// 原生网盘扫码登录的 HTTP 抽象。
///
/// 真实实现走 [TvBoxHttpClient.request]，因此仍受 `TvBoxNetworkGuard`
/// （HTTPS/私网地址拦截）保护；测试可注入 fake，不访问真实上游。
class PanQrHttpResponse {
  const PanQrHttpResponse({
    required this.uri,
    required this.statusCode,
    required this.bytes,
    this.headers = const <String, List<String>>{},
  });

  final Uri uri;
  final int statusCode;
  final List<int> bytes;
  final Map<String, List<String>> headers;

  String get text => utf8.decode(bytes, allowMalformed: true);

  String? header(String name) {
    final String key = name.toLowerCase();
    for (final MapEntry<String, List<String>> entry in headers.entries) {
      if (entry.key.toLowerCase() == key && entry.value.isNotEmpty) {
        return entry.value.join(', ');
      }
    }
    return null;
  }

  List<String> get setCookies {
    final List<String> out = <String>[];
    for (final MapEntry<String, List<String>> entry in headers.entries) {
      if (entry.key.toLowerCase() == 'set-cookie') {
        out.addAll(entry.value);
      }
    }
    return out;
  }
}

abstract class PanQrHttp {
  Future<PanQrHttpResponse> send(
    Uri uri, {
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    int maxRedirects = 6,
    Duration timeout = const Duration(seconds: 12),
  });

  /// 当前会话已累积的 Cookie；仅用于同一次登录的后续请求。
  Map<String, String> get cookies;

  /// 开始一次新登录前清空上一条二维码遗留的 Cookie，避免旧账号 Session
  /// 被带进新登录或跨网盘复用。
  void clearSession();
}

/// 单次扫码登录复用的 Cookie 会话。
///
/// 注意：不复用 [TvBoxHttpClient] 自带的 SiteCookieJar（不同网盘 API 请求必须
/// 隔离），每次请求使用独立 siteKey 并于请求后清掉，Cookie 自己按请求域累积。
class TvBoxPanQrHttp implements PanQrHttp {
  TvBoxPanQrHttp({TvBoxHttpClient? client})
    : _client = client ?? TvBoxHttpClient();

  final TvBoxHttpClient _client;
  final Map<String, String> _cookies = <String, String>{};
  int _seq = 0;

  @override
  Map<String, String> get cookies => Map<String, String>.unmodifiable(_cookies);

  @override
  void clearSession() => _cookies.clear();

  @override
  Future<PanQrHttpResponse> send(
    Uri uri, {
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    int maxRedirects = 6,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    Uri current = uri;
    String currentMethod = method.toUpperCase();
    String? currentBody = body;
    final Map<String, String> requestHeaders = <String, String>{...headers};
    final int hops = followRedirects ? maxRedirects : 0;
    for (int hop = 0; hop <= hops; hop++) {
      if (current.scheme != 'https') {
        throw const PanQrHttpException('登录接口只允许 HTTPS');
      }
      final String jar = _cookieHeader;
      final Map<String, String> finalHeaders = <String, String>{
        ...requestHeaders,
        'Accept-Language':
            requestHeaders['Accept-Language'] ?? 'zh-CN,zh;q=0.9',
        if (jar.isNotEmpty && !_hasHeader(requestHeaders, 'cookie'))
          'Cookie': jar,
      };
      final String siteKey = 'pan-qr-${_seq++}';
      final HttpResponseData response;
      try {
        response = await _client.request(
          current,
          siteKey: siteKey,
          method: currentMethod,
          headers: finalHeaders,
          body: currentBody,
          timeout: timeout,
          maxBytes: 4 * 1024 * 1024,
          maxRedirects: 0,
        );
      } finally {
        _client.cookies.clear(siteKey);
      }
      final Map<String, List<String>> responseHeaders =
          <String, List<String>>{};
      response.headers.forEach((String name, List<String> values) {
        responseHeaders[name.toLowerCase()] = List<String>.of(values);
      });
      final PanQrHttpResponse out = PanQrHttpResponse(
        uri: current,
        statusCode: response.statusCode,
        bytes: response.bytes,
        headers: responseHeaders,
      );
      _absorbCookies(out.setCookies);

      final String? location = out.header('location');
      if (!followRedirects ||
          hop == hops ||
          location == null ||
          !_isRedirect(out.statusCode)) {
        return out;
      }
      final Uri next = current.resolve(location);
      if (next.scheme != 'https') {
        throw const PanQrHttpException('登录跳转只允许 HTTPS');
      }
      if (out.statusCode == 303 ||
          ((out.statusCode == 301 || out.statusCode == 302) &&
              currentMethod == 'POST')) {
        currentMethod = 'GET';
        currentBody = null;
        requestHeaders.removeWhere(
          (String key, String _) =>
              key.toLowerCase() == 'content-type' ||
              key.toLowerCase() == 'content-length',
        );
      }
      current = next;
    }
    throw const PanQrHttpException('登录跳转次数过多');
  }

  String get _cookieHeader {
    final List<String> parts = <String>[];
    _cookies.forEach((String name, String value) {
      if (name.isNotEmpty && value.isNotEmpty) {
        parts.add('$name=$value');
      }
    });
    return parts.join('; ');
  }

  void _absorbCookies(List<String> setCookies) {
    for (final String raw in setCookies) {
      final String first = raw.split(';').first.trim();
      final int eq = first.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      final String name = first.substring(0, eq).trim();
      final String value = first.substring(eq + 1).trim();
      if (name.isEmpty || name.startsWith('\$')) {
        continue;
      }
      if (value.isEmpty || value.toLowerCase() == 'deleted') {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
  }

  static bool _hasHeader(Map<String, String> headers, String name) {
    final String lower = name.toLowerCase();
    for (final String key in headers.keys) {
      if (key.toLowerCase() == lower) {
        return true;
      }
    }
    return false;
  }

  static bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;
}

class PanQrHttpException implements Exception {
  const PanQrHttpException(this.message);

  final String message;

  @override
  String toString() => message;
}
