import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/ui/context.dart';

/// 播放页视频下方的影视信息区：当前来源、预览式选集、演员、平台、
/// 详细信息与猜你喜欢。数据全部来自 TMDB 与站源真实字段，缺数据整节隐藏。
class PlayerMediaInfo extends StatelessWidget {
  const PlayerMediaInfo({
    super.key,
    required this.vod,
    required this.tmdb,
    required this.groups,
    required this.flag,
    required this.currentEpisodeId,
    required this.onSelectEpisode,
    required this.onOpenAllEpisodes,
    this.onOpenRecommendation,
  });

  final Vod? vod;
  final TmdbInfo? tmdb;
  final List<EpisodeGroup> groups;
  final String flag;
  final String currentEpisodeId;
  final ValueChanged<Episode> onSelectEpisode;
  final VoidCallback onOpenAllEpisodes;
  final ValueChanged<TmdbCard>? onOpenRecommendation;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    final EpisodeGroup? group = _currentGroup();
    final List<TmdbPerson> cast = tmdb?.cast ?? const <TmdbPerson>[];
    final List<TmdbProvider> providers = tmdb?.providers ?? const <TmdbProvider>[];
    final List<String> genres = tmdb?.genres ?? const <String>[];
    final List<TmdbCard> recommendations =
        tmdb?.recommendations ?? const <TmdbCard>[];
    final String overview = _overview();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (overview.isNotEmpty) ...<Widget>[
          Text(
            overview,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (group != null && group.episodes.isNotEmpty) ...<Widget>[
          Row(
            children: <Widget>[
              Text('选集', style: text.titleSmall),
              const SizedBox(width: 8),
              Text(
                '共 ${group.episodes.length} 集',
                style: text.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: onOpenAllEpisodes,
                child: const Text('查看全部集数'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final Episode episode in group.episodes.take(6))
                _EpisodeChip(
                  label: _episodeLabel(episode, group),
                  selected: episode.url == currentEpisodeId ||
                      episode.name == currentEpisodeId,
                  onTap: () => onSelectEpisode(episode),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (cast.isNotEmpty) ...<Widget>[
          Text('演员', style: text.titleSmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cast.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (BuildContext context, int index) => SizedBox(
                width: 76,
                child: Column(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 26,
                      child: Text(cast[index].name.characters.firstOrNull ?? '?'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      cast[index].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: text.labelSmall,
                    ),
                    if (cast[index].role.isNotEmpty)
                      Text(
                        cast[index].role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: text.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (providers.isNotEmpty) ...<Widget>[
          Text('播出平台', style: text.titleSmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 84,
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
          const SizedBox(height: 18),
        ],
        if (genres.isNotEmpty) ...<Widget>[
          Text('类型', style: text.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String genre in genres) Chip(label: Text(genre)),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (_detailRows().isNotEmpty) ...<Widget>[
          Text('详细信息', style: text.titleSmall),
          const SizedBox(height: 8),
          for (final (String, String) row in _detailRows())
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 84,
                    child: Text(
                      row.$1,
                      style: text.labelMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(child: Text(row.$2, style: text.bodySmall)),
                ],
              ),
            ),
          const SizedBox(height: 18),
        ],
        if (recommendations.isNotEmpty) ...<Widget>[
          Text('猜你喜欢', style: text.titleSmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 200,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recommendations.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (BuildContext context, int index) {
                final TmdbCard card = recommendations[index];
                return GestureDetector(
                  onTap: onOpenRecommendation == null
                      ? null
                      : () => onOpenRecommendation!(card),
                  child: SizedBox(
                    width: 106,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: AspectRatio(
                            aspectRatio: 2 / 3,
                            child: card.posterUrl.isEmpty
                                ? ColoredBox(
                                    color: colorScheme.primaryContainer,
                                  )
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
                          style: text.labelMedium,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  EpisodeGroup? _currentGroup() {
    for (final EpisodeGroup group in groups) {
      if (group.flag == flag) return group;
    }
    return groups.isEmpty ? null : groups.first;
  }

  String _episodeLabel(Episode episode, EpisodeGroup group) {
    final int index = group.episodes.indexOf(episode) + 1;
    final String name = episode.name.trim();
    return name.isEmpty ? '$index' : name;
  }

  String _overview() {
    final String fromTmdb = tmdb?.overview.trim() ?? '';
    if (fromTmdb.isNotEmpty) return fromTmdb;
    final String fromVod = vod?.vodContent.trim() ?? '';
    return fromVod.replaceAll(RegExp(r'<[^>]+>'), '').trim();
  }

  List<(String, String)> _detailRows() {
    final List<(String, String)> rows = <(String, String)>[];
    void add(String label, String value) {
      final String trimmed = value.trim();
      if (trimmed.isEmpty || trimmed == '0') return;
      rows.add((label, trimmed));
    }

    final TmdbInfo? info = tmdb;
    if (info != null) {
      add('状态', info.status);
      add('原始标题', info.originalTitle);
      add('地区', info.countries.join(' / '));
      add('上映日期', info.releaseDate);
      if (info.kind == TmdbKind.movie) {
        if (info.runtimeMinutes > 0) add('片长', '${info.runtimeMinutes} 分钟');
      } else {
        if (info.seasonCount > 0) add('季数', '${info.seasonCount}');
        if (info.episodeCount > 0) add('集数', '${info.episodeCount}');
      }
    }
    add('年份', vod?.vodYear ?? '');
    add('备注', vod?.vodRemarks ?? '');
    return rows;
  }
}

class _EpisodeChip extends StatelessWidget {
  const _EpisodeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colorScheme.primary : colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
