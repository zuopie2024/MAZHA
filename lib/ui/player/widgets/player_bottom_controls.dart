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
              IconButton.filledTonal(
                onPressed: onTogglePlay,
                icon: GlyphIcon(
                  isPlaying ? CatGlyphs.pause : CatGlyphs.play,
                  color: const Color(0xFFFFFFFF),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_formatDuration(position)} / ${_formatDuration(duration)}',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: const Color(0xFFFFFFFF)),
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
                    style: AppTextStyle.caption1.of(context, emphasized: true),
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
              IconButton.filledTonal(
                onPressed: onTogglePlay,
                icon: GlyphIcon(
                  isPlaying ? CatGlyphs.pause : CatGlyphs.play,
                  color: const Color(0xFFFFFFFF),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: onToggleFullscreen,
                icon: const GlyphIcon(
                  CatGlyphs.fullscreen,
                  color: Color(0xFFFFFFFF),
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
              color: const Color(0x66000000),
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
