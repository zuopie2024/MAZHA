import 'package:shared_preferences/shared_preferences.dart';

/// SOURCE-P3-2：TMDB 接入配置（本机保存，不写日志）。
///
/// 没配置也能用：统一详情页会退回站源资料，只是少了演员/导演/平台这些补充。
class TmdbSettings {
  TmdbSettings._();

  /// v3 API Key 或 v4 Read Access Token 都支持（以 `eyJ` 开头的按 Bearer 处理）。
  static const String kApiKeyPref = 'tmdb_api_key_v1';

  static Future<String> load({SharedPreferences? prefs}) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    return (p.getString(kApiKeyPref) ?? '').trim();
  }

  static Future<void> save(String value, {SharedPreferences? prefs}) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    final String key = value.trim();
    if (key.isEmpty) {
      await p.remove(kApiKeyPref);
      return;
    }
    await p.setString(kApiKeyPref, key);
  }

  static Future<void> clear({SharedPreferences? prefs}) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    await p.remove(kApiKeyPref);
  }
}
