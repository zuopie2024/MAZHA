import 'dart:convert';
import 'dart:io';

import 'package:m3_catvod/catvod/baidu_session.dart' show BaiduProbeRaw;
import 'package:m3_catvod/catvod/pan_cookie.dart';
import 'package:m3_catvod/catvod/secure_store.dart';

/// UC 网盘的会话探测（移植自 MisaTV `lib/services/drive/uc_session_io.dart`，GPL-3.0）。
///
/// 为什么不能只看「有没有 Cookie」：UC 登录页一打开就会下发 `__pus` / `PUVID`
/// 这类访客 Cookie，把它当登录态保存下来，蜘蛛随后所有网盘接口都返回「没有返回数据」。
/// 所以判据是官方 `/member` 接口：`HTTP 200 + code == 0` 才算登录态；
/// `401` 或 `code == 31001` 是明确访客；其它形态再打一次账号信息接口复核。
class UcSessionResult {
  const UcSessionResult({
    required this.cookie,
    required this.changed,
    required this.valid,
    this.nickname = '',
  });

  final String cookie;
  final bool changed;

  /// `true` 登录态 / `false` 访客 / `null` 没探清（网络、网关错误页）。
  final bool? valid;
  final String nickname;

  bool get loggedIn => valid == true;
  bool get unknown => valid == null;
}

const String kUcMemberUrl =
    'https://pc-api.uc.cn/1/clouddrive/member'
    '?entry=ft&fr=pc&pr=UCBrowser&fetch_subscribe=true&_ch=home';
const String kUcInfoUrl = 'https://fast.uc.cn/api/info?fr=pc&pr=UCBrowser';
const String kUcReferer = 'https://drive.uc.cn/';
const String kUcUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

typedef UcProbe = Future<BaiduProbeRaw> Function(String cookie);

/// 纯函数判定：把一次 `/member` 响应翻成 [UcSessionResult]。
UcSessionResult evaluateUcProbe(
  String originalCookie,
  BaiduProbeRaw raw, {
  String nickname = '',
}) {
  final String merged = mergeSetCookies(
    sanitizeCookie(originalCookie),
    raw.setCookies,
  );
  final bool changed = merged != originalCookie;
  Object? decoded;
  try {
    decoded = raw.body.isEmpty ? null : jsonDecode(raw.body);
  } catch (_) {
    // 网关错误页 / HTML → 状态未知，不当登出
    decoded = null;
  }
  final Map<String, dynamic>? json = decoded is Map<String, dynamic>
      ? decoded
      : null;
  final Object? code = json?['code'];
  if (raw.status == 200 && code == 0) {
    return UcSessionResult(
      cookie: merged,
      changed: changed,
      valid: true,
      nickname: nickname,
    );
  }
  final bool guest = raw.status == 401 || code == 31001;
  if (guest) {
    return UcSessionResult(cookie: merged, changed: changed, valid: false);
  }
  if (nickname.isNotEmpty) {
    return UcSessionResult(
      cookie: merged,
      changed: changed,
      valid: true,
      nickname: nickname,
    );
  }
  return UcSessionResult(cookie: merged, changed: changed, valid: null);
}

/// 探测 UC 登录态并吸收响应里的新 Cookie（不写盘，调用方决定是否保存）。
Future<UcSessionResult> refreshUcSession(
  String cookie, {
  UcProbe? probe,
  UcProbe? infoProbe,
}) async {
  final String original = cookie.trim();
  if (original.isEmpty) {
    return const UcSessionResult(cookie: '', changed: false, valid: null);
  }
  final UcProbe runner = probe ?? _httpProbe;
  final BaiduProbeRaw raw;
  try {
    raw = await runner(sanitizeCookie(original));
  } catch (_) {
    return UcSessionResult(cookie: original, changed: false, valid: null);
  }
  UcSessionResult result = evaluateUcProbe(original, raw);
  if (result.valid == null) {
    // 只有「形态异常」才用账号信息接口复核，避免每次轮询多打一个请求。
    final UcProbe fallback = infoProbe ?? _httpInfoProbe;
    try {
      final BaiduProbeRaw info = await fallback(sanitizeCookie(original));
      final String nick = _nicknameOf(info);
      result = evaluateUcProbe(original, raw, nickname: nick);
    } catch (_) {
      // 复核也失败 → 保持未知
    }
  }
  return result;
}

