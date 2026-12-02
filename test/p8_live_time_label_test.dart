import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/ui/player/widgets/player_time_label.dart';

/// 时间文案：直播不写「剩余」，点播时长未知也不编总时长。
void main() {
  group('formatPlayerDuration', () {
    test('分钟秒补零，跨小时带小时', () {
      expect(formatPlayerDuration(const Duration(seconds: 5)), '00:05');
      expect(formatPlayerDuration(const Duration(minutes: 3, seconds: 7)), '03:07');
      expect(
        formatPlayerDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });

    test('负数归零，不写出 -00:0x', () {
      expect(formatPlayerDuration(const Duration(seconds: -30)), '00:00');
    });
  });

  group('playerTimeLabel', () {
    test('点播时长已知：已播 / -剩余', () {
      expect(
        playerTimeLabel(
          position: const Duration(minutes: 1, seconds: 7),
          duration: const Duration(minutes: 45, seconds: 30),
          isLive: false,
        ),
        '01:07 / -44:23',
      );
    });

    test('直播：只写「直播 + 已播」，绝不出现负数剩余', () {
      final String label = playerTimeLabel(
        position: const Duration(minutes: 12, seconds: 3),
        // HLS 滑动窗口只有 30 秒，旧实现会算出「-00:30」。
        duration: const Duration(seconds: 30),
        isLive: true,
      );
      expect(label, '直播 12:03');
      expect(label.contains('-'), isFalse);
    });

    test('点播但时长未知（刚起播）：只写已播', () {
      expect(
        playerTimeLabel(
          position: const Duration(seconds: 2),
          duration: Duration.zero,
          isLive: false,
        ),
        '00:02',
      );
    });

    test('位置超过时长时剩余钳到 0，不出现 -00:00 之外的负数', () {
      expect(
        playerTimeLabel(
          position: const Duration(minutes: 2),
          duration: const Duration(minutes: 1),
          isLive: false,
        ),
        '02:00 / -00:00',
      );
    });
  });

  test('playerHasKnownDuration 只认正时长', () {
    expect(playerHasKnownDuration(Duration.zero), isFalse);
    expect(playerHasKnownDuration(const Duration(seconds: -1)), isFalse);
    expect(playerHasKnownDuration(const Duration(seconds: 1)), isTrue);
  });
}
