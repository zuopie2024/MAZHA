
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/history/history_card.dart';
import 'package:m3_catvod/ui/inherited.dart';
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

/// 把「按集存储」的观看历史折叠成「按作品一行」（P2E）。
///
/// 底层数据不变：`WatchRecord` 仍然按集存（续播需要集粒度、需要 episodeUrl），
/// 这里只在展示层按 `sourceKey|siteKey|vodId` 取 `updatedAt` 最新的一条，
/// 因此同一部剧不会在列表里刷出一长串仅集数不同的行，且不是用去重掩盖写入错误。
List<WatchRecord> collapseHistoryByWork(List<WatchRecord> records) {
  final Map<String, WatchRecord> latest = <String, WatchRecord>{};
  for (final WatchRecord record in records) {
    // 站源同一作品的不同线路/不同集会带不同 siteKey 甚至不同 vodId，
    // 折叠时按「来源 + 作品名」认同一部作品；没有名字才退回 vodId。
    final String source = record.sourceKey.isEmpty
        ? record.siteKey
        : record.sourceKey;
    final String name = record.vodName.trim();
    final String workKey = '$source|${name.isEmpty ? record.vodId : name}';
    final WatchRecord? previous = latest[workKey];
    if (previous == null || record.updatedAt >= previous.updatedAt) {
      latest[workKey] = record;
    }
  }
  final List<WatchRecord> out = latest.values.toList(growable: false);
  out.sort(
    (WatchRecord a, WatchRecord b) => b.updatedAt.compareTo(a.updatedAt),
  );
  return out;
}

class _HistoryViewState extends ConsumerState<HistoryView> {
  /// 同时只允许一条记录处于「删除已露出」状态。
  String? _openKey;

  /// 0 = 观看记录（默认），1 = 追剧。
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    // 展示用列表按作品折叠；写入与存储仍是按集的原始记录，不动数据结构。
    final List<WatchRecord> records = collapseHistoryByWork(
      ref.watch(visibleWatchHistoryProvider),
    );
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
              ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
                label: '清空',

                // 一次误触就把所有进度删光，比单条删除危险得多，先问一句。
                onPressed: () => _confirmClear(records, notifier),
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
                  ExpressiveHaptics.press();
                  setState(() => _tab = 0);
                },
              ),
              const SizedBox(width: 8),
              _SectionTab(
                label: '追剧',
                count: following,
                selected: _tab == 1,
                onTap: () {
                  ExpressiveHaptics.press();
                  setState(() => _tab = 1);
                },
              ),
            ],
          ),
        ),
        // 两个分区常驻同一个位置（IndexedStack）：切换不重建根布局、不掉滚动位置，
        // 内容多少只影响内容区自身，不会把顶部切换条顶来顶去。
        Expanded(
          child: IndexedStack(
            index: _tab,
            sizing: StackFit.expand,
            children: <Widget>[
              _historyBody(records, notifier),
              const WatchlistPane(),
            ],
          ),
        ),
      ],
    );
  }

  /// 「清空」二次确认。
  ///
  /// 以前这里是 `notifier.clear()` 一行：点错一下，所有作品的进度、续播位置全没了，
  /// 而且没有撤销。单条删除有左滑这一步缓冲，批量清空反而没有 —— 补上确认框，
  /// 并把「会删掉多少」写清楚（原始条数 + 折叠后的作品数），让用户在点之前就知道代价。
  Future<void> _confirmClear(
    List<WatchRecord> records,
    WatchHistoryNotifier notifier,
  ) async {
    ExpressiveHaptics.press();
    final int rawCount = ref.read(visibleWatchHistoryProvider).length;
    final int works = records.length;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('清空观看记录？'),
          content: Text(
            works == rawCount
                ? '会删掉全部 $works 条观看记录，继续观看和进度都会被清空。收藏和追剧不受影响。'
                : '会删掉全部 $rawCount 条观看记录（按作品折叠后 $works 部），继续观看和进度都会被清空。收藏和追剧不受影响。',
          ),
          actions: <Widget>[
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: '取消',
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            ExpressiveButton(
              size: ExpressiveButtonSize.small,
              label: '清空',
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        );
      },
    );
    if (ok != true) {
      return;
    }
    notifier.clear();
    sourceLog('P10 history.clear raw=$rawCount works=$works');
  }

  Widget _historyBody(
    List<WatchRecord> records,
    WatchHistoryNotifier notifier,
  ) {
    // P2：末尾让出底部导航。只读 [BottomInsetScope] 一次 —— 它已经把系统
    // 手势区与导航占位合过，旧代码在这里又叠了一遍 `padding.bottom`，
    // 还套了个 `min(…, 480)` 的上限，两个都是无依据的二次调整。
    final double bottomFoot = BottomInsetScope.of(context);
    if (records.isEmpty) {
      return const NullStatus(
        label: '还没有观看记录',
        description: '看过的片子会自动出现在这里，点一下就能接着看',
      );
    }
    return ListView.separated(
      // P2：末尾让出底部导航，否则最后一条记录的进度压在导航下面。
      // 内容间距是自己的 28，全局占位只取一次。
      padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + bottomFoot),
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
            ExpressiveHaptics.press();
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
