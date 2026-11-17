// 阿里云盘授权：refresh_token → access_token 会话。
//
// 实现来源（均为可核查的真实代码，非推测）：
//   · OpenList  drivers/aliyundrive/util.go  refreshToken()
//     POST https://auth.alipan.com/v2/account/token
//     body {"refresh_token": "...", "grant_type": "refresh_token"}
//     —— 该请求**不带 client_id / client_secret**，属消费端账号令牌接口。
//     许可：AGPL-3.0（OpenList），本文件为按协议独立重写，未复制其源码。
//   · aliyundrive-webdav  backend/refresh_token.py（MIT）
//     说明同一条链路：先取得 refresh_token，再由服务端换 access_token。
//
// 为什么不做「扫码登录」：见 docs/SOURCE_P7_ALIYUN_QR_REAL_LOGIN_VERIFY.md。
// 官方 passport 二维码（jar 内的 generate.do / query.do）在裸客户端下
// 首跳即 qrCodeStatus=EXPIRED（缺少 Baxia 风控参数），本轮真实复测仍为 EXPIRED；
// 而 openapi 侧创建二维码需要已注册客户端的凭据。两条路都不能在
// 「不申请开发者应用、不依赖第三方中转服务、不伪造风控参数」的前提下完成，
// 因此这里只实现真实可用的 refresh_token 会话，绝不伪造成登录成功。
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// 授权失败（与「分享失效」「网络错误」区分开，便于上层给不同提示）。
class AliyunAuthException implements Exception {
  const AliyunAuthException(this.code, this.message);

  final String code;
  final String message;

  /// refresh_token 本身失效，只能重新导入，不能靠重试或刷新恢复。
  bool get needsReimport =>
      code == 'RefreshTokenInvalid' ||
      code == 'InvalidParameter.RefreshToken' ||
      code == 'InvalidToken';

  @override
  String toString() => 'AliyunAuthException($code: $message)';
}

class AliyunAuth {
  AliyunAuth({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
                // 令牌接口对 4xx 也返回结构化 code，交给下面自己判。
                validateStatus: (_) => true,
              ),
            );

  final Dio _dio;

  static const String _primaryTokenUrl =
      'https://auth.alipan.com/v2/account/token';
  static const String _fallbackTokenUrl =
      'https://auth.aliyundrive.com/v2/account/token';

  /// 用 refresh_token 换一个可用会话。
  ///
  /// 网络失败会抛 [DioException]；令牌无效抛 [AliyunAuthException]。
  /// 返回的 [AliyunSession] 里通常会带**新的** refresh_token（服务端轮换），
  /// 调用方必须落盘新值，否则下次刷新会失败。
  Future<AliyunSession> loginWithRefreshToken(String refreshToken) async {
    final String token = refreshToken.trim();
    if (token.isEmpty) {
      throw const AliyunAuthException('RefreshTokenEmpty', '还没有填写 refresh_token');
    }
    final Map<String, Object?>? body = await _postToken(token);
    if (body == null) {
      throw const AliyunAuthException('RefreshTokenInvalid', 'refresh_token 无效或已过期');
    }
    return _sessionOf(body, fallbackRefresh: token);
  }

  /// 当前会话过期时调用；语义与 [loginWithRefreshToken] 相同。
  Future<AliyunSession> refresh(AliyunSession current) {
    if (!current.hasRefreshToken) {
      throw const AliyunAuthException('RefreshTokenEmpty', '没有可用的 refresh_token');
    }
    return loginWithRefreshToken(current.refreshToken);
  }

  /// 会话是否还能用；不能就刷新，刷新不了就把异常抛给上层去要求重新导入。
  Future<AliyunSession> ensureFresh(
    AliyunSession current, {
    DateTime? now,
    Duration skew = const Duration(minutes: 2),
  }) async {
    final DateTime at = now ?? DateTime.now();
    if (!current.expiredAt(at.add(skew))) return current;
    return refresh(current);
  }

  Future<Map<String, Object?>?> _postToken(String refreshToken) async {
    final Map<String, Object?> payload = <String, Object?>{
      'refresh_token': refreshToken,
      'grant_type': 'refresh_token',
    };
    for (final String url in <String>[_primaryTokenUrl, _fallbackTokenUrl]) {
      final Response<Object?> response = await _dio.post<Object?>(
        url,
        data: jsonEncode(payload),
        options: Options(
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ),
      );
      final Map<String, Object?>? json = _asMap(response.data);
      if (json == null) continue;
      final String accessToken = '${json['access_token'] ?? ''}';
      if (accessToken.isNotEmpty) return json;
      final String code = '${json['code'] ?? ''}';
      final String message = '${json['message'] ?? ''}';
      // 明确的令牌错误：换域名也没用，直接报给上层。
      if (code.isNotEmpty && !code.startsWith('Http')) {
        throw AliyunAuthException(code, message.isEmpty ? 'refresh_token 被拒绝' : message);
      }
      // 域名级错误（5xx / 空响应）继续试下一个域名。
    }
    return null;
  }

  AliyunSession _sessionOf(
    Map<String, Object?> json, {
    required String fallbackRefresh,
  }) {
    final String accessToken = '${json['access_token'] ?? ''}';
    final String refreshToken = '${json['refresh_token'] ?? ''}';
    final Object? expiresIn = json['expires_in'];
    final int seconds = expiresIn is int
        ? expiresIn
        : int.tryParse('${expiresIn ?? ''}') ?? 7200;
    return AliyunSession(
      accessToken: accessToken,
      refreshToken: refreshToken.isEmpty ? fallbackRefresh : refreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: seconds)),
    );
  }

  static Map<String, Object?>? _asMap(Object? data) {
    Object? value = data;
    if (value is String) {
      final String text = value.trim();
      if (!text.startsWith('{')) return null;
      try {
        value = jsonDecode(text);
      } on FormatException {
        return null;
      }
    }
    if (value is Map) {
      return value.map<String, Object?>(
        (Object? key, Object? v) => MapEntry<String, Object?>('$key', v),
      );
    }
    return null;
  }
}
