import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/ui/detail/detail_accent.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';

import 'detail_dynamic_colors.dart';

import 'package:m3_catvod/ui/widgets/tmdb_picture.dart';

/// TMDB **资料季**（P1-D1）。
///
/// 硬约束（决策一）：
/// - 只有这一处会因为切季而变化；
/// - 站源线路、选集、集名、顺序、播放索引**一律不读**这里的数据；
/// - 不做站源分季映射，不推导集数对应关系；
/// - 界面上必须写明「TMDB 资料季」，不得伪装成真实播放季切换。
class DetailSeasonSection extends ConsumerStatefulWidget {
  const DetailSeasonSection({
    super.key,
    required this.tvId,
    required this.seasonCount,
  });

  final int tvId;
  final int seasonCount;

  @override
  ConsumerState<DetailSeasonSection> createState() =>
      _DetailSeasonSectionState();
}

class _DetailSeasonSectionState extends ConsumerState<DetailSeasonSection> {
  int _season = 1;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    if (widget.seasonCount <= 0) {
      return const SizedBox.shrink();
    }
    final int selected = _season.clamp(1, widget.seasonCount);
    final AsyncValue<TmdbSeasonInfo?> season = ref.watch(
      tmdbSeasonProvider((widget.tvId, selected)),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'TMDB 资料季',
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: DetailDynamicScope.of(context).selectedBackground
                      .withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '资料',
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(
                        color: DetailDynamicScope.of(context).selectedOutline,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '只切换 TMDB 资料，站源线路与选集不变',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.seasonCount,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final int number = index + 1;
                final Color accent = DetailAccentScope.colorOf(context);
                return ChoiceChip(
                  label: Text('第 $number 季'),
                  selected: number == selected,
                  selectedColor: accent.withValues(alpha: 0.18),
                  labelStyle: TextStyle(
                    color: number == selected
                        ? accent
                        : colorScheme.onSurfaceVariant,
                    fontWeight: number == selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
                  onSelected: (_) {
                    Haptics.tap();
                    setState(() => _season = number);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          season.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (_, _) => Text(
              '这一季的资料暂时取不到',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            data: (TmdbSeasonInfo? info) {
              if (info == null) {
                return Text(
                  'TMDB 没有这一季的资料',
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (info.posterUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: AppRadius.all(12),
                      child: SizedBox(
                        width: 72,
                        height: 108,
                        child: TmdbPicture(
                          urls: <String>[info.posterUrl],
                          label: '季海报',
                          showErrorLabel: false,
                        ),
                      ),
                    ),
                  if (info.posterUrl.isNotEmpty) const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          info.name.isEmpty ? '第 $selected 季' : info.name,
                          style: AppTextStyle.callout.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          <String>[
                            if (info.airDate.isNotEmpty) info.airDate,
                            if (info.episodeCount > 0) '${info.episodeCount} 集',
                          ].join(' · '),
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        if (info.overview.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Text(
                            info.overview,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.body
                                .of(context)
                                .copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  height: 1.45,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: SurfaceLevel.block.colorOf(colorScheme),
              borderRadius: AppRadius.all(12),
            ),
            child: Text(
              '选集与线路以站源为准，不随资料季变化',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
