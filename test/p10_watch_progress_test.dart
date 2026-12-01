import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/watch_progress.dart';

/// P10 第二片：看完判定。
///
/// 目标不是「百分比好看」，而是：**已看完的一集不能再把人送到片尾**。
void main() {
  group('watchStateOf', () {
    test('没看过 / 位置为 0 → unseen', () {
      expect(
        watchStateOf(positionMs: 0, durationMs: 2760000),
        WatchState.unseen,
      );
    });

    test('时长未知（站源没给总时长）→ unseen，不编百分比', () {
      expect(
        watchStateOf(positionMs: 600000, durationMs: 0),
        WatchState.unseen,
      );
    });

    test('看到一半 → inProgress', () {
      expect(
        watchStateOf(positionMs: 900000, durationMs: 2760000),
        WatchState.inProgress,
      );
    });

    test('播到 95% 及以上 → finished（不是只在 100% 才算）', () {
      expect(
        watchStateOf(positionMs: 2622000, durationMs: 2760000),
        WatchState.finished,
      );
      expect(
        watchStateOf(positionMs: 2760000, durationMs: 2760000),
        WatchState.finished,
      );
    });

    test('94% 仍是 inProgress（最后几分钟正常观看不该被判看完）', () {
      expect(
        watchStateOf(positionMs: 2594400, durationMs: 2760000),
        WatchState.inProgress,
      );
    });
  });

  group('resumeStartFor', () {
    test('看到一半 → 原位置续播', () {
      expect(resumeStartFor(positionMs: 900000, durationMs: 2760000), 900000);
    });

    test('已看完 → 从 0 开始，不再落在片尾', () {
      expect(resumeStartFor(positionMs: 2750000, durationMs: 2760000), 0);
    });

    test('时长未知 → 保留原位置（没有分母就不做判断）', () {
      expect(resumeStartFor(positionMs: 600000, durationMs: 0), 600000);
    });

    test('自定义阈值生效', () {
      expect(
        resumeStartFor(positionMs: 900000, durationMs: 2760000, threshold: 0.3),
        0,
      );
    });
  });
}
