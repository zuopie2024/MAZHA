import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/douban_cover_image.dart';

import 'douban_board_state.dart';

/// 豆瓣榜单页：`发现 → 豆瓣热门电影/剧集 → 更多`。
///
/// 发现页那一栏只能放 20 条（`j/search_subjects` 的一页），想看更多就进这里：
/// 滚到底自动按 `page_start += limit` 追加下一页，直到接口给不满一页为止。
///
/// 三条纪律（与发现页一致）：
/// 1) 榜单只有片名/评分/海报，**没有线路**；点卡仍是拿片名去站源搜索；
/// 2) 失败与空表显示「暂无 / 加载失败」，不生成榜单、不用 TMDB 顶替；
/// 3) 追加与去重走 `doubanBoardOutcome`（纯函数，可单测）。
class DoubanBoardPage extends ConsumerStatefulWidget {
  const DoubanBoardPage({
    super.key,
    required this.kind,
    required this.title,
    required this.onOpen,
  });

  /// `movie` 或 `tv`。
  final String kind;

  /// 页面标题（发现页那一栏的名字）。
  final String title;

  /// 点一张卡之后去哪儿（复用发现页的「按片名聚合搜索」路径）。
  final ValueChanged<DoubanHot> onOpen;

  @override
  ConsumerState<DoubanBoardPage> createState() => _DoubanBoardPageState();
}

class _DoubanBoardPageState extends ConsumerState<DoubanBoardPage> {
  /// 豆瓣一页 20 条；翻页步长与之一致，否则 `page_start` 会错位。
  static const int pageSize = 20;

  /// 预取窗口沿用首页的口径（约 3 行），到位即请求下一页。
  static const double _prefetchWindow = 480;

  final ScrollController _scroll = ScrollController();

  List<DoubanHot> _items = const <DoubanHot>[];
  int _start = 0;
  bool _loading = false;
  bool _exhausted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_loadMore());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final double remaining =
        _scroll.position.maxScrollExtent - _scroll.position.pixels;
    if (remaining <= _prefetchWindow) unawaited(_loadMore());
  }

  Future<void> _loadMore() async {
    if (_loading || _exhausted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    List<DoubanHot> received = const <DoubanHot>[];
    // 失败与空页要分开：失败不能把榜单标成「已经到底了」。
    bool failed = false;
    try {
      final ({List<DoubanHot> items, bool failed}) feed = await DoubanClient
          .instance
          .hotListFeed(
            type: widget.kind == 'tv' ? 'tv' : 'movie',
            limit: pageSize,
            start: _start,
          );
      received = feed.items;
      failed = feed.failed;
    } finally {
      if (!mounted) return;
      final DoubanBoardOutcome outcome = doubanBoardOutcome(
        loaded: _items,
        received: received,
        limit: pageSize,
      );
      if (!failed) {
        // 失败时不推进游标，重试还是取同一页。
        _start += received.length;
      }
      setState(() {
        _items = outcome.items;
        _exhausted = !failed && outcome.exhausted;
        _loading = false;
        if (failed) {
          _error = AppStrings.of(context).id('discover.doubanUnavailable');
        } else if (received.isEmpty && outcome.items.isEmpty) {
          _error = AppStrings.of(context).id('discover.doubanEmpty');
        } else {
          _error = null;
        }
      });
      sourceLog(
        'DOUBAN board kind=${widget.kind} start=$_start got=${received.length} '
        'total=${outcome.items.length} exhausted=${outcome.exhausted} '
        'failed=$failed',
      );
    }
  }

  void _retry() {
    Haptics.tap();
    DoubanClient.instance.resetForTest();
    setState(() {
      _items = const <DoubanHot>[];
      _start = 0;
      _exhausted = false;
      _error = null;
    });
    unawaited(_loadMore());
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: <Widget>[
          if (_error != null)
            TextButton(
              onPressed: _retry,
              child: Text(AppStrings.of(context).id('discover.retry')),
            ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: _items.isEmpty
                ? _emptyBody(context)
                : LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      // 列数与卡高都按「当前窗口宽度 + 当前字号」算：
                      // 369dp 与 707dp 共用同一套公式，2.0× 字号下标签区不再被裁。
                      const double padding = 16;
                      const double spacing = 12;
                      final int columns = doubanBoardColumns(
                        c.maxWidth - padding * 2,
                        spacing: spacing,
                      );
                      final double tileWidth =
                          (c.maxWidth -
                              padding * 2 -
                              spacing * (columns - 1)) /
                          columns;
                      final double textScale = MediaQuery.textScalerOf(
                        context,
                      ).scale(1);
                      return GridView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(
                          padding,
                          12,
                          padding,
                          24,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: spacing,
                          mainAxisExtent: doubanBoardTileHeight(
                            tileWidth: tileWidth,
                            textScale: textScale,
                          ),
                        ),
                        itemCount: _items.length,
                        itemBuilder: (BuildContext context, int index) {
                          final DoubanHot item = _items[index];
                          return _BoardCard(
                            item: item,
                            onTap: () {
                              Haptics.tap();
                              widget.onOpen(item);
                            },
                          );
                        },
                      );
                    },
                  ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (_exhausted && _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                AppStrings.of(context).id('discover.doubanBoardEnd'),
                style: AppTextStyle.caption1.of(context).copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyBody(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          _error ?? AppStrings.of(context).id('discover.doubanEmpty'),
          textAlign: TextAlign.center,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant, height: 1.5),
        ),
      ),
    );
  }
}

class _BoardCard extends StatelessWidget {
  const _BoardCard({required this.item, required this.onTap});

  final DoubanHot item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: item.coverUrl.isEmpty
                  ? ColoredBox(color: scheme.surfaceContainerHighest)
                  : Image(
                      image: DoubanCoverImage(item.coverUrl),
                      fit: BoxFit.cover,
                      errorBuilder:
                          (BuildContext _, Object error, StackTrace? __) =>
                              ColoredBox(color: scheme.surfaceContainerHighest),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(height: 1.25, fontWeight: FontWeight.w600),
          ),
          if (item.hasScore)
            // 榜单接口不返回评价人数，`RatingBadgeRow` 要求 votes ≥ 10 才渲染，
            // 这里用纯文本，宁可朴素也不编人数。
            Text(
              '豆瓣 ${double.parse(item.rate).toStringAsFixed(1)}',
              style: AppTextStyle.caption2.of(context).copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}
