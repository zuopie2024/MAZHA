import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/history/history_view.dart';

/// 「我的 → 观看记录」入口行。
///
/// 与「追剧」是两个独立功能：这里读的是播放历史（`watchHistoryProvider`），
/// 追剧读的是 `watchlistStoreProvider`，两套存储互不读写、互不覆盖。
/// 单独成文件的原因与 `watchlist_entry.dart` 相同：`mine_view.dart` 有
/// 「源码不得残留中文字面量」的守卫。
class HistoryEntry extends ConsumerWidget {
  const HistoryEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int count = ref.watch(visibleWatchHistoryProvider).length;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          unawaited(ExpressiveHaptics.press());
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const HistoryView()));
        },
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.history_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '观看记录',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        count > 0 ? '$count 条 · 继续上次进度' : '播放后在这里继续观看',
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
