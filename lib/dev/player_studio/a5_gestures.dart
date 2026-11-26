import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// A5-R4：播放器手势仲裁器（纯逻辑，可单测）。
///
/// 一次手势只允许进入一种状态：seek / brightness / volume。
/// 方向未明确前不产生任何状态；进入后锁定，直到 up/cancel 释放。
enum GestureKind { none, seek, brightness, volume }

/// 手势中每一帧的产物。只有 [kind] 对应的字段有意义。
class GestureFrame {
  const GestureFrame({
    required this.kind,
    this.targetSeconds = 0,
    this.deltaSeconds = 0,
    this.level = 0,
    this.muted = false,
  });

  final GestureKind kind;

  /// seek：目标播放位置（秒，已 clamp 到 [0, duration]）。
  final double targetSeconds;

  /// seek：相对手势起点的变化量（秒，正为快进）。
  final double deltaSeconds;

  /// brightness / volume：0..1。
  final double level;

  /// volume 专用：level 是否为 0。
  final bool muted;
}

class GestureArbiter {
  GestureArbiter({
    this.deadZoneDp = 12,
    this.dominance = 1.3,
    this.seekSecondsPerDp = 0.35,
    this.levelPerDp = 0.0055,
  });

  /// 位移小于该值时不判定方向。
  final double deadZoneDp;

  /// 主轴位移需要超过另一轴多少倍才判定方向。
  final double dominance;

  /// 横向每 dp 对应多少秒。
  final double seekSecondsPerDp;

  /// 纵向每 dp 对应多少比例（0..1）。
  final double levelPerDp;

  GestureKind _kind = GestureKind.none;
  Offset _origin = Offset.zero;
  Size _stage = Size.zero;
  double _baseSeconds = 0;
  double _baseLevel = 0;
  double _durationSeconds = 0;
  bool _active = false;

  GestureKind get kind => _kind;
  bool get isActive => _active;

  /// 手势起点是否落在可用手势区内：
  /// 顶部操作行、底部时间轴与胶囊区都不能起手。
  bool canStart(Offset p, Size stage) {
    const double topBand = 64;
    const double bottomBand = 132;
    if (p.dy < topBand) return false;
    if (p.dy > stage.height - bottomBand) return false;
    return p.dx >= 0 && p.dx <= stage.width && p.dy <= stage.height;
  }

  /// 按下。返回是否接受本次手势。
  bool begin(
    Offset p, {
    required Size stage,
    required bool locked,
    required double currentSeconds,
    required double durationSeconds,
    required double brightness,
    required double volume,
  }) {
    if (locked) return false;
    if (!canStart(p, stage)) return false;
    _active = true;
    _kind = GestureKind.none;
    _origin = p;
    _stage = stage;
    _baseSeconds = currentSeconds;
    _durationSeconds = durationSeconds <= 0 ? 0 : durationSeconds;
    _baseLevel = 0;
    _pendingBrightness = brightness;
    _pendingVolume = volume;
    return true;
  }

  double _pendingBrightness = 1;
  double _pendingVolume = 1;

  /// 移动。返回 null 表示方向仍未明确（不显示 HUD）。
  GestureFrame? update(Offset p, {required bool multPointer}) {
    if (!_active) return null;
    if (multPointer) return null; // 多指不累加
    final double dx = p.dx - _origin.dx;
    final double dy = p.dy - _origin.dy;

    if (_kind == GestureKind.none) {
      final bool horizontal = dx.abs() >= deadZoneDp && dx.abs() > dy.abs() * dominance;
      final bool vertical = dy.abs() >= deadZoneDp && dy.abs() > dx.abs() * dominance;
      if (!horizontal && !vertical) return null;
      if (horizontal) {
        _kind = GestureKind.seek;
      } else {
        final bool leftHalf = _origin.dx < _stage.width / 2;
        _kind = leftHalf ? GestureKind.brightness : GestureKind.volume;
        _baseLevel = _kind == GestureKind.brightness ? _pendingBrightness : _pendingVolume;
      }
    }

    switch (_kind) {
      case GestureKind.seek:
        final double raw = _baseSeconds + dx * seekSecondsPerDp;
        final double target =
            _durationSeconds <= 0 ? 0 : raw.clamp(0.0, _durationSeconds).toDouble();
        return GestureFrame(
          kind: GestureKind.seek,
          targetSeconds: target,
          deltaSeconds: target - _baseSeconds,
        );
      case GestureKind.brightness:
        final double v = (_baseLevel - dy * levelPerDp).clamp(0.0, 1.0).toDouble();
        return GestureFrame(kind: GestureKind.brightness, level: v);
      case GestureKind.volume:
        final double v = (_baseLevel - dy * levelPerDp).clamp(0.0, 1.0).toDouble();
        return GestureFrame(kind: GestureKind.volume, level: v, muted: v <= 0.001);
      case GestureKind.none:
        return null;
    }
  }

  /// 松手。返回最终帧（供调用方落盘数值），并释放状态。
  GestureFrame? end(Offset p, {required bool multPointer}) {
    final GestureFrame? frame = update(p, multPointer: multPointer);
    _release();
    return frame;
  }

  /// 取消 / 系统中断。
  void cancel() => _release();

  void _release() {
    _active = false;
    _kind = GestureKind.none;
    _baseSeconds = 0;
    _baseLevel = 0;
  }

  /// 供 HUD 排版使用：把 0..1 映射到像素高度。
  static double levelToPx(double level, double trackPx) =>
      level.clamp(0.0, 1.0) * math.max(0, trackPx);
}

/// A5-R5：Seek HUD 只显示相对变化量。
/// 规则：正数带 `+`，负数带 `−`（U+2212，避免与连字符混淆），
/// 格式 MM:SS，达到 1 小时才用 H:MM:SS。
String formatSignedDelta(double seconds) {
  final bool neg = seconds < 0;
  final int total = seconds.abs().round();
  final String sign = neg ? '\u2212' : '+';
  final int h = total ~/ 3600;
  final int m = (total % 3600) ~/ 60;
  final int s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) return '$sign$h:${two(m)}:${two(s)}';
  return '$sign${two(m)}:${two(s)}';
}

/// 通用时钟：MM:SS / H:MM:SS（用于时间轴两端，不带符号）。
String formatClock(double seconds) {
  final int total = seconds < 0 ? 0 : seconds.round();
  final int h = total ~/ 3600;
  final int m = (total % 3600) ~/ 60;
  final int s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(s)}';
  return '${two(m)}:${two(s)}';
}