part of '../player_view.dart';

/// D 态（展开横屏）：视频主区 + 自适应信息侧栏。
///
/// 侧栏宽度来自 [PlayerWindowInfo.railWidth]（由真实可用宽度算出，已扣安全区与有效铰链）：
/// `<800dp → 0`、`800–999dp → 360dp`、`1000–1199dp → 380dp`、`≥1200dp → 400dp`。
/// `railWidth == 0`（窗口放不下）时**收回侧栏**，退化为 B 态同款整屏叠层，
/// 绝不把「算出来的宽度」当成已经渲染的侧栏。
///
/// 视频主区与侧栏各自独立滚动；两侧共用同一个播放会话（Controller 不重建）。
class PlayerSplitLayout extends StatelessWidget {
  const PlayerSplitLayout({
    super.key,
    required this.window,
    required this.video,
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
    required this.onBack,
    required this.onTogglePlay,
    required this.onSeekRelative,
    required this.onPreview,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onCycleAspect,
    required this.onToggleFullscreen,
    required this.onSelectEpisode,
    required this.onFlagSelected,
    required this.onOpenEpisodes,
    required this.onToggleLock,
    required this.onReplay,
  });

  final PlayerWindowInfo window;
  final Widget video;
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

  final VoidCallback onBack;
  final VoidCallback onTogglePlay;
  final ValueChanged<int> onSeekRelative;
  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onCycleAspect;
  final VoidCallback onToggleFullscreen;
  final void Function(String flag, Episode episode) onSelectEpisode;
  final ValueChanged<String> onFlagSelected;
  final VoidCallback onOpenEpisodes;
  final VoidCallback onToggleLock;
  final VoidCallback onReplay;

  int get _episodeCount {
    for (final EpisodeGroup group in groups) {
      if (group.flag == flag) {
        return group.episodes.length;
      }
    }
    return 0;
  }

  Widget _overlay(BuildContext context) {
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
      aspectLabels: kAspectLabels,
      aspectIndex: kAspectLabels.indexOf(aspectLabel).clamp(0, 3),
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
      onToggleFullscreen: onToggleFullscreen,
      onReplay: onReplay,
    );
  }

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final double rail = window.railWidth;

    // 侧栏放不下 → 收回，整屏叠层（不伪造侧栏）。
    if (rail <= 0) {
      return ColoredBox(color: tokens.canvas, child: _overlay(context));
    }

    final Widget main = Expanded(
      // 视频主区永远是中性黑画布（Cinema 底），不能露出页面表面色。
      child: ColoredBox(color: tokens.canvas, child: _overlay(context)),
    );
    final Widget railWidget = SizedBox(
      width: rail,
      child: _PlayerSideRail(
        tokens: tokens,
        railWidth: rail,
        title: title,
        subtitle: subtitle,
        synopsis: synopsis,
        groups: groups,
        flag: flag,
        currentEpisodeId: currentEpisodeId,
        watches: watches,
        onSelect: onSelectEpisode,
        onFlagSelected: onFlagSelected,
      ),
    );

    // 只在有真实、非退化的铰链时留出避让沟槽。
    final double gutterWidth = window.hasHinge ? window.hingeGutter : 0;
    final List<Widget> children = <Widget>[
      if (!window.railOnRight) railWidget,
      if (gutterWidth > 0) SizedBox(width: gutterWidth),
      main,
      if (window.railOnRight) railWidget,
    ];

    return ColoredBox(
      color: tokens.pageSurface,
      child: Row(children: children),
    );
  }
}

/// D 态侧栏：片名/集名 → 简介 → 线路 → 真实剧集网格，独立滚动。
class _PlayerSideRail extends StatelessWidget {
  const _PlayerSideRail({
    required this.tokens,
    required this.railWidth,
    required this.title,
    required this.subtitle,
    required this.synopsis,
    required this.groups,
    required this.flag,
    required this.currentEpisodeId,
    required this.watches,
    required this.onSelect,
    required this.onFlagSelected,
  });

  final PlayerTokens tokens;
  final double railWidth;
  final String title;
  final String subtitle;
  final String synopsis;
  final List<EpisodeGroup> groups;
  final String flag;
  final String currentEpisodeId;
  final Map<String, EpisodeWatchInfo> watches;
  final void Function(String flag, Episode episode) onSelect;
  final ValueChanged<String> onFlagSelected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.railSurface,
        border: BorderDirectional(
          start: BorderSide(color: tokens.hairline),
        ),
      ),
      child: SafeArea(
        left: false,
        top: false,
        bottom: false,
        minimum: const EdgeInsets.fromLTRB(
          PlayerMetrics.gapL,
          PlayerMetrics.gapM,
          PlayerMetrics.gapL,
          PlayerMetrics.gapM,
        ),
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            PlayerInfoPanel(
              title: title,
              episodeName: subtitle,
              subtitle: subtitle,
              synopsis: synopsis,
              groups: groups,
              currentFlag: flag,
              onFlagSelected: onFlagSelected,
              compact: true,
            ),
            const SizedBox(height: 14),
            PlayerEpisodeGrid(
              groups: groups,
              currentFlag: flag,
              currentEpisodeId: currentEpisodeId,
              watches: watches,
              onSelect: onSelect,
              onFlagSelected: onFlagSelected,
              showFlagRow: false,
              compact: true,
              railWidth: railWidth,
            ),
          ],
        ),
      ),
    );
  }
}
