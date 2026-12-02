import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../common/haptics.dart';
import '../../metadata/tmdb_models.dart';
import '../../providers/tmdb_providers.dart';
import 'detail_dynamic_colors.dart';
import 'episode_selection.dart';
import '../typography.dart';
import '../../catvod/episode_normalizer.dart';
import '../widgets/connected_button_group.dart';
import '../widgets/tmdb_picture.dart';

/// 剧集缩略图（P2D）。
///
/// 有真实 `still_path` 就用 TMDB 官方剧照；没有就画一个「设计过的」占位：
/// 主题渐变 + 大号集号 + 轻量纹理，而不是纯灰方块或「未知」字样。
/// 图片加载失败时退回同一占位，三态（有图/无图/失败）视觉一致。
class EpisodeThumb extends StatelessWidget {
  const EpisodeThumb({
    super.key,
    required this.episodeNumber,
    this.url = '',
    this.width = 150,
    this.height = 84,
    this.radius = 12,
    this.colors,
  });

  final int episodeNumber;
  final String url;
  final double width;
  final double height;
  final double radius;

  /// P2K：缩略图周边与无图占位取当前作品的动态配色，
  /// 不再用与海报无关的固定 surface 渐变。
  final DetailDynamicColors? colors;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final DetailDynamicColors dyn =
        colors ??
        DetailDynamicScope.maybeOf(context) ??
        DetailDynamicColors.fallback(scheme);
    final Widget placeholder = _EpisodePlaceholder(
      number: episodeNumber,
      height: height,
      colors: dyn,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: url.isEmpty
            ? placeholder
            : Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  TmdbPicture.fromUrl(url: url, label: '剧集缩略图'),
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: dyn.pageTop.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Text(
                          '$episodeNumber',
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(
                                color: dyn.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _EpisodePlaceholder extends StatelessWidget {
  const _EpisodePlaceholder({
    required this.number,
    required this.height,
    required this.colors,
  });

  final int number;
  final double height;
  final DetailDynamicColors colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colors.thumbnailPlaceholder,
            colors.thumbnailPlaceholderDeep,
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned(
            right: -height * 0.25,
            top: -height * 0.25,
            child: Icon(
              Icons.movie_filter_outlined,
              size: height * 0.9,
              color: colors.iconPrimary.withValues(alpha: 0.10),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '$number',
                  style: AppTextStyle.title2
                      .of(context)
                      .copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  '集',
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 详情页的轻量播出入口：点开才展开播出日历抽屉（不是无操作的只读横条）。
class DetailAirEntry extends StatelessWidget {
  const DetailAirEntry({
    super.key,
    required this.next,
    required this.onOpen,
    this.loading = false,
    this.failed = false,
  });

  final TmdbEpisodeAir? next;
  final VoidCallback onOpen;
  final bool loading;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TmdbEpisodeAir? episode = next;
    final String title;
    final String subtitle;
    if (loading) {
      title = '正在读取官方播出安排';
      subtitle = '来自 TMDB';
    } else if (failed) {
      title = '播出安排暂时取不到';
      subtitle = '网络或 TMDB 配置有问题，点开可重试';
    } else if (episode == null || !episode.hasAirDate) {
      title = '暂无官方播出安排';
      subtitle = 'TMDB 没有给出下一集日期';
    } else {
      title = '下一集 ${episode.code} · ${episode.airDate}';
      subtitle = episode.name.isEmpty ? '查看完整播出日历' : episode.name;
    }
    return Semantics(
      button: true,
      label: '播出日历：$title',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Haptics.tap();
          onOpen();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: DetailDynamicScope.of(context).surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.calendar_month_rounded,
                size: 20,
                color: DetailDynamicScope.of(context).iconSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: DetailDynamicScope.of(context).textPrimary,
                            height: 1.3,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption2
                          .of(context)
                          .copyWith(
                            color: DetailDynamicScope.of(context).textSecondary,
                            height: 1.25,
                          ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: DetailDynamicScope.of(context).iconSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 播出日历抽屉：季切换 + 官方集列表（即将播出 / 已播出 / 暂无日期）。
///
/// 数据只来自 TMDB：`/tv/{id}/season/{n}` 的 `episodes`（含 `air_date`、`still_path`）。
/// 季列表拿不到时退回 `next_episode_to_air` / `last_episode_to_air`；都没有就显示
/// 「暂无官方播出安排」，不编日期。
Future<void> showDetailAirCalendar(
  BuildContext context, {
  required int tvId,
  required int seasonCount,
  required TmdbEpisodeAir? next,
  required TmdbEpisodeAir? last,
  DetailDynamicColors? colors,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // P2K.1：M3 BottomSheet 会默认叠 surfaceTint（Material You 主色），
    // 不关掉的话动态底色会被主题色罩成绿/紫，看起来像「没接动态色」。
    backgroundColor:
        (colors ?? DetailDynamicColors.fallback(Theme.of(context).colorScheme))
            .surfaceElevated,
    builder: (BuildContext _) => _AirCalendarSheet(
      tvId: tvId,
      seasonCount: seasonCount,
      next: next,
      last: last,
      colors: colors,
    ),
  );
}

class _AirCalendarSheet extends ConsumerStatefulWidget {
  const _AirCalendarSheet({
    required this.tvId,
    required this.seasonCount,
    required this.next,
    required this.last,
    this.colors,
  });

  /// 当前作品海报的动态主色：抽屉内的选中态/日期高亮跟随它。
  final DetailDynamicColors? colors;

  final int tvId;
  final int seasonCount;
  final TmdbEpisodeAir? next;
  final TmdbEpisodeAir? last;

  @override
  ConsumerState<_AirCalendarSheet> createState() => _AirCalendarSheetState();
}

class _AirCalendarSheetState extends ConsumerState<_AirCalendarSheet> {
  late int _season = (widget.next?.season ?? 0) > 0 ? widget.next!.season : 1;

  @override
  Widget build(BuildContext context) {
    final ColorScheme base = Theme.of(context).colorScheme;
    final DetailDynamicColors dyn =
        widget.colors ?? DetailDynamicColors.fallback(base);
    final int seasons = widget.seasonCount > 0 ? widget.seasonCount : 1;
    final AsyncValue<TmdbSeasonInfo?> async = ref.watch(
      tmdbSeasonProvider((widget.tvId, _season)),
    );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: <Widget>[
                  Text('播出日历', style: AppTextStyle.title3.of(context)),
                  const SizedBox(width: 8),
                  Text(
                    'TMDB 官方',
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: dyn.textSecondary),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    color: dyn.iconSecondary,
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            if (seasons > 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ConnectedButtonGroup(
                  height: 40,
                  showLabels: true,
                  accent: dyn.accent,
                  primaryFill: dyn.buttonPrimary,
                  onPrimaryFill: dyn.onButtonPrimary,
                  idleFill: dyn.segmentIdle,
                  idleFg: dyn.onSegmentIdle,
                  selectedEmphasis: dyn.segmentSelected,
                  onSelectedEmphasis: dyn.onSegmentSelected,
                  selectedFill: dyn.accentFill,
                  unselectedFill: dyn.surface,
                  unselectedFg: dyn.textSecondary,
                  actions: <ConnectedAction>[
                    for (int i = 0; i < seasons; i++)
                      ConnectedAction(
                        icon: Icons.calendar_month_rounded,
                        label: '第 ${i + 1} 季',
                        tooltip: '第 ${i + 1} 季',
                        selected: (i + 1) == _season,
                        onTap: () {
                          Haptics.tap();
                          setState(() => _season = i + 1);
                        },
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Flexible(
              child: async.when(
                loading: () => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: CircularProgressIndicator(color: dyn.accent),
                  ),
                ),
                error: (Object error, StackTrace _) =>
                    _fallback(dyn, '播出安排读取失败，可稍后重试'),
                data: (TmdbSeasonInfo? info) {
                  final List<TmdbEpisodeAir> episodes =
                      info?.episodes ?? const <TmdbEpisodeAir>[];
                  if (episodes.isEmpty) {
                    return _fallback(dyn, '暂无官方播出安排');
                  }
                  return _episodeList(dyn, episodes);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback(DetailDynamicColors dyn, String message) {
    final List<TmdbEpisodeAir> known = <TmdbEpisodeAir>[
      if (widget.last != null && widget.last!.episode > 0) widget.last!,
      if (widget.next != null && widget.next!.episode > 0) widget.next!,
    ];
    if (known.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        child: Text(
          message,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: dyn.textSecondary),
        ),
      );
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: <Widget>[
        Text(
          'TMDB 只提供了下列集的官方日期',
          style: AppTextStyle.caption2
              .of(context)
              .copyWith(color: dyn.textSecondary),
        ),
        const SizedBox(height: 8),
        _AirGrid(episodes: known, now: DateTime.now(), colors: dyn),
      ],
    );
  }

  Widget _episodeList(DetailDynamicColors dyn, List<TmdbEpisodeAir> episodes) {
    final DateTime now = DateTime.now();
    final List<TmdbEpisodeAir> aired = <TmdbEpisodeAir>[];
    final List<TmdbEpisodeAir> upcoming = <TmdbEpisodeAir>[];
    final List<TmdbEpisodeAir> undated = <TmdbEpisodeAir>[];
    for (final TmdbEpisodeAir episode in episodes) {
      if (!episode.hasAirDate) {
        undated.add(episode);
      } else if (episode.isUpcoming(now)) {
        upcoming.add(episode);
      } else {
        aired.add(episode);
      }
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: <Widget>[
        if (upcoming.isNotEmpty) ...<Widget>[
          _groupLabel(dyn, '即将播出', upcoming.length),
          _AirGrid(episodes: upcoming, now: now, colors: dyn),
        ],
        if (aired.isNotEmpty) ...<Widget>[
          _groupLabel(dyn, '已播出', aired.length),
          _AirGrid(episodes: aired, now: now, colors: dyn),
        ],
        if (undated.isNotEmpty) ...<Widget>[
          _groupLabel(dyn, '暂无日期', undated.length),
          _AirGrid(episodes: undated, now: now, colors: dyn),
        ],
      ],
    );
  }

  Widget _groupLabel(DetailDynamicColors dyn, String label, int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(
        '$label · $count',
        style: AppTextStyle.caption2
            .of(context)
            .copyWith(color: dyn.textSecondary, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 播出日历的平铺网格（P2G-H）：以剧照与集号为主体，按可用宽度自动 1/2/3 列。
///
/// 日期缺失的集只标「暂无日期」，不补造日期；即将播出用主色日期强调。
class _AirGrid extends StatelessWidget {
  const _AirGrid({
    required this.episodes,
    required this.now,
    required this.colors,
  });

  final List<TmdbEpisodeAir> episodes;
  final DateTime now;
  final DetailDynamicColors colors;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final int columns = width >= 720
            ? 3
            : width >= 480
            ? 2
            : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            mainAxisExtent: 96,
          ),
          itemCount: episodes.length,
          itemBuilder: (BuildContext context, int index) {
            return _AirTile(episode: episodes[index], now: now, colors: colors);
          },
        );
      },
    );
  }
}

class _AirTile extends StatelessWidget {
  const _AirTile({
    required this.episode,
    required this.now,
    required this.colors,
  });

  final TmdbEpisodeAir episode;
  final DateTime now;
  final DetailDynamicColors colors;

  @override
  Widget build(BuildContext context) {
    final bool upcoming = episode.isUpcoming(now);
    final String date = episode.hasAirDate ? episode.airDate : '暂无日期';
    final String runtime = episode.runtimeMinutes > 0
        ? ' · ${episode.runtimeMinutes} 分钟'
        : '';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        EpisodeThumb(
          episodeNumber: episode.episode,
          url: episode.stillUrl,
          width: 118,
          height: 66,
          radius: 10,
          colors: colors,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '${episode.code}${episode.name.isEmpty ? '' : ' · ${episode.name}'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colors.textPrimary, height: 1.26),
              ),
              const SizedBox(height: 3),
              Text(
                '$date$runtime',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(
                      color: upcoming
                          ? colors.thumbnailSelected
                          : colors.textSecondary,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 「全部集数」抽屉里网格最多能占的高度（跟着屏高走，但留出标题区）。
///
/// 抽屉整体上限是屏高的 82%，扣掉拖拽柄、标题行、`线路 · 站源 N 集` 说明、
/// 可能的季选择条与内边距后，剩下的才是网格可用高度；给一个下限，
/// 避免超小屏 / 多季时算成负数把列表压成一条缝。
double episodePickerGridMaxHeight(double screenHeight) {
  final double budget = screenHeight * 0.82 - 148;
  return budget < 180 ? 180 : budget;
}

/// 「全部集数」抽屉：站源真实可播列表 + TMDB 官方季集做封面/标题辅助。
///
/// 映射规则（宁可空着也不错配）：站源第 i 集 ↔ 当前季第 i 集（`episode_number == i`）。
/// 某季里站源没有对应集号时标为「站源无此集」且不可点播，不拿别的图硬套。
Future<void> showEpisodePicker(
  BuildContext context, {
  required int tvId,
  required int seasonCount,
  required List<String> episodeNames,
  required String lineLabel,
  required void Function(int index) onPlay,
  int initialSeason = 1,
  int selectedIndex = -1,
  DetailDynamicColors? colors,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // P2K.1：M3 BottomSheet 会默认叠 surfaceTint（Material You 主色），
    // 不关掉的话动态底色会被主题色罩成绿/紫，看起来像「没接动态色」。
    backgroundColor:
        (colors ?? DetailDynamicColors.fallback(Theme.of(context).colorScheme))
            .surfaceElevated,
    builder: (BuildContext _) => _EpisodePickerSheet(
      tvId: tvId,
      seasonCount: seasonCount,
      episodeNames: episodeNames,
      lineLabel: lineLabel,
      onPlay: onPlay,
      initialSeason: initialSeason,
      selectedIndex: selectedIndex,
      colors: colors,
    ),
  );
}

class _EpisodePickerSheet extends ConsumerStatefulWidget {
  const _EpisodePickerSheet({
    required this.tvId,
    required this.seasonCount,
    required this.episodeNames,
    required this.lineLabel,
    required this.onPlay,
    required this.initialSeason,
    required this.selectedIndex,
    this.colors,
  });

  /// 当前作品海报的动态主色：抽屉内的选中态跟随它。
  final DetailDynamicColors? colors;

  final int tvId;
  final int seasonCount;
  final List<String> episodeNames;
  final String lineLabel;
  final void Function(int index) onPlay;
  final int initialSeason;
  final int selectedIndex;

  @override
  ConsumerState<_EpisodePickerSheet> createState() =>
      _EpisodePickerSheetState();
}

class _EpisodePickerSheetState extends ConsumerState<_EpisodePickerSheet> {
  late int _season = widget.initialSeason <= 0 ? 1 : widget.initialSeason;

  /// 正序/倒序（MM `MobileDetailScreen.java:1266-1275` 同语义）。
  EpisodeOrder _order = EpisodeOrder.ascending;

  /// 每 [kEpisodePageSize] 集一页；265 集的线路一次性铺 265 张卡又长又费，
  /// 分组后每页最多 50 张，页码条直接给「1-50 / 51-100 / …」。
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final ColorScheme base = Theme.of(context).colorScheme;
    final DetailDynamicColors dyn =
        widget.colors ?? DetailDynamicColors.fallback(base);
    final int seasons = widget.seasonCount > 0 ? widget.seasonCount : 1;
    final AsyncValue<TmdbSeasonInfo?> async = ref.watch(
      tmdbSeasonProvider((widget.tvId, _season)),
    );
    final TmdbSeasonInfo? info = async.value;
    // 站源集数才是可播真相：TMDB 只提供封面、标题、时长。
    final int total = widget.episodeNames.length;
    final List<TmdbEpisodeAir> official =
        info?.episodes ?? const <TmdbEpisodeAir>[];
    final Map<int, TmdbEpisodeAir> byNumber = <int, TmdbEpisodeAir>{
      for (final TmdbEpisodeAir e in official) e.episode: e,
    };
    final int rows = official.isEmpty ? total : official.length;
    // 分页 + 正序/倒序：265 集的线路一次性铺 265 张卡既长又卡，
    // 这里每页最多 kEpisodePageSize 张，页码条写清「1-50 / 51-100 / …」。
    final int pages = episodePageCount(rows);
    final int page = _page.clamp(0, pages - 1);
    final int mappedPage = _order == EpisodeOrder.ascending
        ? page
        : pages - 1 - page;
    final (int pageStart, int pageEnd) = episodePageBounds(rows, mappedPage);
    final List<int> shownRows = <int>[
      for (int i = pageStart; i < pageEnd; i++) i,
    ];
    if (_order == EpisodeOrder.descending) {
      // 倒序时页内也从大到小，与「第 265 集 → 第 216 集」一致。
      final List<int> flipped = shownRows.reversed.toList(growable: false);
      shownRows
        ..clear()
        ..addAll(flipped);
    }
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 2),
              child: Row(
                children: <Widget>[
                  Text(
                    '全部集数',
                    style: AppTextStyle.title3
                        .of(context)
                        .copyWith(color: dyn.textPrimary),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    color: dyn.iconSecondary,
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(
                '${widget.lineLabel} · 站源 $total 集',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: dyn.textSecondary),
              ),
            ),
            if (seasons > 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ConnectedButtonGroup(
                  height: 40,
                  showLabels: true,
                  accent: dyn.accent,
                  primaryFill: dyn.buttonPrimary,
                  onPrimaryFill: dyn.onButtonPrimary,
                  idleFill: dyn.segmentIdle,
                  idleFg: dyn.onSegmentIdle,
                  selectedEmphasis: dyn.segmentSelected,
                  onSelectedEmphasis: dyn.onSegmentSelected,
                  selectedFill: dyn.accentFill,
                  unselectedFill: dyn.surface,
                  unselectedFg: dyn.textSecondary,
                  actions: <ConnectedAction>[
                    for (int i = 0; i < seasons; i++)
                      ConnectedAction(
                        icon: Icons.calendar_month_rounded,
                        label: '第 ${i + 1} 季',
                        tooltip: '第 ${i + 1} 季',
                        selected: (i + 1) == _season,
                        onTap: () {
                          Haptics.tap();
                          setState(() => _season = i + 1);
                        },
                      ),
                  ],
                ),
              ),
            // 正序/倒序 + 页码：只有一页时只留下排序开关，页数 > 1 才出页码条。
            if (rows > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                child: Row(
                  children: <Widget>[
                    Text(
                      episodePageLabel(rows, mappedPage),
                      style: AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: dyn.textSecondary),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        Haptics.tap();
                        setState(() {
                          _order = _order == EpisodeOrder.ascending
                              ? EpisodeOrder.descending
                              : EpisodeOrder.ascending;
                          _page = 0;
                        });
                      },
                      icon: Icon(
                        _order == EpisodeOrder.ascending
                            ? Icons.south_rounded
                            : Icons.north_rounded,
                        size: 16,
                        color: dyn.accent,
                      ),
                      label: Text(
                        _order == EpisodeOrder.ascending ? '正序' : '倒序',
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: dyn.accent),
                      ),
                    ),
                  ],
                ),
              ),
            if (pages > 1)
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: pages,
                  separatorBuilder: (BuildContext _, int __) =>
                      const SizedBox(width: 8),
                  itemBuilder: (BuildContext context, int p) {
                    // 倒序时第 0 个分组就是最后一页，标签跟着显示顺序走，
                    // 否则会出现「点 1-50 却看到 251-265」。
                    final int labelPage = _order == EpisodeOrder.ascending
                        ? p
                        : pages - 1 - p;
                    final bool selected = p == page;
                    return Center(
                      child: TextButton(
                        onPressed: () {
                          if (selected) return;
                          Haptics.tap();
                          setState(() => _page = labelPage);
                        },
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          backgroundColor: selected
                              ? dyn.accentFill
                              : dyn.surface,
                          foregroundColor: selected
                              ? dyn.accent
                              : dyn.textSecondary,
                        ),
                        child: Text(
                          episodePageLabel(rows, labelPage),
                          style: AppTextStyle.caption1.of(context),
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 4),
            // 抽屉高度跟着内容走：3 集时不该撑满大半屏（用户看到的是「片子只有 3 集，
            // 下面却空出一大片」）。只在内容超过上限时才变成长列表滚动。
            // Flexible(loose)：新加的「页码 + 正序/倒序」行会吃掉高度，
            // 用 loose flex 让网格在剩余空间里收缩，而不是把 Column 顶出 19px
            // （真机 4.0 字号/小屏时同样会挤）。
            Flexible(
              fit: FlexFit.loose,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: episodePickerGridMaxHeight(
                    MediaQuery.sizeOf(context).height,
                  ),
                ),
                child: rows == 0
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                        child: Text(
                          '这个线路没有集数',
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: dyn.textMuted),
                        ),
                      )
                    : GridView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount:
                              MediaQuery.sizeOf(context).width >= 760
                              ? 3
                              : MediaQuery.sizeOf(context).width >= 520
                              ? 2
                              : 1,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          mainAxisExtent: 104,
                        ),
                        itemCount: shownRows.length,
                        itemBuilder: (BuildContext context, int slot) {
                          // slot 是「本页第几张」，i 才是站源列表里的真实下标。
                          final int i = shownRows[slot];
                          // 集号优先按集名解析（`S02E05` / `第05集` / `EP05` / `更新至22集`），
                          // 解析不出来才退回列表下标 —— 站源从第 11 集起排时，
                          // 用下标会整体错位，剧照和集号就全串了。
                          final int number = episodeNumberOf(
                            widget.episodeNames,
                            i,
                          );
                          final bool playable = number <= total;
                          final TmdbEpisodeAir? meta = byNumber[number];
                          final String title = playable
                              ? widget.episodeNames[i]
                              : (meta != null && meta.name.isNotEmpty
                                    ? meta.name
                                    : '第 $number 集');
                          final bool selected =
                              playable && i == widget.selectedIndex;
                          return Opacity(
                            opacity: playable ? 1 : 0.5,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: playable
                                  ? () {
                                      Haptics.tap();
                                      Navigator.of(context).maybePop();
                                      widget.onPlay(i);
                                    }
                                  : null,
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? dyn.thumbnailSelected.withValues(
                                          alpha: 0.14,
                                        )
                                      : dyn.surface,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    EpisodeThumb(
                                      episodeNumber: number,
                                      url: meta?.stillUrl ?? '',
                                      width: 118,
                                      height: 66,
                                      radius: 8,
                                      colors: dyn,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Text(
                                            '第 $number 集',
                                            style: AppTextStyle.caption2
                                                .of(context)
                                                .copyWith(color: dyn.textMuted),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            playable
                                                ? (meta != null &&
                                                          meta
                                                              .name
                                                              .isNotEmpty &&
                                                          meta.name != title
                                                      ? meta.name
                                                      : '')
                                                : '站源无此集 · ${meta?.name ?? ''}',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyle.caption1
                                                .of(context)
                                                .copyWith(
                                                  color: dyn.textPrimary,
                                                  height: 1.3,
                                                ),
                                          ),
                                          if (playable &&
                                              (meta?.runtimeMinutes ?? 0) > 0)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 2,
                                              ),
                                              child: Text(
                                                '${meta!.runtimeMinutes} 分钟',
                                                style: AppTextStyle.caption2
                                                    .of(context)
                                                    .copyWith(
                                                      color: dyn.textMuted,
                                                    ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (selected)
                                      Icon(
                                        Icons.play_circle_fill_rounded,
                                        size: 22,
                                        color: dyn.thumbnailSelected,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 从季数据里取某一集的官方剧照地址（没有就返回空串，交给占位）。
String stillForEpisode(TmdbSeasonInfo? info, int episodeNumber) {
  final List<TmdbEpisodeAir> episodes =
      info?.episodes ?? const <TmdbEpisodeAir>[];
  for (final TmdbEpisodeAir episode in episodes) {
    if (episode.episode == episodeNumber) {
      return episode.stillUrl;
    }
  }
  return '';
}

/// 站源第 [index] 条真正对应第几集。
///
/// 优先用集名里解析出的集号（移植自 MisaTV 的 `episode_normalizer`），
/// 因为站源集名常带 `S02E05`、`第05集`、`EP05`、`更新至22集`，而列表下标只是
/// 「第几条」。解析不出来时才退回 `index + 1`，行为与此前一致。
int episodeNumberOf(List<String> names, int index) {
  if (index >= 0 && index < names.length) {
    final int? parsed = normalizeEpisodeInfo(names[index]).episode;
    if (parsed != null && parsed > 0) {
      return parsed;
    }
  }
  return index + 1;
}

/// 按集名解析的集号取剧照；集名解析不出来时按列表下标取。
String stillForEpisodeAt(TmdbSeasonInfo? info, List<String> names, int index) =>
    stillForEpisode(info, episodeNumberOf(names, index));
