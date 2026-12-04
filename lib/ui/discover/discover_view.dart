import 'dart:math' as math;

import 'package:m3_catvod/ui/navigation/soft_fade_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/ui/widgets/rating_badges.dart';
import 'package:m3_catvod/ui/widgets/tmdb_picture.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/ui/discover/collection_providers.dart';
import 'package:m3_catvod/ui/discover/tmdb_fallback_note.dart';
import 'package:m3_catvod/ui/discover/discover_modules.dart';
import 'package:m3_catvod/ui/discover/douban_board_page.dart';
import 'package:m3_catvod/ui/discover/douban_module_section.dart';
import 'package:m3_catvod/ui/discover/hero_palette.dart';
import 'package:m3_catvod/ui/discover/immersive_hero.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/company/company_detail_view.dart';
import 'package:m3_catvod/ui/person/person_detail_view.dart';
import 'package:m3_catvod/ui/provider/provider_detail_view.dart';
import 'package:m3_catvod/ui/settings/tmdb_section.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 把 TMDB 的失败分类翻译成一句人话，避免所有情况都显示「暂无数据」。
String _feedReason(WidgetRef ref, String kind, AppStrings s) {
  final TmdbFeed<TmdbCard>? feed = ref.watch(tmdbFeedProvider(kind)).value;
  if (feed == null) return s.id('discover.tmdbNoData');
  final String detail = feed.message.trim();
  final Map<String, String> args = <String, String>{
    'suffix': detail.isEmpty ? '' : ' · $detail',
  };
  switch (feed.failure) {
    case TmdbFailureKind.notConfigured:
      return s.id('discover.tmdbNoCredentials');
    case TmdbFailureKind.auth:
      return s.idf('discover.tmdbAuthFail', args);
    case TmdbFailureKind.network:
      return s.idf('discover.tmdbNetworkFail', args);
    case TmdbFailureKind.http:
      return s.idf('discover.tmdbHttpFail', args);
    case TmdbFailureKind.parse:
      return s.idf('discover.tmdbParseFail', args);
    case TmdbFailureKind.match:
      return s.id('discover.tmdbZeroMatch');
    case TmdbFailureKind.ok:
      return s.id('discover.tmdbNoData');
    case TmdbFailureKind.ui:
    case TmdbFailureKind.unknown:
      return s.idf('discover.tmdbRequestFail', args);
    case null:
      return s.id('discover.tmdbNoData');
  }
}

/// 发现页（SOURCE-P3-3）：TMDB 真实数据的内容发现中心。
///
/// 与「点播源」是两个独立导航页面：这里**不**列站源、不做站源选择，
/// 只展示 TMDB 的真实趋势内容；点击作品会先做一次站源聚合搜索，
/// 再进入既有的统一详情页（TMDB 只提供资料，不作为播放资源）。
class DiscoverView extends ConsumerStatefulWidget {
  const DiscoverView({super.key});

  @override
  ConsumerState<DiscoverView> createState() => _DiscoverViewState();
}

class _DiscoverViewState extends ConsumerState<DiscoverView> {
  HeroPalette? _palette;

