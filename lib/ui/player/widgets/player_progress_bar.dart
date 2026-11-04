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
    final total = widget.duration.inMilliseconds <= 0
        ? 1
        : widget.duration.inMilliseconds;
    final value = _drag ??
        (widget.position.inMilliseconds / total).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: const Color(0xFFFFFFFF),
        inactiveTrackColor: const Color(0x3DFFFFFF),
        secondaryActiveTrackColor: const Color(0x8AFFFFFF),
        thumbColor: const Color(0xFFFFFFFF),
        overlayColor: const Color(0x33FFFFFF),
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: _drag == null ? 5 : 8,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        trackShape: const _BufferedTrackShape(),
        // M3 Expressive：滑块轨道两端圆头
        padding: const EdgeInsets.symmetric(horizontal: 2),
      ),
      child: Slider(
        value: value.toDouble(),
        secondaryTrackValue: widget.buffer.clamp(0.0, 1.0),
        onChangeStart: (v) => setState(() => _drag = v),
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) {
          widget.onSeek(Duration(milliseconds: (v * total).round()));
          setState(() => _drag = null);
        },
        activeColor: scheme.onPrimary,
        inactiveColor: const Color(0x3DFFFFFF),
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
