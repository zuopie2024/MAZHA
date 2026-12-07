import 'package:flutter/widgets.dart';

import 'ref_palette.dart';

/// 参考播放器的时间轴。
///
/// 视觉（对齐 `ref_016.png` 量到的比例）：
/// - 轨道高 3dp、两端圆角，未播放部分是 22% 白；
/// - 已播放部分是 [PlayerPalette] 的 primary→tertiary 渐变（M3 Expressive）；
/// - 拖动时指示器 12dp，平时隐藏（参考帧里静止时看不到指示器）；
/// - 命中高度 28dp，不改动视觉高度。
class RefProgressBar extends StatefulWidget {
  const RefProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.palette,
    required this.onSeek,
    this.onDraggingChanged,
    this.enabled = true,
    this.preview,
  });

  final Duration position;
  final Duration duration;
  final PlayerPalette palette;

  /// 松手时调用，参数是目标位置。
  final ValueChanged<Duration> onSeek;

  /// 拖动开始/结束（P8.5 §3.4：拖动期间暂停自动隐藏倒计时）。
  final ValueChanged<bool>? onDraggingChanged;
  final bool enabled;

  /// 拖动中的位置（由外层维护，可为 null）。
  final Duration? preview;

  @override
  State<RefProgressBar> createState() => _RefProgressBarState();
}

class _RefProgressBarState extends State<RefProgressBar> {
  bool _dragging = false;
  Duration? _localPreview;

  double get _totalMs => widget.duration.inMilliseconds <= 0
      ? 0
      : widget.duration.inMilliseconds.toDouble();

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

  @override
  Widget build(BuildContext context) {
    final Duration shown = _localPreview ?? widget.preview ?? widget.position;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: widget.enabled
              ? (DragStartDetails d) {
                  setState(() {
                    _dragging = true;
                    _localPreview = _durationAt(d.localPosition.dx, width);
                  });
                  widget.onDraggingChanged?.call(true);
                }
              : null,
          onHorizontalDragUpdate: widget.enabled
              ? (DragUpdateDetails d) {
                  setState(() {
                    _localPreview = _durationAt(d.localPosition.dx, width);
                  });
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
                  if (target != null) {
                    widget.onSeek(target);
                  }
                }
              : null,
          onTapDown: widget.enabled
              ? (TapDownDetails d) {
                  widget.onSeek(_durationAt(d.localPosition.dx, width));
                }
              : null,
          child: SizedBox(
            height: 28,
            child: Center(
              child: SizedBox(
                height: 14,
                child: CustomPaint(
                  size: Size(width, 14),
                  painter: _BarPainter(
                    fraction: _fractionOf(shown),
                    palette: widget.palette,
                    showThumb: _dragging,
                  ),
                ),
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
    required this.palette,
    required this.showThumb,
  });

  final double fraction;
  final PlayerPalette palette;
  final bool showThumb;

  static const double _trackHeight = 3;
  static const double _thumbRadius = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final double cy = size.height / 2;
    final double w = size.width;
    final double r = _trackHeight / 2;
    final Rect track = Rect.fromLTWH(0, cy - r, w, _trackHeight);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, const Radius.circular(2)),
      Paint()..color = const Color(0x38FFFFFF),
    );

    final double fw = (w * fraction).clamp(0.0, w);
    if (fw > 0.5) {
      final Rect active = Rect.fromLTWH(0, cy - r, fw, _trackHeight);
      final Paint paint = Paint()
        ..shader = LinearGradient(
          colors: <Color>[palette.primary, palette.tertiary],
        ).createShader(Rect.fromLTWH(0, 0, w, _trackHeight));
      canvas.drawRRect(
        RRect.fromRectAndRadius(active, const Radius.circular(2)),
        paint,
      );
    }

    if (showThumb) {
      final Offset c = Offset(fw, cy);
      canvas.drawCircle(
        c,
        _thumbRadius + 2,
        Paint()..color = const Color(0x66000000),
      );
      canvas.drawCircle(c, _thumbRadius, Paint()..color = palette.primary);
      canvas.drawCircle(
        c,
        _thumbRadius - 3,
        Paint()..color = palette.onPrimary,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction ||
      old.showThumb != showThumb ||
      old.palette.primary != palette.primary ||
      old.palette.tertiary != palette.tertiary;
}
