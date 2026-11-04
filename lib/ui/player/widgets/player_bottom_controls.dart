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
