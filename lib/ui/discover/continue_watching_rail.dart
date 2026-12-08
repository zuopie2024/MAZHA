import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/watch_progress.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/pressable.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:material_ui/material_ui.dart';

/// 发现页里的「继续观看」模块（P2-⑤）。
///
/// 从「我的」搬过来，但**不是原样搬**：这里不是个人中心那张单条大卡，而是发现页
/// 的内容模块 —— 和「豆瓣热门电影」同一套排版语言（横向海报列 + 标题 + 副标题），
/// 只是每张卡多一条进度和剩余时长。层级比主题材栏略轻（卡片更矮、无副标题堆叠）。
///
/// 数据只有一份：直接读 `visibleWatchHistoryProvider`，不另建 store；播放进度
/// 一变，这里跟着刷新。没有任何「在看」记录时整块不出现（不摆空壳、不留空白）。
class ContinueWatchingRail extends ConsumerWidget {
  const ContinueWatchingRail({super.key, this.onResume, this.maxItems = 8});

  /// 点击行为可注入：测试里不拉起真实播放器（平台通道在单测中不可用）。
  final void Function(WatchRecord record)? onResume;

  final int maxItems;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<WatchRecord> records = resumableRecords(
      ref.watch(visibleWatchHistoryProvider),
      limit: maxItems,
    );
    if (records.isEmpty) {
      return const SizedBox.shrink();
    }
    final AppStrings s = AppStrings.of(context);
    final ColorScheme scheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  s.id('discover.continueWatching'),
                  style: AppTextStyle.title2.of(context, emphasized: true),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.idf('discover.continueWatchingCount', <String, String>{
                      'count': '${records.length}',
                    }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 208,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: records.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (BuildContext context, int i) => _ResumeCard(
                record: records[i],
                onTap: () => _resume(context, records[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _resume(BuildContext context, WatchRecord record) {
    ExpressiveHaptics.press();
    final void Function(WatchRecord record)? handler = onResume;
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
  }
}

class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.record, required this.onTap});

  final WatchRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final double progress = record.progress.clamp(0.0, 1.0);
    final AppStrings s = AppStrings.of(context);
    return Semantics(
      button: true,
      label: '${s.id('discover.continueWatching')} ${record.vodName} '
          '${record.episodeName}',
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: 124,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: AppRadius.md,
                child: SizedBox(
                  width: 124,
                  height: 168,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      VodImage(url: record.vodPic, fit: BoxFit.cover),
                      // 进度条贴在封面最下沿：一眼看出「看到哪了」，
                      // 又不占卡片正文的高度（标题/集数不许被挤）。
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SizedBox(
                          height: 4,
                          child: Stack(
                            children: <Widget>[
                              Positioned.fill(
                                child: ColoredBox(
                                  color: scheme.scrim.withValues(alpha: 0.45),
                                ),
                              ),
                              FractionallySizedBox(
                                widthFactor: progress,
                                child: ColoredBox(color: scheme.primary),
                              ),
                            ],
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        start: 8,
                        bottom: 10,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.scrim.withValues(alpha: 0.55),
                            borderRadius: AppRadius.full,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            child: Text(
                              '${(progress * 100).round()}%',
                              style: AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                record.vodName.isEmpty ? record.episodeName : record.vodName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context),
              ),
              const SizedBox(height: 2),
              Text(
                record.episodeName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 从观看记录里挑出「在看、且没看完」的若干条，按最近观看排序。
///
/// 与「我的」旧卡同一口径（[watchStateOf] 只认 `inProgress`）：位置为 0 或时长
/// 未知的不算「在看」，已看完的不进这里 —— 点进去会从头播，与「继续」名不符。
///
/// **同一部作品只留一条**：真实用户的记录里，同一部剧常有两条（两个站点/两条
/// 线路各写一条），在「继续观看」里并排出现两次会被当成重复数据。这里按片名
/// 归并、保留最近观看的那条；若被保留的那条没有封面、而兄弟记录有，就借用封面
/// （不借进度——进度必须来自最近那条，否则点进去会跳回旧位置）。
List<WatchRecord> resumableRecords(
  List<WatchRecord> records, {
  int limit = 8,
}) {
  final Map<String, WatchRecord> newest = <String, WatchRecord>{};
  final Map<String, String> pics = <String, String>{};
  for (final WatchRecord record in records) {
    if (watchStateOf(
          positionMs: record.positionMs,
          durationMs: record.durationMs,
        ) !=
        WatchState.inProgress) {
      continue;
    }
    final String id = record.vodName.isEmpty ? record.key : record.vodName;
    if (record.vodPic.isNotEmpty) {
      pics[id] = record.vodPic;
    }
    final WatchRecord? kept = newest[id];
    if (kept == null || record.updatedAt > kept.updatedAt) {
      newest[id] = record;
    }
  }
  final List<WatchRecord> picked = <WatchRecord>[
    for (final MapEntry<String, WatchRecord> entry in newest.entries)
      entry.value.vodPic.isNotEmpty || !pics.containsKey(entry.key)
          ? entry.value
          : WatchRecord(
              siteKey: entry.value.siteKey,
              vodId: entry.value.vodId,
              vodName: entry.value.vodName,
              vodPic: pics[entry.key]!,
              flag: entry.value.flag,
              episodeName: entry.value.episodeName,
              episodeUrl: entry.value.episodeUrl,
              positionMs: entry.value.positionMs,
              durationMs: entry.value.durationMs,
              updatedAt: entry.value.updatedAt,
              routeTrack: entry.value.routeTrack,
              routeFingerprint: entry.value.routeFingerprint,
              sourceKey: entry.value.sourceKey,
              origin: entry.value.origin,
            ),
  ];
  picked.sort((WatchRecord a, WatchRecord b) => b.updatedAt - a.updatedAt);
  return picked.length > limit ? picked.sublist(0, limit) : picked;
}
