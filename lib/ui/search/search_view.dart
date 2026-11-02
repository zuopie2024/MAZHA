import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:m3_catvod/ui/detail/detail_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  List<Vod> _results = const [];
  List<AggregateHit> _hits = const [];
  String? _activeSiteKey;
  List<String> _history = const [];
  bool _searching = false;
  String? _error;
  int _requestId = 0;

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
      setState(() {
        _keyword = '';
        _results = const [];
        _error = null;
      });
      return;
    }
    // 边打边搜：400ms 内没有新输入才发请求
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(_search(text, remember: false));
    });
  }

  Future<void> _search(String keyword, {bool remember = true}) async {
    if (keyword.trim().isEmpty) {
      return;
    }
    final requestId = ++_requestId;
    setState(() {
      _searching = true;
      _error = null;
      _keyword = keyword;
    });
    try {
      // 全订阅源聚合搜索：谁有这个片名就列谁
      final hits = await ref
          .read(aggregateSearchProvider(keyword.trim()).future)
          .timeout(const Duration(seconds: 24));
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _hits = hits;
        _results = hits.map((hit) => hit.vod).toList();
      });
      if (remember) {
        unawaited(_remember(keyword.trim()));
      }
    } on Object catch (error) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = '$error');
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _searching = false);
      }
    }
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
        const ShellAppBar(title: '搜索'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: _SearchInput(
            controller: _controller,
            onSubmit: _submit,
            onClear: () {
              Haptics.tap();
              _controller.clear();
              setState(() {
                _results = const [];
                _keyword = '';
              });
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
      return const NullStatus(
        label: '还没有可搜索的源',
        description: '先去「我的」→ 订阅源添加一条',
      );
    }
    final fallbackKey = ref.read(selectedSiteProvider) ??
        ref.read(searchableSitesProvider).first.key;
    // 没输入：实时热词（最近搜索 + 当前源热词）
    if (_controller.text.trim().isEmpty) {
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
    if (_searching && _results.isEmpty) {
      return const Center(child: CommonCircleLoading());
    }
    if (_error != null) {
      return NullStatus(label: '搜索失败', description: _error!);
    }
    if (_results.isEmpty) {
      return NullStatus(
        label: '没有结果',
        description: '「$_keyword」在全订阅源都没搜到，换个词再试',
      );
    }
    // 参考图那套：上面一排「有结果的源」分类签，下面海报墙
    final bySite = <String, List<AggregateHit>>{};
    for (final hit in _hits) {
      bySite.putIfAbsent(hit.site.key, () => []).add(hit);
    }
    final siteKeys = bySite.keys.toList()
      ..sort((a, b) => bySite[b]!.length.compareTo(bySite[a]!.length));
    final active = _activeSiteKey ?? siteKeys.first;
    final visible = bySite[active] ?? const <AggregateHit>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final key in siteKeys)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _SourceChip(
                    label:
                        '${bySite[key]!.first.site.name} '
                        '${bySite[key]!.length}',
                    selected: key == active,
                    onTap: () => setState(() => _activeSiteKey = key),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 10,
              childAspectRatio: 0.52,
            ),
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final hit = visible[index];
              return _HitPoster(hit: hit);
            },
          ),
        ),
      ],
    );
  }
}

/// 结果海报：点开直接进该源详情。
class _HitPoster extends StatelessWidget {
  const _HitPoster({required this.hit});

  final AggregateHit hit;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      onTap: () {
        Haptics.select();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DetailView(
              siteKey: hit.site.key,
              vodId: hit.vod.vodId,
              vodName: hit.vod.vodName,
            ),
          ),
        );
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
          Text(
            hit.vod.vodName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1.of(context),
          ),
          if (hit.vod.vodRemarks.isNotEmpty)
            Text(
              hit.vod.vodRemarks,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption2.of(context).copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// 源分类签（选中态实心）。
class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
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
          child: Text(
            label,
            maxLines: 1,
            style: AppTextStyle.caption1.of(context).copyWith(
              color: selected
                  ? colorScheme.onPrimary
                  : colorScheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// 聚合搜索的一条结果卡：大图 + 片名 + 「哪些源有」的可点小签。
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
                      style: AppTextStyle.caption1.of(context).copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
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
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => DetailView(
                                  siteKey: hit.site.key,
                                  vodId: hit.vod.vodId,
                                  vodName: hit.vod.vodName,
                                ),
                              ),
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
                                style: AppTextStyle.caption1.of(context).copyWith(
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
          emptyHint ?? '暂无',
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
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '最近搜索',
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
            ),
            if (history.isNotEmpty)
              TextButton(onPressed: onClearHistory, child: const Text('清空')),
          ],
        ),
        const SizedBox(height: 6),
        chips(history, emptyHint: '还没有搜索记录'),
        const SizedBox(height: 20),
        Text(
          '本源热词',
          style: AppTextStyle.headline.of(context, emphasized: true),
        ),
        const SizedBox(height: 6),
        chips(hot ?? const [], emptyHint: '该源首页还没出推荐，先回首页加载'),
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
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '片名 / 演员 / 导演（边打边搜）',
                ),
              ),
            ),
            IconButton(
              onPressed: onClear,
              icon: GlyphIcon(
                AppGlyphs.close,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
