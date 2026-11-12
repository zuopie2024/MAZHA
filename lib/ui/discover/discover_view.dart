import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/settings/tmdb_section.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 把 TMDB 的失败分类翻译成一句人话，避免所有情况都显示「暂无数据」。
String _feedReason(WidgetRef ref, String kind) {
  final TmdbFeed<TmdbCard>? feed = ref.watch(tmdbFeedProvider(kind)).value;
  if (feed == null) return 'TMDB 暂无返回数据';
  final String detail = feed.message.trim();
  final String suffix = detail.isEmpty ? '' : '：$detail';
  switch (feed.failure) {
    case TmdbFailureKind.notConfigured:
      return '未配置 TMDB 凭据（我的 → 外观 → TMDB 影视资料）';
    case TmdbFailureKind.auth:
      return 'TMDB 认证失败 AUTH（401）$suffix';
    case TmdbFailureKind.network:
      return 'TMDB 网络不可达 NETWORK$suffix';
    case TmdbFailureKind.http:
      return 'TMDB 服务端错误 HTTP$suffix';
    case TmdbFailureKind.parse:
      return 'TMDB 响应解析失败 PARSE$suffix';
    case TmdbFailureKind.match:
      return 'TMDB 返回 0 条 MATCH';
    case TmdbFailureKind.ok:
      return 'TMDB 暂无返回数据';
    case TmdbFailureKind.ui:
    case TmdbFailureKind.unknown:
      return 'TMDB 请求异常$suffix';
    case null:
      return 'TMDB 暂无返回数据';
  }
}
/// 发现页（SOURCE-P3-3）：TMDB 真实数据的内容发现中心。
///
/// 与「点播源」是两个独立导航页面：这里**不**列站源、不做站源选择，
/// 只展示 TMDB 的真实趋势内容；点击作品会先做一次站源聚合搜索，
/// 再进入既有的统一详情页（TMDB 只提供资料，不作为播放资源）。
class DiscoverView extends ConsumerWidget {
  const DiscoverView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colorScheme = context.colorScheme;
    final AsyncValue<String> key = ref.watch(tmdbApiKeyProvider);
    final bool configured = (key.value ?? '').trim().isNotEmpty;

