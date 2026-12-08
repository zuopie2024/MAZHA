part of '../player_view.dart';

/// B 态（折叠横屏）中央控制：后退 10s / 播放暂停 / 前进 10s。
///
/// 三个键都是真实能力：两个 [seekRelative] 走 `PlayerFacade.seekTo`，
/// 中间键走真实的 `play()` / `pause()`。没有任何「装饰按钮」。
class PlayerCenterControls extends StatelessWidget {
  const PlayerCenterControls({
    super.key,
    required this.isPlaying,
    required this.enabled,
    required this.onTogglePlay,
    required this.onSeekRelative,
  });

  final bool isPlaying;
  final bool enabled;
  final VoidCallback onTogglePlay;

  /// 相对跳转（毫秒，正数快进、负数快退）。
  final ValueChanged<int> onSeekRelative;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _CinemaRoundButton(
          icon: Icons.replay_10_rounded,
          size: PlayerMetrics.centerSecondary,
          tokens: tokens,
          enabled: enabled,
          onPressed: () => onSeekRelative(-10000),
          semanticLabel: '后退 10 秒',
        ),
        const SizedBox(width: PlayerMetrics.centerGap),
        _CinemaRoundButton(
          icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: PlayerMetrics.centerPrimary,
          primary: true,
          tokens: tokens,
          enabled: enabled,
          onPressed: onTogglePlay,
          semanticLabel: isPlaying ? '暂停' : '播放',
        ),
        const SizedBox(width: PlayerMetrics.centerGap),
        _CinemaRoundButton(
          icon: Icons.forward_10_rounded,
          size: PlayerMetrics.centerSecondary,
          tokens: tokens,
          enabled: enabled,
          onPressed: () => onSeekRelative(10000),
          semanticLabel: '前进 10 秒',
        ),
      ],
    );
  }
}

/// 中央控制键：主键用主题强调色实心，次级键用半透明中性圆底。
class _CinemaRoundButton extends StatefulWidget {
  const _CinemaRoundButton({
    required this.icon,
    required this.size,
    required this.tokens,
    required this.enabled,
    required this.onPressed,
    required this.semanticLabel,
    this.primary = false,
  });

  final IconData icon;
  final double size;
  final PlayerTokens tokens;
  final bool enabled;
  final VoidCallback onPressed;
  final String semanticLabel;
  final bool primary;

  @override
  State<_CinemaRoundButton> createState() => _CinemaRoundButtonState();
}

class _CinemaRoundButtonState extends State<_CinemaRoundButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = widget.tokens;
    final Color background = widget.primary
        ? (widget.enabled
              ? tokens.accent
              : tokens.accent.withValues(alpha: 0.3))
        : (widget.enabled
              ? tokens.onMedia.withValues(alpha: 0.12)
              : tokens.onMedia.withValues(alpha: 0.06));
    final Color foreground = widget.primary
        ? tokens.onAccent
        : (widget.enabled
              ? tokens.onMedia
              : tokens.onMedia.withValues(alpha: 0.38));

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: widget.enabled ? () => setState(() => _down = false) : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _down = false);
                ExpressiveHaptics.press();
                widget.onPressed();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: PlayerMotion.playMorph,
          curve: PlayerMotion.curveEmphasis,
          child: AnimatedContainer(
            duration: PlayerMotion.playMorph,
            curve: PlayerMotion.curveEnter,
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(color: background, shape: BoxShape.circle),
            child: Icon(
              widget.icon,
              size: widget.primary ? widget.size * 0.46 : widget.size * 0.5,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}
