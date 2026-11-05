part of '../player_view.dart';

/// A / C / D 三态共用的底部播放控制条（Cinema 语汇，非旧版玻璃条）。
///
/// 能力与 B 态完全一致，全部接真实状态：
/// 时间轴（真实 position/buffered + 拖动 seek）、播放/暂停、±10 秒、
/// 倍速（`setPlaybackSpeed`）、比例（`PlayerAspectMode`）、全屏/沉浸。
///
/// 只有 [snapshot] 会在播放时变化，因此整条控件由它驱动重建，
/// 页面其余部分不受影响（延续 UI-2A 的「只有底栏随进度重建」原则）。
class PlayerTransportBar extends StatelessWidget {
  const PlayerTransportBar({
    super.key,
    required this.snapshot,
    required this.preview,
    required this.aspectLabel,
    required this.onTogglePlay,
    required this.onSeekRelative,
    required this.onPreview,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onCycleAspect,
    required this.onToggleFullscreen,
    this.immersive,
    this.onToggleImmersive,
    this.compact = false,
  });

  final ValueListenable<PlayerSnapshot> snapshot;

  /// 拖动预览位置（上层持有）；非空时时间轴跟随预览。
  final Duration? preview;

  final String aspectLabel;

  final VoidCallback onTogglePlay;
  final ValueChanged<int> onSeekRelative;
  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onCycleAspect;
  final VoidCallback onToggleFullscreen;

  /// 当前是否处于沉浸态（C 态才有意义）；为 null 时不显示该入口。
  final bool? immersive;
  final VoidCallback? onToggleImmersive;

  /// 折叠竖屏（A）用更矮的尺寸。
  final bool compact;

  static const List<double> _speeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2, 3];

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);

    return Container(
      decoration: ShapeDecoration(
        color: tokens.panelSurface,
        shape: AppShape.all(PlayerMetrics.radiusCard),
      ),
      padding: EdgeInsets.fromLTRB(
        PlayerMetrics.gapM,
        compact ? 8 : 10,
        PlayerMetrics.gapM,
        compact ? 8 : 10,
      ),
      child: ValueListenableBuilder<PlayerSnapshot>(
        valueListenable: snapshot,
        builder: (BuildContext context, PlayerSnapshot s, _) {
          final Duration shown = preview ?? s.position;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    _formatDuration(shown),
                    style: AppTextStyle.caption1.of(context).copyWith(
                      color: tokens.onPanel,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  const SizedBox(width: PlayerMetrics.gapM),
                  Expanded(
                    child: PlayerTimeline(
                      position: s.position,
                      duration: s.duration,
                      buffered: s.bufferFraction,
                      preview: preview,
                      onPreview: onPreview,
                      onCommit: onSeek,
                      enabled: s.isInitialized && s.hasDuration,
                    ),
                  ),
                  const SizedBox(width: PlayerMetrics.gapM),
                  Text(
                    _formatDuration(s.duration),
                    style: AppTextStyle.caption1.of(context).copyWith(
                      color: tokens.onPanelMuted,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: compact ? 2 : 4),
              Row(
                children: <Widget>[
                  _TransportPrimary(
                    playing: s.isPlaying,
                    enabled: s.isInitialized,
                    tokens: tokens,
                    compact: compact,
                    onPressed: onTogglePlay,
                  ),
                  const SizedBox(width: 10),
                  _TransportIcon(
                    icon: Icons.replay_10_rounded,
                    tokens: tokens,
                    label: '快退 10 秒',
                    onPressed: () => onSeekRelative(-10000),
                  ),
                  const SizedBox(width: 4),
                  _TransportIcon(
                    icon: Icons.forward_10_rounded,
                    tokens: tokens,
                    label: '快进 10 秒',
                    onPressed: () => onSeekRelative(10000),
                  ),
                  const Spacer(),
                  _TransportChip(
                    label: s.playbackSpeed == s.playbackSpeed.roundToDouble()
                        ? '${s.playbackSpeed.toStringAsFixed(1)}x'
                        : '${s.playbackSpeed}x',
                    tokens: tokens,
                    onPressed: null,
                    menu: <Widget>[
                      for (final double value in _speeds)
                        MenuItemButton(
                          leadingIcon: Icon(
                            (value - s.playbackSpeed).abs() < 0.001
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            size: 18,
                          ),
                          onPressed: () => onSpeedSelected(value),
                          child: Text('${value}x'),
                        ),
                    ],
                  ),
                  const SizedBox(width: 6),
                  _TransportChip(
                    label: aspectLabel,
                    tokens: tokens,
                    onPressed: onCycleAspect,
                  ),
                  if (onToggleImmersive != null) ...<Widget>[
                    const SizedBox(width: 6),
                    _TransportIcon(
                      icon: (immersive ?? false)
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      tokens: tokens,
                      label: (immersive ?? false) ? '退出沉浸' : '沉浸模式',
                      onPressed: onToggleImmersive!,
                    ),
                  ] else ...<Widget>[
                    const SizedBox(width: 6),
                    _TransportIcon(
                      icon: Icons.fullscreen_rounded,
                      tokens: tokens,
                      label: '全屏',
                      onPressed: onToggleFullscreen,
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 主播放键：强调色实心圆。
class _TransportPrimary extends StatelessWidget {
  const _TransportPrimary({
    required this.playing,
    required this.enabled,
    required this.tokens,
    required this.compact,
    required this.onPressed,
  });

  final bool playing;
  final bool enabled;
  final PlayerTokens tokens;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final double size = compact ? 44 : 48;
    return Semantics(
      button: true,
      label: playing ? '暂停' : '播放',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!enabled) {
            return;
          }
          Haptics.tap();
          onPressed();
        },
        child: AnimatedScale(
          scale: enabled ? 1 : 0.94,
          duration: PlayerMotion.enter,
          curve: PlayerMotion.curveEnter,
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: enabled
                  ? tokens.accent
                  : tokens.onPanel.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: compact ? 24 : 26,
              color: enabled ? tokens.onAccent : tokens.onPanelMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 次级图标动作（±10s、全屏/沉浸）。
class _TransportIcon extends StatelessWidget {
  const _TransportIcon({
    required this.icon,
    required this.tokens,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final PlayerTokens tokens;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onPressed();
        },
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.onPanel.withValues(alpha: 0.06),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: tokens.onPanel),
        ),
      ),
    );
  }
}

/// 文字胶囊：可直接点击，或作为 [MenuAnchor] 的锚点。
class _TransportChip extends StatelessWidget {
  const _TransportChip({
    required this.label,
    required this.tokens,
    required this.onPressed,
    this.menu,
  });

  final String label;
  final PlayerTokens tokens;
  final VoidCallback? onPressed;
  final List<Widget>? menu;

  @override
  Widget build(BuildContext context) {
    final Widget chip = Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: tokens.onPanel.withValues(alpha: 0.06),
        shape: const StadiumBorder(),
      ),
      child: Text(
        label,
        style: AppTextStyle.caption2.of(context, emphasized: true).copyWith(
          color: tokens.onPanel,
        ),
      ),
    );

    if (menu == null) {
      return Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed == null
              ? null
              : () {
                  Haptics.tap();
                  onPressed!();
                },
          child: chip,
        ),
      );
    }

    return MenuAnchor(
      menuChildren: menu!,
      builder: (BuildContext context, MenuController controller, Widget? _) =>
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Haptics.tap();
              controller.isOpen ? controller.close() : controller.open();
            },
            child: chip,
          ),
    );
  }
}
