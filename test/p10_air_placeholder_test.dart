import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/ui/watchlist/air_placeholder.dart';

/// P10：追剧行不能把「还没查询」说成「没有安排」。
///
/// 背景：两处追剧列表都硬写「暂无官方播出安排」，于是：
/// - 刚关注、还没查过 TMDB 的剧，和
/// - 查过、TMDB 确实没有下一集的剧，
/// 显示成同一句话。用户无法判断「要不要再等等」。
void main() {
  test('从没查过（airCheckedAt = 0）：说「还没查询」，不说「没有」', () {
    final String text = airPlaceholder(airCheckedAt: 0);
    expect(text, '还没查询播出信息');
    expect(text.contains('暂无'), isFalse);
  });

  test('查过但没有下一集：说清楚「TMDB 暂无下一集」，并给出查询时间', () {
    final DateTime at = DateTime(2026, 12, 3, 9, 20);
    final String text = airPlaceholder(airCheckedAt: at.millisecondsSinceEpoch);
    expect(text, startsWith('TMDB 暂无下一集 · 上次查询 '));
    expect(text, contains('12-03 09:20'));
  });

  test('查询时间补零：个位数月份/日期/时分也写两位', () {
    final DateTime at = DateTime(2026, 1, 5, 7, 3);
    final String text = airPlaceholder(airCheckedAt: at.millisecondsSinceEpoch);
    expect(text, contains('01-05 07:03'));
  });

  test('负数时间戳按「还没查询」处理，不抛异常', () {
    expect(airPlaceholder(airCheckedAt: -1), '还没查询播出信息');
  });
}
