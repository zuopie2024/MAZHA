import 'package:shared_preferences/shared_preferences.dart';

import 'tmdb_default_credentials.dart';

/// SOURCE-P3-2 / P3-3-FIX：TMDB 接入配置（本机保存，不写日志）。
///
/// 两种凭据分开存，互不覆盖：
/// - v3 API Key：作为 `api_key` 查询参数；
/// - v4 Read Access Token：作为 `Authorization: Bearer` 请求头。
///
/// 旧版本只有单个键 `tmdb_api_key_v1`，这里做一次迁移读取。
class TmdbCredentials {
  const TmdbCredentials({
    this.apiKey = '',
    this.readToken = '',
    this.baseUrl = TmdbSettings.kDefaultBaseUrl,
    this.usingDefault = false,
  });

  final String apiKey;
  final String readToken;
  final String baseUrl;

  /// true 表示当前用的是内置默认凭据（用户未自定义）。
  final bool usingDefault;

  bool get isEmpty => apiKey.isEmpty && readToken.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// 掩码展示：只留前 4 位。
  String get masked {
    if (usingDefault) {
      return '内置凭据（可在下方填自己的 Key/Token 覆盖）';
    }
    if (readToken.isNotEmpty) {
      return 'Token ${_mask(readToken)}';
    }
    if (apiKey.isNotEmpty) {
      return 'Key ${_mask(apiKey)}';
    }
    return '';
  }

  static String _mask(String value) {
    final String visible = value.length >= 4
        ? value.substring(0, 4)
        : value;
    return '$visible••••';
  }
}

class TmdbSettings {
  TmdbSettings._();

  static const String kApiKeyPref = 'tmdb_api_key_v3';
  static const String kReadTokenPref = 'tmdb_read_token_v4';
  static const String kBaseUrlPref = 'tmdb_base_url_v1';

  /// 默认 TMDB 官方地址；在无法直连的网络里可换成可访问的镜像/代理。
  static const String kOfficialBaseUrl = 'https://api.themoviedb.org/3';

  /// 构建期覆盖（--dart-define=TMDB_BASE_URL=...），用于镜像/内网验收；空则用官方地址。
  static const String _baseUrlOverride = String.fromEnvironment('TMDB_BASE_URL');

  static const String kDefaultBaseUrl = _baseUrlOverride == ''
      ? kOfficialBaseUrl
      : _baseUrlOverride;

  /// 旧版单键，仅用于迁移。
  static const String kLegacyPref = 'tmdb_api_key_v1';

  /// 去掉复制粘贴常见的污染：标签文字（如「API 读访问令牌」）、首尾空白、
  /// 引号、`Bearer ` 前缀、内部换行/空格，并从中提取真正的凭据。
  static String sanitize(String raw) {
    String value = raw.trim();
    if (value.isEmpty) return '';
    if (value.length >= 2) {
      final String first = value.substring(0, 1);
      final String last = value.substring(value.length - 1);
      if ((first == '"' && last == '"') ||
          (first == "'" && last == "'")) {
        value = value.substring(1, value.length - 1).trim();
      }
    }
    final String lower = value.toLowerCase();
    if (lower.startsWith('bearer ')) {
      value = value.substring(7).trim();
    }
    // 常见粘贴形态：`API 读访问令牌eyJ...` / `(v4 auth) eyJ...`，先把 JWT 抠出来。
    final RegExpMatch? jwt = RegExp(
      r'eyJ[A-Za-z0-9._\-]{20,}',
    ).firstMatch(value);
    if (jwt != null) {
      return jwt.group(0)!;
    }
    // v3 key：32 位十六进制，同样可能在整段文字里。
    final RegExpMatch? hex = RegExp(
      r'(?<![A-Fa-f0-9])[A-Fa-f0-9]{32}(?![A-Fa-f0-9])',
    ).firstMatch(value);
    if (hex != null) {
      return hex.group(0)!;
    }
    return value.replaceAll(RegExp(r'[\s\u200b\ufeff]'), '');
  }

  static Future<TmdbCredentials> load({SharedPreferences? prefs}) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    String apiKey = sanitize(p.getString(kApiKeyPref) ?? '');
    String token = sanitize(p.getString(kReadTokenPref) ?? '');
    if (apiKey.isEmpty && token.isEmpty) {
      // 迁移旧版单键：eyJ 开头按 token，其它按 api key。
      final String legacy = sanitize(p.getString(kLegacyPref) ?? '');
      if (legacy.isNotEmpty) {
        if (legacy.startsWith('eyJ')) {
          token = legacy;
        } else {
          apiKey = legacy;
        }
      }
    }
    // 字段错位自愈：token 被填进了 API Key 框（旧版只有一个输入框。
    if (apiKey.startsWith('eyJ')) {
      if (token.isEmpty) token = apiKey;
      apiKey = '';
    }
    bool usingDefault = false;
    if (apiKey.isEmpty && token.isEmpty) {
      token = kDefaultTmdbReadToken;
      usingDefault = true;
    }
    final String baseUrl = normalizeBaseUrl(p.getString(kBaseUrlPref) ?? '');
    return TmdbCredentials(
      apiKey: apiKey,
      readToken: token,
      baseUrl: baseUrl,
      usingDefault: usingDefault,
    );
  }

  static Future<void> save(
    TmdbCredentials value, {
    SharedPreferences? prefs,
  }) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    final String apiKey = sanitize(value.apiKey);
    final String token = sanitize(value.readToken);
    final String baseUrl = normalizeBaseUrl(value.baseUrl);
    if (baseUrl == kDefaultBaseUrl) {
      await p.remove(kBaseUrlPref);
    } else {
      await p.setString(kBaseUrlPref, baseUrl);
    }
    if (apiKey.isEmpty) {
      await p.remove(kApiKeyPref);
    } else {
      await p.setString(kApiKeyPref, apiKey);
    }
    if (token.isEmpty) {
      await p.remove(kReadTokenPref);
    } else {
      await p.setString(kReadTokenPref, token);
    }
    await p.remove(kLegacyPref);
  }

  /// 规范化 API 根地址：空值回默认；去掉结尾斜杠；必须带 /3 段时可自动补。
  static String normalizeBaseUrl(String raw) {
    String value = raw.trim();
    if (value.isEmpty) return kDefaultBaseUrl;
    if (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    if (!value.endsWith('/3')) {
      value = '$value/3';
    }
    return value;
  }

  static Future<void> clear({SharedPreferences? prefs}) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    await p.remove(kApiKeyPref);
    await p.remove(kReadTokenPref);
    await p.remove(kLegacyPref);
    await p.remove(kBaseUrlPref);
  }
}