  /// Hero 底部渐变与页面底色共用的落点颜色。
  Color get _heroBottom => Color.alphaBlend(
    (_palette ?? HeroPalette.neutral).primary.withValues(alpha: 0.16),
    Theme.of(context).colorScheme.surface,
  );

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final AsyncValue<String> key = ref.watch(tmdbApiKeyProvider);
    final bool configured = (key.value ?? '').trim().isNotEmpty;
    final HeroPalette palette = _palette ?? HeroPalette.neutral;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // 状态栏透明 + 图标亮暗跟随当前海报：暗海报用白字，亮海报用深字。
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: palette.primary.computeLuminance() > 0.55
            ? Brightness.dark
            : Brightness.light,
        statusBarBrightness: palette.primary.computeLuminance() > 0.55
            ? Brightness.light
            : Brightness.dark,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const <double>[0, 0.5, 1],
            colors: <Color>[_heroBottom, _heroBottom, colorScheme.surface],
          ),
        ),
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(tmdbTrendingProvider('movie'));
            ref.invalidate(tmdbTrendingProvider('tv'));
            ref.invalidate(tmdbTrendingProvider('person'));
            ref.invalidate(tmdbFacetsProvider);
          },
          child: CustomScrollView(
            slivers: <Widget>[
              ...configured
                  ? _sections(context, ref)
                  : <Widget>[_unconfigured(context)],
              const SliverToBoxAdapter(child: SizedBox(height: 40)),
            ],
          ),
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

  /// 当前可见模块（按用户顺序，过滤隐藏项）。
  List<String> _visibleModules(WidgetRef ref) {
    final AppearanceSettings settings = ref.watch(appearanceProvider);
    final List<String> order = settings.discoverOrder.isEmpty
        ? kDiscoverModuleIds
        : settings.discoverOrder;
    final List<String> visible = order
        .where(
          (String id) =>
              !settings.discoverHidden.contains(id) &&
              TmdbModule.byId(id) != null,
        )
        .toList();
    return visible.isEmpty ? <String>[kDiscoverModuleIds.first] : visible;
  }

  /// 一个模块对应的区块：豆瓣两栏走豆瓣接口，其余走 TMDB。
  Widget _moduleSection(BuildContext context, WidgetRef ref, String id) {
    final TmdbModule module = TmdbModule.byId(id)!;
    if (module.isDouban) {
      return DoubanModuleSection(
        kind: module.kind,
        titleKey: module.labelKey,
        onOpen: (DoubanHot item) => _openDouban(context, ref, item),
        onMore: () => _openDoubanBoard(context, ref, module),
      );
    }
    return DiscoverModuleSection(
      module: module,
      tint: _palette?.primary,
      onOpen: (TmdbCard card) => _openWork(context, ref, card),
    );
  }

  /// 豆瓣榜单「更多」：进榜单页按 `page_start` 往后翻，
  /// 点卡仍走 `_openDouban`（同样的「按片名聚合搜索 → 统一详情」路径）。
  Future<void> _openDoubanBoard(
    BuildContext context,
    WidgetRef ref,
    TmdbModule module,
  ) async {
    final AppStrings strings = AppStrings.of(context);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DoubanBoardPage(
          kind: module.kind,
          title: strings.id(module.labelKey),
          onOpen: (DoubanHot item) => _openDouban(context, ref, item),
        ),
      ),
    );
  }

  /// 豆瓣榜单点一张卡：拿片名做聚合搜索，进统一详情挑线路。
  Future<void> _openDouban(
    BuildContext context,
    WidgetRef ref,
    DoubanHot item,
  ) async {
    List<AggregateHit> hits = const <AggregateHit>[];
    try {
      hits = await ref.read(aggregateSearchProvider(item.title).future);
    } on Object {
      hits = const <AggregateHit>[];
    }
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: item.title, year: '', hits: hits),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref) {
    return <Widget>[
      SliverToBoxAdapter(
        child: _HeroSection(
          bottomColor: _heroBottom,
          onPalette: (HeroPalette? palette) {
            if (palette != null && palette != _palette) {
              setState(() => _palette = palette);
            }
          },
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 20, 2),
          child: Align(
            // 靠左放，避免和右侧悬浮纵向导航栏重叠。
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                Haptics.tap();
                showDiscoverLayoutSheet(context);
              },
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.tune, size: 18),
              label: Text(AppStrings.of(context).id('discover.customLayout')),
            ),
          ),
        ),
      ),
      // 自定义凭据被拒后客户端会静默改用内置 Token（`TmdbClient._fallback`）；
      // 兜底成功时列表看起来一切正常，必须显式说明这次数据不是用户那把 Key 取到的。
      // 订阅客户端自己的信号：兜底可能发生在 Hero/栏目/详情任何一条请求上。
      SliverToBoxAdapter(
        child: TmdbFallbackNote(
          signal: ref.watch(tmdbClientProvider).fallbackSignal,
        ),
      ),
      // 用户自定义顺序 + 显隐：只影响展示，不删业务数据。
      for (final String id in _visibleModules(ref))
        SliverToBoxAdapter(child: _moduleSection(context, ref, id)),
      SliverToBoxAdapter(child: _FacetSection(ref: ref)),
      SliverToBoxAdapter(child: _PeopleRail(ref: ref)),
      // P11：末尾让出底部导航（横栏占满必须让，竖挂浮条按自身高度让）。
      SliverToBoxAdapter(
        child: SizedBox(height: 24 + math.min(context.bottomInset, 480)),
      ),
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
              AppStrings.of(context).id('discover.tmdbNotConfiguredTitle'),
              style: AppTextStyle.title2.of(context, emphasized: true),
            ),
            const SizedBox(height: 8),
            Text(
              '${AppStrings.of(context).id('discover.tmdbIntro')}\n${AppStrings.of(context).id('discover.tmdbIntro2')}',
              textAlign: TextAlign.center,
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant, height: 1.6),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _openSettings(context),
              icon: const GlyphIcon(AppGlyphs.add, size: 18),
              label: Text(AppStrings.of(context).id('discover.configureKey')),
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
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// 沉浸式 Hero 区：真实趋势内容轮播 + 官方 Logo + 取色回调。
class _HeroSection extends ConsumerWidget {
  const _HeroSection({this.onPalette, required this.bottomColor});