String _nicknameOf(BaiduProbeRaw info) {
  if (info.status != 200) {
    return '';
  }
  try {
    final Object? decoded = jsonDecode(info.body);
    if (decoded is! Map<String, dynamic>) {
      return '';
    }
    final Object? data = decoded['data'];
    final Map<String, dynamic> body = data is Map<String, dynamic>
        ? data
        : decoded;
    for (final String key in <String>['nickname', 'name', 'nick']) {
      final Object? value = body[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
  } catch (_) {
    // 非 JSON
  }
  return '';
}

Future<BaiduProbeRaw> _httpProbe(String cookie) =>
    _request(kUcMemberUrl, cookie, method: 'GET');

Future<BaiduProbeRaw> _httpInfoProbe(String cookie) =>
    _request(kUcInfoUrl, cookie, method: 'POST');

Future<BaiduProbeRaw> _request(
  String url,
  String cookie, {
  required String method,
}) async {
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12);
  try {
    final Uri uri = Uri.parse(url);
    final HttpClientRequest request = method == 'POST'
        ? await client.postUrl(uri)
        : await client.getUrl(uri);
    request.headers
      ..set(HttpHeaders.userAgentHeader, kUcUserAgent)
      ..set(HttpHeaders.refererHeader, kUcReferer)
      ..set('Origin', 'https://drive.uc.cn')
      ..set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*')
      ..set(HttpHeaders.cookieHeader, cookie);
    final HttpClientResponse response = await request.close().timeout(
      const Duration(seconds: 15),
    );
    final String body = await response.transform(utf8.decoder).join();
    final List<String> setCookies = <String>[];
    response.headers.forEach((String name, List<String> values) {
      if (name.toLowerCase() == 'set-cookie') {
        setCookies.addAll(values);
      }
    });
    return BaiduProbeRaw(
      status: response.statusCode,
      body: body,
      setCookies: setCookies,
    );
  } finally {
    client.close(force: true);
  }
}

/// UC 的凭据是 Cookie 串；没有 `__puus=` 就必然不是登录态
/// （`__pus` / `PUVID` 是访客 Cookie，不能当授权）。
class UcCredential {
  UcCredential({SecureKeyValueStore? store})
    : _store = store ?? KeystoreSecureStore();

  static const String kCookieKey = 'uc.cookie.v1';

  static String _cookie = '';
  static bool _loaded = false;

  final SecureKeyValueStore _store;

  static bool isSessionCookie(String cookie) =>
      cookie.split(';').any((String seg) => seg.trim().startsWith('__puus='));

  static String get cookie => _cookie;

  static bool get isLoggedIn => isSessionCookie(_cookie);

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) {
      return;
    }
    _loaded = true;
    try {
      final String raw = (await _store.read(kCookieKey)) ?? '';
      _cookie = isSessionCookie(raw) ? raw : '';
    } catch (_) {
      _cookie = '';
    }
  }

  Future<void> save(String cookie) async {
    final String trimmed = cookie.trim();
    if (!isSessionCookie(trimmed)) {
      return;
    }
    _cookie = trimmed;
    _loaded = true;
    await _store.write(kCookieKey, trimmed);
  }

  Future<void> clear() async {
    _cookie = '';
    _loaded = true;
    try {
      await _store.delete(kCookieKey);
    } catch (_) {
      // 已经没了
    }
  }

  /// 仅测试用：重置进程内缓存。
  static void resetForTest() {
    _cookie = '';
    _loaded = false;
  }
}
