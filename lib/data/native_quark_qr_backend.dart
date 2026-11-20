import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

/// 原生通道错误的分类（B1：错误 / 取消 / 超时 / 成功必须分开处理）。
enum NativeQuarkErrorKind {
  /// 通道本身不可用（旧包、非 Android 平台）。
  channelUnavailable,

  /// 原生侧明确报错（`PlatformException('quark_error', …)`）。
  native,

  /// 等太久没响应。
  timeout,

  /// 原生返回的数据结构不对（缺 query_token、二维码不是 PNG 等）。
  badPayload,
}

class NativeQuarkQrException implements Exception {
  const NativeQuarkQrException(this.kind, this.message, {this.code});

  final NativeQuarkErrorKind kind;
  final String message;

  /// 原生侧错误码（`PlatformException.code`），本地判定时为空。
  final String? code;

  bool get retryable =>
      kind == NativeQuarkErrorKind.timeout ||
      kind == NativeQuarkErrorKind.channelUnavailable;

  @override
  String toString() => 'NativeQuarkQrException(${kind.name}): $message';
}

/// 夸克 TV 扫码的**原生后端适配层**（D-REPAIR-3 / B1）。
///
/// 为什么需要它：产品里真正在跑的夸克扫码走的是 Kotlin 侧
/// `MethodChannel('m3catvod/quark')`（`startAuth → poll → exchange`，
/// token 存在 Android Keystore 加密的 SharedPreferences 里）。而
/// [QuarkPanQrBackend] 走的是网页版 `uop.quark.cn` 的 cookie 流程 —— 两条链路
/// 完全不同，替换不是「逻辑下沉」。本类**只新增适配**，把原生三步映射成
/// [QuarkQrBackend] 契约，供后续 UI 接线时选择，不替换既有流程。
///
/// 纪律（B2/B4）：
/// * 只调用原生已有的 `startAuth` / `poll` / `exchange`，不新增原生方法；
/// * `qrBase64` 解成 **PNG 字节**（校验魔数），供二维码组件绘制，
///   **不做截图/裁切/伪造**；
/// * `release()` 之后不再发起任何通道调用（取消即停，不复活）；
/// * 同一时刻只有一次取码任务（重复 `newSession` 复用同一个会话）。
class NativeQuarkQrBackend implements QuarkQrBackend {
  NativeQuarkQrBackend({
    MethodChannel? channel,
    this.timeout = const Duration(seconds: 15),
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'm3catvod/quark';

  /// 原生 `exchange` 成功后，登录态（access/refresh token）留在 Android 侧的
  /// `quark_tv_auth` 里（Keystore 加密）。Dart 侧拿不到、也**不应该**拿明文
  /// cookie，所以这里返回的是「原生登录态已建立」的标记串。
  ///
  /// 任何把它当 Cookie 写进 `quark_cookie` 的接线都是错的。
  static const String nativeCredentialMarker = 'native:quark-tv';

  final MethodChannel _channel;
  final Duration timeout;

  /// queryToken → 原生 `poll` 拿到的 code（`exchange` 要用）。
  final Map<String, String> _codes = <String, String>{};

  /// queryToken → 二维码 PNG 字节。
  final Map<String, Uint8List> _qrBytes = <String, Uint8List>{};

  /// 已释放的会话：之后再 poll / exchange 一律本地拒绝，不发请求。
  final Set<String> _released = <String>{};

  /// 当前会话（B1：不产生重复授权任务）。
  QuarkScanSession? _session;

  /// 测试可观测：实际打到通道上的方法名。
  final List<String> calls = <String>[];

  QuarkScanSession? get currentSession => _session;

  /// 二维码 PNG 字节（供绘制）；会话释放后返回 null。
  Uint8List? qrPng(String token) => _released.contains(token) ? null : _qrBytes[token];

  /// 原生侧是否已经有登录态（读原生 `status` 的 `loggedIn`）。
  ///
  /// 返回 [nativeCredentialMarker] 表示「已登录」，null 表示未登录或查不到。
  /// **不把标记串写进 `quark_cookie`** —— 原生 token 留在 Android 侧。
  Future<String?> hasNativeSession() async {
    try {
      final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
        'status',
      );
      if (raw != null && raw['loggedIn'] == true) {
        return nativeCredentialMarker;
      }
    } on Object {
      // 通道不可用 / 原生报错都当「查不到」，不要因此把 UI 卡死。
    }
    return null;
  }

  @override
  Future<QuarkScanSession> newSession() async {
    final QuarkScanSession? existing = _session;
    if (existing != null && !_released.contains(existing.token)) {
      return existing;
    }
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'startAuth',
    );
    if (raw == null) {
      throw const NativeQuarkQrException(
        NativeQuarkErrorKind.badPayload,
        '原生 startAuth 没有返回数据',
      );
    }
    final String token = (raw['queryToken'] as String? ?? '').trim();
    final String qrBase64 = (raw['qrBase64'] as String? ?? '').trim();
    if (token.isEmpty) {
      throw const NativeQuarkQrException(
        NativeQuarkErrorKind.badPayload,
        '原生 startAuth 少了 queryToken',
      );
    }
    final Uint8List bytes = decodeQrBase64(qrBase64);
    _qrBytes[token] = bytes;
    _released.remove(token);
    final QuarkScanSession session = QuarkScanSession(
      token: token,
      qrData: qrBase64,
    );
    _session = session;
    return session;
  }

