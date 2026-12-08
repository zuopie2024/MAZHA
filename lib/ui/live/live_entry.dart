import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/live/live_view.dart';

/// 「我的 → 直播」入口行（P4 直播源）。
///
/// 单独成文件的原因与 `data_hub_entry.dart` / `watchlist_entry.dart` 相同：
/// `mine_view.dart` 有「源码不得残留中文字面量」的守卫，入口文案放在这里就不影响它。
class LiveEntry extends StatelessWidget {
  const LiveEntry({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          unawaited(ExpressiveHaptics.press());
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const LiveView()));
        },
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.live_tv_outlined,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('直播', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        '频道清单来自订阅里的直播源（M3U / TXT）',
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
