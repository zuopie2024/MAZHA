part of '../player_view.dart';

/// A 态（折叠竖屏）与 C 态（展开竖屏）的正式布局。
///
/// 与旧控件版的结构差异（UI-2C-4-CONTINUE）：
/// - 视频贴顶、贴安全区，画面下方才是信息区，**不再把控件全部压在画面上**；
/// - 信息层级：片名 → 集名/线路/观看状态 → 简介（可展开）→ 线路切换 → 剧集；
/// - A 态只放「选集入口」，C 态直接铺开**真实剧集网格**（展开屏要体现空间优势）；
/// - 底部是统一的 [PlayerTransportBar]，接入与 B 态同一套真实播放能力；
/// - C 态支持沉浸：整页切成 B 态同款三区叠层（复用 [PlayerLandscapeLayout]），
///   退出沉浸后信息区与网格原样恢复，播放器不重建。
class PlayerPortraitLayout extends StatelessWidget {
  const PlayerPortraitLayout({
    super.key,
    required this.window,
    required this.expanded,
    required this.video,
    required this.aspectRatio,
    required this.snapshot,
    required this.preview,
    required this.aspectLabel,
    required this.title,
    required this.subtitle,
    required this.synopsis,
    required this.groups,
    required this.flag,
    required this.currentEpisodeId,
    required this.watches,
    required this.controlsVisible,
    required this.locked,
    required this.ready,
    required this.phase,
    required this.errorText,
    required this.immersive,
    required this.onBack,
    required this.onTogglePlay,
    required this.onSeekRelative,
    required this.onPreview,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onCycleAspect,
    required this.onToggleFullscreen,
    required this.onToggleImmersive,
    required this.onToggleControls,
    required this.onSelectEpisode,
    required this.onFlagSelected,
    required this.onOpenEpisodes,
    required this.onToggleLock,
    required this.onReplay,
  });

  final PlayerWindowInfo window;

  /// C 态为 true（展开竖屏），A 态为 false。
  final bool expanded;

  /// 已按比例裁好的视频画面（含亮度遮罩），由舞台传入。
  final Widget video;

  /// 画面比例（真实 `PlayerSnapshot.aspectRatio` 或用户选择的档位）。
  final double aspectRatio;

  final ValueListenable<PlayerSnapshot> snapshot;
  final Duration? preview;
  final String aspectLabel;

  final String title;
  final String subtitle;
  final String synopsis;
  final List<EpisodeGroup> groups;
  final String flag;
  final String currentEpisodeId;
  final Map<String, EpisodeWatchInfo> watches;

  final bool controlsVisible;
  final bool locked;
  final bool ready;
  final PlayerPhase phase;
  final String errorText;
  final bool immersive;

  final VoidCallback onBack;
  final VoidCallback onTogglePlay;
  final ValueChanged<int> onSeekRelative;
  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onCycleAspect;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleImmersive;
  final VoidCallback onToggleControls;
  final void Function(String flag, Episode episode) onSelectEpisode;
  final ValueChanged<String> onFlagSelected;
  final VoidCallback onOpenEpisodes;
  final VoidCallback onToggleLock;
  final VoidCallback onReplay;

  bool get _persistent =>
      phase == PlayerPhase.failed || phase == PlayerPhase.ended;

  bool get _showChrome => controlsVisible || _persistent;

