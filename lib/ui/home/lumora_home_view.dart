import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/providers/home_preferences.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/discover/continue_watching_rail.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/explore/vod_all_view.dart';
import 'package:m3_catvod/ui/explore/vod_open.dart';
import 'package:m3_catvod/ui/home/home_view.dart'
    show CategoryListView, HomeView, playableSites, selectedSiteProvider;
import 'package:m3_catvod/ui/home/lumora_home_logic.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/shell/source_sheet.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/pressable.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:material_ui/material_ui.dart';

/// 首页 shell：真实点播源仍在时展示沉浸式结构，设置里可切回原有首页。
class HomeSwitchView extends ConsumerWidget {
  const HomeSwitchView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HomeLayout layout = ref.watch(
      homePreferencesProvider.select((HomePreferences p) => p.layout),
    );
    return layout == HomeLayout.classic
        ? const HomeView()
        : const LumoraHomeView();
  }
}

/// 参考 Lumora 的信息节奏、用 MAZHA 真实数据和组件重写。
///
/// 不展示上游品牌、不使用静态样片。Hero、继续观看、心情筛选和分类行都绑定真实源。
class LumoraHomeView extends ConsumerStatefulWidget {
  const LumoraHomeView({super.key});

  @override
  ConsumerState<LumoraHomeView> createState() => _LumoraHomeViewState();
}

class _LumoraHomeViewState extends ConsumerState<LumoraHomeView> {
  late final PageController _heroController = PageController(
    viewportFraction: 0.88,
  );
  int _heroIndex = 0;
  String? _mood;

  @override
  void initState() {
    super.initState();
    _heroController.addListener(_onHeroScroll);
  }

  void _onHeroScroll() {
    if (!_heroController.hasClients) {
      return;
    }
    final int? page = _heroController.page?.round();
    if (page != null && page != _heroIndex) {
      setState(() => _heroIndex = page);
    }
  }

