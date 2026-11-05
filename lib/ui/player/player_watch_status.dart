import 'package:flutter/foundation.dart';
import 'package:m3_catvod/providers/history_providers.dart';

/// 当前这一集的观看状态（只读）。
///
/// 数据全部来自既有 `watchHistoryProvider` 的 `WatchRecord`，
/// 不新增第二套存储、不在 UI 里读 SharedPreferences。
enum EpisodeWatchState {
  /// 有记录且已看完（进度 ≥ 95% 或距结尾 10s 内）。
  watched,

  /// 有记录但没看完。
  inProgress,

  /// 查到了、确实没有这条记录。
  unwatched,

  /// 读取失败（历史还没加载成功、JSON 损坏等）——不是「没看过」。
  unknown,
}

@immutable
class EpisodeWatchInfo {
  const EpisodeWatchInfo({
    required this.state,
    this.positionMs = 0,
    this.durationMs = 0,
    this.updatedAt = 0,
  });

  const EpisodeWatchInfo.unwatched()
    : state = EpisodeWatchState.unwatched,
      positionMs = 0,
      durationMs = 0,
      updatedAt = 0;

  const EpisodeWatchInfo.unknown()
    : state = EpisodeWatchState.unknown,
      positionMs = 0,
      durationMs = 0,
      updatedAt = 0;

  final EpisodeWatchState state;
  final int positionMs;
  final int durationMs;
  final int updatedAt;

  double get progress {
    if (durationMs <= 0) {
      return 0;
    }
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  String get tag =>
      'state=${state.name} pos=$positionMs dur=$durationMs';
}

/// 只读查询：这一集是否看过、看到哪。
///
/// - 只用 [WatchRecord] 的三个真实字段（flag / episodeUrl / positionMs）；
/// - 记录 key 仍是历史自己的 `site|vodId|flag|episodeUrl`，不另立口径；
/// - 任何异常都收敛成 [EpisodeWatchState.unknown]，绝不冒充「已看/未看」。
Future<EpisodeWatchInfo> queryEpisodeWatch(
  WatchHistoryNotifier history, {
  required String siteKey,
  required String vodId,
  required String flag,
  required String episodeUrl,
}) async {
  if (episodeUrl.isEmpty) {
    return const EpisodeWatchInfo.unknown();
  }
  try {
    await history.ensureLoaded();
    final WatchRecord? record = history.findEpisode(
      siteKey: siteKey,
      vodId: vodId,
      flag: flag,
      episodeUrl: episodeUrl,
    );
    if (record == null) {
      debugPrint(
        'PLAYER watch miss site=$siteKey flag=$flag url.len=${episodeUrl.length}',
      );
      return const EpisodeWatchInfo.unwatched();
    }
    debugPrint(
      'PLAYER watch hit site=$siteKey flag=$flag -> '
      'hitFlag=${record.flag} sameUrl=${record.episodeUrl == episodeUrl} '
      'pos=${record.positionMs} dur=${record.durationMs}',
    );
    final int duration = record.durationMs;
    final int position = record.positionMs;
    final bool finished =
        duration > 0 &&
        (position >= duration - 10000 || position / duration >= 0.95);
    return EpisodeWatchInfo(
      // 记录存在但位置还是 0：这一集实际上没看过，不当成「看了一半」。
      state: finished
          ? EpisodeWatchState.watched
          : (position <= 0
                ? EpisodeWatchState.unwatched
                : EpisodeWatchState.inProgress),
      positionMs: position,
      durationMs: duration,
      updatedAt: record.updatedAt,
    );
  } on Object catch (error) {
    debugPrint('PLAYER watch query failed: $error');
    return const EpisodeWatchInfo.unknown();
  }
}

/// 批量只读查询：某条线路上每一集的观看状态（按 `episodeUrl` 建索引）。
///
/// UI-2C-4-CONTINUE：C 态剧集网格与 D 态侧栏需要一次拿到整条线路的观看状态，
/// 逐集 `await` 会串行 N 次读盘。这里只读一遍已加载的历史列表，
/// 判定口径与 [queryEpisodeWatch] 完全一致（同一个 finished/position 规则）。
/// 读取失败时返回空表——调用方据此显示「未知」，不冒充「未看过」。
Future<Map<String, EpisodeWatchInfo>> queryEpisodeWatches(
  WatchHistoryNotifier history, {
  required String siteKey,
  required String vodId,
  required String flag,
}) async {
  try {
    await history.ensureLoaded();
  } on Object catch (error) {
    debugPrint('PLAYER watch bulk load failed: $error');
    return const <String, EpisodeWatchInfo>{};
  }
  final Map<String, EpisodeWatchInfo> result = <String, EpisodeWatchInfo>{};
  for (final WatchRecord record in history.records) {
    if (record.siteKey != siteKey ||
        record.vodId != vodId ||
        record.flag != flag ||
        record.episodeUrl.isEmpty) {
      continue;
    }
    final int duration = record.durationMs;
    final int position = record.positionMs;
    final bool finished =
        duration > 0 &&
        (position >= duration - 10000 || position / duration >= 0.95);
    result[record.episodeUrl] = EpisodeWatchInfo(
      state: finished
          ? EpisodeWatchState.watched
          : (position <= 0
                ? EpisodeWatchState.unwatched
                : EpisodeWatchState.inProgress),
      positionMs: position,
      durationMs: duration,
      updatedAt: record.updatedAt,
    );
  }
  debugPrint(
    'PLAYER watch bulk site=$siteKey flag=$flag hits=${result.length}',
  );
  return result;
}