  final ValueChanged<HeroPalette?>? onPalette;

  /// Hero 底部渐变落点，与页面底色同一个值。
  final Color bottomColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<TmdbHeroItem>> async = ref.watch(
      tmdbHeroItemsProvider,
    );
    return async.when(
      loading: () => const _HeroSkeleton(),
      error: (Object error, _) => _Block(
        title: AppStrings.of(context).id('discover.weeklyPicks'),
        child: _ErrorLine(
          text: AppStrings.of(context)
              .idf('discover.loadFailed', <String, String>{'error': '$error'}),
        ),
      ),
      data: (List<TmdbHeroItem> items) {
        if (items.isEmpty) {
          return _Block(
            title: AppStrings.of(context).id('discover.weeklyPicks'),
            child: _EmptyLine(
              text: _feedReason(ref, 'movie', AppStrings.of(context)),
            ),
          );
        }
        return ImmersiveHero(
          items: items,
          bottomColor: bottomColor,
          onPalette: onPalette,
          onOpen: (TmdbHeroItem item) => _openWork(context, ref, item.card),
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

class _MovieRail extends ConsumerWidget {
  const _MovieRail({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final AsyncValue<List<TmdbCard>> async = this.ref.watch(
      tmdbTrendingProvider('movie'),
    );
    return _Block(
      title: AppStrings.of(context).id('discover.popularMovies'),
      subtitle: AppStrings.of(context).id('discover.tmdbWeeklyTrend'),
      child: async.when(
        loading: () => const _RailSkeleton(),
        error: (Object error, _) => _ErrorLine(
          text: AppStrings.of(context)
              .idf('discover.loadFailed', <String, String>{'error': '$error'}),
        ),
        data: (List<TmdbCard> cards) => cards.isEmpty
            ? _EmptyLine(
                text: _feedReason(this.ref, 'movie', AppStrings.of(context)),
              )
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
                    : TmdbPicture.network(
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
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                if (card.year.isNotEmpty)
                  Text(
                    card.year,
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                if (card.year.isNotEmpty && card.voteAverage > 0)
                  const SizedBox(width: 8),
                // YXI-P2：海报卡片只放得下一条评分（TMDB），与详情页同一徽标组件。
                if (card.voteAverage > 0)
                  RatingBadgeRow(
                    values: <RatingValue>[RatingValue.tmdb(card.voteAverage)],
                    fontSize: 10.5,
                  ),
              ],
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
      title: AppStrings.of(context).id('discover.doubanHotSeries'),
      subtitle: AppStrings.of(context).id('discover.dataFromDouban'),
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
                AppStrings.of(context).id('discover.doubanPending'),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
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
      title: AppStrings.of(context).id('discover.trendPeople'),
      subtitle: AppStrings.of(context).id('discover.tmdbWeeklyTrend'),
      child: async.when(
        loading: () => const _RailSkeleton(height: 150),
        error: (Object error, _) => _ErrorLine(
          text: AppStrings.of(context)
              .idf('discover.loadFailed', <String, String>{'error': '$error'}),
        ),
        data: (List<TmdbCard> cards) => cards.isEmpty
            ? _EmptyLine(
                text: _feedReason(this.ref, 'person', AppStrings.of(context)),
              )
            : SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: cards.take(12).length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (BuildContext context, int i) {
                    final TmdbCard person = cards[i];
                    return GestureDetector(
                      onTap: () {
                        Haptics.tap();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PersonDetailView(
                              personId: person.id,
                              fallbackName: person.title,
                              fallbackProfileUrl: person.profileUrl,
                            ),
                          ),
                        );
                      },
                      child: _PersonTile(person: person),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

/// 单个人物：头像 + 姓名 + 身份，整块可点（真实 TMDB Person ID）。
class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person});

  final TmdbCard person;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return SizedBox(
      width: 84,
      child: Column(
        children: <Widget>[
          ClipOval(
            child: SizedBox(
              width: 72,
              height: 72,
              child: person.profileUrl.isEmpty
                  ? ColoredBox(color: scheme.surfaceContainerHighest)
                  : TmdbPicture.network(
                      person.profileUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: scheme.surfaceContainerHighest),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            person.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1.of(context, emphasized: true),
          ),
          Text(
            person.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 取名称前两个字符做无 Logo 回退。
String _initials(String name) {
  final String trimmed = name.trim();
  if (trimmed.isEmpty) {
    return '?';
  }
  return trimmed.substring(0, trimmed.length >= 2 ? 2 : 1);
}

/// 播出平台 / 制作公司：真实图片入口，点击进对应作品集合。
class _FacetSection extends ConsumerWidget {
  const _FacetSection({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final AsyncValue<TmdbProviderCatalog> providers = this.ref.watch(
      tmdbWatchProvidersProvider,
    );
    final AsyncValue<List<TmdbRef>> companies = this.ref.watch(
      tmdbCompanyRefsProvider,
    );

    Widget rail(
      String title,
      String Function(TmdbProviderCatalog? catalog) subtitleOf,
      String kind,
      String queryKey,
      AsyncValue<TmdbProviderCatalog> async,
    ) {
      return async.maybeWhen(
        data: (TmdbProviderCatalog catalog) {
          final List<TmdbRef> refs = catalog.items;
          if (refs.isEmpty) {
            return const SizedBox.shrink();
          }
          final String subtitle = subtitleOf(catalog);
          return _Block(
            title: title,
            subtitle: subtitle,
            child: SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: refs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (BuildContext context, int index) {
                  final TmdbRef item = refs[index];
                  final String logo =
                      TmdbImageService(TmdbImageService.active)
                          .url(item.logoPath, TmdbImageKind.logo) ??
                      '';
                  return GestureDetector(
                    onTap: () {
                      Haptics.tap();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => queryKey == 'with_watch_providers'
                              ? ProviderDetailView(
                                  providerId: item.id,
                                  providerName: item.name,
                                  logoPath: item.logoPath,
                                  region: catalog.region,
                                )
                              : CompanyDetailView(
                                  companyId: item.id,
                                  companyName: item.name,
                                  logoPath: item.logoPath,
                                ),
                        ),
                      );
                    },
                    child: SizedBox(
                      width: 96,
                      child: Column(
                        children: <Widget>[
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: SurfaceLevel.card.colorOf(
                                context.colorScheme,
                              ),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: logo.isEmpty
                                ? Center(
                                    child: Text(
                                      _initials(item.name),
                                      style: AppTextStyle.title2.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                  )
                                : TmdbPicture.network(
                                    logo,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => Center(
                                      child: Text(
                                        _initials(item.name),
                                        style: AppTextStyle.title2.of(
                                          context,
                                          emphasized: true,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1.of(context),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
        orElse: () => const SizedBox.shrink(),
      );
    }

    return Column(
      children: <Widget>[
        rail(
          AppStrings.of(context).id('detail.networks'),
          (TmdbProviderCatalog? catalog) {
            final String want = (ref.read(appearanceProvider)).region;
            final String got = catalog?.region ?? want;
            return got == want
                ? AppStrings.of(context).idf(
                    'discover.providersRegion',
                    <String, String>{'region': want},
                  )
                : AppStrings.of(context).idf(
                    'discover.providersFallback',
                    <String, String>{'want': want, 'got': got},
                  );
          },
          'movie',
          'with_watch_providers',
          providers,
        ),
        rail(
          AppStrings.of(context).id('detail.companies'),
          (_) => AppStrings.of(context).id('discover.companiesFromTmdb'),
          'movie',
          'with_companies',
          _companiesAsCatalog(companies),
        ),
      ],
    );
  }

  AsyncValue<TmdbProviderCatalog> _companiesAsCatalog(
    AsyncValue<List<TmdbRef>> async,
  ) {
    return async.whenData(
      (List<TmdbRef> refs) => TmdbProviderCatalog(region: '', items: refs),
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
              child: Text(facet.name, style: AppTextStyle.caption1.of(context)),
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
                      style: AppTextStyle.caption2
                          .of(context)
                          .copyWith(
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
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: context.colorScheme.onSurfaceVariant),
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
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: context.colorScheme.error),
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
              Text(AppStrings.of(context).id('detail.matchingSources')),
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
      SnackBar(
        content: Text(
          AppStrings.of(context).idf(
            'discover.noSourceForKeyword',
            <String, String>{'keyword': keyword},
          ),
        ),
      ),
    );
    return;
  }
  await navigator.push<void>(
    SoftFadeRoute<void>(
      builder: (_) =>
          UnifiedDetailView(title: card.title, year: card.year, hits: hits),
    ),
  );
}
