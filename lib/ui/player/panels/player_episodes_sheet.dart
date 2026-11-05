part of '../player_view.dart';

/// 选集面板（SnapSheet）。
///
/// UI-2C-5 精修点：
/// - 圆角/描边走 [PlayerMetrics] 与 [PlayerTokens]，与 B/C/D 的网格同一套视觉；
/// - 剧集格显示**真实观看状态**（`EpisodeWatchInfo`），未知状态不冒充未看；
/// - 当前集仍只按 `episode.url` 匹配，不看下标。
class _EpisodeSheet extends StatefulWidget {
  const _EpisodeSheet({
    required this.vod,
    required this.currentFlag,
    required this.watches,
    this.currentEpisodeUrl,
  });

  final Vod vod;
  final String currentFlag;
  final Map<String, EpisodeWatchInfo> watches;
  final String? currentEpisodeUrl;

  @override
  State<_EpisodeSheet> createState() => _EpisodeSheetState();
}

class _EpisodeSheetState extends State<_EpisodeSheet> {
  late String _flag = widget.currentFlag;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final List<EpisodeGroup> groups = widget.vod.episodeGroups;
    final EpisodeGroup group = groups.firstWhere(
      (EpisodeGroup item) => item.flag == _flag,
      orElse: () => groups.isEmpty
          ? const EpisodeGroup(flag: '', episodes: <Episode>[])
          : groups.first,
    );
    // 把「当前集身份」打到日志里，方便核对高亮不是猜出来的。
    final int selectedIndex = group.episodes.indexWhere(
      (Episode item) => item.url == widget.currentEpisodeUrl,
    );
    debugPrint(
      'PLAYER episodes sheet flag=$_flag '
      'current=${widget.currentEpisodeUrl} '
      'matched=${selectedIndex >= 0} '
      'index=$selectedIndex total=${group.episodes.length}',
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (BuildContext context, ScrollController controller) => Material(
        color: tokens.pageSurface,
        borderRadius: AppRadius.top(PlayerMetrics.radiusPanel),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: <Widget>[
            // 抓手：Cinema 面板统一的「可拖动」暗示。
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.onPanel.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                PlayerMetrics.gutter,
                12,
                PlayerMetrics.gutter,
                PlayerMetrics.gapS,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '选集 · ${widget.vod.vodName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: tokens.onPanel),
                    ),
                  ),
                  Text(
                    '${group.episodes.length} 集',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: tokens.onPanelMuted),
                  ),
                ],
              ),
            ),
            if (groups.length > 1)
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: PlayerMetrics.gutter,
                  ),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: PlayerMetrics.gapS),
                  itemBuilder: (BuildContext context, int index) {
                    final EpisodeGroup item = groups[index];
                    final bool selected = item.flag == _flag;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (selected) {
                          return;
                        }
                        Haptics.select();
                        setState(() => _flag = item.flag);
                      },
                      child: AnimatedContainer(
                        duration: PlayerMotion.line,
                        curve: PlayerMotion.curveEnter,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: selected
                              ? tokens.accentContainer
                              : tokens.onPanel.withValues(alpha: 0.06),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          '${item.flag} · ${item.episodes.length}',
                          style: AppTextStyle.caption1
                              .of(context, emphasized: selected)
                              .copyWith(
                                color: selected
                                    ? tokens.onAccentContainer
                                    : tokens.onPanelMuted,
                              ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 2),
            Expanded(
              child: GridView.builder(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(
                  PlayerMetrics.gutter,
                  PlayerMetrics.gapS,
                  PlayerMetrics.gutter,
                  28,
                ),
                gridDelegate:
                    const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: PlayerMetrics.episodeTileWidth,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio:
                          PlayerMetrics.episodeTileWidth /
                          PlayerMetrics.episodeTileHeight,
                    ),
                itemCount: group.episodes.length,
                itemBuilder: (BuildContext context, int index) {
                  final Episode episode = group.episodes[index];
                  final bool selected = episode.url == widget.currentEpisodeUrl;
                  return _SheetEpisodeTile(
                    episode: episode,
                    selected: selected,
                    watch: widget.watches[episode.url],
                    tokens: tokens,
                    onTap: () {
                      Haptics.tap();
                      Navigator.of(context).pop((_flag, episode));
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 面板内的剧集格：与 C/D 网格同款状态标记（已看完 / 观看中 / 未看）。
class _SheetEpisodeTile extends StatelessWidget {
  const _SheetEpisodeTile({
    required this.episode,
    required this.selected,
    required this.watch,
    required this.tokens,
    required this.onTap,
  });

  final Episode episode;
  final bool selected;
  final EpisodeWatchInfo? watch;
  final PlayerTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final EpisodeWatchState state =
        watch?.state ?? EpisodeWatchState.unknown;
    final bool watched = state == EpisodeWatchState.watched;
    final bool inProgress = state == EpisodeWatchState.inProgress;
    final double progress = watch?.progress ?? 0;

    final Color background = selected
        ? tokens.accentContainer
        : tokens.onPanel.withValues(alpha: watched ? 0.03 : 0.07);
    final Color foreground = selected
        ? tokens.onAccentContainer
        : (watched ? tokens.onPanelMuted : tokens.onPanel);

    return Semantics(
      button: true,
      selected: selected,
      label:
          '${episode.name}${watched ? ' 已看完' : inProgress ? ' 观看中' : ''}',
      child: Material(
        color: background,
        borderRadius: AppRadius.all(PlayerMetrics.radiusControl),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: <Widget>[
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (watched) ...<Widget>[
                        Icon(Icons.check_rounded, size: 14, color: foreground),
                        const SizedBox(width: 3),
                      ],
                      Flexible(
                        child: Text(
                          episode.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppTextStyle.footnote
                              .of(context, emphasized: selected || watched)
                              .copyWith(color: foreground),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (inProgress && !selected && progress > 0.005)
                PositionedDirectional(
                  start: 8,
                  end: 8,
                  bottom: 5,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 2.5,
                      backgroundColor: tokens.track.withValues(alpha: 0.5),
                      valueColor: AlwaysStoppedAnimation<Color>(tokens.accent),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
