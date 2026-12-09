import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_wavy_progress_indicator/material_wavy_progress_indicator.dart'
    show WavyLinearProgressIndicator;

/// 波浪进度 —— **直接使用 Bunpod vendor 的 `WavyLinearProgressIndicator`**
/// （`third_party/bunpod/material_wavy_progress_indicator`）。
///
/// 参数沿用 Bunpod 播放器里的取值方式：手指按下/拖动时 `grab` 从 0 → 1，
/// 线宽 4 → 6、**波幅 3 → 0**。波幅归零保证拖动定位时不会因为波形起伏而
/// 看不清落点；松开后波幅弹回，恢复"还在播放"的活感。
class ExpressiveWavyProgress extends StatelessWidget {
  const ExpressiveWavyProgress({
    super.key,
    this.value,
    this.grab = 0,
    this.color,
    this.trackColor,
    this.semanticsLabel,
    this.strokeWidth = 4,
    this.wavelength = 40,
    this.waveSpeed = 40,
  });

  /// null = 不确定进度（持续流动）。
  final double? value;

  /// 0 = 常态（有波浪），1 = 抓紧（平直）。
  final double grab;

  final Color? color;
  final Color? trackColor;
  final String? semanticsLabel;
  final double strokeWidth;
  final double wavelength;
  final double waveSpeed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double g = grab.clamp(0.0, 1.0);
    final bool reduce = ExpressiveMotionReduce.of(context);
    return WavyLinearProgressIndicator(
      value: value,
      color: color ?? cs.primary,
      trackColor: trackColor ?? cs.onSurface.withValues(alpha: 0.14),
      stopIndicatorColor: color ?? cs.primary,
      strokeWidth: strokeWidth + 2 * g,
      stopIndicatorWidth: strokeWidth + 2 * g,
      // 波幅随抓紧程度收敛到 0：拖动时是平直的，松手才起伏。
      amplitude: reduce ? 0 : 3 * (1 - g),
      wavelength: wavelength,
      waveSpeed: reduce ? 0 : waveSpeed,
      semanticsLabel: semanticsLabel,
    );
  }
}

/// 平直细进度条：与播放器参考图一致的形态，供非播放器页面复用。
///
/// `value == null` 表示**不确定时长**（顶部细进度条那种滚动条纹）；
/// 有真实进度时必须传真实值，不允许拿常量假装百分比。
class ExpressiveLinearProgress extends StatelessWidget {
  const ExpressiveLinearProgress({
    super.key,
    required this.value,
    this.height = 3,
    this.color,
    this.trackColor,
  });

  /// 0..1 的确定进度；null = 不确定进度。
  final double? value;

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
          value: value?.clamp(0.0, 1.0),
          backgroundColor: trackColor ?? cs.surfaceContainerHighest,
          color: color ?? cs.primary,
          minHeight: height,
          // 不确定进度是"状态反馈"本身，Reduced Motion 下保留（不是装饰动效）。
          semanticsLabel: value == null ? '处理中' : null,
        ),
      ),
    );
  }
}
