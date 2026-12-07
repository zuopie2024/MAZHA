import 'dart:async';

import 'package:collection/collection.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/ui/detail/unified_open.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';

AppStrings _s(BuildContext context) => AppStrings.of(context);

/// 搜索页：边打边搜（400ms 防抖）+ 空框时的「实时热词」。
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

  final _controller = TextEditingController();
  Timer? _debounce;
  String _keyword = '';
  String? _siteKey;
  String? _activeSiteKey;
  List<String> _history = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadHistory());
    _controller.addListener(_onInputChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final intent = ref.read(searchIntentProvider);
      if (intent == null || intent.isEmpty || !mounted) {
        return;
      }
      ref.read(searchIntentProvider.notifier).clear();
      _controller.text = intent;
      _controller.selection = TextSelection.collapsed(offset: intent.length);
      unawaited(_search(intent));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller
      ..removeListener(_onInputChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) {
      return;
    }
    setState(() => _history = prefs.getStringList(_historyKey) ?? const []);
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

  void _onInputChanged() {
    final text = _controller.text.trim();
    _debounce?.cancel();
    if (text.isEmpty) {
      setState(() => _keyword = '');
      return;
    }
    // 边打边搜：400ms 内没有新输入才发请求
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(_search(text, remember: false));
    });
  }

  Future<void> _search(String keyword, {bool remember = true}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return;
    }
    setState(() => _keyword = trimmed);
    if (remember) {
      unawaited(_remember(trimmed));
    }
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
    Haptics.select();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: title, year: year, hits: alive),
      ),
    );
  }

  void _submit(String keyword) {
    if (keyword.trim().isEmpty) {
      return;
    }
    Haptics.tap();
    _debounce?.cancel();
    _controller.text = keyword;
    _controller.selection = TextSelection.collapsed(offset: keyword.length);
    unawaited(_search(keyword));
  }

  @override
  Widget build(BuildContext context) {
    final sites = ref.watch(searchableSitesProvider);
    final current = _siteKey ?? sites.firstOrNull?.key;
    return Column(
      children: [
        ShellAppBar(title: _s(context).id('search.title')),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: _SearchInput(
            controller: _controller,
            onSubmit: _submit,
            onClear: () {
              Haptics.tap();
              _controller.clear();
              setState(() => _keyword = '');
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _buildBody(context, sites.isEmpty, current)),
      ],
    );
  }

  Widget _buildBody(BuildContext context, bool noSites, String? currentKey) {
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
        onClearHistory: () async {
          Haptics.tap();
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_historyKey);
          if (mounted) {
            setState(() => _history = const []);
          }
        },
      );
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
      return const Center(child: CommonCircleLoading());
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
    final ranked = session.ranked;
    // 稳定顺序：同名作品（年份不同、按保守策略不合并）排在一起，便于用户分辨。
    final groups = [...groupAggregateHits(session.hits)]
      ..sort((a, b) {
        final byTitle = a.title.compareTo(b.title);
        return byTitle != 0 ? byTitle : a.year.compareTo(b.year);
      });
    final groupOf = <String, SearchGroup>{
      for (final group in groups)
        for (final hit in group.hits) hit.identity: group,
    };
    final active =
        _activeSiteKey != null &&
            ranked.any((s) => s.sourceKey == _activeSiteKey)
        ? _activeSiteKey
        : null;
    final visibleHits = active == null
        ? const <AggregateHit>[]
        : session.hitsOf(active);
    final itemCount = active == null ? groups.length : visibleHits.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _SourceChip(
                  label: _s(context).id('search.all'),
                  selected: active == null,
                  onTap: () => setState(() => _activeSiteKey = null),
                ),
              ),
              for (final source in ranked)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _SourceChip(
                    label: source.sourceName,
                    badge: source.resultCount,
                    selected: source.sourceKey == active,
                    onTap: () =>
                        setState(() => _activeSiteKey = source.sourceKey),
                  ),
                ),
            ],
          ),
        ),
        if (!session.done || _hasProblems(session))
          Padding(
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
          ),
        const SizedBox(height: 6),
        Expanded(
          child: GridView.builder(
            // P11：末尾让出底部导航（横栏占满必须让，竖挂浮条按自身高度让）。
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              24 + context.bottomInset,
            ),
            // 列数由可用宽度决定：折叠态约 3 列，展开态自动多列。
            // 固定 crossAxisCount: 3 在展开态会把海报拉得过大，一屏只
            // 剩一行，读起来像「不能多行预览」。
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 132,
              mainAxisSpacing: 14,
              crossAxisSpacing: 10,
              childAspectRatio: 0.56,
            ),
            itemCount: itemCount,
            itemBuilder: (context, index) {
              if (active != null) {
                final hit = visibleHits[index];
                final group = groupOf[hit.identity];
                return _HitPoster(
                  hit: hit,
                  sourceCount: group?.sourceCount ?? 1,
                  onTap: () => _openUnified(
                    title: hit.vod.vodName.isEmpty
                        ? group?.title ?? ''
                        : hit.vod.vodName,
                    year: hit.vod.vodYear,
                    hits: group?.hits ?? <AggregateHit>[hit],
                  ),
                );
              }
              final group = groups[index];
              return _HitPoster(
                hit: group.primary,
                sourceCount: group.sourceCount,
                subtitleOverride: _groupSubtitle(group),
                onTap: () => _openUnified(
                  title: group.title,
                  year: group.year,
                  hits: group.hits,
                ),
              );
            },
          ),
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

