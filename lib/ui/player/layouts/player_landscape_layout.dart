part of '../player_view.dart';

/// B 态（折叠横屏）正式布局：Cinema × Expressive。
///
/// 视觉依据固定为 UI-1 定稿（提交 `bf4f5a7`），这里只做**迁移**，不重新设计：
/// 全屏视频画布 + 顶栏（片名/次级信息/比例/选集/锁定）+ 中央三键 +
/// 底部时间轴与入口条 + 状态层 + 隐藏后的极简时间提示。
///
/// 三条硬约束：
/// 1. 所有内容来自真实数据：`PlayerSnapshot`（时间/缓冲/播放态）、
///    `PlayerAspectMode`（比例）、`RouteContext`/`EpisodeGroup`（线路/集数）、
///    `EpisodeWatchInfo`（观看状态）。没有任何演示数据。
/// 2. 唯一的播放器仍是 [PlayerFacade]；本布局只发命令、不碰 controller。
/// 3. 只负责摆放与呈现，不含播放逻辑——状态与回调都在 [PlayerStage]。
class PlayerLandscapeLayout extends StatelessWidget {
  const PlayerLandscapeLayout({
    super.key,
    required this.window,
    required this.video,
    required this.controlsVisible,
    required this.locked,
    required this.ready,
    required this.title,
    required this.subtitle,
    required this.flag,
    required this.episodeCount,
    required this.aspectLabels,
    required this.aspectIndex,
    required this.preview,
    required this.phase,
    required this.errorText,
    required this.snapshot,
    required this.onBack,
    required this.onTogglePlay,
    required this.onSeekRelative,
    required this.onSeekPreview,
    required this.onSeekCommit,
    required this.onSpeedSelected,
    required this.onCycleAspect,
    required this.onOpenLibrary,
    required this.onOpenMore,
    required this.onToggleLock,
    required this.onToggleFullscreen,
    required this.onReplay,
    required this.hasNext,
    required this.onNext,
    this.onRefreshSession,
    this.onRetry,
    this.onReparse,
    this.onOpenAudioTracks,
    this.isLive = false,
    this.onSwitchLine,
    this.switchLineLabel = '换一条线路',
  });

  /// 直播：底栏不写「剩余」，也不画可拖时间轴。
  final bool isLive;

  /// 真实窗口信息（B 态只用到铰链沟槽与是否折叠横屏）。
  final PlayerWindowInfo window;

  /// 视频画面（含亮度遮罩），由舞台传入，保持同一 controller。
  final Widget video;

  final bool controlsVisible;
  final bool locked;
  final bool ready;

  final String title;
  final String subtitle;
  final String flag;
  final int episodeCount;

  final List<String> aspectLabels;
  final int aspectIndex;

  /// 拖动预览位置；非空时中央显示跳转提示。
  final Duration? preview;

  final PlayerPhase phase;
  final String errorText;

  /// 唯一随时间变化的来源；只有时间轴/中央键/状态层订阅它。
  final ValueListenable<PlayerSnapshot> snapshot;

  final VoidCallback onBack;
  final VoidCallback onTogglePlay;
  final ValueChanged<int> onSeekRelative;
  final ValueChanged<Duration> onSeekPreview;
  final ValueChanged<Duration> onSeekCommit;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onCycleAspect;

  /// 唯一的「选集 · 线路」入口（三种姿态共用）。
  final VoidCallback onOpenLibrary;

  /// 刷新播放：只重建播放器会话，影片/集/线路都不变（不是重新解析）。
  final VoidCallback? onRefreshSession;

  /// 右上角唯一的「更多」入口。
  final VoidCallback onOpenMore;
  final VoidCallback onToggleLock;

  /// 右下角唯一的全屏入口（原「自动跟随」三态已删除）。
  final VoidCallback onToggleFullscreen;
  final VoidCallback onReplay;

  /// 播放结束态只提供「下一集（真实存在时）+ 重播」。
  final bool hasNext;
  final VoidCallback onNext;

  /// 失败态入口：重试 / 重新解析；为空时不渲染按钮。
  final VoidCallback? onRetry;
  final VoidCallback? onReparse;

  /// 失败态「换一条线路」：为空时不渲染（与舞台层同一口径）。
  final VoidCallback? onSwitchLine;

  /// 第三个动作的文案（直播是「下一个频道」）。
  final String switchLineLabel;

  /// 音轨面板入口（P8j）：为空时 HUD 的「音轨」保持禁用并显示原因。
  final VoidCallback? onOpenAudioTracks;

  /// 六项操作的唯一分发点：与竖屏同一份语义，禁用项由 [PlayerHudBar] 挡住。
  void _onHudAction(PlayerHudActionId id) {
    switch (id) {
      case PlayerHudActionId.pickEpisode:
        onOpenLibrary();
      case PlayerHudActionId.refresh:
        onRefreshSession?.call();
      case PlayerHudActionId.aspectRatio:
        onCycleAspect();
      case PlayerHudActionId.audioTrack:
        onOpenAudioTracks?.call();
      case PlayerHudActionId.quality:
      case PlayerHudActionId.hdr:
        break;
    }
  }

  /// 失败/结束时控制层必须还能出来，否则用户被卡在画面里。
  bool get _persistent =>
      phase == PlayerPhase.failed || phase == PlayerPhase.ended;

