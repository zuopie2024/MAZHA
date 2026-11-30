import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/history/history_card.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/watchlist/watchlist_pane.dart';
import 'package:material_ui/material_ui.dart';

/// 观看记录 / 追剧：同一页面里的两个内容分区（P2D）。
///
/// 默认进「观看记录」，保持原有使用习惯；两套数据完全独立：
/// 观看历史走 `watchHistoryProvider`，追剧走 `WatchlistStore`（`watchlist.v1`），
/// 取消追剧不动历史，清空历史不动追剧。
class HistoryView extends ConsumerStatefulWidget {
  const HistoryView({super.key});

  @override
  ConsumerState<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends ConsumerState<HistoryView> {
  /// 同时只允许一条记录处于「删除已露出」状态。
  String? _openKey;

  /// 0 = 观看记录（默认），1 = 追剧。
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final List<WatchRecord> records = ref.watch(visibleWatchHistoryProvider);
    final WatchHistoryNotifier notifier = ref.read(
      watchHistoryProvider.notifier,
    );
    final int following = ref.watch(watchlistStoreProvider).length;
    return Column(
      children: <Widget>[
        ShellAppBar(
          title: '观看记录',
          actions: <Widget>[
            if (_tab == 0 && records.isNotEmpty)
              TextButton(
                onPressed: () {
                  Haptics.tap();
                  notifier.clear();
                },
                child: const Text('清空'),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(
            children: <Widget>[
              _SectionTab(
                label: '观看记录',
                count: records.length,
                selected: _tab == 0,
                onTap: () {
                  Haptics.tap();
                  setState(() => _tab = 0);
                },
              ),
              const SizedBox(width: 8),
              _SectionTab(
                label: '追剧',
                count: following,
                selected: _tab == 1,
                onTap: () {
                  Haptics.tap();
                  setState(() => _tab = 1);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _tab == 1
              ? const WatchlistPane()
              : _historyBody(records, notifier),
        ),
      ],
    );
  }

  Widget _historyBody(
    List<WatchRecord> records,
    WatchHistoryNotifier notifier,
  ) {
    if (records.isEmpty) {
      return const NullStatus(
        label: '还没有观看记录',
        description: '看过的片子会自动出现在这里，点一下就能接着看',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: records.length,
      // 记录条按唯一 key 复用，删除后不会被邻座顶掉状态。
      findChildIndexCallback: (Key key) {
        final ValueKey<String>? valueKey = key is ValueKey<String> ? key : null;
        if (valueKey == null) {
          return null;
        }
        final int index = records.indexWhere(
          (WatchRecord item) => item.key == valueKey.value,
        );
        return index < 0 ? null : index;
      },
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final WatchRecord record = records[index];
        return HistoryCard(
          key: ValueKey<String>(record.key),
          record: record,
          revealed: _openKey == record.key,
          onReveal: (bool open) {
            setState(() => _openKey = open ? record.key : null);
          },
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlayerView(
                  siteKey: record.siteKey,
                  flag: record.flag,
                  episodeId: record.episodeUrl,
                  episodeUrl: record.episodeUrl,
                  vodName: record.vodName,
                  episodeName: record.episodeName,
                ),
              ),
            );
          },
          onDelete: () {
            if (_openKey == record.key) {
              setState(() => _openKey = null);
            }
            // 按唯一记录 key 删除，不依赖列表下标。
            notifier.remove(record);
          },
        );
      },
    );
  }
}

/// 两个分区的切换胶囊：选中态实底 + 主色细边，未选中态弱化。
class _SectionTab extends StatelessWidget {
  const _SectionTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: count > 0 ? '$label，$count 条' : label,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.instant,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? scheme.surfaceContainerHighest
                : scheme.surfaceContainerHigh.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.45)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Text(
            count > 0 ? '$label $count' : label,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
          ),
        ),
      ),
    );
  }
}
