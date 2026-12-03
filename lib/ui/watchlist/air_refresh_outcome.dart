/// 追剧页「刷新播出信息」之后该给用户看什么。
///
/// 为什么要单独抽出来：原来的逻辑是
/// `_failed = failures > 0 && failures == shows.length;`
/// —— 只有**全部**失败才提示。四部里三部没查成功时页面一声不响，
/// 用户会以为已经刷新过了，这是「谎报成功」，与本项目反复修的同一类问题。
class AirRefreshOutcome {
  const AirRefreshOutcome({required this.failed, required this.detail});

  /// 是否需要显示「播出信息没能全部更新」横幅。
  final bool failed;

  /// 追加在横幅冒号后的说明；空串表示不需要解释。
  final String detail;
}

/// [refreshed] 是这次真正查成功的部数，[failures] 是没查到的部数。
AirRefreshOutcome airRefreshOutcome({
  required int refreshed,
  required int failures,
}) {
  if (failures <= 0) {
    return const AirRefreshOutcome(failed: false, detail: '');
  }
  if (refreshed <= 0) {
    // 全军覆没：横幅本身已经说清楚了，不再堆一句「0 部已更新」。
    return const AirRefreshOutcome(failed: true, detail: '');
  }
  return AirRefreshOutcome(
    failed: true,
    detail: '$refreshed 部已更新，$failures 部没更新',
  );
}
