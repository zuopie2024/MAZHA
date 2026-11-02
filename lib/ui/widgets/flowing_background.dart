import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/common/tilt_sensor.dart';

/// 陀螺仪式流动背景（ImageToolbox「设置 → 帮助和提示」那种质感）：
///
/// - 几团柔光在底色上缓慢漂移；
/// - **倾斜手机**会让光团的流动方向跟着偏（陀螺仪 + 加速度计，低通滤波 + 阻尼回中）；
/// - [breathing] 打开时再做 6s 一次的呼吸（缩放 + 加光），对应「捐赠」卡片。
///
/// 传感器读不到时（模拟器/异常）自动退化成纯时间驱动，不影响观感。
class FlowingBackground extends StatefulWidget {
  const FlowingBackground({
    super.key,
    required this.child,
    this.breathing = false,
    this.colors,
    this.radius = 24,
    this.padding = EdgeInsets.zero,
    this.tiltStrength = 0.55,
  });

  final Widget child;
  final bool breathing;
  final List<Color>? colors;
  final double radius;
  final EdgeInsets padding;

  /// 倾斜对流动的影响强度（0 = 忽略陀螺仪）
  final double tiltStrength;

  @override
  State<FlowingBackground> createState() => _FlowingBackgroundState();
}

class _FlowingBackgroundState extends State<FlowingBackground>
    with TickerProviderStateMixin {
  late final AnimationController _flow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  )..repeat();
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  StreamSubscription<({double dx, double dy})>? _tilt;

  double _targetX = 0;
  double _targetY = 0;
  double _tiltX = 0;
  double _tiltY = 0;
  Timer? _damp;

  @override
  void initState() {
    super.initState();
    if (widget.breathing) {
      _breath.repeat(reverse: true);
    }
    _listenSensors();
    // 60fps 阻尼积分：慢慢靠拢目标，目标自身衰减 → 甩一下会缓缓滑过去再停住
    _damp = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted) {
        return;
      }
      _targetX *= 0.94;
      _targetY *= 0.94;
      final nextX = _tiltX + (_targetX - _tiltX) * 0.12;
      final nextY = _tiltY + (_targetY - _tiltY) * 0.12;
      if ((nextX - _tiltX).abs() < 0.0004 &&
          (nextY - _tiltY).abs() < 0.0004) {
        return;
      }
      setState(() {
        _tiltX = nextX;
        _tiltY = nextY;
      });
    });
  }

  void _listenSensors() {
    try {
      _tilt = tiltStream().listen(
        (value) {
          // 倾斜量累加到目标：由阻尼器缓慢靠拢，形成「甩一下滑过去再停」的手感
          _targetX = (_targetX * 0.7 + value.dx * 0.9).clamp(-1.0, 1.0);
          _targetY = (_targetY * 0.7 + value.dy * 0.9).clamp(-1.0, 1.0);
        },
        onError: (_) {},
      );
    } on Object {
      // 没有传感器就只走时间动画
    }
  }

  @override
  void didUpdateWidget(covariant FlowingBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.breathing && !_breath.isAnimating) {
      _breath.repeat(reverse: true);
    } else if (!widget.breathing && _breath.isAnimating) {
      _breath.stop();
    }
  }

  @override
  void dispose() {
    _tilt?.cancel();
    _damp?.cancel();
    _flow.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors =
        widget.colors ??
        [scheme.primary, scheme.tertiary, scheme.secondary, scheme.primary];
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: AnimatedBuilder(
        animation: Listenable.merge([_flow, _breath]),
        builder: (context, child) {
          final breath = widget.breathing
              ? Curves.easeInOut.transform(_breath.value)
              : 0.0;
          return Transform.scale(
            scale: 1 + breath * 0.012,
            child: CustomPaint(
              painter: _FlowingPainter(
                t: _flow.value,
                colors: colors,
                brightness: breath,
                dark: scheme.brightness == Brightness.dark,
                tiltX: _tiltX * widget.tiltStrength,
                tiltY: _tiltY * widget.tiltStrength,
              ),
              child: Padding(padding: widget.padding, child: child),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _FlowingPainter extends CustomPainter {
  _FlowingPainter({
    required this.t,
    required this.colors,
    required this.brightness,
    required this.dark,
    required this.tiltX,
    required this.tiltY,
  });

  final double t;
  final List<Color> colors;
  final double brightness;
  final bool dark;
  final double tiltX;
  final double tiltY;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final base = Color.lerp(
      colors.first,
      dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
      dark ? 0.80 : 0.88,
    )!;
    canvas.drawRect(rect, Paint()..color = base);

    final radius = size.longestSide * 0.72;
    for (var i = 0; i < colors.length; i++) {
      final phase = t * 2 * math.pi + i * (math.pi / 2.2);
      final cx =
          size.width * (0.5 + 0.32 * math.cos(phase * (0.6 + i * 0.12))) +
          tiltX * size.width * 0.16 * (1 + i * 0.08);
      final cy =
          size.height * (0.5 + 0.28 * math.sin(phase * (0.5 + i * 0.16))) +
          tiltY * size.height * 0.12 * (1 + i * 0.06);
      final scale = 0.92 + 0.16 * math.sin(phase * 1.3) + brightness * 0.05;
      final color = colors[i].withValues(
        alpha: (dark ? 0.30 : 0.20) + brightness * 0.04,
      );
      final shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0)],
      ).createShader(
        Rect.fromCircle(center: Offset(cx, cy), radius: radius * scale),
      );
      canvas.drawCircle(Offset(cx, cy), radius * scale, Paint()..shader = shader);
    }

    if (brightness > 0) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = colors.first.withValues(alpha: 0.05 * brightness)
          ..blendMode = BlendMode.plus,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowingPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.brightness != brightness ||
      oldDelegate.colors != colors ||
      oldDelegate.dark != dark ||
      oldDelegate.tiltX != tiltX ||
      oldDelegate.tiltY != tiltY;
}
