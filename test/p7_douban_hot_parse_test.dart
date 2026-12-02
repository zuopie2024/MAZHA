import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/douban_client.dart';

/// P7：豆瓣榜单（`j/search_subjects`）的解析口径。
///
/// 纪律：认不出来就空表，绝不编造条目与分数。
void main() {
  test('标准结构：subjects 数组带片名/评分/海报/条目 id', () {
    final List<DoubanHot> items = parseDoubanHotList(<String, Object?>{
      'subjects': <Object?>[
        <String, Object?>{
          'id': '36847425',
          'title': '可能的爱',
          'rate': '8.6',
          'cover': 'https://img3.doubanio.com/p1.jpg',
          'url': 'https://movie.douban.com/subject/36847425/',
          'episodes_info': '',
        },
        <String, Object?>{
          'id': '371681',
          'title': '峡谷',
          'rate': '8.0',
          'cover': '',
        },
      ],
    });

    expect(items, hasLength(2));
    expect(items.first.id, '36847425');
    expect(items.first.title, '可能的爱');
    expect(items.first.hasScore, isTrue);
    expect(items.first.rate, '8.6');
    expect(items.first.coverUrl, contains('doubanio.com'));
    expect(items.last.hasScore, isTrue);
  });

  test('未开分（rate 空串）不算有分', () {
    final List<DoubanHot> items = parseDoubanHotList(<String, Object?>{
      'subjects': <Object?>[
        <String, Object?>{'id': '1', 'title': '暂无评分', 'rate': ''},
      ],
    });

    expect(items, hasLength(1));
    expect(items.single.hasScore, isFalse);
  });

  test('缺 id 或缺片名的条目直接丢弃', () {
    final List<DoubanHot> items = parseDoubanHotList(<String, Object?>{
      'subjects': <Object?>[
        <String, Object?>{'title': '没有 id', 'rate': '7.0'},
        <String, Object?>{'id': '2', 'rate': '7.0'},
        <String, Object?>{'id': '3', 'title': '正常条目', 'rate': '7.5'},
      ],
    });

    expect(items.map((DoubanHot e) => e.id), <String>['3']);
  });

  test('裸数组也认（其它镜像的写法）', () {
    final List<DoubanHot> items = parseDoubanHotList(<Object?>[
      <String, Object?>{'id': '9', 'title': '裸数组条目', 'rate': '6.9'},
    ]);

    expect(items.single.title, '裸数组条目');
  });

  test('结构不符（字符串 / null / 缺 subjects）一律空表', () {
    expect(parseDoubanHotList('not json'), isEmpty);
    expect(parseDoubanHotList(null), isEmpty);
    expect(parseDoubanHotList(<String, Object?>{'msg': 'boom'}), isEmpty);
    expect(parseDoubanHotList(<String, Object?>{'subjects': 'oops'}), isEmpty);
  });
}