/// 首批结果还没回来时的进度态。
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
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CommonCircleLoading(),
          const SizedBox(height: 12),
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
          Text(
            _s(context).idf('search.elapsed', <String, String>{
              'seconds': '${elapsedMs ~/ 1000}',
            }),
            style: AppTextStyle.caption2.of(context),
          ),
        ],
      ),
    );
  }
}

/// 结果海报：单来源直接进详情，多来源由调用方弹来源选择。
class _HitPoster extends StatelessWidget {
  const _HitPoster({
    required this.hit,
    required this.sourceCount,
    required this.onTap,
    this.subtitleOverride,
  });

  final AggregateHit hit;

  /// 同一部片在几个站源都有结果（>1 时显示角标并走来源选择）。
  final int sourceCount;

  /// 「全部」视图用：年份 + 来源站源（为空时退回 `vod_remarks`）。
  final String? subtitleOverride;
  final VoidCallback onTap;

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
    return GestureDetector(
      onTap: () {
        Haptics.select();
        onTap();
      },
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
                  child: Text(
                    _s(context).idf('search.sourceCount', <String, String>{
                      'count': '$sourceCount',
                    }),
                    key: ValueKey('search-multi-${hit.identity}'),
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: colorScheme.primary),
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
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: selected
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.all(20)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
              if (badge > 0) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? colorScheme.onPrimary.withValues(alpha: 0.22)
                        : colorScheme.surface.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$badge',
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: fg, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ),
        ),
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
                            Haptics.select();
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
    required this.onClearHistory,
  });

  final List<String> history;
  final String siteKey;
  final ValueChanged<String> onPick;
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
        children: [
          for (final word in words)
            Material(
              color: SurfaceLevel.card.colorOf(colorScheme),
              borderRadius: AppRadius.full,
              child: InkWell(
                borderRadius: AppRadius.full,
                onTap: () => onPick(word),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    word,
                    style: AppTextStyle.footnote.of(context, emphasized: true),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        24 + context.bottomInset,
      ),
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
        chips(history, emptyHint: _s(context).id('search.noHistory')),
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
    required this.onSubmit,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.full,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            GlyphIcon(
              AppGlyphs.search,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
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
            GlassIconButton(
              glyph: AppGlyphs.close,
              size: 16,
              diameter: 32,
              tooltip: _s(context).id('search.clear'),
              onPressed: onClear,
            ),
          ],
        ),
      ),
    );
  }
}
