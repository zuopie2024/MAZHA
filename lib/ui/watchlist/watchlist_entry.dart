import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/watchlist/watchlist_view.dart';

/// 「我的 → 追剧」入口行（YXI-P2）。
///
/// 单独成文件的原因与 `data_hub_entry.dart` 相同：`mine_view.dart` 有
/// 「源码不得残留中文字面量」的守卫，入口文案放在这里就不影响它。
class WatchlistEntry extends ConsumerWidget {
  const WatchlistEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool loaded = ref.watch(watchlistLoadedProvider);
    final int count = ref.watch(watchlistStoreProvider).length;
    // 没读完之前不要下结论：`WatchlistStore` 的初值就是空列表，
    // 只看 length 会把「还没读」显示成「一部都没关注」。
    final String subtitle = !loaded
        ? '正在读取追剧列表…'
        : (count > 0 ? '已关注 $count 部 · 官方播出日期' : '关注后看 TMDB 官方播出');
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          unawaited(ExpressiveHaptics.press());
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const WatchlistView()),
          );
        },
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.notifications_active_outlined,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('追剧', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
