/// 观看进度语义（P10）：区分「没看过 / 看到一半 / 已看完」。
///
/// 为什么要单独一层：进度条百分比只能说明「看到哪儿」，不能说明「还要不要接着看」。
/// 看完一集的记录如果仍按原位置续播，用户点「继续观看」会直接落在片尾 —— 这是
/// 真实用户路径上的死路，所以「已看完」必须在数据层就有一个明确口径。
library;

/// 判定「已看完」的阈值：播到 95% 就算看完。
///
/// 不取 100% 是因为片尾曲/彩蛋通常不被看完，取 100% 会让绝大多数「看完」的剧集
/// 永远停在 99%；也不取 90%，那会把最后几分钟的正常观看误判成看完。
const double kWatchedThreshold = 0.95;

/// 一条进度记录的状态。
enum WatchState {
  /// 没看过，或时长未知无法判断。
  unseen,

  /// 看到一半，可以续播。
  inProgress,

  /// 已看完，再点应该从头开始。
  finished,
}

/// 由「位置 + 总时长」判断状态。
///
/// 时长未知（<= 0，很多站源不返回总时长）时一律返回 [WatchState.unseen]：
/// 没有总时长就没有分母，任何百分比都是编的。
WatchState watchStateOf({
  required int positionMs,
  required int durationMs,
  double threshold = kWatchedThreshold,
}) {
  if (positionMs <= 0 || durationMs <= 0) {
    return WatchState.unseen;
  }
  final double ratio = positionMs / durationMs;
  return ratio >= threshold ? WatchState.finished : WatchState.inProgress;
}

/// 续播起点：已看完返回 0（从头看），否则返回原位置。
///
/// 这是详情页「继续观看」与播放器读盘共用的唯一口径，避免两处各判一次。
int resumeStartFor({
  required int positionMs,
  required int durationMs,
  double threshold = kWatchedThreshold,
}) {
  return watchStateOf(
            positionMs: positionMs,
            durationMs: durationMs,
            threshold: threshold,
          ) ==
          WatchState.finished
      ? 0
      : positionMs;
}
