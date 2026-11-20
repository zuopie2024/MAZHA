import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/vod_ref.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/detail_actions.dart';
import 'package:m3_catvod/ui/detail/detail_favorite_button.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/detail/detail_section_order.dart';
import 'package:m3_catvod/l10n/app_strings.dart';

AppStrings _s(BuildContext context) => AppStrings.of(context);

/// SOURCE-P3-2：MAZHA 统一影视详情页。
///
/// 资料来自 TMDB（可能没有），资源来自真实站源命中（一定有）。
/// 两者彻底解耦：TMDB 没密钥 / 没匹配上，页面照常展示、照常能进原站选集播放。
class UnifiedDetailView extends ConsumerStatefulWidget {
  const UnifiedDetailView({
    super.key,
    required this.title,
    required this.year,
    required this.hits,
  });

  final String title;
  final String year;
  final List<AggregateHit> hits;

  @override
  ConsumerState<UnifiedDetailView> createState() => _UnifiedDetailViewState();
}

class _UnifiedDetailViewState extends ConsumerState<UnifiedDetailView> {
  /// 当前在页内选中的资源来源（不跳页、不叠加第二层详情）。
  int _selected = 0;

  AggregateHit get _hit =>
      _selected >= 0 && _selected < widget.hits.length
      ? widget.hits[_selected]
      : widget.hits.first;

  AggregateHit get _primary => widget.hits.first;

  TmdbQuery get _query => TmdbQuery(
    title: widget.title,
    year: widget.year.isNotEmpty ? widget.year : _primary.vod.vodYear,
    typeName: _primary.vod.typeName,
  );