  @override
  Widget build(BuildContext context) {
    // C 态沉浸：直接复用 B 态三区叠层，保证「视频 + 必要控制」的沉浸体验一致。
    if (expanded && immersive) {
      return PlayerLandscapeLayout(
        window: window,
        video: video,
        controlsVisible: controlsVisible,
        locked: locked,
        ready: ready,
        title: title,
        subtitle: subtitle,
        flag: flag,
        episodeCount: _episodeCount,
        aspectLabels: const <String>['自适应', '16:9', '4:3', '充满'],
        aspectIndex: const <String>['自适应', '16:9', '4:3', '充满']
            .indexOf(aspectLabel)
            .clamp(0, 3),
        preview: preview,
        phase: phase,
        errorText: errorText,
        snapshot: snapshot,
        onBack: onBack,
        onTogglePlay: onTogglePlay,
        onSeekRelative: onSeekRelative,
        onSeekPreview: onPreview,
        onSeekCommit: onSeek,
        onSpeedSelected: onSpeedSelected,
        onCycleAspect: onCycleAspect,
        onOpenEpisodes: onOpenEpisodes,
        onToggleLock: onToggleLock,
        onToggleFullscreen: onToggleImmersive,
        onReplay: onReplay,
      );
    }

    final PlayerTokens tokens = PlayerTokens.of(context);

    return ColoredBox(
      color: tokens.pageSurface,
      child: Column(
        children: <Widget>[
          // ① 视频：贴顶 + 安全区，宽度撑满，高度按真实画面比例。
          SizedBox(
            width: double.infinity,
            child: ColoredBox(
              color: tokens.canvas,
              child: SafeArea(
                bottom: false,
                child: AspectRatio(
                  aspectRatio: aspectRatio.isFinite && aspectRatio > 0
                      ? aspectRatio
                      : 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggleControls,
                        child: video,
                      ),
                      if (_showChrome && !locked)
                        PositionedDirectional(
                          top: 0,
                          start: 0,
                          end: 0,
                          child: _PortraitVideoTopBar(
                            title: title,
                            aspectLabel: aspectLabel,
                            tokens: tokens,
                            onBack: onBack,
                            onCycleAspect: onCycleAspect,
                          ),
                        ),
                      if (_showChrome && !locked && ready)
                        Center(
                          child: _PortraitPlayButton(
                            snapshot: snapshot,
                            tokens: tokens,
                            onTogglePlay: onTogglePlay,
                          ),
                        ),
                      if (_showChrome && !locked && ready)
                        PositionedDirectional(
                          start: 0,
                          end: 0,
                          bottom: 0,
                          child: _PortraitMiniTimeline(
                            snapshot: snapshot,
                            preview: preview,
                            tokens: tokens,
                            onPreview: onPreview,
                            onSeek: onSeek,
                          ),
                        ),
                      PlayerStatusOverlay(
                        phase: phase,
                        errorText: errorText,
                        title: title,
                        onReplay: onReplay,
                        onBack: onBack,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ② 信息区 / 剧集区：可滚动，不压在画面上。
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                14,
                expanded ? 24 : 16,
                12,
              ),
              children: <Widget>[
                PlayerInfoPanel(
                  title: title,
                  episodeName: subtitle,
                  subtitle: subtitle,
                  synopsis: synopsis,
                  groups: groups,
                  currentFlag: flag,
                  onFlagSelected: onFlagSelected,
                  compact: !expanded,
                  trailing: expanded
                      ? _ImmersiveButton(
                          tokens: tokens,
                          onPressed: onToggleImmersive,
                        )
                      : null,
                ),
                SizedBox(height: expanded ? 18 : 12),
                if (expanded)
                  PlayerEpisodeGrid(
                    groups: groups,
                    currentFlag: flag,
                    currentEpisodeId: currentEpisodeId,
                    watches: watches,
                    onSelect: onSelectEpisode,
                    onFlagSelected: onFlagSelected,
                  )
                else
                  _OpenEpisodesEntry(
                    tokens: tokens,
                    count: _episodeCount,
                    flag: flag,
                    onPressed: onOpenEpisodes,
                  ),
              ],
            ),
          ),

          // ③ 底部控制条：统一运输条，接真实状态。
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: PlayerTransportBar(
              snapshot: snapshot,
              preview: preview,
              aspectLabel: aspectLabel,
              compact: !expanded,
              immersive: expanded ? immersive : null,
              onToggleImmersive: expanded ? onToggleImmersive : null,
              onTogglePlay: onTogglePlay,
              onSeekRelative: onSeekRelative,
              onPreview: onPreview,
              onSeek: onSeek,
              onSpeedSelected: onSpeedSelected,
              onCycleAspect: onCycleAspect,
              onToggleFullscreen: onToggleFullscreen,
            ),
          ),
        ],
      ),
    );
  }