    return Container(
      color: colorScheme.surface,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(tmdbTrendingProvider('movie'));
          ref.invalidate(tmdbTrendingProvider('tv'));
          ref.invalidate(tmdbTrendingProvider('person'));
          ref.invalidate(tmdbFacetsProvider);
        },
        child: CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '发现',
                        style: AppTextStyle.display.of(context, emphasized: true),
                      ),
                      const Spacer(),
                      if (key.isLoading)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        _SourceTag(
                          text: configured ? 'TMDB' : 'TMDB 未配置',
                          onTap: () => _openSettings(context),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            ...configured
                ? _sections(context, ref)
                : <Widget>[_unconfigured(context)],
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        ),
      ),
    );
  }

  void _openSettings(BuildContext context) {
    Haptics.tap();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: TmdbSection(),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref) {
    return <Widget>[
      const SliverToBoxAdapter(child: _Spotlight()),
      SliverToBoxAdapter(child: _MovieRail(ref: ref)),
      const SliverToBoxAdapter(child: _DoubanPending()),
      SliverToBoxAdapter(child: _PeopleRail(ref: ref)),
      SliverToBoxAdapter(child: _FacetSection(ref: ref)),
    ];
  }

  Widget _unconfigured(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 60, 28, 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            GlyphIcon(
              AppGlyphs.info,
              size: 40,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 14),
            Text(
              '还没有配置 TMDB',
              style: AppTextStyle.title2.of(context, emphasized: true),
            ),
            const SizedBox(height: 8),
            Text(
              '发现页的热门影视、趋势人物与平台信息来自 TMDB。\n'
              '配置 API Key 后即可加载真实数据；站源搜索与播放不受影响。',
              textAlign: TextAlign.center,
              style: AppTextStyle.body.of(
                context,
              ).copyWith(color: colorScheme.onSurfaceVariant, height: 1.6),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _openSettings(context),
              icon: const GlyphIcon(AppGlyphs.add, size: 18),
              label: const Text('配置 TMDB API Key'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceTag extends StatelessWidget {
  const _SourceTag({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          text,
          style: AppTextStyle.caption1.of(
            context,
          ).copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// Hero：趋势电影里第一张有背景图的条目。
class _Spotlight extends ConsumerWidget {
  const _Spotlight();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<TmdbCard?> async = ref.watch(tmdbSpotlightProvider);
    return async.when(
      loading: () => const _HeroSkeleton(),
      error: (Object error, _) => _Block(
        title: '本周精选',
        child: _ErrorLine(text: '加载失败：$error'),
      ),
      data: (TmdbCard? card) {
        if (card == null) {
          return _Block(
            title: '本周精选',
            child: _EmptyLine(text: _feedReason(ref, 'movie')),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: _HeroCard(card: card),
        );
      },
    );
  }
}

class _HeroSkeleton extends StatelessWidget {
  const _HeroSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: AspectRatio(
        aspectRatio: 16 / 11,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Center(child: CommonCircleLoading()),
        ),
      ),
    );
  }
}

class _HeroCard extends ConsumerWidget {
  const _HeroCard({required this.card});

  final TmdbCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colorScheme = context.colorScheme;
    return GestureDetector(
      onTap: () => _openWork(context, ref, card),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: AspectRatio(
          aspectRatio: 16 / 11,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (card.backdropUrl.isNotEmpty)
                Image.network(
                  card.backdropUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: colorScheme.primaryContainer,
                  ),
                )
              else
                ColoredBox(color: colorScheme.primaryContainer),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.72),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      card.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title1.of(
                        context,
                        emphasized: true,
                      ).copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 6),
                    if (card.overview.trim().isNotEmpty) ...<Widget>[
                      Text(
                        card.overview.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1.of(context).copyWith(
                              color: Colors.white.withValues(alpha: 0.82),
                              height: 1.35,
                            ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      <String>[
                        if (card.year.isNotEmpty) card.year,
                        if (card.voteAverage > 0)
                          '评分 ${card.voteAverage.toStringAsFixed(1)}',
                        card.kind == 'tv' ? '剧集' : '电影',
                      ].join(' · '),
                      style: AppTextStyle.caption1.of(
                        context,
                      ).copyWith(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 热门电影横排。
class _MovieRail extends ConsumerWidget {
  const _MovieRail({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final AsyncValue<List<TmdbCard>> async = this.ref.watch(
      tmdbTrendingProvider('movie'),
    );
    return _Block(
      title: '热门电影',
      subtitle: 'TMDB 本周趋势',
      child: async.when(
        loading: () => const _RailSkeleton(),
        error: (Object error, _) => _ErrorLine(text: '加载失败：$error'),
        data: (List<TmdbCard> cards) => cards.isEmpty
            ? _EmptyLine(text: _feedReason(this.ref, 'movie'))
            : _Rail(cards: cards.take(12).toList()),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.cards});

  final List<TmdbCard> cards;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 214,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int i) =>
            _PosterCard(card: cards[i]),
      ),
    );
  }
}

class _PosterCard extends ConsumerWidget {
  const _PosterCard({required this.card});

  final TmdbCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colorScheme = context.colorScheme;
    return SizedBox(
      width: 124,
      child: GestureDetector(
        onTap: () => _openWork(context, ref, card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: card.posterUrl.isEmpty
                    ? ColoredBox(color: colorScheme.surfaceContainerHighest)
                    : Image.network(
                        card.posterUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: colorScheme.surfaceContainerHighest,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              card.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1.of(context, emphasized: true),
            ),
            Text(
              <String>[
                if (card.year.isNotEmpty) card.year,
                if (card.voteAverage > 0) card.voteAverage.toStringAsFixed(1),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption2.of(
                context,
              ).copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// 豆瓣热门剧集：没有可靠数据接口，明确「待接入」，绝不用 TMDB 冒充。
class _DoubanPending extends StatelessWidget {
  const _DoubanPending();

  @override
  Widget build(BuildContext context) {
    return _Block(
      title: '豆瓣热门剧集',
      subtitle: '数据来源：豆瓣',
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: BoxDecoration(
          color: context.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: <Widget>[
            GlyphIcon(
              AppGlyphs.info,
              size: 18,
              color: context.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '待接入：当前没有可靠的豆瓣数据接口，'
                '这一栏不会用 TMDB 数据代替，也不会生成榜单。',
                style: AppTextStyle.caption1.of(
                  context,
                ).copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 本周趋势人物。
class _PeopleRail extends ConsumerWidget {
  const _PeopleRail({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final AsyncValue<List<TmdbCard>> async = this.ref.watch(
      tmdbTrendingProvider('person'),
    );
    return _Block(
      title: '本周趋势人物',
      subtitle: 'TMDB 本周趋势',
      child: async.when(
        loading: () => const _RailSkeleton(height: 150),
        error: (Object error, _) => _ErrorLine(text: '加载失败：$error'),
        data: (List<TmdbCard> cards) => cards.isEmpty
            ? _EmptyLine(text: _feedReason(this.ref, 'person'))
            : SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: cards.take(12).length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (BuildContext context, int i) {
                    final TmdbCard person = cards[i];
                    return SizedBox(
                      width: 84,
                      child: Column(
                        children: <Widget>[
                          ClipOval(
                            child: SizedBox(
                              width: 72,
                              height: 72,
                              child: person.profileUrl.isEmpty
                                  ? ColoredBox(
                                      color: context
                                          .colorScheme
                                          .surfaceContainerHighest,
                                    )
                                  : Image.network(
                                      person.profileUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => ColoredBox(
                                        color: context
                                            .colorScheme
                                            .surfaceContainerHighest,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            person.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            person.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption2.of(context).copyWith(
                              color: context.colorScheme.onSurfaceVariant,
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

/// 播出平台 / 电影公司：来自趋势影视条目的真实关联字段。
class _FacetSection extends ConsumerWidget {
  const _FacetSection({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final AsyncValue<TmdbFacets> async = this.ref.watch(tmdbFacetsProvider);
    return async.when(
      loading: () => const _Block(
        title: '播出平台 / 电影公司',
        child: _RailSkeleton(height: 90),
      ),
      error: (Object error, _) => _Block(
        title: '播出平台 / 电影公司',
        child: _ErrorLine(text: '加载失败：$error'),
      ),
      data: (TmdbFacets facets) {
        if (facets.isEmpty) {
          return const _Block(
            title: '播出平台 / 电影公司',
            child: _EmptyLine(text: 'TMDB 详情暂未返回平台与公司信息'),
          );
        }
        return Column(
          children: <Widget>[
            if (facets.networks.isNotEmpty)
              _Block(
                title: '播出平台',
                subtitle: '来自趋势影视的网络信息',
                child: _FacetWrap(facets: facets.networks),
              ),
            if (facets.companies.isNotEmpty)
              _Block(
                title: '电影公司',
                subtitle: '来自趋势影视的制作公司',
                child: _FacetWrap(facets: facets.companies),
              ),
          ],
        );
      },
    );
  }
}

class _FacetWrap extends StatelessWidget {
  const _FacetWrap({required this.facets});

  final List<TmdbFacet> facets;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final TmdbFacet facet in facets)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: SurfaceLevel.card.colorOf(colorScheme),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                facet.name,
                style: AppTextStyle.caption1.of(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// 模块外壳：标题 + 副标题 + 内容。
class _Block extends StatelessWidget {
  const _Block({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  title,
                  style: AppTextStyle.title2.of(context, emphasized: true),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption2.of(context).copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Text(
        text,
        style: AppTextStyle.caption1.of(
          context,
        ).copyWith(color: context.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: <Widget>[
          GlyphIcon(
            AppGlyphs.warning,
            size: 16,
            color: context.colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1.of(
                context,
              ).copyWith(color: context.colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailSkeleton extends StatelessWidget {
  const _RailSkeleton({this.height = 214});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, _) => DecoratedBox(
          decoration: BoxDecoration(
            color: context.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: SizedBox(width: height > 150 ? 124 : 140),
        ),
      ),
    );
  }
}

/// 点作品：先做一次站源聚合搜索，再进入既有统一详情页。
Future<void> _openWork(
  BuildContext context,
  WidgetRef ref,
  TmdbCard card,
) async {
  Haptics.tap();
  final String keyword = card.title.trim();
  if (keyword.isEmpty) return;
  final NavigatorState navigator = Navigator.of(context);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) => const Center(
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
              Text('正在匹配站源资源…'),
            ],
          ),
        ),
      ),
    ),
  );

  List<AggregateHit> hits = const <AggregateHit>[];
  try {
    hits = await ref.read(aggregateSearchProvider(keyword).future);
  } catch (_) {
    hits = const <AggregateHit>[];
  }
  if (!navigator.mounted) return;
  navigator.pop();

  if (hits.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('「$keyword」暂时没有站源资源，可稍后在搜索页重试')),
    );
    return;
  }
  await navigator.push<void>(
    MaterialPageRoute<void>(
      builder: (_) => UnifiedDetailView(
        title: card.title,
        year: card.year,
        hits: hits,
      ),
    ),
  );
}