  void _selectResource(int index) {
    if (index == _selected) return;
    Haptics.tap();
    setState(() => _selected = index);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final info = ref.watch(tmdbInfoProvider(_query));
    final tmdb = info.value;
    final loading = info.isLoading;
    final configured =
        ref.watch(tmdbApiKeyProvider).value?.isNotEmpty ?? false;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            pinned: true,
            expandedHeight: 320,
            backgroundColor: colorScheme.surface,
            leading: GlassIconButton(
              glyph: AppGlyphs.arrowBack,
              tooltip: _s(context).id('detail.back'),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: DetailFavoriteButton(
                  siteKey: _hit.site.key,
                  vod: _hit.vod,
                  strings: (String key) => _s(context).id(key),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: _Hero(
                title: tmdb?.title.isNotEmpty == true ? tmdb!.title : widget.title,
                posterUrl: tmdb?.posterUrl.isNotEmpty == true
                    ? tmdb!.posterUrl
                    : _primary.vod.vodPic,
                backdropUrl: tmdb?.backdropUrl ?? '',
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            sliver: SliverList.list(
              children: <Widget>[
                _TitleBlock(
                  title: tmdb?.title.isNotEmpty == true ? tmdb!.title : widget.title,
                  originalTitle: tmdb?.originalTitle ?? '',
                  year: (tmdb?.year.isNotEmpty == true
                      ? tmdb!.year
                      : (widget.year.isNotEmpty
                            ? widget.year
                            : _primary.vod.vodYear)),
                  genres: tmdb?.genres ?? const <String>[],
                  area: _primary.vod.vodArea,
                  rating: tmdb?.voteAverage ?? 0,
                  runtimeMinutes: tmdb?.runtimeMinutes ?? 0,
                ),
                if (loading) ...<Widget>[
                  const SizedBox(height: 12),
                  _Note(text: _s(context).id('detail.matchingTmdb'), icon: AppGlyphs.sync),
                ] else if (!configured) ...<Widget>[
                  const SizedBox(height: 12),
                  _Note(
                    text: _s(context).id('detail.tmdbNotConfigured'),
                    icon: AppGlyphs.info,
                  ),
                ] else if (tmdb == null) ...<Widget>[
                  const SizedBox(height: 12),
                  _Note(
                    text: _s(context).id('detail.tmdbUnmatched'),
                    icon: AppGlyphs.info,
                  ),
                ],
                const SizedBox(height: 18),
                _Section(
                  title: _s(context).id('detail.synopsis'),
                  child: Text(
                    _overview(tmdb),
                    style: AppTextStyle.body.of(context).copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
                // 顺序固定（见 detail_section_order.dart）：
                // 演员及人物 → 线路与选集 → 类型 → 制作公司 → 猜你喜欢 → 资源中心。
                _PeopleSection(
                  tmdb: tmdb,
                  primary: _primary.vod,
                  onOpenPerson: _openPerson,
                ),
                _Section(
                  title: _s(context).id('detail.linesAndEpisodes'),
                  child: _SourcePanel(
                    key: ValueKey<String>(_hit.site.key + _hit.vod.vodId),
                    hit: _hit,
                  ),
                ),
                _ChipsSection(
                  title: _s(context).id('detail.genres'),
                  items: tmdb?.genres ?? const <String>[],
                ),
                _ChipsSection(
                  title: _s(context).id('detail.companies'),
                  items: <String>[
                    ...?tmdb?.companies,
                    ...?tmdb?.networks,
                  ],
                ),
                _RecommendSection(
                  items: tmdb?.recommendations ?? const <TmdbCard>[],
                  onTap: (TmdbCard card) => _openRecommendation(card),
                ),
                _CollapsedSection(
                  title: _s(context).id('detail.resources'),
                  count: widget.hits.length,
                  summary: ResourceCenterState().summary(
                    sourceCount: widget.hits.length,
                    currentSource: _hit.sourceName,
                  ),
                  child: _ResourceCenter(
                    hits: widget.hits,
                    selected: _selected,
                    onOpen: _selectResource,
                    showHeader: false,
                  ),
                ),
                // 平台 / 剧照 / 结构化字段收进末尾的紧凑信息区，不打断主内容顺序。
                _CompactInfo(
                  providers: tmdb?.providers ?? const <TmdbProvider>[],
                  stills: tmdb?.stills ?? const <TmdbImage>[],
                  tmdb: tmdb,
                  vod: _primary.vod,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openPerson(TmdbPerson person) {
    Haptics.tap();
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(person.name),
        content: Text(
          person.role.isEmpty
              ? _s(context).id('detail.cast')
              : _s(context).idf('detail.asRole', <String, String>{
                  'role': person.role,
                }),
          style: AppTextStyle.body.of(context),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_s(context).id('detail.close')),
          ),
        ],
      ),
    );
  }

  /// 猜你喜欢：仍然进入同一套 UnifiedDetailView，不新建第二套详情页。
  Future<void> _openRecommendation(TmdbCard card) async {
    final String keyword = card.title.trim();
    if (keyword.isEmpty) return;
    Haptics.tap();
    final NavigatorState navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Text(_s(context).id('detail.matchingSources')),
              ],
            ),
          ),
        ),
      ),
    );
    List<AggregateHit> hits;
    try {
      hits = await ref.read(aggregateSearchProvider(keyword).future);
    } catch (_) {
      hits = const <AggregateHit>[];
    }
    if (!mounted) return;
    navigator.pop();
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: card.title, year: card.year, hits: hits),
      ),
    );
  }

  String _overview(TmdbInfo? tmdb) {
    if (tmdb != null && tmdb.overview.isNotEmpty) {
      return tmdb.overview;
    }
    final content = _primary.vod.vodContent.trim();
    if (content.isNotEmpty) {
      return content.replaceAll(RegExp(r'<[^>]+>'), '').trim();
    }
    return _s(context).id('detail.noSynopsis');
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.title,
    required this.posterUrl,
    required this.backdropUrl,
  });

  final String title;
  final String posterUrl;
  final String backdropUrl;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (backdropUrl.isNotEmpty)
          VodImage(url: backdropUrl)
        else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  colorScheme.primaryContainer,
                  colorScheme.surface,
                ],
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                colorScheme.surface.withValues(alpha: 0.10),
                colorScheme.surface.withValues(alpha: 0.92),
              ],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 12,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              ClipRRect(
                borderRadius: AppRadius.all(14),
                child: SizedBox(
                  width: 96,
                  height: 140,
                  child: posterUrl.isEmpty
                      ? ColoredBox(color: colorScheme.surfaceContainerHighest)
                      : VodImage(url: posterUrl),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title1.of(context, emphasized: true),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.title,
    required this.originalTitle,
    required this.year,
    required this.genres,
    required this.area,
    required this.rating,
    required this.runtimeMinutes,
  });

  final String title;
  final String originalTitle;
  final String year;
  final List<String> genres;
  final String area;
  final double rating;
  final int runtimeMinutes;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    const caption = AppTextStyle.caption1;
    final tags = <String>[
      if (year.isNotEmpty) year,
      if (area.isNotEmpty) area,
      if (runtimeMinutes > 0) _s(context).idf('detail.minutes', <String, String>{'count': '$runtimeMinutes'}),
      ...genres.take(3),
      if (rating > 0) 'TMDB ${rating.toStringAsFixed(1)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (originalTitle.isNotEmpty && originalTitle != title)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              originalTitle,
              style: caption.of(
                context,
              ).copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final tag in tags)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: SurfaceLevel.block.colorOf(colorScheme),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  tag,
                  style: caption.of(
                    context,
                  ).copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.icon});

  final String text;
  final Glyph icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GlyphIcon(icon, size: 16, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: AppTextStyle.caption1.of(
              context,
            ).copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: AppTextStyle.headline.of(context, emphasized: true),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// 演员 / 导演 / 编剧 / 制作公司 / 播出平台。
///
/// 只显示**真实拿到**的字段：TMDB 没有就不出现这一行，站源也没有就整节不显示。
class _PeopleSection extends StatelessWidget {
  const _PeopleSection({
    required this.tmdb,
    required this.primary,
    required this.onOpenPerson,
  });

  final TmdbInfo? tmdb;
  final Vod primary;
  final ValueChanged<TmdbPerson> onOpenPerson;

  @override
  Widget build(BuildContext context) {
    final directors = tmdb?.directors ?? const <String>[];
    final writers = tmdb?.writers ?? const <String>[];
    final cast = tmdb?.cast ?? const <TmdbPerson>[];
    final companies = tmdb?.companies ?? const <String>[];
    final networks = tmdb?.networks ?? const <String>[];

    // TMDB 缺失时退回站源自带的导演/演员（站源有就显示，没有就不显示）。
    final fallbackDirector = primary.vodDirector.trim();
    final fallbackActor = primary.vodActor.trim();

    final rows = <Widget>[];
    void addRow(String label, String value) {
      if (value.trim().isEmpty) {
        return;
      }
      rows.add(_InfoRow(label: label, value: value));
    }

    addRow(
      _s(context).id('detail.director'),
      directors.isNotEmpty ? directors.join(' / ') : fallbackDirector,
    );
    addRow(_s(context).id('detail.writers'), writers.join(' / '));
    addRow(
      _s(context).id('detail.starring'),
      cast.isNotEmpty
          ? cast.take(6).map((p) => p.name).join(' / ')
          : fallbackActor,
    );
    addRow(_s(context).id('detail.companies'), companies.take(3).join(' / '));
    addRow(_s(context).id('detail.networks'), networks.take(3).join(' / '));

    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return _Section(
      title: _s(context).id('detail.people'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (cast.isNotEmpty) SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cast.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (BuildContext context, int index) => GestureDetector(
                onTap: () => onOpenPerson(cast[index]),
                child: SizedBox(
                  width: 76,
                  child: Column(
                    children: <Widget>[
                      CircleAvatar(
                        radius: 26,
                        child: Text(
                          cast[index].name.characters.firstOrNull ?? '?',
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        cast[index].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      if (cast[index].role.isNotEmpty)
                        Text(
                          cast[index].role,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ...rows,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: AppTextStyle.caption1.of(
                context,
              ).copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTextStyle.body.of(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// 页内资源面板：当前选中来源的线路与选集。
///
/// P3-2 纠偏：这里取代「点资源 → 打开第二个详情页」的旧链路，
/// 切换来源只重建本面板，选中的集数直接交给播放器。
class _SourcePanel extends ConsumerStatefulWidget {
  const _SourcePanel({super.key, required this.hit});

  final AggregateHit hit;

  @override
  ConsumerState<_SourcePanel> createState() => _SourcePanelState();
}

class _SourcePanelState extends ConsumerState<_SourcePanel> {
  int _group = 0;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final query = (siteKey: widget.hit.site.key, vodId: widget.hit.vod.vodId);
    final detail = ref.watch(detailProvider(query));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Flexible(
              child: Text(
                _s(context).id('detail.linesAndEpisodes'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.hit.sourceName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(
                  context,
                ).copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        detail.when(
          loading: () => _Note(text: _s(context).id('detail.loadingLines'), icon: AppGlyphs.sync),
          error: (Object error, _) => _Note(text: _s(context).idf('detail.sourceError', <String, String>{'error': '$error'}), icon: AppGlyphs.warning),
          data: (Vod? vod) {
            if (vod == null) {
              return _Note(text: _s(context).id('detail.sourceNoDetail'), icon: AppGlyphs.info);
            }
            final List<EpisodeGroup> groups = vod.episodeGroups;
            if (groups.isEmpty) {
              return _Note(text: _s(context).id('detail.sourceNoLine'), icon: AppGlyphs.info);
            }
            final int gi = _group.clamp(0, groups.length - 1);
            final EpisodeGroup group = groups[gi];
            final List<Episode> episodes = group.episodes;
            final int shown = _expanded ? episodes.length : 24;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _s(context).id('detail.line'),
                  style: AppTextStyle.caption1.of(
                    context,
                  ).copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (var i = 0; i < groups.length; i++)
                      _LineChip(
                        // 显示名统一走 EpisodeGroup.label（用户确认的夸父原/夸父智/嘟嘟无限；
                        // 未映射的线路显示站源原始名）；flag 只给 spider 用，不进 UI。
                        label: groups[i].label.isEmpty
                            ? _s(context).idf('detail.lineN', <String, String>{'index': '${i + 1}'})
                            : groups[i].label,
                        count: groups[i].episodes.length,
                        selected: i == gi,
                        onTap: () => setState(() {
                          _group = i;
                          _expanded = false;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Text(
                      _s(context).id('detail.episodes'),
                      style: AppTextStyle.caption1.of(
                        context,
                      ).copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _s(context).idf('detail.totalEpisodes', <String, String>{'count': '${episodes.length}'}),
                      style: AppTextStyle.caption1.of(
                        context,
                      ).copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    const Spacer(),
                    if (episodes.length > 24)
                      TextButton(
                        onPressed: () =>
                            setState(() => _expanded = !_expanded),
                        child: Text(
                          _expanded
                              ? _s(context).id('detail.collapse')
                              : _s(context).idf('detail.showAllEpisodes', <String, String>{'count': '${episodes.length}'}),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (int i = 0; i < episodes.take(shown).length; i++)
                      _EpisodeChip(
                        label: _episodeLabel(episodes[i], i),
                        onTap: () => playSourceEpisode(
                          context,
                          siteKey: widget.hit.site.key,
                          vod: vod,
                          group: group,
                          episode: episodes[i],
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  String _episodeLabel(Episode episode, int index) {
    final String name = episode.name.trim();
    if (name.isEmpty || _looksLikeFile(name)) return '${index + 1}';
    return name.length > 12 ? '${name.substring(0, 12)}…' : name;
  }

  bool _looksLikeFile(String name) {
    return RegExp(
      r'\.(mp4|mkv|avi|flv|ts|m4s|m3u8|mov|wmv)$',
      caseSensitive: false,
    ).hasMatch(name);
  }
}

class _LineChip extends StatelessWidget {
  const _LineChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Material(
      color: selected
          ? colorScheme.primary.withValues(alpha: 0.14)
          : SurfaceLevel.block.colorOf(colorScheme),
      borderRadius: AppRadius.all(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '$label · $count',
            style: AppTextStyle.caption1.of(context).copyWith(
              color: selected ? colorScheme.primary : colorScheme.onSurface,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _EpisodeChip extends StatelessWidget {
  const _EpisodeChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    // 命中区放大到 44×40：原来 12/8 的内边距在窄屏上只有 ~26pt 高，
    // 手指稍微偏一点就落到空白处，被当成「点了没反应」。
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
      child: Material(
        color: SurfaceLevel.block.colorOf(colorScheme),
        borderRadius: AppRadius.all(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(label, style: AppTextStyle.caption1.of(context)),
            ),
          ),
        ),
      ),
    );
  }
}

///
/// 点击只在**当前页内**切换来源（不 push 第二层详情、不叠加旧页面）。
/// 可折叠区块：默认收起，只显示一行摘要；点击标题展开完整内容。
class _CollapsedSection extends StatefulWidget {
  const _CollapsedSection({
    required this.title,
    required this.count,
    required this.summary,
    required this.child,
  });

  final String title;
  final int count;
  final String summary;
  final Widget child;

  @override
  State<_CollapsedSection> createState() => _CollapsedSectionState();
}

class _CollapsedSectionState extends State<_CollapsedSection> {
  final ResourceCenterState _state = ResourceCenterState();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 18),
        Material(
          color: SurfaceLevel.block.colorOf(colorScheme),
          borderRadius: AppRadius.all(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(_state.toggle),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.title,
                          style: AppTextStyle.callout.of(context, emphasized: true),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.summary,
                          style: AppTextStyle.caption1.of(context).copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _state.expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_state.expanded) ...<Widget>[
          const SizedBox(height: 10),
          widget.child,
        ],
      ],
    );
  }
}

/// 末尾紧凑信息区：平台、剧照、结构化字段集中在这里，不再插在主内容顺序中间。
class _CompactInfo extends StatelessWidget {
  const _CompactInfo({
    required this.providers,
    required this.stills,
    required this.tmdb,
    required this.vod,
  });

  final List<TmdbProvider> providers;
  final List<TmdbImage> stills;
  final TmdbInfo? tmdb;
  final dynamic vod;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _ProvidersSection(providers: providers),
        _StillsSection(stills: stills),
        _DetailInfoSection(tmdb: tmdb, vod: vod),
      ],
    );
  }
}

/// 资源中心：这部作品在**真实站源**里的全部命中。
///
/// 点击只在**当前页内**切换来源（不 push 第二层详情、不叠加旧页面）。
class _ResourceCenter extends StatelessWidget {
  const _ResourceCenter({
    required this.hits,
    required this.selected,
    required this.onOpen,
    this.showHeader = true,
  });

  final List<AggregateHit> hits;
  final int selected;
  final ValueChanged<int> onOpen;

  /// 外层已经有标题时不再重复渲染标题行。
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final sources = hits.map((h) => h.sourceName).toSet().length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showHeader)
        Row(
          children: <Widget>[
            Flexible(
              child: Text(
                _s(context).id('detail.resources'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _s(context).idf('detail.resourceSummary', <String, String>{
                  'resources': '${hits.length}',
                  'sources': '$sources',
                }),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(
                  context,
                ).copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        if (showHeader) const SizedBox(height: 10),
        for (var i = 0; i < hits.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: i == selected
                  ? colorScheme.primary.withValues(alpha: 0.10)
                  : SurfaceLevel.block.colorOf(colorScheme),
              borderRadius: AppRadius.all(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpen(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    hits[i].vod.vodName.isEmpty
                                        ? hits[i].sourceName
                                        : hits[i].vod.vodName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.callout.of(
                                      context,
                                      emphasized: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    hits[i].sourceName,
                                    style: AppTextStyle.caption2
                                        .of(context)
                                        .copyWith(color: colorScheme.primary),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              <String>[
                                if (hits[i].vod.vodYear.isNotEmpty)
                                  hits[i].vod.vodYear,
                                hits[i].vod.vodRemarks,
                                describeVodRef(hits[i].vodId),
                              ].where((e) => e.trim().isNotEmpty).join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.caption1.of(
                                context,
                              ).copyWith(color: colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      GlyphIcon(
                        AppGlyphs.chevronForward,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProvidersSection extends StatelessWidget {
  const _ProvidersSection({required this.providers});

  final List<TmdbProvider> providers;

  @override
  Widget build(BuildContext context) {
    if (providers.isEmpty) return const SizedBox.shrink();
    final ColorScheme colorScheme = context.colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.networks'),
        child: SizedBox(
          height: 86,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: providers.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int index) {
              final TmdbProvider provider = providers[index];
              return SizedBox(
                width: 64,
                child: Column(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: provider.logoUrl.isEmpty
                            ? ColoredBox(color: colorScheme.primaryContainer)
                            : Image.network(
                                provider.logoUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => ColoredBox(
                                  color: colorScheme.primaryContainer,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      provider.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: text.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ChipsSection extends StatelessWidget {
  const _ChipsSection({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: title,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final String item in items) Chip(label: Text(item)),
          ],
        ),
      ),
    );
  }
}

class _StillsSection extends StatelessWidget {
  const _StillsSection({required this.stills});

  final List<TmdbImage> stills;

  @override
  Widget build(BuildContext context) {
    if (stills.isEmpty) return const SizedBox.shrink();
    final TmdbImageService images = TmdbImageService(TmdbImageService.active);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.stills'),
        child: SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: stills.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (BuildContext context, int index) {
              final String? url = images.url(
                stills[index].path,
                TmdbImageKind.still,
              );
              if (url == null) return const SizedBox.shrink();
              return GestureDetector(
                onTap: () => _preview(context, url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(url, fit: BoxFit.cover),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _preview(BuildContext context, String url) {
    Haptics.tap();
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          maxScale: 4,
          child: Image.network(url, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

class _DetailInfoSection extends StatelessWidget {
  const _DetailInfoSection({required this.tmdb, required this.vod});

  final TmdbInfo? tmdb;
  final Vod vod;

  @override
  Widget build(BuildContext context) {
    final List<(String, String)> rows = <(String, String)>[];
    void add(String label, String value) {
      if (value.trim().isEmpty || value.trim() == '0') return;
      rows.add((label, value.trim()));
    }

    final TmdbInfo? info = tmdb;
    if (info != null) {
      add(_s(context).id('detail.status'), info.status);
      add(_s(context).id('detail.originalTitle'), info.originalTitle);
      add(_s(context).id('detail.originalLanguage'), info.originalLanguage);
      add(_s(context).id('detail.region'), info.countries.join(' / '));
      add(_s(context).id('detail.releaseDate'), info.releaseDate);
      if (info.kind == TmdbKind.movie) {
        if (info.runtimeMinutes > 0) add(_s(context).id('detail.runtime'), _s(context).idf('detail.minutes', <String, String>{'count': '${info.runtimeMinutes}'}));
      } else {
        if (info.seasonCount > 0) add(_s(context).id('detail.seasons'), '${info.seasonCount}');
        if (info.episodeCount > 0) add(_s(context).id('detail.episodeCount'), '${info.episodeCount}');
      }
    }
    add(_s(context).id('detail.sourceYear'), vod.vodYear);
    add(_s(context).id('detail.sourceArea'), vod.vodArea);
    add(_s(context).id('detail.sourceRemarks'), vod.vodRemarks);

    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.details'),
        child: Column(
          children: <Widget>[
            for (final (String, String) row in rows)
              _InfoRow(label: row.$1, value: row.$2),
          ],
        ),
      ),
    );
  }
}

class _RecommendSection extends StatelessWidget {
  const _RecommendSection({required this.items, required this.onTap});

  final List<TmdbCard> items;
  final ValueChanged<TmdbCard> onTap;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final ColorScheme colorScheme = context.colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.youMayLike'),
        child: SizedBox(
          height: 206,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int index) {
              final TmdbCard card = items[index];
              return GestureDetector(
                onTap: () => onTap(card),
                child: SizedBox(
                  width: 108,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: card.posterUrl.isEmpty
                              ? ColoredBox(color: colorScheme.primaryContainer)
                              : Image.network(
                                  card.posterUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => ColoredBox(
                                    color: colorScheme.primaryContainer,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        card.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}