part of '../player_view.dart';

class _M3ProgressBar extends StatefulWidget {
  const _M3ProgressBar({
    required this.position,
    required this.duration,
    required this.buffer,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;
  final double buffer;
  final ValueChanged<Duration> onSeek;

  @override
  State<_M3ProgressBar> createState() => _M3ProgressBarState();
}

class _M3ProgressBarState extends State<_M3ProgressBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    // 零时长 / 首帧未解析：进度必须是 0，不能拿 1ms 当分母把滑块顶到最右。
    final int total = widget.duration.inMilliseconds;
    final bool hasDuration = total > 0;
    final double progress = hasDuration
        ? (widget.position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
    final double value = (_drag ?? progress).clamp(0.0, 1.0);
    // 缓冲只在「真实超过当前进度」时才有意义：向后 seek 到未缓冲区间时
    // secondary 会落在 thumb 左侧，Slider 会反向绘制一段假缓冲。
    final double buffered = hasDuration ? widget.buffer.clamp(0.0, 1.0) : 0.0;
    final double? secondary = buffered > value ? buffered : null;
    final tokens = PlayerTokens.of(context);
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        // 已播放：主题强调色；已缓冲：中性半透明白；未播放：中性弱轨道。
        activeTrackColor: tokens.trackActive,
        inactiveTrackColor: tokens.track,
        secondaryActiveTrackColor: tokens.trackBuffered,
        thumbColor: tokens.onMedia,
        overlayColor: tokens.trackActive.withValues(alpha: 0.24),
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: _drag == null ? 5 : 8,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        trackShape: const _BufferedTrackShape(),
        // M3 Expressive：滑块轨道两端圆头
        padding: const EdgeInsets.symmetric(horizontal: 2),
      ),
      child: Slider(
        value: value,
        secondaryTrackValue: secondary,
        onChangeStart: (v) => setState(() => _drag = v),
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) {
          setState(() => _drag = null);
          // 时长未知时不做 seek：没有分母就没有可信目标位置。
          if (!hasDuration) {
            return;
          }
          widget.onSeek(Duration(milliseconds: (v * total).round()));
        },
        activeColor: tokens.trackActive,
        inactiveColor: tokens.track,
      ),
    );
  }
}

/// 让 Slider 画出「已加载」与「未加载」两段轨道。
class _BufferedTrackShape extends RoundedRectSliderTrackShape {
  const _BufferedTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = true,
    double additionalActiveTrackHeight = 3,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
  }
}