  @override
  void dispose() {
    _heroController
      ..removeListener(_onHeroScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _refresh(String siteKey) async {
    ref.invalidate(homeContentProvider(siteKey));
    ref.invalidate(categoryProvider);
    await ref.read(homeContentProvider(siteKey).future);
  }

  String _siteName(WidgetRef ref, String siteKey) {
    final TvBoxConfig? config = ref.watch(subscriptionProvider).value;
    if (config != null) {
      for (final TvBoxSite site in playableSites(config)) {
        if (site.key == siteKey) {
          return site.name;
        }
      }
    }
    return siteKey;
  }

  void _setMood(String? mood) {
    if (_mood == mood) {
      return;
    }
    setState(() {
      _mood = mood;
      _heroIndex = 0;
    });
    if (_heroController.hasClients) {
      _heroController.jumpToPage(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? siteKey = ref.watch(selectedSiteProvider);
    if (siteKey == null) {
      return const HomeView();
    }
    final HomePreferences prefs = ref.watch(homePreferencesProvider);
    final String siteName = _siteName(ref, siteKey);
    final AsyncValue<HomeContent> async = ref.watch(
      homeContentProvider(siteKey),
    );
    final double bottom =
        BottomInsetScope.maybeOf(context) ??
        MediaQuery.paddingOf(context).bottom;
    final AppStrings s = AppStrings.of(context);

    final List<Widget> children = <Widget>[
      _Header(
        siteName: siteName,
        siteKey: siteKey,
        onRefresh: () => _refresh(siteKey),
      ),
    ];

    if (async.isLoading) {
      children.add(
        const SizedBox(
          height: 420,
          child: ExpressivePageLoading(label: '加载中', minHeight: 320),
        ),
      );
    } else if (async.hasError) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 0),
          child: ExpressiveErrorState(
            title: s.id('home.errorTitle'),
            message: sanitizeErrorText(async.error),
            kind: ExpressiveErrorKind.network,
            retryLabel: s.id('home.refresh'),
            onRetry: () => _refresh(siteKey),
            secondaryAction: ExpressiveButton(
              label: s.id('home.switchSource'),
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              onPressed: () => showSourceSheet(context),
            ),
          ),
        ),
      );
    } else {
      final HomeContent home = async.requireValue;
      // 首页没有推荐位时，用第一个真实分类的第一页承担 Hero，不伪造片单。
      AsyncValue<CategoryContent>? firstCategory;
      List<Vod> heroSource = home.list;
      if (heroSource.isEmpty && home.categories.isNotEmpty) {
        final VodCategory first = home.categories.first;
        firstCategory = ref.watch(
          categoryProvider((siteKey: siteKey, tid: first.typeId, page: 1)),
        );
        heroSource = firstCategory?.value?.list ?? const <Vod>[];
      }
      final List<String> moodOptions = lumoraMoods(heroSource, limit: 10);
      for (final VodCategory category in home.categories) {
        final String label = category.typeName.trim();
        if (label.isNotEmpty &&
            label.length <= 16 &&
            !moodOptions.contains(label)) {
          moodOptions.add(label);
        }
      }
      final String? activeMood = _mood != null && moodOptions.contains(_mood)
          ? _mood
          : null;
      final List<Vod> heroItems = heroSource
          .where((Vod vod) => lumoraVodMatchesMood(vod, activeMood))
          .take(8)
          .toList(growable: false);
      final List<WatchRecord> records = ref.watch(visibleWatchHistoryProvider);

      if (prefs.heroEnabled && heroItems.isNotEmpty) {
        children.add(
          _HeroCarousel(
            controller: _heroController,
            items: heroItems,
            siteKey: siteKey,
            siteName: siteName,
            records: records,
            index: _heroIndex.clamp(0, heroItems.length - 1),
          ),
        );
      }
      if (prefs.moodChipsEnabled && moodOptions.isNotEmpty) {
        children.add(
          _MoodBar(
            options: moodOptions,
            selected: activeMood,
            onSelected: _setMood,
          ),
        );
      }
      if (prefs.continueWatchingEnabled) {
        children.add(const ContinueWatchingRail(maxItems: 8));
      }

      final int rowLimit = prefs.categoryRows.clamp(0, 8);
      final List<VodCategory> categories = home.categories
          .take(rowLimit)
          .toList(growable: false);
      for (final VodCategory category in categories) {
        children.add(
          _CategoryRail(
            siteKey: siteKey,
            category: category,
            filters: home.filters[category.typeId] ?? const <FilterGroup>[],
            mood: activeMood,
          ),
        );
      }
      if (categories.isEmpty && home.list.isNotEmpty) {
        children.add(
          _RecommendedRail(
            siteKey: siteKey,
            vods: home.list
                .where((Vod vod) => lumoraVodMatchesMood(vod, activeMood))
                .toList(growable: false),
          ),
        );
      }
      if (home.categories.isEmpty && home.list.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 64, 24, 0),
            child: _EmptyHome(
              title: s.id('home.emptyTitle'),
              message: s.id('home.emptyHint'),
              onSwitch: () => showSourceSheet(context),
            ),
          ),
        );
      }
      if (activeMood != null && heroItems.isEmpty && categories.isNotEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 0),
            child: _EmptyHome(
              title: s.id('home.noMoodTitle'),
              message: s.id('home.noMoodHint'),
              actionLabel: s.id('home.clearFilter'),
              onAction: () => _setMood(null),
            ),
          ),
        );
      }
    }

    children.add(SizedBox(height: bottom + 28));
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: children,
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({
    required this.siteName,
    required this.siteKey,
    required this.onRefresh,
  });

  final String siteName;
  final String siteKey;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = AppStrings.of(context);
    final ColorScheme cs = context.colorScheme;
    final double top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, top + 10, 8, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'MAZHA',
                  style: AppTextStyle.title3.of(context, emphasized: true),
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Text(
                      s.id('home.sourceLabel'),
                      style: AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        siteName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1.of(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ExpressiveIconButton(
            icon: const GlyphIcon(AppGlyphs.swap, size: 20),
            tooltip: s.id('home.switchSource'),
            onPressed: () => showSourceSheet(context),
          ),
          ExpressiveIconButton(
            icon: const GlyphIcon(AppGlyphs.refresh, size: 20),
            tooltip: s.id('home.refresh'),
            onPressed: () => unawaited(onRefresh()),
          ),
          ExpressiveIconButton(
            icon: const GlyphIcon(AppGlyphs.settings, size: 20),
            tooltip: s.id('home.settingsTitle'),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const LumoraHomeSettingsPage(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HeroCarousel extends StatelessWidget {
  const _HeroCarousel({
    required this.controller,
    required this.items,
    required this.siteKey,
    required this.siteName,
    required this.records,
    required this.index,
  });

  final PageController controller;
  final List<Vod> items;
  final String siteKey;
  final String siteName;
  final List<WatchRecord> records;
  final int index;

  WatchRecord? _recordFor(Vod vod) {
    for (final WatchRecord record in records) {
      if (record.siteKey == siteKey && record.vodId == vod.vodId) {
        return record;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final AppStrings s = AppStrings.of(context);
    final double scale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // 以实际可用宽度决定 Hero 的节奏，并被 620dp 卡片上限约束在容器内；
        // 折叠/分屏/自由窗口只改变这里的约束，不重建页面状态。
        final double pageWidth = constraints.maxWidth;
        final double heroWidth = pageWidth.clamp(0.0, 705.0);
        final bool wide = pageWidth >= 600;
        final double height = wide
            ? heroWidth * 0.46 + (scale - 1) * 64
            : heroWidth * 0.98 + (scale - 1) * 52;
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            children: <Widget>[
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 705),
                  child: SizedBox(
                    key: const ValueKey('home-hero'),
                    height: height,
                    child: PageView.builder(
                      controller: controller,
                      itemCount: items.length,
                      itemBuilder: (BuildContext context, int i) {
                        final Vod vod = items[i];
                        final WatchRecord? record = _recordFor(vod);
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _HeroCard(
                            vod: vod,
                            siteKey: siteKey,
                            record: record,
                            wide: wide,
                            onOpen: () => unawaited(
                              openVodDetail(
                                context,
                                siteKey: siteKey,
                                vodId: vod.vodId,
                                vodName: vod.vodName,
                              ),
                            ),
                            onResume: record == null
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => PlayerView(
                                        siteKey: record.siteKey,
                                        flag: record.flag,
                                        episodeId: record.episodeUrl,
                                        episodeUrl: record.episodeUrl,
                                        vodName: record.vodName,
                                        episodeName: record.episodeName,
                                      ),
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  for (int i = 0; i < items.length; i++)
                    AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : AppMotion.fast,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == index ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == index
                            ? cs.primary
                            : cs.onSurfaceVariant.withValues(alpha: 0.35),
                        borderRadius: AppRadius.full,
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        s.id('home.recommended'),
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    ExpressiveButton(
                      key: const ValueKey('home-see-all'),
                      label: s.id('home.seeAll'),
                      variant: ExpressiveButtonVariant.text,
                      size: ExpressiveButtonSize.small,
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => VodAllView(
                              siteKey: siteKey,
                              siteName: siteName,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.vod,
    required this.siteKey,
    required this.record,
    required this.wide,
    required this.onOpen,
    required this.onResume,
  });

  final Vod vod;
  final String siteKey;
  final WatchRecord? record;
  final bool wide;
  final VoidCallback onOpen;
  final VoidCallback? onResume;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final AppStrings s = AppStrings.of(context);
    final String title = vod.vodName.isEmpty ? vod.vodId : vod.vodName;
    final String meta = lumoraVodMeta(vod);
    final bool canResume = record != null && onResume != null;
    final Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            color: cs.scrim.withValues(alpha: 0.54),
            borderRadius: AppRadius.full,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            child: Text(
              s.id(canResume ? 'home.badgeResume' : 'home.badgeFeatured'),
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.title1
              .of(context, emphasized: true)
              .copyWith(color: Colors.white),
        ),
        if (canResume) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '${record!.episodeName} · ${(record!.progress * 100).round()}%',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: Colors.white.withValues(alpha: 0.82)),
          ),
        ] else if (meta.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: Colors.white.withValues(alpha: 0.82)),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: ExpressiveButton(
                label: s.id(canResume ? 'home.resume' : 'home.details'),
                icon: Icon(
                  canResume
                      ? Icons.play_arrow_rounded
                      : Icons.info_outline_rounded,
                  size: 20,
                ),
                expand: true,
                size: ExpressiveButtonSize.large,
                onPressed: canResume ? onResume : onOpen,
              ),
            ),
            if (canResume) ...<Widget>[
              const SizedBox(width: 8),
              ExpressiveIconButton(
                icon: const GlyphIcon(AppGlyphs.info, size: 20),
                tooltip: s.id('home.details'),
                size: 48,
                variant: ExpressiveButtonVariant.tonal,
                onPressed: onOpen,
              ),
            ],
          ],
        ),
      ],
    );
    return Semantics(
      button: true,
      label: '$title ${massageMetaForSemantics(record, meta)}',
      child: Pressable(
        onTap: onOpen,
        child: ClipRRect(
          borderRadius: AppRadius.xxl,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              VodImage(url: vod.vodPic, fit: BoxFit.cover),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: wide ? Alignment.centerLeft : Alignment.bottomCenter,
                    end: wide ? Alignment.centerRight : Alignment.topCenter,
                    colors: <Color>[
                      cs.scrim.withValues(alpha: 0.9),
                      cs.scrim.withValues(alpha: 0.56),
                      cs.scrim.withValues(alpha: 0.02),
                    ],
                    stops: const <double>[0, 0.58, 1],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: FractionallySizedBox(
                  widthFactor: wide ? 0.64 : 1,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: content,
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

String massageMetaForSemantics(WatchRecord? record, String meta) {
  if (record != null) {
    return '${record.episodeName} ${(record.progress * 100).round()}%';
  }
  return meta;
}

class _MoodBar extends StatelessWidget {
  const _MoodBar({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<String> options;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = AppStrings.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              s.id('home.moods'),
              style: AppTextStyle.title2.of(context, emphasized: true),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: options.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int i) {
                final String? value = i == 0 ? null : options[i - 1];
                return ExpressiveChip(
                  key: ValueKey<String>('home-mood-${value ?? 'all'}'),
                  label: value ?? s.id('home.moodAll'),
                  role: ExpressiveChipRole.filter,
                  selected: selected == value,
                  dense: true,
                  onTap: () => onSelected(value),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryRail extends ConsumerWidget {
  const _CategoryRail({
    required this.siteKey,
    required this.category,
    required this.filters,
    required this.mood,
  });

  final String siteKey;
  final VodCategory category;
  final List<FilterGroup> filters;
  final String? mood;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = AppStrings.of(context);
    final ColorScheme cs = context.colorScheme;
    final CategoryQuery query = (
      siteKey: siteKey,
      tid: category.typeId,
      page: 1,
    );
    final AsyncValue<CategoryContent> async = ref.watch(
      categoryProvider(query),
    );
    final double scale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0);
    final double railHeight = 236 + (scale - 1) * 40;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Text(
                    category.typeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title2.of(context, emphasized: true),
                  ),
                ),
                ExpressiveButton(
                  label: s.id('home.seeAll'),
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  onPressed: () {
                    final List<Vod> initialVods =
                        async.value?.list ?? const <Vod>[];
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CategoryListView(
                          siteKey: siteKey,
                          typeId: category.typeId,
                          title: category.typeName,
                          filters: filters,
                          initialVods: initialVods,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: railHeight,
            child: async.when(
              loading: () =>
                  const ExpressivePageLoading(size: 24, minHeight: 80),
              error: (Object error, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      s.id('home.categoryError'),
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 4),
                    ExpressiveButton(
                      label: s.id('home.refresh'),
                      variant: ExpressiveButtonVariant.text,
                      size: ExpressiveButtonSize.small,
                      onPressed: () async =>
                          ref.invalidate(categoryProvider(query)),
                    ),
                  ],
                ),
              ),
              data: (CategoryContent content) {
                final List<Vod> vods = content.list
                    .where((Vod vod) => lumoraVodMatchesMood(vod, mood))
                    .toList(growable: false);
                if (vods.isEmpty) {
                  return Center(
                    child: Text(
                      s.id('home.categoryEmpty'),
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  scrollDirection: Axis.horizontal,
                  itemCount: vods.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (BuildContext context, int i) {
                    final Vod vod = vods[i];
                    return _VodPoster(
                      vod: vod,
                      onTap: () => unawaited(
                        openVodDetail(
                          context,
                          siteKey: siteKey,
                          vodId: vod.vodId,
                          vodName: vod.vodName,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendedRail extends StatelessWidget {
  const _RecommendedRail({required this.siteKey, required this.vods});

  final String siteKey;
  final List<Vod> vods;

  @override
  Widget build(BuildContext context) {
    if (vods.isEmpty) {
      return const SizedBox.shrink();
    }
    final AppStrings s = AppStrings.of(context);
    final double scale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0);
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              s.id('home.recommended'),
              style: AppTextStyle.title2.of(context, emphasized: true),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 236 + (scale - 1) * 40,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: vods.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (BuildContext context, int i) {
                final Vod vod = vods[i];
                return _VodPoster(
                  vod: vod,
                  onTap: () => unawaited(
                    openVodDetail(
                      context,
                      siteKey: siteKey,
                      vodId: vod.vodId,
                      vodName: vod.vodName,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VodPoster extends StatelessWidget {
  const _VodPoster({required this.vod, required this.onTap});

  final Vod vod;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final String title = vod.vodName.isEmpty ? vod.vodId : vod.vodName;
    final String meta = lumoraVodMeta(vod);
    return Semantics(
      button: true,
      label: meta.isEmpty ? title : '$title $meta',
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: 124,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: AppRadius.md,
                child: SizedBox(
                  width: 124,
                  height: 168,
                  child: VodImage(url: vod.vodPic, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context),
              ),
              if (meta.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome({
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.onSwitch,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = AppStrings.of(context);
    return Column(
      children: <Widget>[
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTextStyle.title2.of(context, emphasized: true),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: <Widget>[
            if (actionLabel != null && onAction != null)
              ExpressiveButton(
                label: actionLabel!,
                onPressed: onAction,
                variant: ExpressiveButtonVariant.tonal,
                size: ExpressiveButtonSize.small,
              ),
            if (onSwitch != null)
              ExpressiveButton(
                label: s.id('home.switchSource'),
                onPressed: onSwitch,
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
              ),
          ],
        ),
      ],
    );
  }
}

/// 首页与布局设置：每个开关都立即写入真实偏好，页面和重启后保持一致。
class LumoraHomeSettingsPage extends ConsumerWidget {
  const LumoraHomeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = AppStrings.of(context);
    final HomePreferences prefs = ref.watch(homePreferencesProvider);
    final HomePreferencesNotifier notifier = ref.read(
      homePreferencesProvider.notifier,
    );
    final ColorScheme cs = context.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(s.id('home.settingsTitle'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: <Widget>[
          Text(
            s.id('home.settingsSubtitle'),
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Text(s.id('home.layout'), style: AppTextStyle.headline.of(context)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ExpressiveChip(
                label: s.id('home.layoutLumora'),
                role: ExpressiveChipRole.choice,
                selected: prefs.layout == HomeLayout.lumora,
                onTap: () => notifier.setLayout(HomeLayout.lumora),
              ),
              ExpressiveChip(
                label: s.id('home.layoutClassic'),
                role: ExpressiveChipRole.choice,
                selected: prefs.layout == HomeLayout.classic,
                onTap: () => notifier.setLayout(HomeLayout.classic),
              ),
            ],
          ),
          const Divider(height: 32),
          SwitchListTile(
            key: const ValueKey('home-hero-switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(s.id('home.heroEnabled')),
            subtitle: Text(s.id('home.heroEnabledDesc')),
            value: prefs.heroEnabled,
            onChanged: notifier.setHeroEnabled,
          ),
          SwitchListTile(
            key: const ValueKey('home-continue-switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(s.id('home.continueEnabled')),
            subtitle: Text(s.id('home.continueEnabledDesc')),
            value: prefs.continueWatchingEnabled,
            onChanged: notifier.setContinueWatchingEnabled,
          ),
          SwitchListTile(
            key: const ValueKey('home-mood-switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(s.id('home.moodEnabled')),
            subtitle: Text(s.id('home.moodEnabledDesc')),
            value: prefs.moodChipsEnabled,
            onChanged: notifier.setMoodChipsEnabled,
          ),
          const Divider(height: 32),
          Text(
            '${s.id('home.categoryRows')} · ${s.idf('home.categoryRowsValue', <String, String>{'n': '${prefs.categoryRows}'})}',
            style: AppTextStyle.headline.of(context),
          ),
          Slider(
            value: prefs.categoryRows.toDouble(),
            min: 0,
            max: 8,
            divisions: 8,
            label: '${prefs.categoryRows}',
            onChanged: (double value) =>
                notifier.setCategoryRows(value.round()),
          ),
          const SizedBox(height: 8),
          ExpressiveButton(
            label: s.id('home.reset'),
            icon: const GlyphIcon(AppGlyphs.reset, size: 18),
            variant: ExpressiveButtonVariant.tonal,
            onPressed: notifier.reset,
          ),
        ],
      ),
    );
  }
}
