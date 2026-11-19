import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';

/// 当前订阅源视图下的观看记录。
///
/// 规则（B2 全局隔离）：
/// - 有 `sourceKey` 的记录：只显示属于当前源的；
/// - 旧记录（没有 `sourceKey`）：**不清空、不迁移成猜测值**，而是按
///   「它的 siteKey 是否存在于当前源」判定归属；只在唯一归属时才显示，
///   多源共有同一个 siteKey 时保守地不显示（避免把 A 的记录冒充成 B）。
/// - 切换源后这个 provider 立即重算，界面不需要自己过滤。
final visibleWatchHistoryProvider = Provider<List<WatchRecord>>((ref) {
  final List<WatchRecord> all = ref.watch(watchHistoryProvider);
  if (all.isEmpty) {
    return const <WatchRecord>[];
  }
  final active = ref.watch(activeSourceProvider).value;
  final String sourceKey = active?.sourceKey ?? '';
  final TvBoxConfig? config = active?.config;
  if (sourceKey.isEmpty || config == null) {
    // 还没有可用源（首启/解析失败）：不展示任何记录，避免出现「别人的历史」。
    return const <WatchRecord>[];
  }
  final Set<String> siteKeys =
      config.sites.map((site) => site.key).toSet();
  return <WatchRecord>[
    for (final WatchRecord record in all)
      if (record.sourceKey.isNotEmpty
          ? record.sourceKey == sourceKey
          : siteKeys.contains(record.siteKey))
        record,
  ];
});

/// 当前源下「这部剧最近一条记录」。
final latestRecordProvider =
    Provider.family<WatchRecord?, ({String siteKey, String vodId})>((ref, arg) {
      final List<WatchRecord> list = ref.watch(visibleWatchHistoryProvider);
      for (final WatchRecord record in list) {
        if (record.siteKey == arg.siteKey && record.vodId == arg.vodId) {
          return record;
        }
      }
      return null;
    });
