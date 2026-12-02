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
    this.isLive = false,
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

  /// 直播：隐藏进度条，时间只写「直播 + 已播」，绝不写剩余。
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final tokens = PlayerTokens.of(context);
    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 直播没有可信总时长，进度条整个不画（HLS 滑动窗口只有几十秒）。
          if (!isLive)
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
                playerTimeLabel(
                  position: position,
                  duration: duration,
                  isLive: isLive,
                ),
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
                  for (final speed in const <double>[
                    0.5,
                    0.75,
                    1,
                    1.25,
                    1.5,
                    2,
                    3,
                  ])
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

/// 时间文案统一走 `player_time_label.dart`（直播不写剩余）；这里保留旧名做转发，
/// 免得 part 里十几处调用点全改一遍。
String _formatDuration(Duration duration) => formatPlayerDuration(duration);

/// 横屏底栏：唯一的时间轴（左已播 / 右剩余）+ 六项图标胶囊 + 右下全屏。
///
/// 能力与竖屏完全一致（唯一播放器布局）：
/// - 时间轴自绘（已播 / 已缓冲 / 拖动气泡），缓冲来自真实 `bufferedPosition`；
/// - 右下角只留全屏，原「自动跟随」方向三态已删除；
/// - 倍速移入「更多」面板（低频设置），底栏不再放文字 chip。
class PlayerCinematicBottomBar extends StatelessWidget {
  const PlayerCinematicBottomBar({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.preview,
    required this.hudActions,
    required this.onHudAction,
    required this.onPreview,
    required this.onSeek,
    required this.onToggleFullscreen,
    this.hingeGutter = 0,
    this.isLive = false,
  });

  final Duration position;
  final Duration duration;

  /// 真实缓冲比例 0..1。
  final double buffered;

  /// 拖动预览（上层 `_seekPreview`）；非空时时间轴跟随预览。
  final Duration? preview;

  /// 六项操作（选集第一），与竖屏同一模型、同一顺序。
  final List<PlayerHudAction> hudActions;
  final ValueChanged<PlayerHudActionId> onHudAction;

  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;

  /// 右下角唯一的全屏入口。
  final VoidCallback onToggleFullscreen;

  /// 有真实折叠特征时让底栏避开折痕。
  final double hingeGutter;

  /// 直播：左侧只写「直播 + 已播」，右侧剩余时间不显示。
  final bool isLive;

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
                    isLive
                        ? playerTimeLabel(
                            position: position,
                            duration: duration,
                            isLive: true,
                          )
                        : _formatDuration(shown),
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(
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
                  // 右侧显示**剩余时间**（总时长 − 当前/拖动位置），带负号。
                  // 直播的「总时长」只是 HLS 滑动窗口，算出来的剩余是负数，直接不显示。
                  if (!isLive)
                    Text(
                      '-${_formatDuration(duration - shown < Duration.zero ? Duration.zero : duration - shown)}',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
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
                  // 六项操作：图标胶囊，无文字；选集排第一。
                  Expanded(
                    child: PlayerHudBar(
                      tokens: tokens,
                      actions: hudActions,
                      onAction: onHudAction,
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 右下角唯一入口：全屏（原「自动跟随」三态已删除）。
                  _CinemaIconButton(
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
