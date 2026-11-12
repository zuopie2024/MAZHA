import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/vod_ref.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/detail_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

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
              tooltip: '返回',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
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
                  _Note(text: '正在匹配 TMDB 资料…', icon: AppGlyphs.sync),
                ] else if (!configured) ...<Widget>[
                  const SizedBox(height: 12),
                  _Note(
                    text: '未配置 TMDB（我的 → 影视资料），当前仅显示站源资料',
                    icon: AppGlyphs.info,
                  ),
                ] else if (tmdb == null) ...<Widget>[
                  const SizedBox(height: 12),
                  _Note(
                    text: '未匹配到可信的 TMDB 资料，当前仅显示站源资料',
                    icon: AppGlyphs.info,
                  ),
                ],
                const SizedBox(height: 18),
                _Section(
                  title: '剧情简介',
                  child: Text(
                    _overview(tmdb),
                    style: AppTextStyle.body.of(context).copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
                _PeopleSection(tmdb: tmdb, primary: _primary.vod),
                const SizedBox(height: 18),
                _ResourceCenter(
                  hits: widget.hits,
                  selected: _selected,
                  onOpen: _selectResource,
                ),
                const SizedBox(height: 18),
                _SourcePanel(
                  key: ValueKey<String>(_hit.site.key + _hit.vod.vodId),
                  hit: _hit,
                ),
              ],
            ),
          ),
        ],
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
    return '该作品暂无简介';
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
      if (runtimeMinutes > 0) '$runtimeMinutes 分钟',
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
  const _PeopleSection({required this.tmdb, required this.primary});

  final TmdbInfo? tmdb;
  final Vod primary;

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
      '导演',
      directors.isNotEmpty ? directors.join(' / ') : fallbackDirector,
    );
    addRow('编剧', writers.join(' / '));
    addRow(
      '主演',
      cast.isNotEmpty
          ? cast.take(6).map((p) => p.name).join(' / ')
          : fallbackActor,
    );
    addRow('制作公司', companies.take(3).join(' / '));
    addRow('播出平台', networks.take(3).join(' / '));

    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return _Section(
      title: '影视资料',
      child: Column(children: rows),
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
            Text(
              '线路与选集',
              style: AppTextStyle.headline.of(context, emphasized: true),
            ),
            const SizedBox(width: 8),
            Text(
              widget.hit.sourceName,
              style: AppTextStyle.caption1.of(
                context,
              ).copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 10),
        detail.when(
          loading: () => const _Note(text: '正在读取该来源的线路…', icon: AppGlyphs.sync),
          error: (Object error, _) => _Note(text: '该来源无响应：$error', icon: AppGlyphs.warning),
          data: (Vod? vod) {
            if (vod == null) {
              return const _Note(text: '该来源没有返回详情', icon: AppGlyphs.info);
            }
            final List<EpisodeGroup> groups = vod.episodeGroups;
            if (groups.isEmpty) {
              return const _Note(text: '该来源没有可用线路', icon: AppGlyphs.info);
            }
            final int gi = _group.clamp(0, groups.length - 1);
            final EpisodeGroup group = groups[gi];
            final List<Episode> episodes = group.episodes;
            final int shown = _expanded ? episodes.length : 24;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '线路',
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
                        label: groups[i].flag.isEmpty
                            ? '线路 ${i + 1}'
                            : groups[i].flag,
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
                      '选集',
                      style: AppTextStyle.caption1.of(
                        context,
                      ).copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '共 ${episodes.length} 集',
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
                              ? '收起'
                              : '查看全部 ${episodes.length} 集',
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
    return Material(
      color: SurfaceLevel.block.colorOf(colorScheme),
      borderRadius: AppRadius.all(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(label, style: AppTextStyle.caption1.of(context)),
        ),
      ),
    );
  }
}

///
/// 点击只在**当前页内**切换来源（不 push 第二层详情、不叠加旧页面）。
/// 资源中心：这部作品在**真实站源**里的全部命中。
///
/// 点击只在**当前页内**切换来源（不 push 第二层详情、不叠加旧页面）。
class _ResourceCenter extends StatelessWidget {
  const _ResourceCenter({
    required this.hits,
    required this.selected,
    required this.onOpen,
  });

  final List<AggregateHit> hits;
  final int selected;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final sources = hits.map((h) => h.sourceName).toSet().length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '资源中心',
              style: AppTextStyle.headline.of(context, emphasized: true),
            ),
            const SizedBox(width: 8),
            Text(
              '${hits.length} 个资源 · $sources 个来源',
              style: AppTextStyle.caption1.of(
                context,
              ).copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 10),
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
