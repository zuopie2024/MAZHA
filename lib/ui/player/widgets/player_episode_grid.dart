part of '../player_view.dart';

/// 真实剧集网格（C 态正文 / D 态侧栏共用）。
///
/// 硬约束：
/// - 数据只来自 `Vod.episodeGroups`（真实线路与剧集）与 `EpisodeWatchInfo`（真实观看状态），
///   没有演示剧集、没有占位编号；
/// - **当前集只按 `episodeId` 匹配**，不看列表下标；
/// - 观看状态区分 已看完 / 观看中 / 未观看 / 未知；未知不画任何标记，不冒充未看；
/// - 点击交给上层走既有播放链路（`onSwitchEpisode`），这里不自己起播。
class PlayerEpisodeGrid extends StatelessWidget {
  const PlayerEpisodeGrid({
    super.key,
    required this.groups,
    required this.currentFlag,
    required this.currentEpisodeId,
    required this.watches,
    required this.onSelect,
    required this.onFlagSelected,
    this.showFlagRow = true,
    this.compact = false,
    this.railWidth,
  });

  final List<EpisodeGroup> groups;
  final String currentFlag;

  /// 当前播放集的真实身份（`Episode.url`）。
  final String currentEpisodeId;

  /// `episodeUrl -> 观看状态`；缺失表示「未知」，不当作未看。
  final Map<String, EpisodeWatchInfo> watches;

  final void Function(String flag, Episode episode) onSelect;
  final ValueChanged<String> onFlagSelected;

  /// 是否在网格上方显示线路切换行（单线路时自动隐藏）。
  final bool showFlagRow;

  /// 侧栏内的紧凑尺寸。
  final bool compact;

  /// D 态侧栏的可用宽度（dp）。给了它就按 UI-1 的列宽算法铺满，
  /// 而不是用固定 max-extent 让格子忽大忽小。
  final double? railWidth;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final EpisodeGroup group = groups.isEmpty
        ? const EpisodeGroup(flag: '', episodes: <Episode>[])
        : groups.firstWhere(
            (EpisodeGroup item) => item.flag == currentFlag,
            orElse: () => groups.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '剧集',
              style: AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: tokens.onPanel),
            ),
            const SizedBox(width: 8),
            Text(
              '${group.episodes.length} 集',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: tokens.onPanelMuted),
            ),
          ],
        ),
        if (showFlagRow && groups.length > 1) ...<Widget>[
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: groups.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final EpisodeGroup item = groups[index];
                final bool selected = item.flag == currentFlag;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (selected) {
                      return;
                    }
                    ExpressiveHaptics.selection();
                    onFlagSelected(item.flag);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: selected
                          ? tokens.accentContainer
                          : tokens.onPanel.withValues(alpha: 0.06),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      '${item.flag} · ${item.episodes.length}',
                      style: AppTextStyle.caption2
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
        ],
        const SizedBox(height: 10),
        if (group.episodes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '该线路没有返回剧集',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: tokens.onPanelMuted),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: railWidth != null
                ? SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: ((railWidth! - 40) / 82).floor().clamp(3, 8),
                    mainAxisSpacing: PlayerMetrics.gapS,
                    crossAxisSpacing: PlayerMetrics.gapS,
                    childAspectRatio:
                        PlayerMetrics.episodeTileWidth /
                        PlayerMetrics.episodeTileHeight,
                  )
                : SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: compact ? 92 : 108,
                    mainAxisSpacing: PlayerMetrics.gapS,
                    crossAxisSpacing: PlayerMetrics.gapS,
                    childAspectRatio:
                        PlayerMetrics.episodeTileWidth /
                        PlayerMetrics.episodeTileHeight,
                  ),
            itemCount: group.episodes.length,
            itemBuilder: (BuildContext context, int index) {
              final Episode episode = group.episodes[index];
              // 唯一匹配依据：真实 episode url；不看 index。
              final bool selected = episode.url == currentEpisodeId;
              final EpisodeWatchInfo? info = watches[episode.url];
              return _EpisodeTile(
                episode: episode,
                selected: selected,
                watch: info,
                tokens: tokens,
                scheme: scheme,
                onTap: () {
                  ExpressiveHaptics.press();
                  onSelect(group.flag, episode);
                },
              );
            },
          ),
      ],
    );
  }
}

/// 单个剧集格：选中 / 已看完 / 观看中 三种视觉标记，未知状态不标记。
class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({
    required this.episode,
    required this.selected,
    required this.watch,
    required this.tokens,
    required this.scheme,
    required this.onTap,
  });

  final Episode episode;
  final bool selected;
  final EpisodeWatchInfo? watch;
  final PlayerTokens tokens;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final EpisodeWatchState state = watch?.state ?? EpisodeWatchState.unknown;
    final bool watched = state == EpisodeWatchState.watched;
    final bool inProgress = state == EpisodeWatchState.inProgress;
    final double progress = watch?.progress ?? 0;

    final Color background = selected
        ? tokens.accentContainer
        : (watched
              ? tokens.onPanel.withValues(alpha: 0.03)
              : tokens.onPanel.withValues(alpha: 0.07));
    final Color foreground = selected
        ? tokens.onAccentContainer
        : (watched ? tokens.onPanelMuted : tokens.onPanel);

    return Semantics(
      button: true,
      selected: selected,
      label: '${episode.name}${watched ? ' 已看完' : inProgress ? ' 观看中' : ''}',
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
              // 观看中：底部细进度条（真实 position/duration）。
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
