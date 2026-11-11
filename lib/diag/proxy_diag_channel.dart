import 'dart:async';

import 'package:flutter/services.dart';
import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/playback_diag.dart';

/// SOURCE-P2-08B2-1：代理侧诊断事件入口（master / variant / segment）。
///
/// 原生侧只送结构字段（host / status / bytes / count / 标签布尔 / 类型类别），
/// 这里把它们翻成 B1 的 13 事件之一，再交给 [PlaybackDiag.emitProxy] 做
/// 「时间近似」关联（标 `corr=time`，不伪造 `sid`）。
class ProxyDiagChannel {
  ProxyDiagChannel._();

  static const EventChannel _channel = EventChannel('m3catvod/proxy_diag');

  static StreamSubscription<Object?>? _sub;

  /// 收到的原始事件数（测试/自检用）。
  static int received = 0;

  static void start() {
    if (_sub != null) {
      return;
    }
    _sub = _channel.receiveBroadcastStream().listen(
          handle,
          onError: (Object _) {
            // 通道不可用（非 Android / 未注册）时静默：诊断永不打断播放
          },
          cancelOnError: false,
        );
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// 纯函数入口：给事件通道与测试共用。
  static void handle(Object? raw) {
    if (raw is! Map) {
      return;
    }
    received++;
    final String name = '${raw['evt'] ?? ''}';
    final DiagEvent evt;
    if (name == 'master') {
      evt = DiagEvent.hlsMasterReceived;
    } else if (name == 'variant') {
      evt = DiagEvent.hlsVariantReceived;
    } else if (name == 'segment') {
      evt = DiagEvent.hlsSegmentReceived;
    } else {
      return;
    }
    PlaybackDiag.instance.emitProxy(
      evt,
      host: '${raw['host'] ?? ''}',
      status: _int(raw['status']),
      bytes: _int(raw['bytes']),
      count: _int(raw['count']),
      ms: _int(raw['ms']),
      range: raw['range'] == true,
      hasMap: raw['map'] == true,
      hasKey: raw['key'] == true,
      byterange: raw['byterange'] == true,
      ctClass: '${raw['ct'] ?? 'other'}',
    );
  }

  static int? _int(Object? v) {
    if (v is int) {
      return v;
    }
    if (v is num) {
      return v.toInt();
    }
    return null;
  }
}
