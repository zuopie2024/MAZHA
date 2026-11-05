part of '../player_view.dart';

/// B 态（折叠横屏）时间轴：已播 / 已缓冲 / 拖动预览，全部来自真实快照。
///
/// 与旧的 `_M3ProgressBar`（Material Slider 换皮）的区别：
/// - 轨道自绘，能同时画「已缓冲」和「拖动头部」两种量，不会出现
///   `secondaryTrackValue` 在 buffer < progress 时的反向绘制问题；
/// - 拖动时**不直接 seek**，先回调 [onPreview] 让上层出预览，松手才 [onCommit]；
/// - 零时长/缓冲越界在这里再做一次 clamp（快照层已经 clamp 过，这里是双保险）。
class PlayerTimeline extends StatefulWidget {
  const PlayerTimeline({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.preview,
    required this.onPreview,
    required this.onCommit,
    this.enabled = true,
  });

  /// 当前播放位置（拖动中由上层用 preview 覆盖）。
  final Duration position;

  final Duration duration;

  /// 已缓冲比例 0..1（真实 `bufferedPosition / duration`）。
  final double buffered;

  /// 拖动预览位置；非空表示正在拖动。
  final Duration? preview;

  /// 拖动中回调（用于上层显示预览），可为空。
  final ValueChanged<Duration>? onPreview;

  /// 松手提交（真实 seek）。
  final ValueChanged<Duration> onCommit;

  final bool enabled;

  @override
  State<PlayerTimeline> createState() => _PlayerTimelineState();
}

class _PlayerTimelineState extends State<PlayerTimeline> {
  double? _dragFraction;
  bool _bubbleVisible = false;

  /// 点按提交后气泡的收尾定时器：点按没有 drag end 回调，必须自己收。
  Timer? _bubbleTimer;

  @override
  void dispose() {
    _bubbleTimer?.cancel();
    super.dispose();
  }

  bool get _hasDuration => widget.duration.inMilliseconds > 0;

  double get _playedFraction {
    if (!_hasDuration) {
      return 0;
    }
    final Duration shown = widget.preview ?? widget.position;
    final double f = shown.inMilliseconds / widget.duration.inMilliseconds;
    return f.clamp(0.0, 1.0);
  }

  double get _bufferedFraction {
    if (!_hasDuration) {
      return 0;
    }
    final double f = widget.buffered;
    // buffer 不能超过 1，也不能低于已播（视觉上缓冲总是覆盖已播段）。
    return f.clamp(_playedFraction, 1.0);
  }

  Duration _durationAt(double fraction) {
    if (!_hasDuration) {
      return Duration.zero;
    }
    final int ms =
        (widget.duration.inMilliseconds * fraction.clamp(0.0, 1.0)).round();
    return Duration(milliseconds: ms);
  }

  double _fractionAt(double dx, double width) {
    if (width <= 0) {
      return 0;
    }
    return (dx / width).clamp(0.0, 1.0);
  }

  void _update(double dx, double width, {required bool commit}) {
    if (!widget.enabled || !_hasDuration) {
      return;
    }
    final double f = _fractionAt(dx, width);
    setState(() {
      _dragFraction = f;
      _bubbleVisible = true;
    });
    final Duration target = _durationAt(f);
    if (commit) {
      widget.onCommit(target);
      // 点按提交后给一次短反馈再把气泡收掉，避免气泡一直挂在画面上。
      _bubbleTimer?.cancel();
      _bubbleTimer = Timer(const Duration(milliseconds: 600), () {
        if (mounted) {
          _end();
        }
      });
    } else {
      widget.onPreview?.call(target);
    }
  }

  void _end() {
    setState(() {
      _dragFraction = null;
      _bubbleVisible = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final double shown = _dragFraction ?? _playedFraction;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _update(d.localPosition.dx, width, commit: true),
          onHorizontalDragStart: (d) => _update(d.localPosition.dx, width, commit: false),
          onHorizontalDragUpdate: (d) => _update(d.localPosition.dx, width, commit: false),
          onHorizontalDragEnd: (_) {
            final double? f = _dragFraction;
            if (f != null) {
              widget.onCommit(_durationAt(f));
            }
            _end();
          },
          onHorizontalDragCancel: _end,
          child: SizedBox(
            height: PlayerMetrics.timelineHeight,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: <Widget>[
                CustomPaint(
                  size: Size(width, PlayerMetrics.timelineHeight),
                  painter: _PlayerTimelinePainter(
                    played: shown,
                    buffered: _bufferedFraction,
                    tokens: tokens,
                    enabled: widget.enabled,
                  ),
                ),
                if (_bubbleVisible)
                  Positioned(
                    left: (shown * width - 46).clamp(0.0, width - 92),
                    top: -22,
                    child: _TimelineBubble(
                      label: _formatDuration(_durationAt(shown)),
                      tokens: tokens,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 拖动时间气泡（真实预览时间，不是装饰）。
class _TimelineBubble extends StatelessWidget {
  const _TimelineBubble({required this.label, required this.tokens});

  final String label;
  final PlayerTokens tokens;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 92,
        height: 30,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: tokens.panelSurfaceStrong,
          shape: AppShape.all(10),
        ),
        child: Text(
          label,
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: tokens.onPanel),
        ),
      ),
    );
  }
}

/// 自绘轨道：底色 → 缓冲 → 已播 → 头部光环。
class _PlayerTimelinePainter extends CustomPainter {
  _PlayerTimelinePainter({
    required this.played,
    required this.buffered,
    required this.tokens,
    required this.enabled,
  });

  final double played;
  final double buffered;
  final PlayerTokens tokens;
  final bool enabled;

  static const double _trackY = PlayerMetrics.timelineHeight / 2;
  static const double _thickness = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    if (w <= 0) {
      return;
    }
    final double head = played.clamp(0.0, 1.0) * w;

    final Paint base = Paint()
      ..color = tokens.track
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _thickness;
    canvas.drawLine(const Offset(0, _trackY), Offset(w, _trackY), base);

    if (buffered > 0) {
      final Paint buffer = Paint()
        ..color = tokens.trackBuffered
        ..strokeCap = StrokeCap.round
        ..strokeWidth = _thickness;
      canvas.drawLine(
        const Offset(0, _trackY),
        Offset(buffered.clamp(0.0, 1.0) * w, _trackY),
        buffer,
      );
    }

    if (head > 0) {
      final Paint progress = Paint()
        ..color = enabled ? tokens.trackActive : tokens.onMediaMuted
        ..strokeCap = StrokeCap.round
        ..strokeWidth = _thickness;
      canvas.drawLine(const Offset(0, _trackY), Offset(head, _trackY), progress);
    }

    // 头部：光晕 + 实心点，拖动时更大（体现「抓住了」）。
    final Color accent = enabled ? tokens.accent : tokens.onMediaMuted;
    canvas.drawCircle(
      Offset(head, _trackY),
      12,
      Paint()..color = accent.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      Offset(head, _trackY),
      6,
      Paint()..color = tokens.canvas,
    );
    canvas.drawCircle(
      Offset(head, _trackY),
      4.2,
      Paint()..color = accent,
    );
  }

  @override
  bool shouldRepaint(covariant _PlayerTimelinePainter old) =>
      old.played != played ||
      old.buffered != buffered ||
      old.enabled != enabled ||
      old.tokens.trackActive != tokens.trackActive;
}
