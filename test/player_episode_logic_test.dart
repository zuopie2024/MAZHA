import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/player/player_episode_logic.dart';

EpisodeGroup _group(String flag, List<String> urls) => EpisodeGroup(
      flag: flag,
      episodes: <Episode>[
        for (int i = 0; i < urls.length; i++)
          Episode(name: '第${i + 1}集', url: urls[i]),
      ],
    );

void main() {
  final List<EpisodeGroup> groups = <EpisodeGroup>[
    _group('线路A', <String>['a1', 'a2', 'a3', 'a4']),
    _group('线路B', <String>['b1', 'b2']),
  ];

  test('按 flag 找线路，未知 flag 返回 null', () {
    expect(groupOfFlag(groups, '线路B')!.episodes.length, 2);
    expect(groupOfFlag(groups, '不存在'), isNull);
  });

  test('下标按 episode.url 精确匹配，找不到返回 -1 而不是 0', () {
    expect(indexOfEpisode(groups[0], 'a3'), 2);
    expect(indexOfEpisode(groups[0], 'b1'), -1);
    expect(indexOfEpisode(null, 'a1'), -1);
  });

  test('按 id 取集，缺失时返回 null', () {
    expect(episodeById(groups[1], 'b2')!.url, 'b2');
    expect(episodeById(groups[1], 'a2'), isNull);
  });

  test('切到另一条线路且新线路也有同一 id：保留同一集，不用旧下标', () {
    // 旧线路 a2 下标是 1；新线路里 b2 下标也是 1，但真正保证的是 id 而不是位置。
    final Episode? picked = episodeAfterLineSwitch(
      groups: groups,
      fromEpisodeId: 'b2',
      toFlag: '线路B',
    );
    expect(picked!.url, 'b2');
  });

  test('新线路没有这一集：回落到新线路自己的第一集，绝不沿用旧索引', () {
    final Episode? picked = episodeAfterLineSwitch(
      groups: groups,
      fromEpisodeId: 'a3',
      toFlag: '线路B',
    );
    expect(picked!.url, 'b1');
    // 旧线路第 3 集是 a3；新线路只有 2 集，若沿用下标会越界/错位。
    expect(picked.url, isNot('a3'));
  });

  test('两条线路集数顺序完全相反时也按 id 命中，不按位置', () {
    final List<EpisodeGroup> reversed = <EpisodeGroup>[
      _group('甲', <String>['x3', 'x2', 'x1']),
      _group('乙', <String>['x1', 'x2', 'x3']),
    ];
    final Episode? picked = episodeAfterLineSwitch(
      groups: reversed,
      fromEpisodeId: 'x1',
      toFlag: '乙',
    );
    expect(picked!.url, 'x1');
    expect(indexOfEpisode(reversed[1], picked.url), 0);
    // 同一个 id 在两条线路里的下标不同（2 vs 0），证明没有拿旧下标去套。
    expect(indexOfEpisode(reversed[0], 'x1'), 2);
  });

  test('目标线路不存在或为空：返回 null，调用方不得播旧地址', () {
    expect(
      episodeAfterLineSwitch(
        groups: groups,
        fromEpisodeId: 'a1',
        toFlag: '线路C',
      ),
      isNull,
    );
    expect(
      episodeAfterLineSwitch(
        groups: <EpisodeGroup>[_group('空线路', const <String>[])],
        fromEpisodeId: 'a1',
        toFlag: '空线路',
      ),
      isNull,
    );
  });
}
