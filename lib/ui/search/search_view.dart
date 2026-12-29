import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/ui/detail/unified_open.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/explore/vod_explore.dart';
import 'package:m3_catvod/ui/explore/vod_link_match.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/material_glass.dart';
import 'package:m3_catvod/ui/material_glass_components.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/subscription/subscription_view.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/search/search_filters.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_icon_button.dart'
    as expressive_icon;
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/system_overlay.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';
import 'package:m3_catvod/ui/expressive/expressive_badge.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';

AppStrings _s(BuildContext context) => AppStrings.of(context);

/// P14-G：可用高度低于 hShort（480dp）时，搜索页进入紧凑布局。
///
/// 只看窗口高度和键盘占用后的剩余空间，不按机型或固定分辨率分支。
const double _kSearchCompactHeight = 480;

/// 搜索页：边打边搜（250ms 防抖）+ 空框时的「实时热词」。
///
/// 热词两部分：
/// 1. **最近搜索**（本地记录，最多 12 条）
/// 2. **当前源热词**：直接取当前订阅源首页返回的推荐片名 —— 换源热词就跟着换，
///    没有内置词库，也不额外发请求。
class SearchView extends ConsumerStatefulWidget {
  const SearchView({super.key});

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView> {
  static const _historyKey = 'search_history';
  static const _scopeKey = 'search_scope';
  static const _activeSitePrefKey = 'search_active_site';
  static const _yearKey = 'search_year';
  static const _genreKey = 'search_genre';
  static const _sortKey = 'search_sort';
  static const _keywordKey = 'search_keyword';
  static const int _pageSize = 24;

  final _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;
  String _keyword = '';
  String? _siteKey;
  String? _activeSiteKey;
  List<String> _history = const [];
  SearchScope _scope = SearchScope.all;
  SearchYearFilter _yearFilter = SearchYearFilter.any;
  String? _genreFilter;
  SearchSort _sort = SearchSort.relevance;
  int _visibleCount = _pageSize;

  /// 沉浸式头部状态：聚焦、有输入文字或有关键词时切到搜索栏形态。
  bool get _searching =>
      _focus.hasFocus || _controller.text.isNotEmpty || _keyword.isNotEmpty;

  void _onFocusChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrefs());
    _controller.addListener(_onInputChanged);
    _focus.addListener(_onFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final intent = ref.read(searchIntentProvider);
      if (intent == null || intent.isEmpty || !mounted) {
        return;
      }
      ref.read(searchIntentProvider.notifier).clear();
      _controller.text = intent;
      _controller.selection = TextSelection.collapsed(offset: intent.length);
      _debounce?.cancel();
      unawaited(_search(intent));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _controller
      ..removeListener(_onInputChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) {
      return;
    }
    final String? site = prefs.getString(_activeSitePrefKey);
    final String savedGenre = (prefs.getString(_genreKey) ?? '').trim();
    final String savedKeyword = (prefs.getString(_keywordKey) ?? '').trim();
    final bool restoreKeyword =
        savedKeyword.isNotEmpty && _keyword.isEmpty && _controller.text.isEmpty;
    String? pendingRestore;
    setState(() {
      _history = prefs.getStringList(_historyKey) ?? const [];
      _scope = SearchScope.fromValue(prefs.getString(_scopeKey));
      _activeSiteKey = (site == null || site.isEmpty) ? null : site;
      _yearFilter = SearchYearFilter.fromValue(prefs.getString(_yearKey));
      _genreFilter = savedGenre.isEmpty ? null : savedGenre;
      _sort = SearchSort.fromValue(prefs.getString(_sortKey));
      if (restoreKeyword) {
        _keyword = savedKeyword;
        pendingRestore = savedKeyword;
      }
    });
    if (pendingRestore != null) {
      _controller.value = TextEditingValue(
        text: pendingRestore!,
        selection: TextSelection.collapsed(offset: pendingRestore!.length),
      );
    }
  }

