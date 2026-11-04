import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:m3_catvod/dev/player_proto/proto_tokens.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 时间轴：已播放 / 已缓冲 / 拖动预览 三层，全部来自播放器真实状态（原型用模拟值）。
class ProtoTimeline extends StatefulWidget {
  const ProtoTimeline({
    super.key,
    required this.position,
    required this.buffered,
    required this.duration,
    required this.onSeekPreview,
    required this.onSeekEnd,
    this.chapters = const <double>[],
    this.accent = PlayerTokens.silver,
  });

  final Duration position;
  final Duration buffered;
  final Duration duration;
  final ValueChanged<Duration> onSeekPreview;
  final ValueChanged<Duration> onSeekEnd;
  final List<double> chapters;
  final Color accent;

  @override
  State<ProtoTimeline> createState() => _ProtoTimelineState();
}

class _ProtoTimelineState extends State<ProtoTimeline> {
  double? _dragFraction;

  double get _total => math.max(1, widget.duration.inMilliseconds).toDouble();

  void _update(Offset local, double width, {required bool commit}) {
    final fraction = (local.dx / width).clamp(0.0, 1.0);
    final target = Duration(milliseconds: (fraction * _total).round());
    setState(() => _dragFraction = fraction);
    widget.onSeekPreview(target);
    if (commit) {
      widget.onSeekEnd(target);
      setState(() => _dragFraction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double played = widget.position.inMilliseconds / _total;
    final double buffered = widget.buffered.inMilliseconds / _total;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _update(d.localPosition, width, commit: true),
          onHorizontalDragStart: (d) => _update(d.localPosition, width, commit: false),
          onHorizontalDragUpdate: (d) => _update(d.localPosition, width, commit: false),
          onHorizontalDragEnd: (_) {
            if (_dragFraction != null) {
              widget.onSeekEnd(Duration(milliseconds: (_dragFraction! * _total).round()));
              setState(() => _dragFraction = null);
            }
          },
          child: SizedBox(
            height: PlayerTokens.timelineHeight + 22,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  top: 11,
                  child: CustomPaint(
                    size: Size(width, PlayerTokens.timelineHeight),
                    painter: _TimelinePainter(
                      played: played.clamp(0, 1),
                      buffered: buffered.clamp(0, 1),
                      preview: _dragFraction,
                      chapters: widget.chapters,
                      accent: widget.accent,
                    ),
                  ),
                ),
                if (_dragFraction != null)
                  Positioned(
                    left: (_dragFraction! * width - 46).clamp(0.0, math.max(0.0, width - 92)),
                    top: -26,
                    child: _TimeBubble(
                      text: _fmt(Duration(milliseconds: (_dragFraction! * _total).round())),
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

class _TimeBubble extends StatelessWidget {
  const _TimeBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 92,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: PlayerTokens.titaniumFloat,
        borderRadius: AppRadius.all(PlayerTokens.radiusChip),
        border: Border.all(color: PlayerTokens.hairline),
      ),
      child: Text(
        text,
        style: AppTextStyle.caption1.of(context).copyWith(
          color: PlayerTokens.textPrimary,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter({
    required this.played,
    required this.buffered,
    required this.preview,
    required this.chapters,
    required this.accent,
  });

  final double played;
  final double buffered;
  final double? preview;
  final List<double> chapters;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    const double trackY = PlayerTokens.timelineHeight / 2;
    final double w = size.width;
    final double head = (preview ?? played) * w;

    final Paint base = Paint()
      ..color = PlayerTokens.alpha(PlayerTokens.silver, 0.16)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    canvas.drawLine(Offset(0, trackY), Offset(w, trackY), base);

    final Paint buffer = Paint()
      ..color = PlayerTokens.alpha(PlayerTokens.silver, 0.38)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    if (buffered > 0) {
      canvas.drawLine(Offset(0, trackY), Offset(buffered.clamp(0, 1) * w, trackY), buffer);
    }

    final Paint progress = Paint()
      ..color = accent
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    if (head > 0) {
      canvas.drawLine(Offset(0, trackY), Offset(head, trackY), progress);
    }

    final Paint tick = Paint()..color = PlayerTokens.alpha(PlayerTokens.silver, 0.45);
    for (final double chapter in chapters) {
      final double x = chapter.clamp(0, 1) * w;
      canvas.drawRect(Rect.fromLTWH(x - 0.5, trackY - 7, 1, 14), tick);
    }

    final Paint halo = Paint()..color = PlayerTokens.alpha(accent, 0.22);
    canvas.drawCircle(Offset(head, trackY), 15, halo);
    canvas.drawCircle(Offset(head, trackY), 8.5, Paint()..color = PlayerTokens.graphite);
    canvas.drawCircle(Offset(head, trackY), 6, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter old) =>
      old.played != played || old.buffered != buffered || old.preview != preview;
}

String _fmt(Duration d) {
  final int h = d.inHours;
  final String m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final String s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String protoFormat(Duration d) => _fmt(d);

/// 能力徽标：设置项与边界清单里必带，避免"看起来能点其实是假的"。
class ProtoCapBadge extends StatelessWidget {
  const ProtoCapBadge(this.capability, {super.key, this.compact = false});
  final ProtoCapability capability;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        color: PlayerTokens.alpha(capability.color, 0.14),
        borderRadius: AppRadius.all(PlayerTokens.radiusChip),
        border: Border.all(color: PlayerTokens.alpha(capability.color, 0.4)),
      ),
      child: Text(
        compact ? capability.short : capability.label,
        style: AppTextStyle.caption2.of(context).copyWith(color: capability.color),
      ),
    );
  }
}

/// 面板容器：统一的浮层材质与圆角（Expressive 但克制：低透明度 + 细描边，不做满屏玻璃）。
class ProtoPanelSurface extends StatelessWidget {
  const ProtoPanelSurface({
    super.key,
    required this.child,
    this.radius = PlayerTokens.radiusPanel,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 24),
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: PlayerTokens.titaniumDark,
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        border: const Border(top: BorderSide(color: PlayerTokens.hairline)),
        boxShadow: <BoxShadow>[
          BoxShadow(color: PlayerTokens.alpha(const Color(0xFF000000), 0.5), blurRadius: 28, offset: const Offset(0, -8)),
        ],
      ),
      child: SafeArea(top: false, child: Padding(padding: padding, child: child)),
    );
  }
}

/// 中央控制按钮：主控圆形 + 次控描边，按下有缩放反馈（Cinema Motion）。
class ProtoControlButton extends StatefulWidget {
  const ProtoControlButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.label,
    this.primary = false,
    this.size = PlayerTokens.touchPrimary,
    this.enabled = true,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? label;
  final bool primary;
  final double size;
  final bool enabled;

  @override
  State<ProtoControlButton> createState() => _ProtoControlButtonState();
}

class _ProtoControlButtonState extends State<ProtoControlButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    final Color fg = widget.enabled ? PlayerTokens.textPrimary : PlayerTokens.alpha(PlayerTokens.textPrimary, 0.38);
    final Color bg = widget.primary
        ? (widget.enabled ? PlayerTokens.alpha(accent, 0.92) : PlayerTokens.alpha(accent, 0.3))
        : (widget.enabled ? PlayerTokens.alpha(PlayerTokens.silver, 0.12) : PlayerTokens.alpha(PlayerTokens.silver, 0.06));

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: widget.enabled ? () => setState(() => _down = false) : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _down = false);
                widget.onPressed?.call();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: PlayerTokens.dPlayMorph,
          curve: PlayerTokens.cEnter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedContainer(
                duration: PlayerTokens.dPlayMorph,
                curve: PlayerTokens.cEnter,
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: widget.primary ? null : Border.all(color: PlayerTokens.hairline),
                ),
                child: Icon(widget.icon, size: widget.primary ? 34 : 24, color: widget.primary ? PlayerTokens.graphite : fg),
              ),
              if (widget.label != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(widget.label!, style: AppTextStyle.caption2.of(context).copyWith(color: PlayerTokens.textSecondary)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 视频画面（原型用渐变 + 字幕模拟，不接真实视频）。
class ProtoVideoCanvas extends StatelessWidget {
  const ProtoVideoCanvas({super.key, required this.title, required this.dimmed});
  final String title;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: dimmed ? 0.55 : 1,
      duration: PlayerTokens.dControls,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFF20282C), Color(0xFF0C1113), Color(0xFF1A1410), Color(0xFF07090A)],
            stops: <double>[0, 0.45, 0.8, 1],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 画面结构线：只为让布局评审看清视频区域边界，不是装饰性动画。
            Positioned.fill(
              child: CustomPaint(painter: _FramePainter()),
            ),
            Align(
              alignment: const Alignment(0, 0.82),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AppTextStyle.body.of(context).copyWith(color: PlayerTokens.alpha(PlayerTokens.textPrimary, 0.16)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = PlayerTokens.alpha(PlayerTokens.silver, 0.05);
    final Rect inner = Rect.fromLTWH(size.width * 0.08, size.height * 0.1, size.width * 0.84, size.height * 0.8);
    canvas.drawRect(inner, p);
    final Paint line = Paint()
      ..color = PlayerTokens.alpha(PlayerTokens.silver, 0.07)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(inner.left, size.height / 2), Offset(inner.right, size.height / 2), line);
    canvas.drawLine(Offset(size.width / 2, inner.top), Offset(size.width / 2, inner.bottom), line);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 初始化加载：与"缓冲中"必须视觉可区分（任务书 §三.6）。
class ProtoInitializing extends StatelessWidget {
  const ProtoInitializing({super.key});
  @override
  Widget build(BuildContext context) {
    return _CenterCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(strokeWidth: 3, color: PlayerTokens.silver),
          ),
          const SizedBox(height: 16),
          Text('正在初始化播放器', style: AppTextStyle.callout.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
          const SizedBox(height: 6),
          Text(
            '解码器与数据源建立中 · 与缓冲是两件事',
            style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 缓冲中：轻量 pill，不挡画面，显示真实缓冲进度。
class ProtoBufferingPill extends StatelessWidget {
  const ProtoBufferingPill({super.key, required this.progress, required this.onRetry, required this.onSwitchLine});
  final double progress;
  final VoidCallback onRetry;
  final VoidCallback onSwitchLine;

  @override
  Widget build(BuildContext context) {
    return _CenterCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: PlayerTokens.silver)),
              const SizedBox(width: 12),
              Text('缓冲中', style: AppTextStyle.subheadline.of(context).copyWith(color: PlayerTokens.textPrimary)),
              const SizedBox(width: 8),
              Text(
                '${(progress * 100).clamp(0, 100).toStringAsFixed(0)}%',
                style: AppTextStyle.caption1.of(context).copyWith(
                  color: PlayerTokens.textSecondary,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _MiniAction(text: '重试', onTap: onRetry),
              const SizedBox(width: 8),
              _MiniAction(text: '换线路', onTap: onSwitchLine),
            ],
          ),
        ],
      ),
    );
  }
}

/// 播放失败：可操作、给原因、给下一步（不得无限转圈）。
class ProtoErrorCard extends StatelessWidget {
  const ProtoErrorCard({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onSwitchLine,
    required this.onBack,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSwitchLine;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return _CenterCard(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.error_outline_rounded, size: 30, color: PlayerTokens.capUnsupported),
          const SizedBox(height: 12),
          Text('播放失败', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyle.footnote.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.4),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: <Widget>[
              _PrimaryAction(text: '重试', onTap: onRetry),
              _MiniAction(text: '换线路', onTap: onSwitchLine),
              _MiniAction(text: '返回', onTap: onBack),
            ],
          ),
        ],
      ),
    );
  }
}

