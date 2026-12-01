import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/episode_align.dart';

void main() {
  group('按真实集号对齐', () {
    test('标准「第N集」直接命中', () {
      final List<String> names = <String>['第1集', '第2集', '第8集'];
      expect(indexOfEpisode(names, 8), 2);
      expect(indexOfEpisode(names, 1), 0);
    });

    test('不同命名风格混排也能命中', () {
      final List<String> names = <String>[
        'S01E01',
        '第02集 更新',
        'S01E03',
        '04 完结',
      ];
      expect(indexOfEpisode(names, 3), 2);
      expect(indexOfEpisode(names, 4), 3);
      expect(indexOfEpisode(names, 2), 1);
    });

    test('带体积前缀的集名解析不出集号时，交给调用方按下标兜底', () {
      // `[2.1GB] 03.mp4` 会被噪声标签吃掉集号 —— 已知限制，不在对齐层猜。
      const List<String> names = <String>['[2.1GB] 03.mp4'];
      expect(indexOfEpisode(names, 3), isNull);
    });

    test('站源缺集时返回 null，不瞎猜', () {
      final List<String> names = <String>['第1集', '第2集', '第3集'];
      expect(indexOfEpisode(names, 9), isNull);
    });

    test('集名解析不出集号时，允许「从 1 连排」的保守回退', () {
      final List<String> names = <String>['上', '中', '下'];
      // 三个都解析不出集号 → 允许按下标回退
      expect(alignedEpisodeIndex(names, 2), 1);
    });

    test('该位置能解析出不同集号时绝不回退', () {
      final List<String> names = <String>['第05集', '第06集'];
      expect(alignedEpisodeIndex(names, 2), isNull);
    });

    test('越界与非法输入返回 null', () {
      expect(indexOfEpisode(<String>[], 3), isNull);
      expect(indexOfEpisode(const <String>['第1集'], 0), isNull);
      expect(alignedEpisodeIndex(const <String>['第1集'], 5), isNull);
    });
  });
}