  Future<void> _persistFilters() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_scopeKey, _scope.value);
    await prefs.setString(_yearKey, _yearFilter.value);
    final String? genre = _genreFilter;
    if (genre == null || genre.isEmpty) {
      await prefs.remove(_genreKey);
    } else {
      await prefs.setString(_genreKey, genre);
    }
    await prefs.setString(_sortKey, _sort.value);
    final String keyword = _keyword.trim();
    if (keyword.isEmpty) {
      await prefs.remove(_keywordKey);
    } else {
      await prefs.setString(_keywordKey, keyword);
    }
    final String? site = _activeSiteKey;
    if (site == null || site.isEmpty) {
      await prefs.remove(_activeSitePrefKey);
    } else {
      await prefs.setString(_activeSitePrefKey, site);
    }
  }

  void _setScope(SearchScope next, SearchSession session) {
    if (next == _scope) {
      return;
    }
    final String? currentSite = _activeSiteKey;
    final bool keepSite =
        currentSite != null &&
        session.hits.any(
          (hit) =>
              hit.sourceKey == currentSite &&
              next.matches(hit.vod.typeName) &&
              SearchResultFilters.matches(
                hit,
                year: _yearFilter,
                genre: _genreFilter,
              ),
        );
    setState(() {
      _scope = next;
      _visibleCount = _pageSize;
      if (!keepSite) {
        _activeSiteKey = null;
      }
    });
    unawaited(_persistFilters());
  }

  void _setActiveSite(String? key) {
    if (key == _activeSiteKey) {
      return;
    }
    setState(() {
      _activeSiteKey = key;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  void _setYearFilter(SearchYearFilter next) {
    if (next == _yearFilter) return;
    unawaited(ExpressiveHaptics.selection());
    setState(() {
      _yearFilter = next;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  void _setGenreFilter(String? next) {
    final String? normalized = (next == null || next.trim().isEmpty)
        ? null
        : next.trim();
    if (normalized == _genreFilter) return;
    unawaited(ExpressiveHaptics.selection());
    setState(() {
      _genreFilter = normalized;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  void _setSort(SearchSort next) {
    if (next == _sort) return;
    unawaited(ExpressiveHaptics.selection());
    setState(() {
      _sort = next;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  void _showMore(int total) {
    if (_visibleCount >= total) return;
    setState(() {
      _visibleCount = math.min(total, _visibleCount + _pageSize);
    });
  }

  void _clearAllFilters() {
    unawaited(ExpressiveHaptics.press());
    setState(() {
      _scope = SearchScope.all;
      _yearFilter = SearchYearFilter.any;
      _genreFilter = null;
      _sort = SearchSort.relevance;
      _activeSiteKey = null;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  Future<void> _remember(String keyword) async {
    final prefs = await SharedPreferences.getInstance();
    final next = [
      keyword,
      ..._history.where((item) => item != keyword),
    ].take(12).toList();
    await prefs.setStringList(_historyKey, next);
    if (mounted) {
      setState(() => _history = next);
    }
  }

  Future<void> _removeHistory(String keyword) async {
    final next = [..._history.where((item) => item != keyword)];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_historyKey, next);
    if (mounted) {
      setState(() => _history = next);
    }
  }

  void _onInputChanged() {
    final text = _controller.text.trim();
    _debounce?.cancel();
    if (text.isEmpty) {
      final bool hadKeyword = _keyword.isNotEmpty;
      setState(() {
        _keyword = '';
        _visibleCount = _pageSize;
      });
      if (hadKeyword) {
        unawaited(_persistFilters());
      }
      return;
    }
    // 边打边搜：输入停顿 250ms 才发请求；前一次请求随 provider 换代被取消。
    _debounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_search(text, remember: false));
    });
  }

  Future<void> _search(String keyword, {bool remember = true}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return;
    }
    _debounce?.cancel();
    final bool changed = trimmed != _keyword;
    setState(() {
      _keyword = trimmed;
      if (changed) {
        _visibleCount = _pageSize;
      }
    });
    // 地址/配置输入不走片名搜索，也不占最近搜索历史。
    if (remember && !looksLikeVodLinkInput(trimmed)) {
      unawaited(_remember(trimmed));
    }
    unawaited(_persistFilters());
  }

  /// 进入 MAZHA 统一详情页（P3-2）：TMDB 资料 + 这部作品的全部真实站源资源。
  ///
  /// 资源行点进去仍然是原站详情（线路 / 选集 / 播放），播放链路一行没改。
  void _openUnified({
    required String title,
    required String year,
    required List<AggregateHit> hits,
  }) {
    if (hits.isEmpty) {
      return;
    }
    final version = ref.read(configVersionProvider);
    final alive = hits.where((hit) => !isHitStale(hit, version)).toList();
    for (final hit in hits.where((hit) => isHitStale(hit, version))) {
      // 只记一行诊断：命中的版本与当前版本都留档，便于核对"谁变了"。
      debugPrint(
        'AGG stale hit=${hit.identity} ver_hit=${hit.configVersion} '
        'ver_now=$version',
      );
    }
    if (alive.isEmpty) {
      ExpressiveFeedback.info(context, _s(context).id('search.expired'));
      return;
    }
    ExpressiveHaptics.selection();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: title, year: year, hits: alive),
      ),
    );
  }

  /// 搜索结果海报的长按菜单：与 Discover 的候选/模块卡共用同一套径向玻璃
  /// 交互；动作直接复用真实结果数据，不生成模拟条目。
  Future<void> _showHitActions(
    BuildContext cardContext, {
    required String title,
    required String year,
    required List<AggregateHit> hits,
  }) async {
    if (hits.isEmpty) return;
    final RenderObject? renderObject = cardContext.findRenderObject();
    final RenderBox? box = renderObject is RenderBox && renderObject.hasSize
        ? renderObject
        : null;
    final Size screen = MediaQuery.sizeOf(context);
    final Offset raw = box == null || !box.hasSize
        ? Offset(screen.width / 2, screen.height / 2)
        : box.localToGlobal(box.size.center(Offset.zero));
    final Offset anchor = Offset(
      raw.dx.clamp(72.0, math.max(72.0, screen.width - 72.0)),
      raw.dy.clamp(72.0, math.max(72.0, screen.height - 72.0)),
    );
    final String cleanTitle = title.trim();
    final String? action = await showMaterialGlassRadialMenu(
      context: context,
      anchor: anchor,
      anchorIcon: Icons.touch_app_rounded,
      items: <MaterialGlassRadialMenuItem>[
        const MaterialGlassRadialMenuItem(
          id: 'open',
          icon: Icons.info_outline_rounded,
          label: '查看详情',
        ),
        if (cleanTitle.isNotEmpty && cleanTitle != _keyword)
          const MaterialGlassRadialMenuItem(
            id: 'search',
            icon: Icons.search_rounded,
            label: '搜索同名',
          ),
        const MaterialGlassRadialMenuItem(
          id: 'refresh',
          icon: Icons.refresh_rounded,
          label: '重新搜索',
        ),
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        _openUnified(title: title, year: year, hits: hits);
        break;
      case 'search':
        _submit(cleanTitle);
        break;
      case 'refresh':
        if (_keyword.isNotEmpty) {
          ref.invalidate(searchSessionProvider(_keyword));
        }
        break;
    }
  }

  void _submit(String keyword) {
    if (keyword.trim().isEmpty) {
      return;
    }
    unawaited(ExpressiveHaptics.press());
    _debounce?.cancel();
    _controller.text = keyword;
    _controller.selection = TextSelection.collapsed(offset: keyword.length);
    _debounce?.cancel();
    unawaited(_search(keyword));
  }

  /// 退出搜索形态：清空输入并收起键盘，回到热词/四态展示。
  void _exitSearch() {
    unawaited(ExpressiveHaptics.press());
    _debounce?.cancel();
    _focus.unfocus();
    _controller.clear();
    setState(() {
      _keyword = '';
      _activeSiteKey = null;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  /// 清除按钮：保留聚焦，回到热词态。
  void _clearInput() {
    unawaited(ExpressiveHaptics.press());
    _debounce?.cancel();
    _focus.requestFocus();
    _controller.clear();
    setState(() {
      _keyword = '';
      _activeSiteKey = null;
      _visibleCount = _pageSize;
    });
    unawaited(_persistFilters());
  }

  String _bodyKey(bool noSites) {
    if (noSites) {
      return 'no-sites';
    }
    if (_keyword.isEmpty) {
      return 'idle';
    }
    if (looksLikeVodLinkInput(_keyword)) {
      return 'link-$_keyword';
    }
    return 'results-$_keyword';
  }

  @override
  Widget build(BuildContext context) {
    final sites = ref.watch(searchableSitesProvider);
    final current = _siteKey ?? sites.firstOrNull?.key;
    final ColorScheme cs = context.colorScheme;
    final bool searching = _searching;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final double topInset = MediaQuery.paddingOf(context).top;
    final MediaQueryData media = MediaQuery.of(context);
    // R4.3：整页由搜索页自绘主题 Surface（SurfaceLevel.card：深色走
    // surfaceContainer，不再让外壳的页面底色透成一块黑色底板）；顶部沉浸容器、
    // 胶囊轨与结果区都在这同一层之上，之间没有额外容器/黑色残留。
    return Material(
      color: SurfaceLevel.card.colorOf(cs),
      child: MazhaSystemOverlayRegion(
        surface: cs.surfaceContainerHigh,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // 键盘占用后的剩余高度也按矮窗处理：窄横屏 / 外屏弹出 IME 时，
            // 不能让固定的标题与筛选行把结果区挤出屏幕。Scaffold 吞掉 IME
            // 时 MediaQuery 仍可能是全高，因此同时看当前布局约束。
            final double insetAvailable =
                media.size.height - media.viewInsets.bottom;
            final double layoutAvailable = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : insetAvailable;
            final bool compact =
                insetAvailable < _kSearchCompactHeight ||
                layoutAvailable < _kSearchCompactHeight;
            // AppShell 不缩页面高度，IME 以 viewInsets 叠在底部；在真实壳内
            // 把内容区抬到键盘上方，否则空态/清除筛选等操作会落到键盘后面。
            return Padding(
              padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
              child: Column(
                children: [
                  Container(
                    key: const ValueKey<String>('search-header'),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(44),
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      12,
                      topInset + (compact ? 6 : 10),
                      12,
                      compact ? 8 : 16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!searching && !compact)
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 10,
                              bottom: 10,
                            ),
                            child: Text(
                              _s(context).id('search.title'),
                              style: AppTextStyle.pageTitle.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            if (searching) ...[
                              expressive_icon.ExpressiveIconButton(
                                icon: const GlyphIcon(
                                  AppGlyphs.arrowBack,
                                  size: 20,
                                ),
                                label: '退出搜索',
                                visualSize: 40,
                                tooltip: '退出搜索',
                                onPressed: _exitSearch,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: _SearchInput(
                                controller: _controller,
                                focusNode: _focus,
                                onSubmit: _submit,
                                onClear: _clearInput,
                                compact: compact,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 4 : 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: reduce
                          ? Duration.zero
                          : ExpressiveTokens.durationFast,
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: KeyedSubtree(
                        key: ValueKey<String>(_bodyKey(sites.isEmpty)),
                        child: _buildBody(
                          context,
                          sites.isEmpty,
                          current,
                          compact: compact,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _scopeFilterBar(
    BuildContext context,
    SearchSession session, {
    bool compact = false,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact) ...<Widget>[
            Text(
              _s(context).id('search.filterLabel'),
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
          ],
          ExpressiveChipGroup<SearchScope>(
            key: const ValueKey('search-scope-filter'),
            values: SearchScope.values,
            labelOf: (scope) => _s(context).id(scope.labelKey),
            selected: <SearchScope>{_scope},
            onChanged: (selection) {
              if (selection.isEmpty) {
                return;
              }
              unawaited(ExpressiveHaptics.selection());
              _setScope(selection.first, session);
            },
            mode: ExpressiveChipGroupMode.single,
            role: ExpressiveChipRole.filter,
          ),
        ],
      ),
    );
  }

  /// 本地结果筛选条：年份、类型（来自真实 vod_type/vod_tag）、排序。
  /// 只对当前已加载的搜索结果生效，不额外发网络请求。
  Widget _resultFilterBar(
    BuildContext context, {
    required List<SearchGenreOption> genres,
  }) {
    final AppStrings s = _s(context);
    final List<String> genreValues = <String>[
      '',
      for (final SearchGenreOption option in genres) option.label,
    ];
    final String? selectedGenre = _genreFilter;
    if (selectedGenre != null && !genreValues.contains(selectedGenre)) {
      genreValues.add(selectedGenre);
    }
    final bool active =
        _yearFilter.isActive ||
        _genreFilter != null ||
        _sort != SearchSort.relevance;
    return SingleChildScrollView(
      key: const ValueKey('search-result-filters'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
      child: Row(
        children: <Widget>[
          PopupMenuButton<SearchYearFilter>(
            key: const ValueKey('search-year-filter'),
            tooltip: s.id('search.yearFilter'),
            initialValue: _yearFilter,
            onSelected: _setYearFilter,
            itemBuilder: (BuildContext menuContext) =>
                <PopupMenuEntry<SearchYearFilter>>[
                  for (final SearchYearFilter value in SearchYearFilter.values)
                    PopupMenuItem<SearchYearFilter>(
                      value: value,
                      child: Text(s.id(value.labelKey)),
                    ),
                ],
            child: _FilterPill(
              label: s.id('search.yearFilter'),
              value: s.id(_yearFilter.labelKey),
              active: _yearFilter.isActive,
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            key: const ValueKey('search-genre-filter'),
            tooltip: s.id('search.genreFilter'),
            initialValue: _genreFilter ?? '',
            onSelected: (String value) =>
                _setGenreFilter(value.isEmpty ? null : value),
            itemBuilder: (BuildContext menuContext) => <PopupMenuEntry<String>>[
              for (final String value in genreValues)
                PopupMenuItem<String>(
                  value: value,
                  child: Text(value.isEmpty ? s.id('search.genreAny') : value),
                ),
            ],
            child: _FilterPill(
              label: s.id('search.genreFilter'),
              value: _genreFilter ?? s.id('search.genreAny'),
              active: _genreFilter != null,
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<SearchSort>(
            key: const ValueKey('search-sort-filter'),
            tooltip: s.id('search.sortFilter'),
            initialValue: _sort,
            onSelected: _setSort,
            itemBuilder: (BuildContext menuContext) =>
                <PopupMenuEntry<SearchSort>>[
                  for (final SearchSort value in SearchSort.values)
                    PopupMenuItem<SearchSort>(
                      value: value,
                      child: Text(s.id(value.labelKey)),
                    ),
                ],
            child: _FilterPill(
              label: s.id('search.sortFilter'),
              value: s.id(_sort.labelKey),
              active: _sort != SearchSort.relevance,
            ),
          ),
          if (active) ...<Widget>[
            const SizedBox(width: 8),
            ExpressiveButton(
              key: const ValueKey('search-clear-filters'),
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: s.id('search.clearFilter'),
              onPressed: _clearAllFilters,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    bool noSites,
    String? currentKey, {
    bool compact = false,
  }) {
    if (noSites) {
      return NullStatus(
        label: _s(context).id('search.noSourceTitle'),
        description: _s(context).id('search.noSourceHint'),
      );
    }
    final fallbackKey =
        ref.read(selectedSiteProvider) ??
        ref.read(searchableSitesProvider).first.key;
    // 没输入：实时热词（最近搜索 + 当前源热词）
    final keyword = _keyword;
    if (keyword.isEmpty) {
      return _HotWords(
        history: _history,
        siteKey: _siteKey ?? fallbackKey,
        onPick: _submit,
        onRemoveHistory: (String keyword) => unawaited(_removeHistory(keyword)),
        onClearHistory: () async {
          unawaited(ExpressiveHaptics.press());
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_historyKey);
          if (mounted) {
            setState(() => _history = const []);
          }
        },
      );
    }
    // 输入像地址/配置：给出真实匹配结果，不当作片名去搜。
    if (looksLikeVodLinkInput(keyword)) {
      final List<String> knownUrls = <String>[
        ...ref.watch(subscriptionListProvider).urls,
        for (final SingleFileSource source in ref.watch(
          singleFileSourcesProvider,
        ))
          source.url,
      ];
      final VodLinkMatch match = matchVodLink(keyword, existingUrls: knownUrls);
      return _LinkResult(keyword: keyword, match: match);
    }
    final asyncSession = ref.watch(searchSessionProvider(keyword));
    if (asyncSession.hasError && !asyncSession.hasValue) {
      return NullStatus(
        label: _s(context).id('search.failed'),
        description: '${asyncSession.error}',
        action: ExpressiveButton(
          variant: ExpressiveButtonVariant.text,
          size: ExpressiveButtonSize.small,
          label: _s(context).id('search.retry'),
          onPressed: () => ref.invalidate(searchSessionProvider(keyword)),
        ),
      );
    }
    final session = asyncSession.asData?.value;
    if (session == null) {
      return const ExpressivePageLoading();
    }
    if (session.hits.isEmpty) {
      if (!session.done) {
        return _SearchProgress(
          keyword: keyword,
          status: session.statusSummary,
          elapsedMs: session.elapsedMs,
        );
      }
      final failed =
          session.count(SourceSearchStatus.timeout) +
          session.count(SourceSearchStatus.failed);
      final network = session.count(SourceSearchStatus.networkError);
      final unknown = session.count(SourceSearchStatus.unknown);
      final busy = session.count(SourceSearchStatus.busy);
      final isolated = session.count(SourceSearchStatus.qualityIsolated);
      final unhealthy = session.count(SourceSearchStatus.unhealthy);
      final notes = <String>[
        if (failed > 0)
          _s(context)
              .idf('search.note.failed', <String, String>{'count': '$failed'}),
        if (network > 0)
          _s(
            context,
          ).idf('search.note.network', <String, String>{'count': '$network'}),
        if (unknown > 0)
          _s(
            context,
          ).idf('search.note.unknown', <String, String>{'count': '$unknown'}),
        if (busy > 0)
          _s(context)
              .idf('search.note.busy', <String, String>{'count': '$busy'}),
        if (unhealthy > 0)
          _s(context).idf('search.note.unhealthy', <String, String>{
            'count': '$unhealthy',
          }),
        if (isolated > 0)
          _s(
            context,
          ).idf('search.note.isolated', <String, String>{'count': '$isolated'}),
      ];
      final int unavailable =
          failed + network + unknown + busy + isolated + unhealthy;
      return NullStatus(
        label: _s(context).id('search.noResult'),
        description: notes.isEmpty
            ? _s(context).idf('search.noResultAll', <String, String>{
                'keyword': keyword,
                'count': '${session.sources.length - isolated - unhealthy}',
              })
            : _s(context).idf('search.noResultPartial', <String, String>{
                'keyword': keyword,
                'notes': notes.join(_s(context).id('search.noteSep')),
              }),
        action: unavailable > 0
            ? ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
                label: _s(context).id('search.retryThese'),
                onPressed: () => ref.invalidate(searchSessionProvider(keyword)),
              )
            : null,
      );
    }
    // 上面一排「全部 / 各源」分类签，下面是海报墙。
    //
    // P3-1：默认「全部」——跨站源保守去重后每个作品只出现一次，
    // 角标显示有几个来源；点进去先选来源，再进该源真实详情。
    final scopedHits = _scope == SearchScope.all
        ? session.hits
        : session.hits
              .where((hit) => _scope.matches(hit.vod.typeName))
              .toList(growable: false);
    final genres = SearchResultFilters.genreOptions(scopedHits);
    final resultFilter = _resultFilterBar(context, genres: genres);
    final filteredHits = SearchResultFilters.apply(
      scopedHits,
      year: _yearFilter,
      genre: _genreFilter,
    );
    if (filteredHits.isEmpty) {
      final Widget body = !session.done
          ? _SearchProgress(
              keyword: keyword,
              status: session.statusSummary,
              elapsedMs: session.elapsedMs,
            )
          : NullStatus(
              label: _s(context).id('search.noFilteredTitle'),
              description: _s(context).id('search.noFilteredHint'),
              action: ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
                label: _s(context).id('search.clearFilter'),
                onPressed: _clearAllFilters,
              ),
            );
      if (compact) {
        return CustomScrollView(
          key: const ValueKey<String>('search-filtered-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: _scopeFilterBar(context, session, compact: true),
            ),
            SliverToBoxAdapter(child: resultFilter),
            SliverFillRemaining(hasScrollBody: false, child: body),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _scopeFilterBar(context, session),
          resultFilter,
          Expanded(child: body),
        ],
      );
    }
    final counts = <String, int>{};
    for (final hit in filteredHits) {
      counts.update(hit.sourceKey, (count) => count + 1, ifAbsent: () => 1);
    }
    final ranked = <SourceSearchState>[
      for (final source in session.ranked)
        if (counts[source.sourceKey] != null)
          source.copyWith(resultCount: counts[source.sourceKey]),
    ];
    // 稳定顺序：同名作品（年份不同、按保守策略不合并）排在一起，便于用户分辨。
    final groups = SearchResultFilters.sortGroups(
      groupAggregateHits(filteredHits),
      _sort,
    );
    final groupOf = <String, SearchGroup>{
      for (final group in groups)
        for (final hit in group.hits) hit.identity: group,
    };
    final active =
        _activeSiteKey != null &&
            ranked.any((s) => s.sourceKey == _activeSiteKey)
        ? _activeSiteKey
        : null;
    final activeHits = active == null
        ? const <AggregateHit>[]
        : SearchResultFilters.sortHits(
            filteredHits
                .where((hit) => hit.sourceKey == active)
                .toList(growable: false),
            _sort,
          );
    final totalCount = active == null ? groups.length : activeHits.length;
    final itemCount = math.min(_visibleCount, totalCount);
    final bool hasMore = itemCount < totalCount;
    Widget buildItem(BuildContext context, int index) {
      if (active != null) {
        final hit = activeHits[index];
        final group = groupOf[hit.identity];
        final String itemTitle = hit.vod.vodName.isEmpty
            ? group?.title ?? ''
            : hit.vod.vodName;
        final List<AggregateHit> itemHits = group?.hits ?? <AggregateHit>[hit];
        return Builder(
          builder: (BuildContext cardContext) => _HitPoster(
            hit: hit,
            sourceCount: group?.sourceCount ?? 1,
            onTap: () => _openUnified(
              title: itemTitle,
              year: hit.vod.vodYear,
              hits: itemHits,
            ),
            onLongPress: () => _showHitActions(
              cardContext,
              title: itemTitle,
              year: hit.vod.vodYear,
              hits: itemHits,
            ),
          ),
        );
      }
      final group = groups[index];
      return Builder(
        builder: (BuildContext cardContext) => _HitPoster(
          hit: group.primary,
          sourceCount: group.sourceCount,
          subtitleOverride: _groupSubtitle(group),
          onTap: () => _openUnified(
            title: group.title,
            year: group.year,
            hits: group.hits,
          ),
          onLongPress: () => _showHitActions(
            cardContext,
            title: group.title,
            year: group.year,
            hits: group.hits,
          ),
        ),
      );
    }

    final Widget scopeFilter = _scopeFilterBar(
      context,
      session,
      compact: compact,
    );
    final Widget sourceFilter = SizedBox(
      height: 52,
      child: ListView(
        key: const ValueKey('search-source-filter'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: _SourceChip(
              label: _s(context).id('search.all'),
              selected: active == null,
              onTap: () => _setActiveSite(null),
            ),
          ),
          for (final source in ranked)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: _SourceChip(
                label: source.sourceName,
                badge: source.resultCount,
                selected: source.sourceKey == active,
                onTap: () => _setActiveSite(source.sourceKey),
              ),
            ),
        ],
      ),
    );
    final Widget? status = (!session.done || _hasProblems(session))
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              session.done
                  ? session.statusSummary
                  : _s(context).idf('search.stillSearching', <String, String>{
                      'summary': session.statusSummary,
                    }),
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          )
        : null;
    // 列数由可用宽度决定，不写机型分支；同一套栅格也用于加载骨架：
    // 336dp 可用宽度为 3 列，展开内屏约 675dp 可用宽度为 5 列。
    const SliverGridDelegateWithMaxCrossAxisExtent gridDelegate =
        SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 140,
          mainAxisSpacing: 14,
          crossAxisSpacing: 10,
          childAspectRatio: 0.56,
        );
    final Widget? loadMoreButton = hasMore
        ? ExpressiveButton(
            key: const ValueKey('search-load-more'),
            variant: ExpressiveButtonVariant.text,
            size: ExpressiveButtonSize.small,
            label: _s(context).idf('search.loadMore', <String, String>{
              'shown': '$itemCount',
              'total': '$totalCount',
            }),
            onPressed: () => _showMore(totalCount),
          )
        : null;
    final Widget loadMore = hasMore
        ? SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                6,
                16,
                shellTailGap(context) + 8,
              ),
              child: Center(child: loadMoreButton),
            ),
          )
        : SliverToBoxAdapter(
            child: SizedBox(height: shellTailGap(context) + 4),
          );

    if (compact) {
      // 矮窗 / 键盘占用时把筛选与海报墙放进同一个可滚动区域：
      // 非弹性行不再把结果区挤到 overflow，筛选也能随滚动让出高度。
      return CustomScrollView(
        key: const ValueKey<String>('search-results-scroll'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: <Widget>[
          SliverToBoxAdapter(child: scopeFilter),
          const SliverToBoxAdapter(child: SizedBox(height: 2)),
          // 来源筛选保持在首屏；本地年份/类型/排序紧随其后，
          // 矮窗下下滚即可到达，不挤掉现有来源筛选入口。
          SliverToBoxAdapter(child: sourceFilter),
          SliverToBoxAdapter(child: resultFilter),
          if (status != null) SliverToBoxAdapter(child: status),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            sliver: SliverGrid(
              gridDelegate: gridDelegate,
              delegate: SliverChildBuilderDelegate(
                buildItem,
                childCount: itemCount,
              ),
            ),
          ),
          loadMore,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        scopeFilter,
        const SizedBox(height: 2),
        sourceFilter,
        resultFilter,
        if (status != null) status,
        const SizedBox(height: 6),
        Expanded(
          child: GridView.builder(
            // P11：末尾让出底部导航（横栏占满必须让，竖挂浮条按自身高度让）。
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              hasMore ? 4 : shellTailGap(context),
            ),
            gridDelegate: gridDelegate,
            itemCount: itemCount,
            itemBuilder: buildItem,
          ),
        ),
        if (loadMoreButton != null)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, shellTailGap(context) + 4),
            child: Center(child: loadMoreButton),
          ),
      ],
    );
  }

  /// 结果区是否需要展示一行状态：只有"有问题源"或"还在搜"时才显示，
  /// 全部健康完成时不占空间。
  static bool _hasProblems(SearchSession session) {
    for (final state in session.sources) {
      switch (state.status) {
        case SourceSearchStatus.timeout:
        case SourceSearchStatus.failed:
        case SourceSearchStatus.networkError:
        case SourceSearchStatus.unknown:
        case SourceSearchStatus.busy:
        case SourceSearchStatus.unhealthy:
          return true;
        case SourceSearchStatus.notParticipating:
        case SourceSearchStatus.searching:
        case SourceSearchStatus.hasResults:
        case SourceSearchStatus.empty:
        case SourceSearchStatus.needsAuth:
        case SourceSearchStatus.qualityIsolated:
          break;
      }
    }
    return false;
  }

  /// 「全部」视图下的副标题：年份（有则显示）+ 来源站源名。
  String _groupSubtitle(SearchGroup group) {
    final year = group.year;
    final sources = group.hits.map((h) => h.sourceName).toSet();
    final sourceText = sources.length <= 2
        ? sources.join(' / ')
        : _s(context).idf('search.plusSources', <String, String>{
            'names': sources.take(2).join(' / '),
            'count': '${sources.length}',
          });
    return [if (year.isNotEmpty) year, sourceText].join(' · ');
  }
}

/// 本地筛选/排序的胶囊按钮（显示当前值）。
class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.value,
    required this.active,
  });

  final String label;
  final String value;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final Color foreground = active ? cs.primary : cs.onSurfaceVariant;
    return Semantics(
      button: true,
      label: '$label: $value',
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active
              ? cs.primaryContainer.withValues(alpha: 0.72)
              : cs.surfaceContainerHighest.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '$label · $value',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: foreground),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down_rounded, size: 20, color: foreground),
          ],
        ),
      ),
    );
  }
}

/// 首批结果还没回来时的进度态。
///
/// 用与真实结果相同列宽节奏的海报骨架占住结果区，避免先出现一个居中
/// 转圈、结果到达后整片布局再跳一次；进度文字仍保留真实源状态与耗时。
class _SearchProgress extends StatelessWidget {
  const _SearchProgress({
    required this.keyword,
    required this.status,
    required this.elapsedMs,
  });

  final String keyword;
  final String status;
  final int elapsedMs;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            children: <Widget>[
              Text(
                _s(context).idf('search.progress', <String, String>{
                  'status': status.isEmpty
                      ? _s(context).id('search.searching')
                      : status,
                  'keyword': keyword,
                }),
                textAlign: TextAlign.center,
                style: AppTextStyle.caption1.of(context),
              ),
              const SizedBox(height: 2),
              Text(
                _s(context).idf('search.elapsed', <String, String>{
                  'seconds': '${elapsedMs ~/ 1000}',
                }),
                style: AppTextStyle.caption2.of(context),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            key: const ValueKey<String>('search-skeleton-grid'),
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: 10,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 140,
              mainAxisSpacing: 14,
              crossAxisSpacing: 10,
              childAspectRatio: 0.56,
            ),
            itemBuilder: (BuildContext context, int index) {
              return const ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: ExpressiveSkeleton(
                        width: double.infinity,
                        height: double.infinity,
                        radius: ExpressiveTokens.cornerMd,
                      ),
                    ),
                    SizedBox(height: 8),
                    ExpressiveSkeleton(width: 66, height: 12),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 结果海报：单来源直接进详情，多来源由调用方弹来源选择。
class _HitPoster extends StatelessWidget {
  const _HitPoster({
    required this.hit,
    required this.sourceCount,
    required this.onTap,
    this.onLongPress,
    this.subtitleOverride,
  });

  final AggregateHit hit;

  /// 同一部片在几个站源都有结果（>1 时显示角标并走来源选择）。
  final int sourceCount;

  /// 「全部」视图用：年份 + 来源站源（为空时退回 `vod_remarks`）。
  final String? subtitleOverride;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  String get _subtitle {
    final override = subtitleOverride?.trim() ?? '';
    if (override.isNotEmpty) {
      return override;
    }
    return hit.vod.vodRemarks;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    void handleTap() {
      ExpressiveHaptics.selection();
      onTap();
    }

    void handleLongPress() {
      if (onLongPress == null) return;
      unawaited(ExpressiveHaptics.press());
      onLongPress!();
    }

    final countLabel = sourceCount > 1
        ? _s(
            context,
          ).idf('search.sourceCount', <String, String>{'count': '$sourceCount'})
        : '';
    final semanticLabel = <String>[
      hit.vod.vodName,
      if (_subtitle.isNotEmpty) _subtitle,
      if (countLabel.isNotEmpty) countLabel,
    ].where((part) => part.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: handleTap,
      onLongPress: onLongPress == null ? null : handleLongPress,
      child: GestureDetector(
        onTap: handleTap,
        onLongPress: onLongPress == null ? null : handleLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: AppRadius.all(14),
                child: VodImage(url: hit.vod.vodPic),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hit.vod.vodName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1.of(context),
                  ),
                ),
                if (sourceCount > 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: KeyedSubtree(
                      key: ValueKey('search-multi-${hit.identity}'),
                      child: ExpressiveCountBadge(
                        count: sourceCount,
                        tone: ExpressiveBadgeTone.accent,
                        semanticsLabel: _s(context).idf(
                          'search.sourceCount',
                          <String, String>{'count': '$sourceCount'},
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_subtitle.isNotEmpty)
              Text(
                _subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

/// 源分类签（选中态实心）。
///
/// P3-3：只显示站源名；数量以独立小角标呈现，避免文字被数字挤爆。
class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = 0,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final Color fg = selected
        ? colorScheme.onPrimary
        : colorScheme.onSurfaceVariant;
    // R4.3：数量徽章是胶囊之外的独立 Superscript——不占胶囊内部空间，
    // 胶囊文字因此始终居中；角标挂在按压层外侧的 Stack 上，不被按压态
    // 的裁剪吞掉（clipBehavior: Clip.none + 列表自身不裁剪）。
    final Color background = selected
        ? colorScheme.primary
        : colorScheme.surfaceContainerHighest;
    final String semantics = badge > 0
        ? _s(context).idf('search.sourceSemantic', <String, String>{
            'name': label,
            'count': '$badge',
          })
        : label;
    return Semantics(
      button: true,
      selected: selected,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          MotionPressable(
            restRadius: ExpressiveTokens.cornerXl,
            pressedRadius: ExpressiveTokens.cornerMd,
            color: background,
            onTap: onTap,
            semanticLabel: null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 148),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: fg,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                ),
              ),
            ),
          ),
          if (badge > 0)
            PositionedDirectional(
              top: -6,
              end: -6,
              child: ExcludeSemantics(
                child: ExpressiveCountBadge(
                  count: badge,
                  tone: selected
                      ? ExpressiveBadgeTone.inverse
                      : ExpressiveBadgeTone.accent,
                  semanticsLabel: semantics,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 聚合搜索的一条结果卡：大图 + 片名 + 「哪些源有」的可点小签。
// ignore: unused_element
class _AggregateResultCard extends StatelessWidget {
  const _AggregateResultCard({required this.name, required this.hits});

  final String name;
  final List<AggregateHit> hits;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final vod = hits.first.vod;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.block.colorOf(colorScheme),
        shape: RoundedRectangleBorder(borderRadius: AppRadius.all(20)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: AppRadius.all(14),
              child: SizedBox(
                width: 92,
                height: 128,
                child: VodImage(url: vod.vodPic),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title3.of(context),
                  ),
                  if (vod.vodRemarks.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      vod.vodRemarks,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final hit in hits)
                        GestureDetector(
                          onTap: () {
                            ExpressiveHaptics.selection();
                            openUnifiedDetail(
                              context,
                              siteKey: hit.site.key,
                              vodId: hit.vod.vodId,
                              vodName: hit.vod.vodName,
                            );
                          },
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: colorScheme.primaryContainer,
                              shape: RoundedRectangleBorder(
                                borderRadius: AppRadius.all(10),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Text(
                                hit.site.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(
                                      color: colorScheme.onPrimaryContainer,
                                    ),
                              ),
                            ),
                          ),
                        ),
                    ],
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

/// 空框态：最近搜索 + 当前源热词（推荐片名）。
class _HotWords extends ConsumerWidget {
  const _HotWords({
    required this.history,
    required this.siteKey,
    required this.onPick,
    required this.onRemoveHistory,
    required this.onClearHistory,
  });

  final List<String> history;
  final String siteKey;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onRemoveHistory;
  final VoidCallback onClearHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final hot = ref
        .watch(homeContentProvider(siteKey))
        .value
        ?.list
        .map((vod) => vod.vodName)
        .where((name) => name.isNotEmpty)
        .take(12)
        .toList(growable: false);

    Widget wordChip(String word, {Widget? trailing}) {
      return Material(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.full,
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              borderRadius: AppRadius.full,
              onTap: () => onPick(word),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  14,
                  12,
                  trailing == null ? 14 : 4,
                  12,
                ),
                child: Text(
                  word,
                  style: AppTextStyle.footnote.of(context, emphasized: true),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      );
    }

    Widget chips(List<String> words, {String? emptyHint}) {
      if (words.isEmpty) {
        return Text(
          emptyHint ?? _s(context).id('search.unknownYear'),
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        );
      }
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final word in words) wordChip(word)],
      );
    }

    Widget historyChips() {
      if (history.isEmpty) {
        return Text(
          _s(context).id('search.noHistory'),
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        );
      }
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final word in history)
            wordChip(
              word,
              trailing: expressive_icon.ExpressiveIconButton(
                key: ValueKey<String>('search-history-remove-$word'),
                icon: const GlyphIcon(AppGlyphs.close, size: 16),
                label: _s(context).id('search.removeHistory'),
                tooltip: _s(context).id('search.removeHistory'),
                visualSize: 36,
                onPressed: () => onRemoveHistory(word),
              ),
            ),
        ],
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, shellTailGap(context)),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _s(context).id('search.recent'),
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
            ),
            if (history.isNotEmpty)
              ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
                label: _s(context).id('search.clear'),
                onPressed: onClearHistory,
              ),
          ],
        ),
        const SizedBox(height: 6),
        historyChips(),
        const SizedBox(height: 20),
        Text(
          _s(context).id('search.sourceHotWords'),
          style: AppTextStyle.headline.of(context, emphasized: true),
        ),
        const SizedBox(height: 6),
        chips(
          hot ?? const <String>[],
          emptyHint: _s(context).id('search.noHotWords'),
        ),
      ],
    );
  }
}

class _SearchInput extends StatelessWidget {
  const _SearchInput({
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
    required this.onClear,
    this.compact = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final Duration dur = reduce
        ? Duration.zero
        : ExpressiveTokens.durationInstant;
    return MaterialGlass(
      borderRadius: AppRadius.full,
      child: SizedBox(
        key: const ValueKey<String>('search-input-shell'),
        height: compact ? 48 : 56,
        child: Row(
          children: [
            const SizedBox(width: 16),
            GlyphIcon(
              AppGlyphs.search,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const ValueKey('search-input'),
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.search,
                onSubmitted: onSubmit,
                style: AppTextStyle.body.of(context),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: _s(context).id('search.hint'),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (BuildContext context, TextEditingValue value, _) {
                final bool hasText = value.text.isNotEmpty;
                return IgnorePointer(
                  ignoring: !hasText,
                  child: AnimatedOpacity(
                    opacity: hasText ? 1 : 0,
                    duration: dur,
                    child: AnimatedRotation(
                      turns: hasText ? 0 : -0.25,
                      duration: dur,
                      child: AnimatedScale(
                        scale: hasText ? 1 : 0.6,
                        duration: dur,
                        child: expressive_icon.ExpressiveIconButton(
                          key: const ValueKey('search-clear'),
                          icon: const GlyphIcon(AppGlyphs.close, size: 16),
                          label: _s(context).id('search.clear'),
                          visualSize: 32,
                          tooltip: _s(context).id('search.clear'),
                          onPressed: onClear,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

/// 链接输入结果：按真实匹配给 Link Card，不做片名搜索。
class _LinkResult extends StatelessWidget {
  const _LinkResult({required this.keyword, required this.match});

  final String keyword;
  final VodLinkMatch match;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, shellTailGap(context)),
      children: [
        Text(
          '识别到输入的是地址/配置，不做片名搜索',
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        VodLinkCard(
          title: match.title,
          message: match.message,
          icon: switch (match.kind) {
            VodLinkMatchKind.existing => AppGlyphs.checkCircle,
            VodLinkMatchKind.addable => AppGlyphs.addCircle,
            VodLinkMatchKind.invalid => AppGlyphs.warning,
            VodLinkMatchKind.unrecognized => AppGlyphs.info,
          },
          actionLabel: match.actionLabel,
          onAction: switch (match.kind) {
            VodLinkMatchKind.existing => () => openSubscriptionPage(context),
            VodLinkMatchKind.addable => () => openSubscriptionPage(
              context,
              initialInput: keyword.trim(),
            ),
            _ => null,
          },
        ),
        const SizedBox(height: 12),
        Text(
          '匹配只比对已保存的订阅源 / 单文件站源的 URL，不按字符串相似度猜测。',
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
