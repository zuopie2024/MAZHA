import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 握持状态（原生 GripEngine 的推断结果，不是系统真值）。
enum GripState { leftHand, rightHand, bothHands, deskMode }

/// 交互侧只有两种：左、右。没有「中间」这个状态。
enum GripSide { left, right }

@immutable
class GripSnapshot {
  const GripSnapshot({
    this.state = GripState.deskMode,
    this.effective = GripState.deskMode,
    this.confidence = 0,
    // 首帧保守取「居中」：还没拿到窗口信息前不要先跳一下。
    this.compact = true,
    this.latencyMs = 0,
    this.switches = 0,
    this.misfires = 0,
    this.verdict = 'UNKNOWN(insufficient)',
    this.suppressed = 0,
    this.resolved = GripSide.right,
  });

  final GripState state;
  final GripState effective;
  final double confidence;
  /// true = 合屏 / 外屏 / 普通手机（一律居中，不做握姿迁移）
  final bool compact;
  final int latencyMs;
  final int switches;
  final int misfires;

  /// 内部判定（LEFT / RIGHT / UNKNOWN），只用于展示与调试。
  final String verdict;

  /// 冷却期内被压住的切换次数。
  final int suppressed;

  /// 实际使用的交互侧。只有左 / 右两种取值，永远不会是「中间」。
  final GripSide resolved;

  /// 只有左 / 右两种布局，没有中间态。
  /// 未识别到手（刚启动 / 从没握过）时用 [fallback]（上次持久化的侧别，默认右）。
  GripSide sideWith({GripSide fallback = GripSide.right}) {
    switch (effective) {
      case GripState.leftHand:
        return GripSide.left;
      case GripState.rightHand:
        return GripSide.right;
      case GripState.bothHands:
      case GripState.deskMode:
        return fallback;
    }
  }

  GripSide get side => resolved;

  /// 永远跟随：左右两种布局只有切换、不会回中间。
  bool get adaptive => true;

  GripSnapshot copyWith({
    GripState? state,
    GripState? effective,
    double? confidence,
    bool? compact,
    int? latencyMs,
    int? switches,
    int? misfires,
    String? verdict,
    int? suppressed,
    GripSide? resolved,
  }) {
    return GripSnapshot(
      state: state ?? this.state,
      effective: effective ?? this.effective,
      confidence: confidence ?? this.confidence,
      compact: compact ?? this.compact,
      latencyMs: latencyMs ?? this.latencyMs,
      switches: switches ?? this.switches,
      misfires: misfires ?? this.misfires,
      verdict: verdict ?? this.verdict,
      suppressed: suppressed ?? this.suppressed,
      resolved: resolved ?? this.resolved,
    );
  }
}

GripState _stateOf(String? name) {
  switch (name) {
    case 'LEFT_HAND':
      return GripState.leftHand;
    case 'RIGHT_HAND':
      return GripState.rightHand;
    case 'BOTH_HANDS':
      return GripState.bothHands;
    default:
      return GripState.deskMode;
  }
}

class GripNotifier extends Notifier<GripSnapshot> {
  static const MethodChannel _m = MethodChannel('m3catvod/grip');
  static const EventChannel _e = EventChannel('m3catvod/grip_events');

  StreamSubscription<dynamic>? _sub;
  int _lastFeedAt = 0;

  /// 上次确定下来的交互侧（持久化，重启后仍然只有左/右）。
  static GripSide _lastSide = GripSide.right;
  static const String _kSide = 'grip_side';

  @override
  GripSnapshot build() {
    ref.onDispose(() {
      _sub?.cancel();
    });
    unawaited(_loadSide());
    _sub ??= _e.receiveBroadcastStream().listen((dynamic event) {
      if (event is Map) {
        state = _fromMap(event);
      }
    }, onError: (Object e) => debugPrint('GRIP stream error: $e'));
    unawaited(_start());
    return GripSnapshot(resolved: _lastSide);
  }

  Future<void> _loadSide() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? v = prefs.getString(_kSide);
      if (v == 'left' || v == 'right') {
        _lastSide = v == 'left' ? GripSide.left : GripSide.right;
        state = state.copyWith(resolved: _lastSide);
      }
    } catch (e) {
      debugPrint('GRIP load side failed: $e');
    }
  }

  Future<void> _saveSide(GripSide side) async {
    if (side == _lastSide) return;
    _lastSide = side;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSide, side.name);
    } catch (e) {
      debugPrint('GRIP save side failed: $e');
    }
  }

  Future<void> _start() async {
    try {
      final Map<dynamic, dynamic>? r = await _m.invokeMapMethod<dynamic, dynamic>('start');
      if (r != null) state = _fromMap(r);
    } catch (e) {
      debugPrint('GRIP start failed: $e');
    }
  }

  GripSnapshot _fromMap(Map<dynamic, dynamic> m) {
    final GripSnapshot raw = GripSnapshot(
      state: _stateOf(m['state'] as String?),
      effective: _stateOf(m['effective'] as String?),
      confidence: (m['confidence'] as num?)?.toDouble() ?? 0,
      compact: (m['compact'] as bool?) ?? false,
      latencyMs: (m['latency'] as num?)?.toInt() ?? 0,
      switches: (m['switches'] as num?)?.toInt() ?? 0,
      misfires: (m['misfires'] as num?)?.toInt() ?? 0,
      verdict: (m['verdict'] as String?) ?? 'UNKNOWN(insufficient)',
      suppressed: (m['suppressed'] as num?)?.toInt() ?? 0,
    );
    // 有效握持侧只有左/右；双手/桌面沿用上一次。没有中间态。
    final GripSide resolved = raw.sideWith(fallback: _lastSide);
    if (raw.effective == GripState.leftHand ||
        raw.effective == GripState.rightHand) {
      unawaited(_saveSide(resolved));
    }
    return raw.copyWith(resolved: resolved);
  }

  /// 指针采样：move 20Hz 限流；down/up 必须立即上报，否则算不出「按住不动」。
  void feed(
    Offset position,
    Size size, {
    double radius = 0,
    int action = 1,
    int pointer = 0,
  }) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (action == 1 && now - _lastFeedAt < 50) return;
    _lastFeedAt = now;
    unawaited(
      _m.invokeMethod<void>('feed', <String, dynamic>{
        'x': position.dx,
        'y': position.dy,
        'w': size.width,
        'h': size.height,
        'r': radius,
        'a': action,
        'i': pointer,
      }).catchError((Object e) {
        debugPrint('GRIP feed failed: $e');
      }),
    );
  }

}

final NotifierProvider<GripNotifier, GripSnapshot> gripProvider =
    NotifierProvider<GripNotifier, GripSnapshot>(GripNotifier.new);
