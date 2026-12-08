import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

import '../../diag/diag_log.dart';
import '../feedback/message_capsule.dart';
import '../../data/favorites.dart';
import '../detail/unified_open.dart';
import '../shape.dart';
import '../typography.dart';
import '../widgets/vod_image.dart';

/// 收藏列表（P10 第四片）。
///
/// 收藏数据早在 `favorites.v1` 里，`FavoritesStore.toggle` 也一直在写，
/// 但**没有自己的页面**：只在「数据」hub 里被列成一小段，用户想点开某个收藏
/// 还得先滚到那一页。这里把它做成正经页面：按最近收藏排序、点开进详情、可移除。
///
/// 三条纪律：
/// 1) 列表只显示 store 里真实存在的条目，不按站点配置反查、不补占位；
/// 2) 移除走 `FavoritesStore.remove`（写墓碑、参与同步），不直接改列表；
/// 3) 详情打不开（站源已删）时如实提示，而不是静默无反应。
class FavoritesView extends ConsumerStatefulWidget {
  const FavoritesView({super.key});

  @override
  ConsumerState<FavoritesView> createState() => _FavoritesViewState();
}

class _FavoritesViewState extends ConsumerState<FavoritesView> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await ref.read(favoritesProvider.notifier).load();
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final List<Favorite> favorites = ref.watch(favoritesProvider);
    final List<Favorite> sorted = <Favorite>[...favorites]
      ..sort((Favorite a, Favorite b) => b.updatedAt.compareTo(a.updatedAt));

    return Scaffold(
      appBar: AppBar(title: Text('收藏 · ${sorted.length}')),
      body: _loading
          ? const Center(child: ExpressiveLoadingIndicator(size: 28))
          : sorted.isEmpty
          ? _EmptyState(
              onOpenDataHub: () {
                ExpressiveHaptics.press();
                Navigator.of(context).maybePop();
              },
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              itemCount: sorted.length,
              separatorBuilder: (BuildContext _, int _) => const SizedBox(height: 10),
              itemBuilder: (BuildContext context, int index) {
                final Favorite favorite = sorted[index];
                return _FavoriteRow(
                  favorite: favorite,
                  onOpen: () => _open(context, favorite),
                  onRemove: () => _remove(favorite),
                );
              },
            ),
    );
  }

  Future<void> _open(BuildContext context, Favorite favorite) async {
    unawaited(ExpressiveHaptics.press());
    await openUnifiedDetail(
      context,
      siteKey: favorite.siteKey,
      vodId: favorite.vodId,
      vodName: favorite.vodName,
    );
  }

  Future<void> _remove(Favorite favorite) async {
    unawaited(ExpressiveHaptics.press());
    await ref.read(favoritesProvider.notifier).remove(favorite.identity);
    // 与详情页那颗心记同一条日志口径：收藏页里取消也要能在日志里对上，
    // 否则「这条收藏怎么没了」只能靠猜。
    sourceLog(
      'DETAIL favorite result=FavoriteToggle.removed site=${favorite.siteKey} '
      'vod=${favorite.vodId} from=favorites_page',
    );
    if (!mounted) return;
    AppFeedback.info(context, '已取消收藏：${favorite.vodName}');
  }
}

class _FavoriteRow extends StatelessWidget {
  const _FavoriteRow({required this.favorite, required this.onOpen, required this.onRemove});

  final Favorite favorite;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: AppRadius.all(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: AppRadius.all(10),
                child: SizedBox(width: 62, height: 86, child: VodImage(url: favorite.vodPic)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      favorite.vodName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.body.of(context),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      favorite.siteKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '收藏于 ${_formatDay(favorite.updatedAt)}',
                      style: AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '取消收藏',
                onPressed: onRemove,
                icon: const Icon(Icons.favorite_rounded),
                color: scheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 毫秒时间戳 → `2026-12-02`；0 或异常值如实说「时间未知」，不编日期。
String _formatDay(int millis) {
  if (millis <= 0) return '时间未知';
  final DateTime t = DateTime.fromMillisecondsSinceEpoch(millis);
  final String m = t.month.toString().padLeft(2, '0');
  final String d = t.day.toString().padLeft(2, '0');
  return '${t.year}-$m-$d';
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onOpenDataHub});

  final VoidCallback onOpenDataHub;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.favorite_border_rounded, size: 44, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text('还没有收藏', style: AppTextStyle.body.of(context)),
            const SizedBox(height: 6),
            Text(
              '在作品详情页点「收藏」，这里就会出现',
              textAlign: TextAlign.center,
              style: AppTextStyle.caption1.of(context).copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: '返回',
              onPressed: onOpenDataHub,
            ),
          ],
        ),
      ),
    );
  }
}
