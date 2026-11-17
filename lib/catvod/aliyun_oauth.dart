// 阿里云盘「开放平台 OAuth 应用」授权。
//
// 与 `aliyun_auth.dart`（消费端 refresh_token 会话）互补：
//   · `aliyun_auth.dart` 走 https://auth.alipan.com/v2/account/token，
//     body 只有 refresh_token + grant_type，用在「用户已有 refresh_token」的场合；
//   · 本文件走官方开放平台的 OAuth 应用流程：
//       授权页 https://open.aliyundrive.com/oauth/users/authorize
//       令牌页 https://openapi.alipan.com/oauth/access_token
//     body 需要 client_id / client_secret / code（或 refresh_token）。
//
// 这两条链路在服务端是分开的，凭据不可互换：
//   · 网页扫码登录只下发 Cookie（见 docs/SOURCE_P7_ALIYUN_WEB_QR.md），两条都不给；
//   · 消费端 refresh_token 不能当 OAuth 授权码用；
//   · OAuth 的 access_token 才能调 openapi.alipan.com/adrive/v1.0/openFile/*。
//
// 本文件不内置任何他人 client_id / client_secret：应用必须由**使用者本人**
// 在阿里云盘开发者门户注册，然后把 client_id / client_secret / redirect_uri
// 填进 MAZHA（三者只进 Android Keystore，不进日志、不进仓库）。
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// 一个「本人注册」的开放平台应用。`clientSecret` 属敏感值，绝不打印。
class AliyunOAuthApp {
  const AliyunOAuthApp({
    required this.clientId,
    required this.clientSecret,
    required this.redirectUri,
    this.scope = defaultScope,
  });

  static const String defaultScope = 'user:base,file:all:read,file:all:write';

  final String clientId;
  final String clientSecret;
  final String redirectUri;
  final String scope;

  bool get isComplete =>
      clientId.trim().isNotEmpty &&
      clientSecret.trim().isNotEmpty &&
      redirectUri.trim().isNotEmpty;

  /// 官方授权页地址（用户在系统浏览器里打开并确认授权）。
  ///
  /// `state` 只用于回跳校验，不含任何凭据。
  String authorizeUrl({String state = ''}) {
    // 用 encodeComponent 而不是 encodeQueryComponent：后者把空格编成 '+',
    // 官方授权页把它当字面加号处理，state 校验会失败。
    final String query = <String>[
      'client_id=${Uri.encodeComponent(clientId.trim())}',
      'redirect_uri=${Uri.encodeComponent(redirectUri.trim())}',
      'scope=${Uri.encodeComponent(scope)}',
      if (state.isNotEmpty) 'state=${Uri.encodeComponent(state)}',
    ].join('&');
    return 'https://open.aliyundrive.com/oauth/users/authorize?$query';
  }

  /// 授权页回跳地址里带的 code（也可能带 error）。
  static String? codeOf(String callbackUrl) {
    final Uri? uri = Uri.tryParse(callbackUrl.trim());
    if (uri == null) return null;
    final String code = uri.queryParameters['code'] ?? '';
    return code.trim().isEmpty ? null : code;
  }

  @override
  String toString() =>
      'AliyunOAuthApp(clientId: $clientId, redirectUri: $redirectUri)';
}

/// 开放平台令牌交换失败。
class AliyunOAuthException implements Exception {
  const AliyunOAuthException(this.code, this.message);

  final String code;
  final String message;

  /// 授权码只能用一次 / 已过期：要让用户重新走授权页。
  bool get needsReauthorize =>
      code == 'invalid_grant' ||
      code == 'InvalidParameter.RefreshToken' ||
      code == 'invalid_client';

  @override
  String toString() => 'AliyunOAuthException($code: $message)';
}

class AliyunOAuth {
  AliyunOAuth({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
                validateStatus: (_) => true,
              ),
            );

  final Dio _dio;

  static const String tokenUrl =
      'https://openapi.alipan.com/oauth/access_token';

  /// 用授权码换会话（授权码一次性，换完即作废）。
  Future<AliyunSession> exchangeCode({
    required AliyunOAuthApp app,
    required String code,
  }) {
    final String value = code.trim();
    if (value.isEmpty) {
      throw const AliyunOAuthException('CodeEmpty', '还没有填写授权码');
    }
    return _token(<String, Object?>{
      'grant_type': 'authorization_code',
      'client_id': app.clientId.trim(),
      'client_secret': app.clientSecret.trim(),
      'code': value,
      'redirect_uri': app.redirectUri.trim(),
    });
  }

  /// 用 refresh_token 续期（开放平台会轮换 refresh_token，必须回存）。
  Future<AliyunSession> refresh({
    required AliyunOAuthApp app,
    required String refreshToken,
  }) {
    final String value = refreshToken.trim();
    if (value.isEmpty) {
      throw const AliyunOAuthException('RefreshTokenEmpty', '没有可用的 refresh_token');
    }
    return _token(<String, Object?>{
      'grant_type': 'refresh_token',
      'client_id': app.clientId.trim(),
      'client_secret': app.clientSecret.trim(),
      'refresh_token': value,
    });
  }

  Future<AliyunSession> _token(Map<String, Object?> payload) async {
    final Response<Object?> response = await _dio.post<Object?>(
      tokenUrl,
      data: jsonEncode(payload),
      options: Options(
        headers: const <String, String>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );
    final Map<String, Object?> body = _asMap(response.data);
    final String accessToken = '${body['access_token'] ?? ''}';
    if (accessToken.trim().isEmpty) {
      final String code = '${body['code'] ?? body['error'] ?? 'Http${response.statusCode}'}';
      final String message = '${body['message'] ?? body['error_description'] ?? ''}';
      throw AliyunOAuthException(code, message.isEmpty ? '令牌交换被拒绝' : message);
    }
    final Object? expiresIn = body['expires_in'];
    final int seconds = expiresIn is int
        ? expiresIn
        : int.tryParse('${expiresIn ?? ''}') ?? 7200;
    return AliyunSession(
      accessToken: accessToken,
      refreshToken: '${body['refresh_token'] ?? ''}',
      expiresAt: DateTime.now().add(Duration(seconds: seconds)),
    );
  }

  static Map<String, Object?> _asMap(Object? data) {
    Object? value = data;
    if (value is String) {
      final String text = value.trim();
      if (!text.startsWith('{')) return const <String, Object?>{};
      try {
        value = jsonDecode(text);
      } on FormatException {
        return const <String, Object?>{};
      }
    }
    if (value is Map) {
      return value.map<String, Object?>(
        (Object? key, Object? v) => MapEntry<String, Object?>('$key', v),
      );
    }
    return const <String, Object?>{};
  }
}
