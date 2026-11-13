import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

TvBoxSite _site(String key) => TvBoxSite(
  key: key,
  name: '源$key',
  type: 3,
  api: 'csp_${key}Guard',
  searchable: 1,
);

Vod _vod(String id, String name, {String year = '', String type = ''}) => Vod(
  vodId: id,
  vodName: name,
  vodYear: year,
  typeName: type,
);

AggregateHit _hit(String key, Vod vod) =>
    AggregateHit(site: _site(key), vod: vod);

void main() {
  group('类型桶', () {
    test('常见分类归到 movie / tv / anime / variety', () {
      expect(typeBucketOf('电影'), 'movie');
      expect(typeBucketOf('动作片'), 'movie');
      expect(typeBucketOf('纪录片'), 'movie');
      expect(typeBucketOf('国产剧'), 'tv');
      expect(typeBucketOf('美剧'), 'tv');
      expect(typeBucketOf('连续剧'), 'tv');
      expect(typeBucketOf('动漫'), 'anime');
      expect(typeBucketOf('动画片'), 'anime');
      expect(typeBucketOf('综艺'), 'variety');
      expect(typeBucketOf('脱口秀'), 'variety');
    });

    test('空值与未知分类落到 unknown，不抛异常', () {
      expect(typeBucketOf(''), 'unknown');
      expect(typeBucketOf('   '), 'unknown');
      expect(typeBucketOf('其它'), 'unknown');
    });
  });

  group('类型感知去重', () {
    test('同名同年但电影与剧集不合并', () {
      final groups = groupAggregateHits(<AggregateHit>[
        _hit('A', _vod('1', '同一个名字', year: '2026', type: '电影')),
        _hit('B', _vod('2', '同一个名字', year: '2026', type: '国产剧')),
      ]);

      expect(groups.length, 2);
      expect(groups.every((SearchGroup g) => g.sourceCount == 1), isTrue);
    });

    test('同名同年同类型跨源合并，并保留全部来源', () {
      final groups = groupAggregateHits(<AggregateHit>[
        _hit('A', _vod('1', '同一部片', year: '2026', type: '电影')),
        _hit('B', _vod('2', '同一部片', year: '2026', type: '动作片')),
        _hit('C', _vod('3', '同一部片', year: '2026', type: '电影')),
      ]);

      expect(groups.length, 1);
      expect(groups.first.sourceCount, 3);
      expect(
        groups.first.hits.map((AggregateHit h) => h.sourceKey).toSet(),
        <String>{'A', 'B', 'C'},
      );
    });

    test('缺年份时即便同类型也不跨源合并（保守策略）', () {
      final groups = groupAggregateHits(<AggregateHit>[
        _hit('A', _vod('1', '无年份作品', type: '电影')),
        _hit('B', _vod('2', '无年份作品', type: '电影')),
      ]);

      expect(groups.length, 2);
    });
  });
}
