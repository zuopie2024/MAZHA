import 'package:m3_catvod/catvod/pan_cookie.dart';
import 'package:m3_catvod/catvod/secure_store.dart';

/// 115 网盘（官方 Web 登录）Cookie 凭据。
///
/// 登录态必须同时包含 `UID`、`CID`、`SEID`；缺一不可。
class Pan115Credential {
  Pan115Credential({SecureKeyValueStore? store})
    : _store = store ?? KeystoreSecureStore();

  static const String kCookieKey = 'pan115.cookie.v1';

  static String _cookie = '';
  static bool _loaded = false;

  final SecureKeyValueStore _store;

  static bool isSessionCookie(String cookie) {
    final Set<String> names = <String>{};
    for (final String segment in cookie.split(';')) {
      final String trimmed = segment.trim();
      final int eq = trimmed.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      if (trimmed.substring(eq + 1).trim().isNotEmpty) {
        names.add(trimmed.substring(0, eq).trim());
      }
    }
    return names.containsAll(<String>{'UID', 'CID', 'SEID'});
  }

  static String get cookie => _cookie;

  static bool get isLoggedIn => isSessionCookie(_cookie);

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) {
      return;
    }
    _loaded = true;
    try {
      final String raw = (await _store.read(kCookieKey)) ?? '';
      _cookie = isSessionCookie(raw) ? sanitizeCookie(raw) : '';
    } catch (_) {
      _cookie = '';
    }
  }

  Future<void> save(String cookie) async {
    final String clean = sanitizeCookie(cookie.trim());
    if (!isSessionCookie(clean)) {
      return;
    }
    _cookie = clean;
    _loaded = true;
    await _store.write(kCookieKey, clean);
  }

  Future<void> clear() async {
    _cookie = '';
    _loaded = true;
    try {
      await _store.delete(kCookieKey);
    } catch (_) {
      // 已经不存在
    }
  }

  static void resetForTest() {
    _cookie = '';
    _loaded = false;
  }
}
