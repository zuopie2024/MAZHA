part of '../player_view.dart';

/// 播放页唯一的选集入口：底部抽屉。
///
/// 设计约束（P6-F 第 5 项）：
/// - 只有这一个面板，页面里不再出现第二处选集控制区；
/// - 抽屉自带线路切换，切线路后列的是**新线路自己的集数**，不沿用旧索引；
/// - 当前正在播放的集按 `episode.url` 精确高亮，找不到就不高亮（宁可不高亮也不猜）。
Future<void> showPlayerEpisodesSheet({
  required BuildContext context,
  required List<EpisodeGroup> groups,
  required String currentFlag,
  required String currentEpisodeId,
  required void Function(String flag, Episode episode) onSelect,
  Map<String, EpisodeWatchInfo> watches = const <String, EpisodeWatchInfo>{},
}) async {
  if (groups.isEmpty) {
    return;
  }
  unawaited(Haptics.tap());
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _PlayerEpisodesSheet(
      groups: groups,
      currentFlag: currentFlag,
      currentEpisodeId: currentEpisodeId,
      watches: watches,
      onSelect: onSelect,
    ),
  );
}

class _PlayerEpisodesSheet extends StatefulWidget {
  const _PlayerEpisodesSheet({
    required this.groups,
    required this.currentFlag,
    required this.currentEpisodeId,
    required this.watches,
    required this.onSelect,
  });

  final List<EpisodeGroup> groups;
  final String currentFlag;
  final String currentEpisodeId;
  final Map<String, EpisodeWatchInfo> watches;
  final void Function(String flag, Episode episode) onSelect;

  @override
  State<_PlayerEpisodesSheet> createState() => _PlayerEpisodesSheetState();
}

class _PlayerEpisodesSheetState extends State<_PlayerEpisodesSheet> {
  late String _flag = groupOfFlag(widget.groups, widget.currentFlag)?.flag ??
      widget.groups.first.flag;

  EpisodeGroup get _group =>
      groupOfFlag(widget.groups, _flag) ?? widget.groups.first;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final EpisodeGroup group = _group;
    final int currentIndex = indexOfEpisode(group, widget.currentEpisodeId);
    return DraggableScrollableSheet(
      initialChildSize: 0.52,
      minChildSize: 0.26,
      maxChildSize: 0.92,
      expand: false,
      builder: (BuildContext context, ScrollController controller) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Row(
                  children: <Widget>[
                    Text(
                      playerString(AppStrings.of(context), 'player.p70'),
                      style: AppTextStyle.title2
                          .of(context, emphasized: true)
                          .copyWith(color: scheme.onSurface),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      playerStringf(AppStrings.of(context), 'player.p71', <String, String>{'count': '${group.episodes.length}'}),
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const Spacer(),
                    if (currentIndex >= 0)
                      Text(
                        playerStringf(AppStrings.of(context), 'player.p72', <String, String>{'index': '${currentIndex + 1}'}),
                        style: AppTextStyle.caption1.of(context).copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                  ],
                ),
              ),
              if (widget.groups.length > 1)
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: widget.groups.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final EpisodeGroup item = widget.groups[index];
                      final bool selected = item.flag == group.flag;
                      final String label = item.label.trim().isEmpty
                          ? item.flag
                          : item.label.trim();
                      return GestureDetector(
                        onTap: () {
                          if (item.flag == _flag) return;
                          // 只切「看哪条线路」，不把旧线路的集数索引带过来。
                          setState(() => _flag = item.flag);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: selected
                                ? scheme.primary
                                : scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1.of(context).copyWith(
                                  color: selected
                                      ? scheme.onPrimary
                                      : scheme.onSurfaceVariant,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 92,
                    mainAxisExtent: 46,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: group.episodes.length,
                  itemBuilder: (BuildContext context, int index) {
                    final Episode episode = group.episodes[index];
                    final bool selected = episode.url == widget.currentEpisodeId;
                    final EpisodeWatchInfo? watch = widget.watches[episode.url];
                    final String label = episode.name.trim().isEmpty
                        ? '${index + 1}'
                        : episode.name.trim();
                    return GestureDetector(
                      onTap: () {
                        Navigator.of(context).maybePop();
                        // 真实切集：传的是新线路自己的 Episode，地址由它决定。
                        widget.onSelect(group.flag, episode);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        decoration: BoxDecoration(
                          color: selected
                              ? scheme.primary
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? scheme.primary
                                : scheme.outlineVariant
                                    .withValues(alpha: 0.5),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(
                                    color: selected
                                        ? scheme.onPrimary
                                        : scheme.onSurfaceVariant,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                            ),
                            if (watch != null && watch.state != EpisodeWatchState.unwatched)
                              Container(
                                margin: const EdgeInsets.only(top: 3),
                                width: 12,
                                height: 2,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? scheme.onPrimary.withValues(alpha: 0.8)
                                      : scheme.primary.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
