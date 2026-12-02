import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_route_tags.dart';

/// 同名多渠道的标注：只加标签，不合并、不删条目。
void main() {
  LiveChannel ch(String name, List<String> urls) => LiveChannel(
    name: name,
    number: '',
    logo: '',
    tvgId: '',
    tvgName: '',
    userAgent: '',
    urls: urls,
    headers: const <String, String>{},
  );

  test('每个名字只出现一次时没有标签', () {
    final List<String?> tags = liveRouteTags(<LiveChannel>[
      ch('CCTV1', <String>['http://a/1.m3u8']),
      ch('CCTV2', <String>['http://a/2.m3u8']),
    ]);
    expect(tags, <String?>[null, null]);
  });

  test('同名两条给出 源 1/2、源 2/2（URL 不同，两条都留）', () {
    final List<String?> tags = liveRouteTags(<LiveChannel>[
      ch('CCTV1', <String>['http://a/1.m3u8']),
      ch('CCTV1', <String>['http://b/1.m3u8']),
      ch('CCTV2', <String>['http://a/2.m3u8']),
    ]);
    expect(tags, <String?>['源 1/2', '源 2/2', null]);
  });

  test('同名三条按出现顺序编号到 3/3', () {
    final List<String?> tags = liveRouteTags(<LiveChannel>[
      ch('咪视界18', <String>['http://a']),
      ch('咪视界18', <String>['http://b']),
      ch('咪视界18', <String>['http://c']),
    ]);
    expect(tags, <String?>['源 1/3', '源 2/3', '源 3/3']);
  });

  test('名字两端空白不影响归并', () {
    final List<String?> tags = liveRouteTags(<LiveChannel>[
      ch(' CCTV1 ', <String>['http://a']),
      ch('CCTV1', <String>['http://b']),
    ]);
    expect(tags, <String?>['源 1/2', '源 2/2']);
  });

  test('空列表安全', () {
    expect(liveRouteTags(const <LiveChannel>[]), isEmpty);
  });
}
