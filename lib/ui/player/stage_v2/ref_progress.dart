import 'dart:async';

import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring.dart';
import 'package:material_ui/material_ui.dart';

import 'ref_palette.dart';

/// 参考播放器的时间轴。
///
/// 视觉（对齐 `ref_016.png` 量到的比例）：
/// - 轨道高 3dp、两端圆角，未播放部分是 22% 白；
/// - 已播放部分是 [PlayerPalette] 的 primary→tertiary 渐变（M3 Expressive）；
/// - 命中高度 28dp，不改动视觉高度。
///
/// 交互（取 Bunpod `PlayerProgress` 的机制，但不搬它的视觉）：
/// - **grab 弹簧**：按下/拖动时 `grab` 由 [ExpressiveSprings.press] 弹到 1，
///   轨道 3dp → 6dp、拇指弹出；松手弹回。Bunpod 用同一根弹簧把波幅从 3 压到 0，
///   MAZHA 这里本来就画平条（参考帧是平的、且不允许波浪干扰定位），所以只借
///   "抓紧变粗"这一半，视觉仍与参考一致。
/// - **触觉分级**：跨 10% 刻度 `select()`，两端 `settle()`，与 Bunpod 的
///   selection/rigid 两档对应。
/// - 拖动期间 `onDraggingChanged(true)`，外层据此暂停自动隐藏。
class RefProgressBar extends StatefulWidget {
  const RefProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.palette,
    required this.onSeek,
    this.onDraggingChanged,
    this.onPreviewChanged,
    this.enabled = true,
    this.preview,
    this.buffered = Duration.zero,
  });

  final Duration position;
  final Duration duration;
  final PlayerPalette palette;

  /// 松手时调用，参数是目标位置。
  final ValueChanged<Duration> onSeek;

  /// 拖动开始/结束（P8.5 §3.4：拖动期间暂停自动隐藏倒计时）。
  final ValueChanged<bool>? onDraggingChanged;

  /// 拖动位置变化（P9.1-C：外层据此去取该时间点的预览帧）。
  final ValueChanged<Duration?>? onPreviewChanged;
  final bool enabled;

  /// 拖动中的位置（由外层维护，可为 null）。
  final Duration? preview;

  /// 已缓冲到的位置（`PlayerSnapshot.bufferedPosition`，真实数据）。
  ///
  /// P5-3-4-α-UI §5.7：缓冲段必须与已播放段可区分 —— 这里画成
  /// 比空闲轨道更亮、比已播放渐变更暗的一段，三者层次固定。
  final Duration buffered;

  @override
  State<RefProgressBar> createState() => _RefProgressBarState();
}

class _RefProgressBarState extends State<RefProgressBar> {
  bool _dragging = false;
  Duration? _localPreview;
  int _lastTick = -1;

  double get _totalMs =>
      widget.duration.inMilliseconds <= 0 ? 0 : widget.duration.inMilliseconds.toDouble();

  double _fractionOf(Duration d) {
    if (_totalMs <= 0) {
      return 0;
    }
    return (d.inMilliseconds / _totalMs).clamp(0.0, 1.0);
  }

  Duration _durationAt(double dx, double width) {
    if (_totalMs <= 0 || width <= 0) {
      return Duration.zero;
    }
    final double f = (dx / width).clamp(0.0, 1.0);
    return Duration(milliseconds: (f * _totalMs).round());
  }

