import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/watch_progress.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/log_safe.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/feedback/message_capsule.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/pressable.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:material_ui/material_ui.dart';

/// 「继续观看」：个人中心里唯一的续播入口（P10 第三片）。
///
/// 与「观看记录」列表的分工：
/// - 列表回答「我看过什么」，可以翻、可以删、可以看已看完的；
/// - 这张卡回答「我接着看哪个」，**只挑一条**正在看、且没看完的记录，
///   已看完的不出现在这里（否则点进去是从头开始，和「继续」名不符）。
///
/// 没有任何在看的记录时整块消失，不占位、不给空态文案。
class ContinueWatchingCard extends ConsumerWidget {
  const ContinueWatchingCard({super.key, this.onPlay});

  /// 点击行为可注入：测试里不拉起真实播放器（平台通道在单测中不可用）。
  final void Function(WatchRecord record)? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WatchRecord? record = latestResumable(ref.watch(visibleWatchHistoryProvider));
    if (record == null) {
      return const SizedBox.shrink();
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int remainingMs = record.durationMs - record.positionMs;
    return Semantics(
      button: true,
      label: '继续观看 ${record.vodName} ${record.episodeName}',
      child: Pressable(
        onTap: () {
          ExpressiveHaptics.press();
          final void Function(WatchRecord)? handler = onPlay;
          if (handler != null) {
            handler(record);
            return;
          }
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
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: SurfaceLevel.card.colorOf(scheme),
            borderRadius: AppRadius.lg,
          ),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 54,
                  height: 76,
                  child: VodImage(url: record.vodPic, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      record.vodName.isEmpty ? '继续观看' : record.vodName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title3.of(context),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${record.episodeName} · 还剩 ${formatRemaining(remainingMs)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 4,
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: ColoredBox(color: scheme.surfaceContainerHighest),
                            ),
                            FractionallySizedBox(
                              widthFactor: record.progress.clamp(0.0, 1.0),
                              child: ColoredBox(color: scheme.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // 「接着看哪个」这条记录以前**没有任何出口**：选错集、或在片尾
              // 被记成 1% 的记录会一直占着这张卡，用户只能把它播完。
              // 这里给一个显式的移除入口（带确认，避免误删整条观看记录）。
              IconButton(
                onPressed: () => _dismiss(context, ref, record),
                tooltip: '从继续观看移除',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: scheme.onSurfaceVariant,
                icon: const Icon(Icons.close_rounded),
              ),
              Icon(Icons.play_circle_fill_rounded, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }

  /// 移除这条续播记录：只删观看历史里的这一条，不动收藏/追剧。
  ///
  /// 先确认再删 —— 这张卡与「记录」页共用同一条 `WatchRecord`，删掉之后
  /// 记录页也看不到它了，误触的代价不该是"再去重新找这部片"。
  Future<void> _dismiss(BuildContext context, WidgetRef ref, WatchRecord record) async {
    ExpressiveHaptics.press();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('从继续观看移除？'),
        content: Text(
          '只删掉「${record.vodName} · ${record.episodeName}」这一条观看记录，'
          '收藏和追剧不受影响。下次播放会重新记录进度。',
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            size: ExpressiveButtonSize.small,
            label: '取消',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.filled,
            size: ExpressiveButtonSize.small,
            label: '移除',
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await ref.read(watchHistoryProvider.notifier).remove(record);
    sourceLog(
      'P10 continue.dismiss site=${record.siteKey} '
      'vod=${logDescribeRef(record.vodId)} flag=${record.flag}',
    );
    if (!context.mounted) {
      return;
    }
    AppFeedback.info(context, '已从继续观看移除：${record.vodName}');
  }
}

/// 「还剩 3 分 12 秒」：粗到分钟就够，不假装精确。
String formatRemaining(int milliseconds) {
  if (milliseconds <= 0) {
    return '不到 1 分钟';
  }
  final int totalMinutes = (milliseconds / 60000).ceil();
  if (totalMinutes < 60) {
    return '$totalMinutes 分钟';
  }
  final int hours = totalMinutes ~/ 60;
  final int minutes = totalMinutes % 60;
  return minutes == 0 ? '$hours 小时' : '$hours 小时 $minutes 分';
}

/// 从观看记录里挑「最近一条还在看、且没看完」的记录。
///
/// 排序口径用 `updatedAt`（最近在看优先），过滤口径用 [watchStateOf]：
/// 位置为 0 或时长未知的不算「在看」（没有进度就没有「继续」的意义）。
WatchRecord? latestResumable(List<WatchRecord> records) {
  WatchRecord? best;
  for (final WatchRecord record in records) {
    if (watchStateOf(positionMs: record.positionMs, durationMs: record.durationMs) !=
        WatchState.inProgress) {
      continue;
    }
    if (best == null || record.updatedAt > best.updatedAt) {
      best = record;
    }
  }
  return best;
}
