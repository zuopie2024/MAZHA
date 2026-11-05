part of '../player_view.dart';

/// D 态（展开横屏）：视频主区 + 信息侧栏，默认 **50 / 50** 双区域。
///
/// 侧栏宽度来自 [PlayerWindowInfo.railWidth]（由真实可用宽度算出，已扣安全区与有效铰链）：
/// `clamp(可用宽 × 0.5, 320, 560)`；可用宽度不足 640dp 时 `railWidth == 0`，
/// **收回侧栏**退化为 B 态同款整屏叠层——绝不把算出来的宽度当成已渲染的侧栏。
///
/// UI-2C-6-2：侧栏可收起 / 推入（宽度动画，动画期间不重建播放会话），
/// 全屏时侧栏与非必要信息区一并收起，退出全屏按进入前状态恢复。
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
    required this.railOpen,
    required this.onToggleRail,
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
    required this.onOpenLines,
    required this.onOpenMore,
    required this.onToggleLock,
    required this.onReplay,
    required this.hasNext,
    required this.onNext,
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

  /// 侧栏是否展开（全屏时恒为 false）。
  final bool railOpen;
  final VoidCallback onToggleRail;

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
  final VoidCallback onOpenLines;
  final VoidCallback onOpenMore;
  final VoidCallback onToggleLock;
  final VoidCallback onReplay;
  final bool hasNext;
  final VoidCallback onNext;

  int get _episodeCount {
    for (final EpisodeGroup group in groups) {
      if (group.flag == flag) {
        return group.episodes.length;
      }
    }
    return 0;
  }

  Widget _overlay(BuildContext context, {required bool railVisible}) {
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
      // D 态：选集不弹面板，而是收起 / 推入右侧信息区（原则 3）。
      onOpenEpisodes: railVisible ? onToggleRail : onOpenEpisodes,
      onOpenLines: onOpenLines,
      onOpenMore: onOpenMore,
      onToggleLock: onToggleLock,
      onToggleFullscreen: onToggleFullscreen,
      onReplay: onReplay,
      hasNext: hasNext,
      onNext: onNext,
    );
  }

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final double rail = window.railWidth;

    // 侧栏放不下 → 收回，整屏叠层（不伪造侧栏）。
    if (rail <= 0) {
      return ColoredBox(
        color: tokens.canvas,
        child: _overlay(context, railVisible: false),
      );
    }

    final Widget main = Expanded(
      // 视频主区永远是中性黑画布（Cinema 底），不能露出页面表面色。
      child: ColoredBox(
        color: tokens.canvas,
        child: _overlay(context, railVisible: true),
      ),
    );

    // 侧栏：AnimatedContainer 只负责占位宽度，内容由 AnimatedSlide 做**真实侧向位移**。
    // 位移量取「1.0 个自身宽度」= 固定侧栏宽度，与占位宽度用同一 duration/curve，
    // 两者按同一条曲线同步推进，因此不会出现双重位移或不同步。
    final double railExit = window.railOnRight ? 1 : -1;
    final Widget railSlot = AnimatedContainer(
      width: railOpen ? rail : 0,
      duration: PlayerMotion.window,
      curve: PlayerMotion.curveEnter,
      child: ClipRect(
        child: OverflowBox(
          alignment: window.railOnRight
              ? Alignment.centerLeft
              : Alignment.centerRight,
          minWidth: rail,
          maxWidth: rail,
          // 收起后不留不可见的点击区域：位置已移出可视区时彻底忽略输入。
          child: IgnorePointer(
            ignoring: !railOpen,
            child: AnimatedSlide(
              offset: railOpen ? Offset.zero : Offset(railExit, 0),
              duration: PlayerMotion.window,
              curve: PlayerMotion.curveEnter,
              child: SizedBox(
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
                  onCollapse: onToggleRail,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // 只在有真实、非退化的铰链时留出避让沟槽。
    final double gutterWidth = window.hasHinge ? window.hingeGutter : 0;
    final List<Widget> children = <Widget>[
      if (!window.railOnRight) railSlot,
      if (gutterWidth > 0) SizedBox(width: gutterWidth),
      main,
      if (window.railOnRight) railSlot,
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
    required this.onCollapse,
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
  final VoidCallback onCollapse;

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
            // 收起入口：只收侧栏，视频区拿回空间（不重建会话）。
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Semantics(
                button: true,
                label: '收起选集',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.tap();
                    onCollapse();
                  },
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: tokens.onPanel.withValues(alpha: 0.06),
                      shape: const StadiumBorder(),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.keyboard_double_arrow_right_rounded,
                          size: 16,
                          color: tokens.onPanelMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '收起',
                          style: AppTextStyle.caption2
                              .of(context, emphasized: true)
                              .copyWith(color: tokens.onPanelMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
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
