part of '../player_view.dart';

/// 底部控制条：进度 + 播放/暂停 + 时间 + 倍速菜单 + 全屏。
///
/// 结构与重构前逐像素一致（含底栏现有的两个播放/暂停按钮——这是重构前的
/// 现状，UI-2A 不改界面，已记入报告待 UI-2B 决定是否合并）。
class PlayerBottomControls extends StatelessWidget {
  const PlayerBottomControls({
    super.key,
    required this.position,
    required this.duration,
    required this.buffer,
    required this.isPlaying,
    required this.speed,
    required this.glass,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onTogglePlay,
    required this.onToggleFullscreen,
  });

  final Duration position;
  final Duration duration;
  final double buffer;
  final bool isPlaying;
  final double speed;
  final bool glass;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final tokens = PlayerTokens.of(context);
    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _M3ProgressBar(
            position: position,
            duration: duration,
            buffer: buffer,
            onSeek: onSeek,
          ),
          Row(
            children: [
              // 主操作：跟随主题强调色（动态取色时这里最先变）。
              IconButton.filled(
                onPressed: onTogglePlay,
                style: IconButton.styleFrom(
                  backgroundColor: tokens.accent,
                  foregroundColor: tokens.onAccent,
                ),
                icon: GlyphIcon(
                  isPlaying ? CatGlyphs.pause : CatGlyphs.play,
                  color: tokens.onAccent,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_formatDuration(position)} / ${_formatDuration(duration)}',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: tokens.onPanel),
              ),
              const Spacer(),
              // 倍速（M3 菜单，FongMi 的 1.0x 位）
              MenuAnchor(
                builder: (context, controller, child) => TextButton(
                  onPressed: () {
                    Haptics.tap();
                    controller.isOpen ? controller.close() : controller.open();
                  },
                  child: Text(
                    '${speed == speed.roundToDouble() ? speed.toInt() : speed}x',
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: tokens.onPanel),
                  ),
                ),
                menuChildren: <Widget>[
                  for (final speed in const <double>[0.5, 0.75, 1, 1.25, 1.5, 2, 3])
                    MenuItemButton(
                      leadingIcon: Icon(
                        speed == this.speed
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 18,
                      ),
                      onPressed: () => onSpeedSelected(speed),
                      child: Text('${speed}x'),
                    ),
                ],
              ),
              // UI-2B-1：此处原有一枚与左侧完全同义的播放/暂停键（同一个
              // onTogglePlay 回调），已合并为左侧唯一入口；保留同宽占位，
              // 使倍速与全屏等其它控件的位置、尺寸不变。
              const SizedBox(width: 48, height: 48),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: onToggleFullscreen,
                icon: GlyphIcon(
                  CatGlyphs.fullscreen,
                  color: tokens.onAccentContainer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return glass
        ? LiquidGlass(
            style: LiquidGlassStyle.regular(Theme.of(context).colorScheme),
            borderRadius: AppRadius.all(20),
            child: bar,
          )
        : Container(
            decoration: ShapeDecoration(
              color: tokens.panelSurface,
              shape: AppShape.all(20),
            ),
            child: bar,
          );
  }
}

String _formatDuration(Duration duration) {
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${duration.inHours > 0 ? '${duration.inHours}:' : ''}$minutes:$seconds';
}

/// B 态（折叠横屏）底栏：Cinema 时间轴 + 真实入口。
///
/// 与 [PlayerBottomControls] 的区别只在视觉与信息密度，能力完全一致：
/// - 时间轴自绘（已播 / 已缓冲 / 拖动气泡），缓冲来自真实 `bufferedPosition`；
/// - 倍速是真实菜单（`setPlaybackSpeed`），选项与 A/C/D 相同；
/// - 播放/暂停不在这里重复出现（B 态放在中央控制区，避免重复键）；
/// - 比例也不在这里重复：顶栏同一个 [PlayerAspectMode] 入口即可。
class PlayerCinematicBottomBar extends StatelessWidget {
  const PlayerCinematicBottomBar({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.preview,
    required this.speed,
    required this.flag,
    required this.episodeCount,
    required this.onPreview,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onOpenEpisodes,
    required this.onOpenLines,
    required this.onOpenMore,
    required this.onToggleFullscreen,
    this.hingeGutter = 0,
  });

  final Duration position;
  final Duration duration;

  /// 真实缓冲比例 0..1。
  final double buffered;

  /// 拖动预览（上层 `_seekPreview`）；非空时时间轴跟随预览。
  final Duration? preview;

  final double speed;
  final String flag;
  final int episodeCount;

  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onOpenEpisodes;
  final VoidCallback onOpenLines;
  final VoidCallback onOpenMore;
  final VoidCallback onToggleFullscreen;

  /// 有真实折叠特征时让底栏避开折痕。
  final double hingeGutter;

  static const List<double> _speeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2, 3];

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final Duration shown = preview ?? position;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            tokens.scrimBottom,
            tokens.scrimBottom.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            PlayerMetrics.gutter + hingeGutter / 2,
            30,
            PlayerMetrics.gutter + hingeGutter / 2,
            PlayerMetrics.gapM,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    _formatDuration(shown),
                    style: AppTextStyle.caption1.of(context).copyWith(
                      color: tokens.onMedia,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PlayerTimeline(
                      position: position,
                      duration: duration,
                      buffered: buffered,
                      preview: preview,
                      onPreview: onPreview,
                      onCommit: onSeek,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _formatDuration(duration),
                    style: AppTextStyle.caption1.of(context).copyWith(
                      color: tokens.onMediaMuted,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  _CinemaChip(
                    label: '线路 · $flag',
                    tokens: tokens,
                    onPressed: onOpenLines,
                  ),
                  if (episodeCount > 0) ...<Widget>[
                    const SizedBox(width: 8),
                    _CinemaChip(
                      label: '选集 · $episodeCount',
                      tokens: tokens,
                      onPressed: onOpenEpisodes,
                    ),
                  ],
                  const SizedBox(width: 8),
                  // 倍速：真实 setPlaybackSpeed
                  MenuAnchor(
                    builder: (context, controller, child) => _CinemaChip(
                      label: speed == speed.roundToDouble()
                          ? '${speed.toStringAsFixed(1)}x'
                          : '${speed}x',
                      tokens: tokens,
                      onPressed: () {
                        controller.isOpen
                            ? controller.close()
                            : controller.open();
                      },
                    ),
                    menuChildren: <Widget>[
                      for (final double value in _speeds)
                        MenuItemButton(
                          leadingIcon: Icon(
                            (value - speed).abs() < 0.001
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            size: 18,
                          ),
                          onPressed: () => onSpeedSelected(value),
                          child: Text('${value}x'),
                        ),
                    ],
                  ),
                  const Spacer(),
                  _CinemaIconAction(
                    icon: Icons.more_horiz_rounded,
                    tokens: tokens,
                    tooltip: '更多',
                    onPressed: onOpenMore,
                  ),
                  const SizedBox(width: 8),
                  _CinemaIconAction(
                    icon: Icons.fullscreen_rounded,
                    tokens: tokens,
                    tooltip: '全屏',
                    onPressed: onToggleFullscreen,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底栏右端的图标动作（全屏）。
class _CinemaIconAction extends StatelessWidget {
  const _CinemaIconAction({
    required this.icon,
    required this.tokens,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final PlayerTokens tokens;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onPressed();
        },
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.onMedia.withValues(alpha: 0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: tokens.onMedia),
        ),
      ),
    );
  }
}
