// 阿里云盘会话持久化（系统安全存储版）。
//
// 设计要点：
//   · 正式存储走 [KeystoreSecureStore]（Android Keystore + EncryptedSharedPreferences）；
//   · 会话用**一个** JSON 键保存 `{refresh_token, expires_at}`，刷新时整键替换——
//     单次写入即原子，避免"refresh_token 已换、过期时间没跟上"的半更新状态；
//   · access_token 不落盘：每次启动用 refresh_token 重换，避免陈旧令牌被复用；
//   · 退出登录删除会话键与昵称键；
//   · 读失败（Keystore 不可用/数据损坏）不让应用崩，返回空会话并标记
//     [lastFailureWasSecureStore]，由 UI 提示"需要重新导入"；
//   · 旧版本用过 SharedPreferences + Base64 混淆，这里提供一次性迁移并**删除旧键**。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aliyun_oauth.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/secure_store.dart';

class AliyunTokenStore {
  AliyunTokenStore({SecureKeyValueStore? store, SharedPreferences? prefs})
    : _store = store ?? KeystoreSecureStore(),
      _prefs = prefs;

  /// 会话（refresh_token + 过期时间）所在的安全存储键。
  static const String kSessionKey = 'aliyun.session.v1';

  /// OAuth 应用登记（client_id / client_secret / redirect_uri）。
  static const String kOAuthKey = 'aliyun.oauth.v1';

  /// 会话属于哪条授权链路：`consumer`（refresh_token）或 `oauth`（本人注册应用）。
  static const String kKindKey = 'aliyun.session.kind.v1';

  /// 昵称不是密文，但放同一安全存储里可以随退出登录一起清掉。
  static const String kNickKey = 'aliyun.nick.v1';

  // 旧版（混淆存储）键名，仅用于迁移与清理。
  static const String _legacyRefresh = 'aliyun_refresh_token';
  static const String _legacyExpiresAt = 'aliyun_token_expires_at';
  static const String _legacyNick = 'aliyun_nick_name';

  final SecureKeyValueStore _store;
  SharedPreferences? _prefs;

  bool _lastFailureWasSecureStore = false;

  /// 上一次 [loadSession] 是否因为安全存储不可用而返回了空会话。
  bool get lastFailureWasSecureStore => _lastFailureWasSecureStore;

  /// 当前存储是否由系统安全存储承载（用于 UI 如实提示）。
  bool get isHardwareBacked => _store.isHardwareBacked;

  Future<SharedPreferences> _legacy() async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// 保存会话。[persist] 是唯一写盘入口，刷新成功后必须调用。
  ///
  /// [kind] 记录会话来自哪条授权链路（`consumer` / `oauth`），
  /// 刷新时必须按同一条链路走，不能混用。
  Future<void> saveSession(
    AliyunSession session, {
    String nickName = '',
    String kind = 'consumer',
  }) async {
    final String refresh = session.refreshToken.trim();
    if (refresh.isEmpty) return;
    final Map<String, Object?> payload = <String, Object?>{
      'refresh_token': refresh,
      'expires_at': session.expiresAt?.millisecondsSinceEpoch,
    };
    await _store.write(kSessionKey, jsonEncode(payload));
    await _store.write(kKindKey, kind);
    if (nickName.trim().isNotEmpty) {
      await _store.write(kNickKey, nickName.trim());
    }
  }

  /// 会话所属授权链路；读不到时按消费端处理（历史数据都是这类）。
  Future<String> loadKind() async {
    try {
      final String raw = (await _store.read(kKindKey)) ?? '';
      return raw == 'oauth' ? 'oauth' : 'consumer';
    } on SecureStoreException {
      return 'consumer';
    }
  }

  /// 保存「本人注册」的 OAuth 应用配置（client_secret 属敏感值，只进 Keystore）。
  Future<void> saveOAuthApp(AliyunOAuthApp app) async {
    if (!app.isComplete) return;
    await _store.write(
      kOAuthKey,
      jsonEncode(<String, Object?>{
        'client_id': app.clientId.trim(),
        'client_secret': app.clientSecret.trim(),
        'redirect_uri': app.redirectUri.trim(),
        'scope': app.scope,
      }),
    );
  }