  @override
  Future<QuarkScanState> poll(String token) async {
    if (_released.contains(token)) {
      return QuarkScanState.failed; // 已释放：本地终止，零请求
    }
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'poll',
      <String, Object?>{'queryToken': token},
    );
    final String state = (raw?['state'] as String? ?? '').trim();
    switch (state) {
      case 'confirmed':
        final String code = (raw?['code'] as String? ?? '').trim();
        if (code.isEmpty) {
          return QuarkScanState.failed;
        }
        _codes[token] = code;
        return QuarkScanState.confirmed;
      case 'scanned':
        return QuarkScanState.scanned;
      case 'waiting':
        return QuarkScanState.waiting;
      case 'expired':
        return QuarkScanState.expired;
      case 'error':
      default:
        return QuarkScanState.failed;
    }
  }

  @override
  Future<String> exchangeTicket(String token) async {
    if (_released.contains(token)) {
      throw const NativeQuarkQrException(
        NativeQuarkErrorKind.native,
        '会话已释放，不再交换登录态',
      );
    }
    final String? code = _codes[token];
    if (code == null || code.isEmpty) {
      throw const NativeQuarkQrException(
        NativeQuarkErrorKind.native,
        '还没有确认的授权码，先 poll 到 confirmed',
      );
    }
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'exchange',
      <String, Object?>{'code': code},
    );
    if (raw == null || raw['ok'] != true) {
      final String message = (raw?['message'] as String? ?? '').trim();
      throw NativeQuarkQrException(
        NativeQuarkErrorKind.native,
        message.isEmpty ? '交换登录态失败' : message,
      );
    }
    _codes.remove(token);
    return nativeCredentialMarker;
  }

  /// 释放一次会话：清掉 code 与二维码字节，之后的 poll/exchange 不发请求。
  ///
  /// 注意：原生侧没有 `cancel` 方法（B1 只允许调用已有三步），
  /// 所以「停止」在 Dart 侧完成；原生 token 到期自行失效。
  void release(String token) {
    _released.add(token);
    _codes.remove(token);
    _qrBytes.remove(token);
    final QuarkScanSession? session = _session;
    if (session != null && session.token == token) {
      _session = null;
    }
  }

  /// 彻底释放（页面销毁时调用）。
  void dispose() {
    for (final QuarkScanSession? session in <QuarkScanSession?>[_session]) {
      if (session != null) {
        _released.add(session.token);
      }
    }
    _session = null;
    _codes.clear();
    _qrBytes.clear();
  }

  /// `qrBase64` → 图片字节。允许带 `data:image/png;base64,` 前缀。
  ///
  /// 原生今天返回的是 PNG（`oauth/authorize?...&qrcode=1&qr_width=460`），
  /// 这里同时放行 JPEG，避免上游换图格式时把可用二维码判成脏数据；
  /// 两种都不匹配才算 badPayload —— 校验的目的只是挡住「二维码其实是一串文字」
  /// 这种必须当场失败的情况，而不是限定图片编码。
  static Uint8List decodeQrBase64(String raw) {
    String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const NativeQuarkQrException(
        NativeQuarkErrorKind.badPayload,
        '二维码内容为空',
      );
    }
    final int comma = trimmed.indexOf(',');
    if (trimmed.startsWith('data:') && comma > 0) {
      trimmed = trimmed.substring(comma + 1);
    }
    Uint8List bytes;
    try {
      bytes = base64Decode(trimmed);
    } on FormatException catch (error) {
      throw NativeQuarkQrException(
        NativeQuarkErrorKind.badPayload,
        '二维码不是合法 base64：${error.message}',
      );
    }
    final bool png =
        bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final bool jpeg =
        bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    if (!png && !jpeg) {
      throw const NativeQuarkQrException(
        NativeQuarkErrorKind.badPayload,
        '二维码既不是 PNG 也不是 JPEG（原生应返回 qrcode=1&qr_width 生成的位图）',
      );
    }
    return bytes;
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    calls.add(method);
    try {
      final T? result = await _channel
          .invokeMethod<T>(method, args)
          .timeout(timeout);
      return result;
    } on TimeoutException {
      throw NativeQuarkQrException(
        NativeQuarkErrorKind.timeout,
        '原生 $method 超过 ${timeout.inSeconds}s 没响应',
      );
    } on MissingPluginException catch (error) {
      throw NativeQuarkQrException(
        NativeQuarkErrorKind.channelUnavailable,
        '原生通道不可用：${error.message}',
      );
    } on PlatformException catch (error) {
      throw NativeQuarkQrException(
        NativeQuarkErrorKind.native,
        error.message ?? error.code,
        code: error.code,
      );
    }
  }
}
