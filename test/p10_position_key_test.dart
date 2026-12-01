import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/position_key.dart';

void main() {
  group('playbackPositionKey', () {
    test('普通站源：源|线路|集地址（与播放器历史行为一致）', () {
      expect(
        playbackPositionKey(
          siteKey: '玩偶',
          flag: '轉存原畫',
          episodeUrl: 'http://example.invalid/b2.m3u8',
        ),
        '玩偶|轉存原畫|http://example.invalid/b2.m3u8',
      );
    });

    test('网盘直链归到规范键，不再拼源与线路', () {
      final String key = playbackPositionKey(
        siteKey: 'quark',
        flag: '网盘',
        episodeUrl: 'quarkown://fid12345',
      );
      expect(key.startsWith('quark|'), isTrue);
      expect(key.contains('quarkown://'), isFalse);
    });

    test('不同线路同一集地址 → 键不同（不会被互相覆盖）', () {
      final String a = playbackPositionKey(
        siteKey: 's',
        flag: 'A',
        episodeUrl: 'http://x/1.mp4',
      );
      final String b = playbackPositionKey(
        siteKey: 's',
        flag: 'B',
        episodeUrl: 'http://x/1.mp4',
      );
      expect(a, isNot(b));
    });

    test('legacy 键保持老格式（旧进度仍可读）', () {
      expect(
        legacyPlaybackPositionKey(
          siteKey: 'quark',
          flag: '网盘',
          episodeUrl: 'quarkown://fid12345',
        ),
        'quark|网盘|quarkown://fid12345',
      );
    });
  });
}
