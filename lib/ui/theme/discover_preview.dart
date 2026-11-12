import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 外观设置里的「发现页实时预览」。
///
/// 用发现页的真实数据（TMDB 趋势）与同一套主题参数画一张缩小版页面：
/// Hero 大图、标题、评分/年份、海报横排、底部导航胶囊。这里只读 provider，
/// 不写任何状态，也不影响真实发现页的列表与观看记录。
class DiscoverLivePreview extends ConsumerWidget {
  const DiscoverLivePreview({super.key, required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<TmdbCard> cards =
        ref.watch(tmdbTrendingProvider('movie')).value ?? const <TmdbCard>[];
    final TmdbCard? hero = cards.isEmpty ? null : cards.first;
    final List<TmdbCard> row = cards.length > 1
        ? cards.sublist(1, cards.length.clamp(0, 5))
        : const <TmdbCard>[];
    final Color onHero = colorScheme.onPrimary;

    return ClipRRect(
      borderRadius: AppRadius.all(20),
      child: SizedBox(
        height: 236,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 背景：主题色 → 表面的渐变，和发现页 Hero 同一套取色。
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    colorScheme.primary,
                    Color.alphaBlend(
                      colorScheme.primary.withValues(alpha: 0.55),
                      colorScheme.surface,
                    ),
                  ],
                ),
              ),
            ),
            if (hero?.backdropUrl != null)
              Image.network(
                hero!.backdropUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '发现',
                        style: AppTextStyle.title2.of(context).copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      DecoratedBox(
                        decoration: ShapeDecoration(
                          color: colorScheme.surface.withValues(alpha: 0.72),
                          shape: const StadiumBorder(),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            'TMDB',
                            style: AppTextStyle.caption2.of(context).copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    hero?.title ?? '本周精选',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title2.of(context).copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hero == null
                        ? '发现页 · 真实数据加载后显示'
                        : '${hero.year.isEmpty ? '—' : hero.year} · '
                              '评分 ${hero.voteAverage.toStringAsFixed(1)} · 电影',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1.of(context).copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: row.isEmpty ? 4 : row.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final TmdbCard? card = row.isEmpty ? null : row[index];
                        return ClipRRect(
                          borderRadius: AppRadius.all(8),
                          child: SizedBox(
                            width: 54,
                            child: card?.posterUrl == null
                                ? DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: SurfaceLevel.floatingOf(
                                        colorScheme,
                                      ).colorOf(colorScheme),
                                    ),
                                  )
                                : Image.network(
                                    card!.posterUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: SurfaceLevel.floatingOf(
                                          colorScheme,
                                        ).colorOf(colorScheme),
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
          ],
        ),
      ),
    );
  }
}
