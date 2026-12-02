import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/episode_order.dart';

Episode _ep(String name) => Episode(name: name, url: 'http://x/$name');

List<String> _names(List<Episode> episodes) =>
    episodes.map((Episode e) => e.name).toList();

void main() {
  group('episodeNumberFromName', () {
    test('第N集 / 第 N 话 / 第N期', () {
      expect(episodeNumberFromName('第12集'), 12);
      expect(episodeNumberFromName('第 3 话'), 3);
      expect(episodeNumberFromName('第8期'), 8);
    });

    test('文件名结尾序号，文件大小里的数字不算', () {
      expect(episodeNumberFromName('[1.3GB] 08.mkv'), 8);
      expect(episodeNumberFromName('[886MB] 05.mkv'), 5);
      expect(episodeNumberFromName('12.mp4'), 12);
      expect(episodeNumberFromName('E05.mkv'), 5);
    });

    test('开头 EP07 / E5 / 12', () {
      expect(episodeNumberFromName('EP07'), 7);
      expect(episodeNumberFromName('E5'), 5);
      expect(episodeNumberFromName('12'), 12);
    });

    test('认不出就 null（多个数字且没有明确集号语义）', () {
      expect(episodeNumberFromName('预告'), isNull);
      expect(episodeNumberFromName(''), isNull);
      expect(episodeNumberFromName('S01E05'), isNull);
      expect(episodeNumberFromName('1080P 高清'), isNull);
    });
  });

  group('orderEpisodesByNumber', () {
    test('站源乱序（真机样本 1/7/6/5/1/4/3/2）按集号升序，同号保持站源先后', () {
      final List<Episode> input = <Episode>[
        _ep('第1集'),
        _ep('第7集'),
        _ep('第6集'),
        _ep('第5集'),
        _ep('第1集'),
        _ep('第4集'),
        _ep('第3集'),
        _ep('第2集'),
      ];
      expect(_names(orderEpisodesByNumber(input)), <String>[
        '第1集',
        '第1集',
        '第2集',
        '第3集',
        '第4集',
        '第5集',
        '第6集',
        '第7集',
      ]);
    });

    test('文件名式集名（带文件大小）按结尾序号排，不被 1.3GB 带偏', () {
      final List<Episode> input = <Episode>[
        _ep('[1.3GB] 08.mkv'),
        _ep('[886MB] 05.mkv'),
        _ep('[889MB] 04.mkv'),
        _ep('[892MB] 03.mkv'),
        _ep('[870MB] 01.mkv'),
        _ep('[880MB] 02.mkv'),
        _ep('[900MB] 06.mkv'),
        _ep('[910MB] 07.mkv'),
      ];
      expect(_names(orderEpisodesByNumber(input)), <String>[
        '[870MB] 01.mkv',
        '[880MB] 02.mkv',
        '[892MB] 03.mkv',
        '[889MB] 04.mkv',
        '[886MB] 05.mkv',
        '[900MB] 06.mkv',
        '[910MB] 07.mkv',
        '[1.3GB] 08.mkv',
      ]);
    });

    test('本来就有序时原样返回（同一个对象，不做无谓重建）', () {
      final List<Episode> input = <Episode>[_ep('第1集'), _ep('第2集'), _ep('第3集')];
      expect(identical(orderEpisodesByNumber(input), input), isTrue);
    });

    test('有一个集名认不出就完全不动（混合内容乱排更糟）', () {
      final List<Episode> input = <Episode>[
        _ep('第3集'),
        _ep('预告'),
        _ep('第1集'),
        _ep('第2集'),
      ];
      expect(identical(orderEpisodesByNumber(input), input), isTrue);
      expect(_names(orderEpisodesByNumber(input)),
          <String>['第3集', '预告', '第1集', '第2集']);
    });

    test('空列表与单集不崩', () {
      expect(orderEpisodesByNumber(const <Episode>[]), isEmpty);
      final List<Episode> single = <Episode>[_ep('第1集')];
      expect(identical(orderEpisodesByNumber(single), single), isTrue);
    });
  });

  group('Vod.episodeGroups 接线', () {
    test('乱序 playUrl 解析出来就是升序，样本地址取第 1 集', () {
      final Vod vod = Vod.fromJson(<String, dynamic>{
        'vod_id': 1,
        'vod_name': '魔法骑士',
        'vod_play_from': '玩偶剧集',
        'vod_play_url': '第1集\$http://x/1#第7集\$http://x/7#第2集\$http://x/2',
      });
      final EpisodeGroup group = vod.episodeGroups.single;
      expect(_names(group.episodes), <String>['第1集', '第2集', '第7集']);
      expect(group.sampleUrl, 'http://x/1');
    });
  });
}