  bool get _showChrome => controlsVisible || _persistent;

  @override
  Widget build(BuildContext context) {
    final double gutter = window.hasHinge ? window.hingeGutter : 0;
    final ValueListenable<PlayerSnapshot> snap = snapshot;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        video,

        // 控制层隐藏时的极简提示：真实位置/时长，不抢画面。
        if (!_showChrome)
          ValueListenableBuilder<PlayerSnapshot>(
            valueListenable: snap,
            builder: (context, s, _) {
              if (!s.isInitialized || !s.hasDuration) {
                return const SizedBox.shrink();
              }
              final PlayerTokens tokens = PlayerTokens.of(context);
              return PositionedDirectional(
                start: 20 + gutter / 2,
                bottom: 14,
                child: IgnorePointer(
                  child: Text(
                    playerTimeLabel(
                      position: s.position,
                      duration: s.duration,
                      isLive: isLive,
                    ),
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(
                          color: tokens.onMediaMuted,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                  ),
                ),
              );
            },
          ),

        // 顶栏
        PositionedDirectional(
          top: 0,
          start: 0,
          end: 0,
          child: _ChromeFade(
            visible: _showChrome,
            fromTop: true,
            child: PlayerTopBar(
              title: title,
              subtitle: subtitle,
              aspectLabel:
                  aspectLabels[aspectIndex.clamp(0, aspectLabels.length - 1)],
              locked: locked,
              episodeCount: episodeCount,
              hingeGutter: gutter,
              onBack: onBack,
              onCycleAspect: onCycleAspect,
              onOpenMore: onOpenMore,
              lineLabel: flag,
              onToggleLock: onToggleLock,
            ),
          ),
        ),

        // 中央控制：只在就绪且未锁定时出现
        if (ready && !locked)
          Center(
            child: _ChromeFade(
              visible: _showChrome && !_persistent,
              child: ValueListenableBuilder<PlayerSnapshot>(
                valueListenable: snap,
                builder: (context, s, _) => PlayerCenterControls(
                  isPlaying: s.isPlaying,
                  enabled: s.isInitialized,
                  onTogglePlay: onTogglePlay,
                  onSeekRelative: onSeekRelative,
                ),
              ),
            ),
          ),

        // 拖动预览：+30 秒 / -10 秒 这类相对跳转提示
        if (preview != null)
          Align(
            alignment: const Alignment(0, -0.45),
            child: Builder(
              builder: (context) {
                final PlayerTokens tokens = PlayerTokens.of(context);
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: ShapeDecoration(
                    color: tokens.panelSurfaceStrong,
                    shape: AppShape.all(12),
                  ),
                  child: Text(
                    playerTimeLabel(
                      position: preview!,
                      duration: _durationOf(),
                      isLive: isLive,
                    ),
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: tokens.onPanel),
                  ),
                );
              },
            ),
          ),

        // 底部时间轴与入口
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          child: _ChromeFade(
            visible: _showChrome && !locked,
            fromTop: false,
            child: ValueListenableBuilder<PlayerSnapshot>(
              valueListenable: snap,
              builder: (context, s, _) => PlayerCinematicBottomBar(
                position: s.position,
                duration: s.duration,
                buffered: s.bufferFraction,
                preview: preview,
                hudActions: buildPlayerHudActions(
                  canPickEpisode: episodeCount > 0,
                  canRefresh: onRefreshSession != null,
                  canSwitchAudio: onOpenAudioTracks != null,
                  aspectLabel:
                      aspectLabels[aspectIndex.clamp(
                        0,
                        aspectLabels.length - 1,
                      )],
                ),
                onHudAction: _onHudAction,
                hingeGutter: gutter,
                isLive: isLive,
                onPreview: onSeekPreview,
                onSeek: onSeekCommit,
                onToggleFullscreen: onToggleFullscreen,
              ),
            ),
          ),
        ),

        // 状态层：缓冲 / 失败 / 结束（按真实相位切换）
        PlayerStatusOverlay(
          phase: phase,
          errorText: errorText,
          title: title,
          onReplay: onReplay,
          onBack: onBack,
          hasNext: hasNext,
          onNext: onNext,
          onRetry: onRetry,
          onReparse: onReparse,
          onSwitchLine: onSwitchLine,
          switchLineLabel: switchLineLabel,
          isLive: isLive,
        ),
      ],
    );
  }

  Duration _durationOf() => snapshot.value.duration;
}

/// 控制层显隐：透明度 + 轻微位移，曲线与时长来自 [PlayerMotion]。
///
/// 隐藏时 [IgnorePointer] 让出触摸，避免「看不见但能点到」的幽灵控件。
class _ChromeFade extends StatelessWidget {
  const _ChromeFade({
    required this.visible,
    required this.child,
    this.fromTop = false,
  });

  final bool visible;
  final Widget child;
  final bool fromTop;

  @override
  Widget build(BuildContext context) {
    final Duration duration = visible ? PlayerMotion.enter : PlayerMotion.exit;
    final Curve curve = visible
        ? PlayerMotion.curveEnter
        : PlayerMotion.curveExit;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        curve: curve,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : Offset(0, (fromTop ? -1 : 1) * 0.04),
          duration: duration,
          curve: curve,
          child: child,
        ),
      ),
    );
  }
}
