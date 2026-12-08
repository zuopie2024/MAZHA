import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/favorites/favorites_view.dart';

/// 「我的 → 收藏」入口行（P10 第四片）。
///
/// 单独成文件的原因与 `data_hub_entry.dart`、`watchlist_entry.dart` 相同：
/// `mine_view.dart` 有「源码不得残留中文字面量」的守卫，入口文案放在这里
/// 就不会影响它。
///
/// 条数直接读 store（`favorites.v1` 在 `main.dart` 启动时已 `load()`），
/// 没有收藏时显示「收藏后在这里统一回看」，不显示 0 条这种空话。
class FavoritesEntry extends ConsumerWidget {
  const FavoritesEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int count = ref.watch(favoritesProvider).length;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          unawaited(ExpressiveHaptics.press());
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const FavoritesView()),
          );
        },
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.favorite_border_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('收藏', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        count > 0 ? '已收藏 $count 部 · 点开回看' : '在详情页收藏后在这里统一回看',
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
