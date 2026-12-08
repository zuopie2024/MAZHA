part of '../player_view.dart';

/// 「选集 · 线路」统一面板（UI-2C-6-R1 §3）。
///
/// 一个入口、一块面板：上半是真实线路（`EpisodeGroup.flag` + 集数 + 当前 ✓），
/// 下半是该线路的真实剧集网格（`Episode.url`、当前集高亮、已看/进度）。
///
/// 与旧 `_EpisodeSheet` 的区别只在**承载方式**：不再是底部弹层，而是从左侧
/// 真实位移推入的侧面板（宽度按窗口自适应），关闭时原路退回。内容与数据链路
/// 完全复用：点线路只换列表，点剧集用真实 `episodeId` 回传。
class PlayerLibraryPanel extends StatefulWidget {
  const PlayerLibraryPanel({
    super.key,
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
  State<PlayerLibraryPanel> createState() => _PlayerLibraryPanelState();
}

/// 面板返回结果：线路 + 剧集（都用真实字段）。
typedef PlayerLibraryPick = ({String flag, Episode episode});

class _PlayerLibraryPanelState extends State<PlayerLibraryPanel> {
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
    final int selectedIndex = group.episodes.indexWhere(
      (Episode item) => item.url == widget.currentEpisodeUrl,
    );
    debugPrint(
      'PLAYER library flag=$_flag current=${widget.currentEpisodeUrl} '
      'matched=${selectedIndex >= 0} index=$selectedIndex '
      'total=${group.episodes.length} lines=${groups.length}',
    );

    final Size size = MediaQuery.sizeOf(context);
    final bool landscape = size.width >= size.height;
    // 横屏：不遮住一半以上画面；竖屏：留出左侧安全边距即可。
    final double panelWidth = landscape
        ? (size.width * 0.46).clamp(320.0, 460.0)
        : (size.width * 0.92).clamp(280.0, 520.0);

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: panelWidth,
        child: Material(
          color: tokens.pageSurface,
          borderRadius: AppRadius.all(PlayerMetrics.radiusPanel),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            left: false,
            top: true,
            bottom: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PlayerMetrics.gapL,
                    PlayerMetrics.gapM,
                    PlayerMetrics.gapS,
                    PlayerMetrics.gapS,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              playerString(AppStrings.of(context), 'player.p73'),
                              style: AppTextStyle.title3
                                  .of(context, emphasized: true)
                                  .copyWith(color: tokens.onPanel),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${widget.vod.vodName} · $_flag · ${playerStringf(AppStrings.of(context), 'player.p74', <String, String>{'count': '${group.episodes.length}'})}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: tokens.onPanelMuted),
                            ),
                          ],
                        ),
                      ),
                      _LibraryCloseButton(
                        tokens: tokens,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                if (groups.isNotEmpty)
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: PlayerMetrics.gapL,
                      ),
                      itemCount: groups.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: PlayerMetrics.gapS),
                      itemBuilder: (BuildContext context, int index) {
                        final EpisodeGroup item = groups[index];
                        final bool selected = item.flag == _flag;
                        return _LibraryChip(
                          tokens: tokens,
                          label: '${item.flag} · ${item.episodes.length}',
                          selected: selected,
                          onTap: () {
                            if (selected) {
                              return;
                            }
                            unawaited(ExpressiveHaptics.selection());
                            setState(() => _flag = item.flag);
                          },
                        );
                      },
                    ),
                  ),
                const SizedBox(height: PlayerMetrics.gapS),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      PlayerMetrics.gapL,
                      PlayerMetrics.gapS,
                      PlayerMetrics.gapL,
                      PlayerMetrics.gapL,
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
                      final bool selected =
                          episode.url == widget.currentEpisodeUrl;
                      return _LibraryEpisodeTile(
                        episode: episode,
                        selected: selected,
                        watch: widget.watches[episode.url],
                        tokens: tokens,
                        onTap: () {
                          unawaited(ExpressiveHaptics.press());
                          Navigator.of(context)
                              .pop<PlayerLibraryPick>((flag: _flag, episode: episode));
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryChip extends StatelessWidget {
  const _LibraryChip({
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final PlayerTokens tokens;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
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
          label,
          style: AppTextStyle.caption1
              .of(context, emphasized: selected)
              .copyWith(
                color: selected ? tokens.onAccentContainer : tokens.onPanelMuted,
              ),
        ),
      ),
    );
  }
}

class _LibraryCloseButton extends StatelessWidget {
  const _LibraryCloseButton({required this.tokens, required this.onPressed});

  final PlayerTokens tokens;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playerString(AppStrings.of(context), 'player.p46'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.onPanel.withValues(alpha: 0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.close_rounded, size: 20, color: tokens.onPanel),
        ),
      ),
    );
  }
}

/// 面板里的剧集格：真实观看状态（已看完 / 观看中 / 未知），当前集高亮。
class _LibraryEpisodeTile extends StatelessWidget {
  const _LibraryEpisodeTile({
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
    final EpisodeWatchState state = watch?.state ?? EpisodeWatchState.unknown;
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
