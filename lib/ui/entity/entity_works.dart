/// 实体页共享的作品集合：平台 / 公司用真实 `/discover` 分页。
///
/// 设计要点：
/// - 缓存键由 `tmdbClientProvider`（语言/地区）+ 实体 id + 类型 + 页码共同决定，
///   页面重建不会重复请求同一页；
/// - 分页只在用户点击「加载更多」时前进，失败可直接重试当前页，不会跳页；
/// - 作品按 `kind:id` 去重，TMDB 偶发把同一部作品放进相邻两页也不会出重复卡片。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/unified_open.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/segmented_capsule.dart';

/// 作品集合：筛选（电影 / 剧集）+ 网格 + 分页。
class EntityWorksGrid extends ConsumerStatefulWidget {
  const EntityWorksGrid({
    super.key,
    required this.filterKey,
    required this.filterId,
    this.region = '',
    this.initialKind = 'movie',
    this.emptyHint = '这个筛选下暂无作品',
  });

  /// `with_watch_providers` 或 `with_companies`。
  final String filterKey;
  final int filterId;

  /// 仅平台集合需要：`watch_region`。
  final String region;

  final String initialKind;

  /// 空态文案（平台页与公司页的语义不同）。
  final String emptyHint;

  @override
  ConsumerState<EntityWorksGrid> createState() => _EntityWorksGridState();
}

class _EntityWorksGridState extends ConsumerState<EntityWorksGrid> {
  final List<TmdbCard> _items = <TmdbCard>[];
  final Set<String> _seen = <String>{};
  late String _kind = widget.initialKind;
  int _page = 0;
  bool _loading = false;
  bool _exhausted = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) {
      return;
    }
    if (!reset && _exhausted) {
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
      if (reset) {
        _items.clear();
        _seen.clear();
        _page = 0;
        _exhausted = false;
      }
    });
    final int nextPage = _page + 1;
    final TmdbFeed<TmdbCard> feed = await ref
        .read(tmdbClientProvider)
        .discover(
          kind: _kind,
          query: <String, Object?>{
            widget.filterKey: '${widget.filterId}',
            if (widget.region.trim().isNotEmpty)
              'watch_region': widget.region.trim(),
          },
          page: nextPage,
        );
    if (!mounted) {
      return;
    }
    setState(() {
      _loading = false;
      if (feed.failure == TmdbFailureKind.ok ||
          feed.failure == TmdbFailureKind.match) {
        for (final TmdbCard card in feed.items) {
          if (_seen.add('${card.kind}:${card.id}')) {
            _items.add(card);
          }
        }
        _page = nextPage;
        _exhausted = feed.items.isEmpty || nextPage >= 20;
      } else {
        _error = feed.message.isEmpty ? '加载失败，请重试' : feed.message;
      }
    });
  }

  void _switchKind(String kind) {
    if (kind == _kind) {
      return;
    }
    setState(() => _kind = kind);
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: CapsuleSegmented<String>(
            values: const <String>['movie', 'tv'],
            labels: const <String>['电影', '剧集'],
            selected: _kind,
            onChanged: _switchKind,
          ),
        ),
        if (_items.isEmpty && _loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: ExpressiveLoadingIndicator(size: 28)),
          )
        else if (_items.isEmpty && _error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _error,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  label: '重试',
                  onPressed: () => _load(reset: _page == 0),
                ),
              ],
            ),
          )
        else if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Text(
              widget.emptyHint,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 132,
                mainAxisSpacing: 14,
                crossAxisSpacing: 10,
                childAspectRatio: 0.56,
              ),
              itemCount: _items.length,
              itemBuilder: (BuildContext context, int index) {
                final TmdbCard card = _items[index];
                return _EntityWorkCard(
                  card: card,
                  onTap: () => openWorkDetail(context, card),
                );
              },
            ),
          ),
        if (_error.isNotEmpty && _items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(
              _error,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (_items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (_loading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: ExpressiveLoadingIndicator(size: 28),
                  )
                else if (!_exhausted)
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.text,
                    size: ExpressiveButtonSize.small,
                    label: '加载更多',
                    onPressed: () => _load(),
                  )
                else
                  Text(
                    '已经到底了',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EntityWorkCard extends StatelessWidget {
  const _EntityWorkCard({required this.card, required this.onTap});

  final TmdbCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: card.posterUrl.isEmpty
                    ? const SizedBox.expand()
                    : Image.network(
                        card.posterUrl,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        errorBuilder: (_, _, _) => const SizedBox.expand(),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1.of(context),
          ),
          if (card.year.isNotEmpty)
            Text(
              card.year,
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