  /// 触觉唯一出口：跨 10% 刻度 —— 两端收束用 `snap`，刻度内用 `selection`。
  ///
  /// P5-2 收口：原来两处分别直接调 snaps / selections 两个捷径（返回的 Future 被丢弃、
  /// 且禁用态照样发）。现在只在这里发一次、显式 unawaited，禁用时不发。
  void _hapticFor(double fraction) {
    if (!widget.enabled) {
      return;
    }
    final int tick = (fraction * 10).floor();
    if (tick == _lastTick) {
      return;
    }
    _lastTick = tick;
    final bool edge = tick <= 0 || tick >= 10;
    unawaited(
      ExpressiveHaptics.play(
        edge ? ExpressiveHapticLevel.snap : ExpressiveHapticLevel.selection,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Duration shown = _localPreview ?? widget.preview ?? widget.position;
    final double fraction = _fractionOf(shown);
    final double bufferedFraction = _fractionOf(widget.buffered);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: widget.enabled
              ? (DragStartDetails d) {
                  final Duration at = _durationAt(d.localPosition.dx, width);
                  setState(() {
                    _dragging = true;
                    _localPreview = at;
                  });
                  _hapticFor(_fractionOf(at));
                  widget.onDraggingChanged?.call(true);
                  widget.onPreviewChanged?.call(at);
                }
              : null,
          onHorizontalDragUpdate: widget.enabled
              ? (DragUpdateDetails d) {
                  final Duration at = _durationAt(d.localPosition.dx, width);
                  setState(() {
                    _localPreview = at;
                  });
                  _hapticFor(_fractionOf(at));
                  widget.onPreviewChanged?.call(at);
                }
              : null,
          onHorizontalDragEnd: widget.enabled
              ? (DragEndDetails _) {
                  final Duration? target = _localPreview;
                  setState(() {
                    _dragging = false;
                    _localPreview = null;
                  });
                  widget.onDraggingChanged?.call(false);
                  widget.onPreviewChanged?.call(null);
                  if (target != null) {
                    widget.onSeek(target);
                  }
                  _lastTick = -1;
                }
              : null,
          onTapDown: widget.enabled
              ? (TapDownDetails d) {
                  final Duration at = _durationAt(d.localPosition.dx, width);
                  _hapticFor(_fractionOf(at));
                  widget.onSeek(at);
                  _lastTick = -1;
                }
              : null,
          child: SizedBox(
            height: 28,
            child: Center(
              child: ExpressiveSpringValue(
                value: _dragging ? 1 : 0,
                animateWhen: widget.enabled,
                builder: (BuildContext context, double grab) {
                  return SizedBox(
                    height: 14,
                    child: CustomPaint(
                      size: Size(width, 14),
                      painter: _BarPainter(
                        fraction: fraction,
                        bufferedFraction: bufferedFraction,
                        palette: widget.palette,
                        grab: grab.clamp(0.0, 1.0),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.fraction,
    required this.bufferedFraction,
    required this.palette,
    required this.grab,
  });

  final double fraction;

  /// 已缓冲比例：画在空闲轨道之上、已播放渐变之下。
  final double bufferedFraction;
  final PlayerPalette palette;

  /// 0 = 静止细条，1 = 抓紧加粗（弹簧驱动）。
  final double grab;

  static const double _trackHeight = 3;
  static const double _grabTrackHeight = 6;
  static const double _thumbRadius = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final double cy = size.height / 2;
    final double w = size.width;
    final double h = _trackHeight + (_grabTrackHeight - _trackHeight) * grab;
    final double r = h / 2;
    final Rect track = Rect.fromLTWH(0, cy - r, w, h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, Radius.circular(r)),
      Paint()..color = const Color(0x38FFFFFF),
    );

    final double fw = (w * fraction).clamp(0.0, w);
    // 缓冲段：只在「缓冲比已播放更远」时画，且永远不超过命中宽度。
    final double bw = (w * bufferedFraction).clamp(0.0, w);
    if (bw > fw + 0.5) {
      final Rect buffered = Rect.fromLTWH(fw, cy - r, bw - fw, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(buffered, Radius.circular(r)),
        Paint()..color = const Color(0x5CFFFFFF),
      );
    }
    if (fw > 0.5) {
      final Rect active = Rect.fromLTWH(0, cy - r, fw, h);
      final Paint paint = Paint()
        ..shader = LinearGradient(colors: <Color>[palette.primary, palette.tertiary])
            .createShader(Rect.fromLTWH(0, 0, w, h));
      canvas.drawRRect(RRect.fromRectAndRadius(active, Radius.circular(r)), paint);
    }

    // 拇指随 grab 弹入，静止时不出现（参考帧里静止看不到指示器）。
    if (grab > 0.02) {
      final Offset c = Offset(fw, cy);
      final double scale = grab.clamp(0.0, 1.0);
      canvas.drawCircle(c, (_thumbRadius + 2) * scale, Paint()..color = const Color(0x66000000));
      canvas.drawCircle(c, _thumbRadius * scale, Paint()..color = palette.primary);
      canvas.drawCircle(c, (_thumbRadius - 3) * scale, Paint()..color = palette.onPrimary);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction ||
      old.bufferedFraction != bufferedFraction ||
      old.grab != grab ||
      old.palette.primary != palette.primary ||
      old.palette.tertiary != palette.tertiary;
}
