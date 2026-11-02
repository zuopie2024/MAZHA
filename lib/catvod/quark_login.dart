// 夸克网盘扫码登录（已验证的官方接口，2026-10 实测可用）
//
// 实测：
//   POST https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin  {}
//     → 200 {"status":2000000,"message":"ok","data":{"members":{"token":"sta3263..."}}}
//   GET  https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken?token=<token>
//     → 200 {"status":50004001,"message":"Query result is empty"}   （= 尚未扫码，接口正常）
//
// 扫码由手机上的「夸克 APP」完成，我们只负责：取 token → 展示二维码 → 轮询票据。

import 'dart:convert';

import 'package:dio/dio.dart';

/// 扫码状态。
enum QuarkScanState {
  /// 还没扫码
  waiting,

  /// 已扫码，等待手机上确认
  scanned,

  /// 已确认，拿到票据
  confirmed,

  /// 过期或出错
  expired,
}

class QuarkScanResult {
  const QuarkScanResult(this.state, {this.ticket, this.message});

  final QuarkScanState state;

  /// confirmed 时返回的 service_ticket
  final String? ticket;

  final String? message;
}

class QuarkLogin {
  QuarkLogin({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
                validateStatus: (int? code) => code != null && code < 500,
              ),
            );

  final Dio _dio;

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  /// 取一次扫码 token；返回 null 表示取不到。
  Future<String?> requestToken() async {
    try {
      final res = await _dio.post<String>(
        'https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin',
        data: <String, dynamic>{},
        options: Options(
          contentType: Headers.jsonContentType,
          responseType: ResponseType.plain,
          headers: <String, dynamic>{'User-Agent': _ua},
        ),
      );
      final body = res.data ?? '';
      if (body.isEmpty) {
        return null;
      }
      final map = jsonDecode(body) as Map<String, dynamic>;
      final data = map['data'];
      if (data is Map && data['members'] is Map) {
        final token = (data['members'] as Map)['token'];
        if (token is String && token.isNotEmpty) {
          return token;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 轮询扫码结果。
  Future<QuarkScanResult> poll(String token) async {
    try {
      final res = await _dio.get<String>(
        'https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken',
        queryParameters: <String, dynamic>{'token': token},
        options: Options(
          responseType: ResponseType.plain,
          headers: <String, dynamic>{'User-Agent': _ua},
        ),
      );
      final body = res.data ?? '';
      if (body.isEmpty) {
        return const QuarkScanResult(QuarkScanState.waiting);
      }
      final map = jsonDecode(body) as Map<String, dynamic>;
      final status = map['status'];
      final message = (map['message'] ?? '').toString();
      final data = map['data'];
      if (status == 2000000 && data is Map) {
        final members = data['members'];
        if (members is Map) {
          final ticket = members['service_ticket'] ?? members['ticket'];
          if (ticket is String && ticket.isNotEmpty) {
            return QuarkScanResult(QuarkScanState.confirmed, ticket: ticket);
          }
        }
        return const QuarkScanResult(QuarkScanState.scanned);
      }
      if (status == 50004001) {
        return QuarkScanResult(QuarkScanState.waiting, message: message);
      }
      if ('$status'.startsWith('50004')) {
        // 50004002/3/4 常见于已扫码待确认 / 超时
        return QuarkScanResult(QuarkScanState.scanned, message: message);
      }
      return QuarkScanResult(QuarkScanState.expired, message: message);
    } catch (_) {
      return const QuarkScanResult(QuarkScanState.waiting);
    }
  }
}
