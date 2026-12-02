import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/js/js_vod_parse.dart';

/// 搜索列表解析要带出年份/类型：聚合搜索靠「片名 + 年份 + 类型桶」判断跨源同一个作品，
/// 只解析 id/name/pic 会让同名的两个站源永远分成两组，换源入口直接失效。
void main() {
  test('搜索列表带出年份、类型与备注', () {
    final list = parseVodList(
      '{"list":[{"vod_id":"1","vod_name":"自检片 A","vod_pic":"p.jpg",'
      '"vod_year":"2026","type_name":"剧情片","vod_remarks":"更新至3集"}]}',
    );
    expect(list, hasLength(1));
    expect(list.first.vodYear, '2026');
    expect(list.first.typeName, '剧情片');
    expect(list.first.vodRemarks, '更新至3集');
  });

  test('缺年份时仍然解析，只是年份为空', () {
    final list = parseVodList('{"list":[{"vod_id":"2","vod_name":"无年份片"}]}');
    expect(list, hasLength(1));
    expect(list.first.vodYear, '');
  });

  test('同名同年两个源会被聚成一个作品（换源可用的前提）', () {
    final list = parseVodList(
      '{"list":['
      '{"vod_id":"1","vod_name":"自检片 A","vod_year":"2026","type_name":"剧情片"},'
      '{"vod_id":"2","vod_name":"自检片 A","vod_year":"2026","type_name":"剧情片"}'
      ']}',
    );
    final hits = <AggregateHit>[
      for (var i = 0; i < list.length; i++)
        AggregateHit(
          site: TvBoxSite(key: 'site$i', name: '源$i', type: 4),
          vod: list[i],
          configVersion: 'v1',
        ),
    ];
    final groups = groupAggregateHits(hits);
    expect(groups, hasLength(1));
    expect(groups.first.hits, hasLength(2));
  });

  test('没有年份时按源分开，不硬并成一部', () {
    final list = parseVodList(
      '{"list":['
      '{"vod_id":"1","vod_name":"同名片"},'
      '{"vod_id":"2","vod_name":"同名片"}'
      ']}',
    );
    final hits = <AggregateHit>[
      for (var i = 0; i < list.length; i++)
        AggregateHit(
          site: TvBoxSite(key: 'site$i', name: '源$i', type: 4),
          vod: list[i],
          configVersion: 'v1',
        ),
    ];
    expect(groupAggregateHits(hits), hasLength(2));
  });
}
