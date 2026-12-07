import 'dart:math' as math;

import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

/// 波浪进度（Material Wavy Progress 机制）。
///
/// 只用于"等待型"进度（下载、同步、载入），**播放器进度条不使用它** ——
/// 播放器必须保持参考图里的平直细条。
class ExpressiveWavyProgress extends StatefulWidget {
  const ExpressiveWavyProgress({
    super.key,
    this.value,
    this.height = 10,
    this.color,
    this.trackColor,
  });

  /// null = 不确定进度（波浪持续流动）。
  final double? value;
  final double height;
  final Color? color;
  final Color? trackColor;

  @override
  State<ExpressiveWavyProgress> createState() => _ExpressiveWavyProgressState();
}

class _ExpressiveWavyProgressState extends State<ExpressiveWavyProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color color = widget.color ?? cs.primary;
    final Color track = widget.trackColor ?? cs.surfaceContainerHighest;
    final bool animate = !ExpressiveMotionReduce.of(context);

    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (BuildContext context, Widget? child) {
          return CustomPaint(
            painter: _WavyProgressPainter(
              value: widget.value,
              phase: animate ? _ctrl.value : 0,
              color: color,
              trackColor: track,
            ),
          );
        },
      ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  _WavyProgressPainter({
    required this.value,
    required this.phase,
    required this.color,
    required this.trackColor,
  });

  final double? value;
  final double phase;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double amplitude = math.min(size.height / 2 - 1, 4);
    final double midY = size.height / 2;
    final double wavelength = math.max(24.0, size.width / 6);

    Path wave(double fromX, double toX) {
      final Path p = Path()..moveTo(fromX, midY);
      for (double x = fromX; x <= toX; x += 2) {
        final double y =
            midY + amplitude * math.sin((x / wavelength) * 2 * math.pi + phase * 2 * math.pi);
        p.lineTo(x, y);
      }
      return p;
    }

    final Paint trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(wave(0, size.width), trackPaint);

    final double ratio = value?.clamp(0.0, 1.0) ??
        (0.25 + 0.1 * math.sin(phase * 2 * math.pi));
    final double endX = size.width * ratio;
    final Paint progressPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(wave(0, endX), progressPaint);
  }

  @override
  bool shouldRepaint(_WavyProgressPainter old) =>
      old.value != value || old.phase != phase || old.color != color;
}

/// 平直细进度条：与播放器参考图一致的形态，供非播放器页面复用。
class ExpressiveLinearProgress extends StatelessWidget {
  const ExpressiveLinearProgress({
    super.key,
    required this.value,
    this.height = 3,
    this.color,
    this.trackColor,
  });

  final double value;
  final double height;
  final Color? color;
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: LinearProgressIndicator(
          value: value.clamp(0.0, 1.0),
          backgroundColor: trackColor ?? cs.surfaceContainerHighest,
          color: color ?? cs.primary,
          minHeight: height,
        ),
      ),
    );
  }
}
