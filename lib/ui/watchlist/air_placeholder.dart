/// 追剧行在「没有下一集」时该写什么。
///
/// 以前两处（`watchlist_view.dart`、`watchlist_pane.dart`）都硬写一句
/// 「暂无官方播出安排」。可是那句话把两件事混成一件：
///
/// 1. **还没查过**（`airCheckedAt == 0`）—— 只是没拿到数据，不代表没有安排；
/// 2. **查过了，TMDB 确实没有下一集**（`airCheckedAt > 0`）—— 这才是「没有」。
///
/// 这和 P10 里「我的 → 追剧」那一行把 4 部说成 0 部是同一类错误：拿「还没读」冒充
/// 「确实没有」。这里按 `airCheckedAt` 分开说，并带上真正的查询时间。
library;

/// 追剧行里「没有下一集」的说明文字。
///
/// - 从没查过：`还没查询播出信息`（明确是「还没查」，不是「没有」）；
/// - 查过但没有：`TMDB 暂无下一集 · 上次查询 12-03 09:20`。
String airPlaceholder({required int airCheckedAt}) {
  if (airCheckedAt <= 0) {
    return '还没查询播出信息';
  }
  final DateTime at = DateTime.fromMillisecondsSinceEpoch(airCheckedAt);
  final String mm = at.month.toString().padLeft(2, '0');
  final String dd = at.day.toString().padLeft(2, '0');
  final String hh = at.hour.toString().padLeft(2, '0');
  final String mi = at.minute.toString().padLeft(2, '0');
  return 'TMDB 暂无下一集 · 上次查询 $mm-$dd $hh:$mi';
}