  /// 读回 OAuth 应用配置；没有或不完整返回 null。
  Future<AliyunOAuthApp?> loadOAuthApp() async {
    String raw;
    try {
      raw = (await _store.read(kOAuthKey)) ?? '';
    } on SecureStoreException {
      return null;
    }
    if (raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final String clientId = '${decoded['client_id'] ?? ''}'.trim();
    final String secret = '${decoded['client_secret'] ?? ''}'.trim();
    final String redirect = '${decoded['redirect_uri'] ?? ''}'.trim();
    if (clientId.isEmpty || secret.isEmpty || redirect.isEmpty) return null;
    return AliyunOAuthApp(
      clientId: clientId,
      clientSecret: secret,
      redirectUri: redirect,
      scope: '${decoded['scope'] ?? AliyunOAuthApp.defaultScope}',
    );
  }

  /// 只回 refresh_token 与过期时间；access_token 永远留空。
  ///
  /// 不抛异常：安全存储读失败时降级为"未登录"，并把原因记在
  /// [lastFailureWasSecureStore] 上，让 UI 提示重新导入而不是无声失败。
  Future<AliyunSession> loadSession() async {
    _lastFailureWasSecureStore = false;
    String raw;
    try {
      raw = (await _store.read(kSessionKey)) ?? '';
    } on SecureStoreException {
      _lastFailureWasSecureStore = true;
      return const AliyunSession(accessToken: '');
    }
    if (raw.isEmpty) return const AliyunSession(accessToken: '');
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const AliyunSession(accessToken: '');
    }
    if (decoded is! Map) return const AliyunSession(accessToken: '');
    final Object? token = decoded['refresh_token'];
    final String refresh = token is String ? token.trim() : '';
    if (refresh.isEmpty) return const AliyunSession(accessToken: '');
    final Object? ms = decoded['expires_at'];
    return AliyunSession(
      accessToken: '',
      refreshToken: refresh,
      expiresAt: ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null,
    );
  }

  Future<String> loadNickName() async {
    try {
      return (await _store.read(kNickKey)) ?? '';
    } on SecureStoreException {
      return '';
    }
  }

  /// 退出登录：会话、链路标记、昵称（默认还有 OAuth 应用密钥）一并删除。
  ///
  /// `client_secret` 属凭据，默认也清；确实想保留应用登记可传
  /// [keepOAuthApp] = true，但测试与「退出」路径都用默认值。
  Future<void> clear({bool keepOAuthApp = false}) async {
    await _store.delete(kSessionKey);
    await _store.delete(kNickKey);
    await _store.delete(kKindKey);
    if (!keepOAuthApp) await _store.delete(kOAuthKey);
    await clearLegacy();
  }

  Future<bool> hasSession() async => (await loadSession()).hasRefreshToken;

  /// 把旧版 SharedPreferences 里的混淆令牌搬到安全存储，随后删掉旧键。
  ///
  /// 返回是否发生过迁移。旧值解不开（损坏）时也一并删除，避免反复尝试。
  Future<bool> migrateLegacy() async {
    final SharedPreferences prefs = await _legacy();
    final String legacy = prefs.getString(_legacyRefresh) ?? '';
    if (legacy.isEmpty) return false;
    String plain = '';
    try {
      plain = utf8.decode(base64Url.decode(legacy)).trim();
    } on FormatException {
      plain = '';
    }
    if (plain.isEmpty) {
      await clearLegacy();
      return false;
    }
    final int? ms = prefs.getInt(_legacyExpiresAt);
    await saveSession(
      AliyunSession(
        accessToken: '',
        refreshToken: plain,
        expiresAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
      ),
      nickName: prefs.getString(_legacyNick) ?? '',
    );
    await clearLegacy();
    return true;
  }

  /// 删除旧版明文/混淆键（幂等）。
  Future<void> clearLegacy() async {
    final SharedPreferences prefs = await _legacy();
    await prefs.remove(_legacyRefresh);
    await prefs.remove(_legacyExpiresAt);
    await prefs.remove(_legacyNick);
  }
}
