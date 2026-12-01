import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/episode_align_season.dart';

void main() {
  group('indexOfSeasonEpisode', () {
    test('季与集都对上才算命中（同名集号跨季不会串）', () {
      final List<String> names = <String>[
        'S01E08 第一季第八集',
        'S02E08 第二季第八集',
        'S02E09 第二季第九集',
      ];
      expect(indexOfSeasonEpisode(names, season: 2, episode: 8), 1);
      expect(indexOfSeasonEpisode(names, season: 1, episode: 8), 0);
    });

    test('没有季信息时退化为只比集号', () {
      final List<String> names = <String>['第08集', '第09集'];
      expect(indexOfSeasonEpisode(names, episode: 9), 1);
      expect(indexOfSeasonEpisode(names, episode: 10), isNull);
    });

    test('只有一边带季时仍然命中（站源常一边写 S02E08、一边写第8集）', () {
      final List<String> names = <String>['第08集', '第09集'];
      expect(indexOfSeasonEpisode(names, season: 2, episode: 8), 0);
    });

    test('非法输入返回 null', () {
      expect(indexOfSeasonEpisode(const <String>[], episode: 1), isNull);
      expect(indexOfSeasonEpisode(const <String>['第01集'], episode: 0), isNull);
    });
  });

  group('alignedSeasonEpisodeIndex', () {
    test('精确命中优先于位置', () {
      final List<String> names = <String>['S02E01', 'S02E02', 'S02E08'];
      expect(alignedSeasonEpisodeIndex(names, season: 2, episode: 8), 2);
    });

    test('目标源没有这一季的这集 → 不猜，返回 null', () {
      // A 源看的是 S02E08；B 源只有 S01 的 1～8 集。
      final List<String> names = <String>['S01E07', 'S01E08'];
      expect(alignedSeasonEpisodeIndex(names, season: 2, episode: 8), isNull);
    });

    test('目标源该位置解析不出集号时保守回退到顺序位置', () {
      final List<String> names = <String>['[A] x.mp4', '[B] y.mp4'];
      expect(alignedSeasonEpisodeIndex(names, season: 1, episode: 2), 1);
    });

    test('目标源该位置解析出了别的集号 → 不回退', () {
      final List<String> names = <String>['第05集', '第06集'];
      expect(alignedSeasonEpisodeIndex(names, season: 1, episode: 2), isNull);
    });

    test('超出目标源集数 → null', () {
      final List<String> names = <String>['第01集'];
      expect(alignedSeasonEpisodeIndex(names, season: 1, episode: 9), isNull);
    });

    test('没有季信息时行为与 P5b 一致', () {
      final List<String> names = <String>['第01集', '第02集', '第03集'];
      expect(alignedSeasonEpisodeIndex(names, episode: 3), 2);
      expect(alignedSeasonEpisodeIndex(names, episode: 5), isNull);
    });
  });
}
