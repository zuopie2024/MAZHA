import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/player/controller/next_line.dart';

/// 「换一条线路」的目标选择：失败卡上写着「换一条线路试试」，
/// 就必须真的能算出下一条，并且把同一集对上。
void main() {
  EpisodeGroup line(String flag, List<String> names) => EpisodeGroup(
    flag: flag,
    episodes: <Episode>[
      for (final String name in names) Episode(name: name, url: '$flag/$name'),
    ],
  );

  group('nextEpisodeGroup', () {
    test('只有一条线路时没有下一条', () {
      expect(
        nextEpisodeGroup(<EpisodeGroup>[
          line('A', <String>['第1集']),
        ], currentFlag: 'A'),
        isNull,
      );
    });

    test('按站源顺序取下一条，最后一条回到第一条', () {
      final List<EpisodeGroup> groups = <EpisodeGroup>[
        line('A', <String>['第1集']),
        line('B', <String>['第1集']),
        line('C', <String>['第1集']),
      ];
      expect(nextEpisodeGroup(groups, currentFlag: 'A')?.flag, 'B');
      expect(nextEpisodeGroup(groups, currentFlag: 'C')?.flag, 'A');
    });

    test('跳过没有集数的空线路', () {
      final List<EpisodeGroup> groups = <EpisodeGroup>[
        line('A', <String>['第1集']),
        line('空线路', <String>[]),
        line('C', <String>['第1集']),
      ];
      expect(nextEpisodeGroup(groups, currentFlag: 'A')?.flag, 'C');
    });

    test('当前线路不在列表里（站源改名）时从第一条开始', () {
      final List<EpisodeGroup> groups = <EpisodeGroup>[
        line('A', <String>['第1集']),
        line('B', <String>['第1集']),
      ];
      expect(nextEpisodeGroup(groups, currentFlag: '已改名')?.flag, 'A');
    });
  });

  group('episodeInGroupAt', () {
    test('集名一致时按集名对齐（集数不同的线路也能对上）', () {
      final EpisodeGroup b = line('B', <String>['第1集', '第2集', '第3集', '第4集']);
      expect(
        episodeInGroupAt(b, episodeName: '第3集', currentIndex: 0)?.name,
        '第3集',
      );
    });

    test('集名对不上时按当前下标对齐', () {
      final EpisodeGroup b = line('B', <String>['EP1', 'EP2', 'EP3']);
      expect(
        episodeInGroupAt(b, episodeName: '第2集', currentIndex: 1)?.name,
        'EP2',
      );
    });

    test('下标越界退回第 1 集，不凭空造一条', () {
      final EpisodeGroup b = line('B', <String>['EP1', 'EP2']);
      expect(
        episodeInGroupAt(b, episodeName: '第9集', currentIndex: 8)?.name,
        'EP1',
      );
    });

    test('空线路返回 null', () {
      expect(
        episodeInGroupAt(line('B', <String>[]), episodeName: '第1集'),
        isNull,
      );
    });
  });
}
