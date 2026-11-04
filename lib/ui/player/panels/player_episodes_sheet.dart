part of '../player_view.dart';

class _EpisodeSheet extends StatefulWidget {
  const _EpisodeSheet({
    required this.vod,
    required this.currentFlag,
    this.currentEpisodeUrl,
  });

  final Vod vod;
  final String currentFlag;
  final String? currentEpisodeUrl;

  @override
  State<_EpisodeSheet> createState() => _EpisodeSheetState();
}

class _EpisodeSheetState extends State<_EpisodeSheet> {
  late String _flag = widget.currentFlag;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final tokens = PlayerTokens.of(context);
    final groups = widget.vod.episodeGroups;
    final group = groups.firstWhere(
      (item) => item.flag == _flag,
      orElse: () => groups.isEmpty
          ? const EpisodeGroup(flag: '', episodes: [])
          : groups.first,
    );
    // UI-2B-1：把「当前集身份」打到日志里，方便核对高亮不是猜出来的。
    final int selectedIndex = group.episodes.indexWhere(
      (item) => item.url == widget.currentEpisodeUrl,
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
      builder: (context, controller) => Material(
        color: SurfaceLevel.page.colorOf(colorScheme),
        borderRadius: AppRadius.top(28),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '选集 · ${widget.vod.vodName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title3.of(context, emphasized: true),
                    ),
                  ),
                  Text(
                    '${group.episodes.length} 集',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (groups.length > 1)
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = groups[index];
                    return ChoiceChip(
                      label: Text(item.flag),
                      selected: item.flag == _flag,
                      showCheckmark: false,
                      onSelected: (_) {
                        Haptics.select();
                        setState(() => _flag = item.flag);
                      },
                    );
                  },
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: GridView.builder(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 96,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2.1,
                ),
                itemCount: group.episodes.length,
                itemBuilder: (context, index) {
                  final episode = group.episodes[index];
                  final selected = episode.url == widget.currentEpisodeUrl;
                  return Material(
                    color: selected
                        ? tokens.accentContainer
                        : SurfaceLevel.card.colorOf(colorScheme),
                    borderRadius: AppRadius.all(12),
                    child: InkWell(
                      borderRadius: AppRadius.all(12),
                      onTap: () {
                        Haptics.tap();
                        Navigator.of(context).pop((_flag, episode));
                      },
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            episode.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote
                                .of(context, emphasized: selected)
                                .copyWith(
                                  color: selected
                                      ? tokens.onAccentContainer
                                      : null,
                                ),
                          ),
                        ),
                      ),
                    ),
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
