import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/player/controller/playback_sequencer.dart';

/// 按名字和 url 造一组选集（名字就是要断言的东西，所以不走 helper 自动编号）。
List<EpisodeGroup> _make(String flag, List<(String, String)> items) {
  return <EpisodeGroup>[
    EpisodeGroup(
      flag: flag,
      episodes: <Episode>[
        for (final (String name, String url) in items)
          Episode(name: name, url: url),
      ],
    ),
  ];
}

void main() {
  group('选集顺序归一化', () {
    test('升序列表保持原顺序', () {
      final groups = _make('线路1', <(String, String)>[
        ('第1集', 'u1'),
        ('第2集', 'u2'),
        ('第3集', 'u3'),
      ]);
      expect(
        PlaybackSequencer.playOrder(groups, '线路1').map((Episode e) => e.name),
        <String>['第1集', '第2集', '第3集'],
      );
    });

    test('降序列表（最新在前）归一化为播放顺序', () {
      final groups = _make('线路1', <(String, String)>[
        ('185', 'u185'),
        ('184', 'u184'),
        ('183', 'u183'),
      ]);
      expect(
        PlaybackSequencer.playOrder(groups, '线路1').map((Episode e) => e.url),
        <String>['u183', 'u184', 'u185'],
      );
    });

    test('01/02/03 形式能被识别为升序', () {
      final groups = _make('线路1', <(String, String)>[
        ('01', 'u1'),
        ('02', 'u2'),
        ('03', 'u3'),
      ]);
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'u1')?.url, 'u2');
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'u3'), isNull);
    });

    test('1/2/10 形式按位置判断，不按字典序', () {
      final groups = _make('线路1', <(String, String)>[
        ('1', 'u1'),
        ('2', 'u2'),
        ('10', 'u10'),
      ]);
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'u2')?.url, 'u10');
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'u10'), isNull);
    });

    test('集号不连续时仍按位置前后移动', () {
      final groups = _make('线路1', <(String, String)>[
        ('第1集', 'u1'),
        ('第2集', 'u2'),
        ('第7集', 'u7'),
        ('第9集', 'u9'),
      ]);
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'u2')?.url, 'u7');
      expect(PlaybackSequencer.previousEpisode(groups, '线路1', 'u7')?.url, 'u2');
    });

    test('特别篇等非数字集名保持原顺序', () {
      final groups = _make('线路1', <(String, String)>[
        ('特别篇', 'sp'),
        ('第1集', 'u1'),
        ('第2集', 'u2'),
      ]);
      expect(PlaybackSequencer.playOrder(groups, '线路1').first.url, 'sp');
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'sp')?.url, 'u1');
    });
  });

  group('边界与不可定位', () {
    test('降序列表中最新一集没有下一集', () {
      final groups = _make('线路1', <(String, String)>[
        ('3', 'u3'),
        ('2', 'u2'),
        ('1', 'u1'),
      ]);
      expect(PlaybackSequencer.hasNext(groups, '线路1', 'u3'), isFalse);
      expect(PlaybackSequencer.hasPrevious(groups, '线路1', 'u3'), isTrue);
      expect(PlaybackSequencer.previousEpisode(groups, '线路1', 'u3')?.url, 'u2');
    });

    test('播放顺序第一集没有上一集', () {
      final groups = _make('线路1', <(String, String)>[
        ('3', 'u3'),
        ('2', 'u2'),
        ('1', 'u1'),
      ]);
      expect(PlaybackSequencer.hasPrevious(groups, '线路1', 'u1'), isFalse);
      expect(PlaybackSequencer.hasPrevious(groups, '线路1', 'u2'), isTrue);
    });

    test('当前集不在列表里时上一集/下一集都返回 null（不猜）', () {
      final groups = _make('线路1', <(String, String)>[
        ('1', 'u1'),
        ('2', 'u2'),
      ]);
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'other'), isNull);
      expect(PlaybackSequencer.previousEpisode(groups, '线路1', 'other'), isNull);
      expect(PlaybackSequencer.indexOf(groups, '线路1', 'other'), -1);
    });

    test('线路不存在时返回空表与 null', () {
      final groups = _make('线路1', <(String, String)>[('1', 'u1')]);
      expect(PlaybackSequencer.playOrder(groups, '线路2'), isEmpty);
      expect(PlaybackSequencer.nextEpisode(groups, '线路2', 'u1'), isNull);
    });

    test('没有选集列表时判定为不可定位', () {
      expect(PlaybackSequencer.playOrder(const <EpisodeGroup>[], '线路1'), isEmpty);
      expect(PlaybackSequencer.indexOf(const <EpisodeGroup>[], '线路1', 'u1'), -1);
      expect(
        PlaybackSequencer.hasNext(const <EpisodeGroup>[], '线路1', 'u1'),
        isFalse,
      );
    });
  });
}