/// 播放结束：只做"下一集/重播"，不做自动跳转（自动连播未实现）。
class ProtoEndedCard extends StatelessWidget {
  const ProtoEndedCard({super.key, required this.hasNext, required this.onNext, required this.onReplay});
  final bool hasNext;
  final VoidCallback onNext;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) {
    return _CenterCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('播放结束', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
          const SizedBox(height: 8),
          Text(
            hasNext ? '自动连播尚未实现，需要手动选下一集' : '已经是最后一集',
            style: AppTextStyle.footnote.of(context).copyWith(color: PlayerTokens.textSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (hasNext) _PrimaryAction(text: '下一集', onTap: onNext),
              if (hasNext) const SizedBox(width: 10),
              _MiniAction(text: '重播本集', onTap: onReplay),
            ],
          ),
        ],
      ),
    );
  }
}

class _CenterCard extends StatelessWidget {
  const _CenterCard({required this.child, this.padding = const EdgeInsets.fromLTRB(24, 22, 24, 22)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: PlayerTokens.alpha(PlayerTokens.titaniumDark, 0.94),
          borderRadius: AppRadius.all(PlayerTokens.radiusCard),
          border: Border.all(color: PlayerTokens.hairline),
        ),
        child: child,
      ),
    );
  }
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: accent, borderRadius: AppRadius.all(PlayerTokens.radiusChip)),
        child: Text(text, style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(color: PlayerTokens.graphite)),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: PlayerTokens.alpha(PlayerTokens.silver, 0.1),
          borderRadius: AppRadius.all(PlayerTokens.radiusChip),
          border: Border.all(color: PlayerTokens.hairline),
        ),
        child: Text(text, style: AppTextStyle.footnote.of(context).copyWith(color: PlayerTokens.textPrimary)),
      ),
    );
  }
}