  int get _episodeCount {
    for (final EpisodeGroup group in groups) {
      if (group.flag == flag) {
        return group.episodes.length;
      }
    }
    return 0;
  }
}

/// 视频区顶部：返回 + 比例（信息在画面下方，这里只留最小必要项）。
class _PortraitVideoTopBar extends StatelessWidget {
  const _PortraitVideoTopBar({
    required this.title,
    required this.aspectLabel,
    required this.tokens,
    required this.onBack,
    required this.onCycleAspect,
  });

  final String title;
  final String aspectLabel;
  final PlayerTokens tokens;
  final VoidCallback onBack;
  final VoidCallback onCycleAspect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[tokens.scrimTop, tokens.scrimTop.withValues(alpha: 0)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 8, 18),
        child: Row(
          children: <Widget>[
            _PortraitIcon(
              icon: Icons.arrow_back_rounded,
              tokens: tokens,
              label: '返回',
              onPressed: onBack,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: tokens.onMedia),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Haptics.tap();
                onCycleAspect();
              },
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: tokens.onMedia.withValues(alpha: 0.16),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  aspectLabel,
                  style: AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .copyWith(color: tokens.onMedia),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 视频区中央播放键（真实 isPlaying）。
class _PortraitPlayButton extends StatelessWidget {
  const _PortraitPlayButton({
    required this.snapshot,
    required this.tokens,
    required this.onTogglePlay,
  });

  final ValueListenable<PlayerSnapshot> snapshot;
  final PlayerTokens tokens;
  final VoidCallback onTogglePlay;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlayerSnapshot>(
      valueListenable: snapshot,
      builder: (BuildContext context, PlayerSnapshot s, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onTogglePlay();
        },
        child: Container(
          width: 62,
          height: 62,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.accent.withValues(alpha: 0.92),
            shape: BoxShape.circle,
          ),
          child: Icon(
            s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 30,
            color: tokens.onAccent,
          ),
        ),
      ),
    );
  }
}

/// 视频区底部细时间轴：贴画面，用于快速定位（真实缓冲与 seek）。
class _PortraitMiniTimeline extends StatelessWidget {
  const _PortraitMiniTimeline({
    required this.snapshot,
    required this.preview,
    required this.tokens,
    required this.onPreview,
    required this.onSeek,
  });

  final ValueListenable<PlayerSnapshot> snapshot;
  final Duration? preview;
  final PlayerTokens tokens;
  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlayerSnapshot>(
      valueListenable: snapshot,
      builder: (BuildContext context, PlayerSnapshot s, _) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: <Color>[
              tokens.scrimTop.withValues(alpha: 0.85),
              tokens.scrimTop.withValues(alpha: 0),
            ],
          ),
        ),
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
    );
  }
}

/// A 态的单手选集入口。
class _OpenEpisodesEntry extends StatelessWidget {
  const _OpenEpisodesEntry({
    required this.tokens,
    required this.count,
    required this.flag,
    required this.onPressed,
  });

  final PlayerTokens tokens;
  final int count;
  final String flag;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '选集',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onPressed();
        },
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(
            color: tokens.onPanel.withValues(alpha: 0.06),
            shape: AppShape.all(16),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.grid_view_rounded, size: 18, color: tokens.onPanelMuted),
              const SizedBox(width: 10),
              Text(
                '选集',
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: tokens.onPanel),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  count > 0 ? '$flag · $count 集' : flag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: tokens.onPanelMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// C 态沉浸入口。
class _ImmersiveButton extends StatelessWidget {
  const _ImmersiveButton({required this.tokens, required this.onPressed});

  final PlayerTokens tokens;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '沉浸模式',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onPressed();
        },
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: tokens.onPanel.withValues(alpha: 0.07),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.fullscreen_rounded, size: 16, color: tokens.onPanelMuted),
              const SizedBox(width: 5),
              Text(
                '沉浸',
                style: AppTextStyle.caption2
                    .of(context, emphasized: true)
                    .copyWith(color: tokens.onPanel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 视频区小圆钮。
class _PortraitIcon extends StatelessWidget {
  const _PortraitIcon({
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
