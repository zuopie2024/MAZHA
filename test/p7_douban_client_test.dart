import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/douban_client.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 12, 1, 12);

  group('pickDoubanSubject', () {
    final List<Map<String, Object?>> rows = <Map<String, Object?>>[
      <String, Object?>{
        'id': '1',
        'title': '盗梦空间',
        'year': '2010',
        'type': 'movie',
      },
      <String, Object?>{
        'id': '2',
        'title': '盗梦空间：花絮',
        'year': '2010',
        'type': 'movie',
      },
      <String, Object?>{'id': '3', 'title': '甄嬛传', 'year': '2011', 'type': 'tv'},
    ];

    test('片名与年份都相等：直接命中', () {
      final DoubanSubject? got = pickDoubanSubject(
        rows,
        '盗梦空间',
        wantYear: '2010',
      );
      expect(got?.id, '1');
    });

    test('包含关系 + 年份相同：命中带前缀的官方片名', () {
      final DoubanSubject? got = pickDoubanSubject(
        <Map<String, Object?>>[
          <String, Object?>{'id': '9', 'title': '后宫·甄嬛传', 'year': '2011'},
        ],
        '甄嬛传',
        wantYear: '2011',
      );
      expect(got?.id, '9');
    });

    test('片名毫不相干：不硬凑', () {
      expect(pickDoubanSubject(rows, '沙丘', wantYear: '2021'), isNull);
    });

    test('年份冲突时宁可不匹配', () {
      // 「盗梦空间」和「盗梦空间：花絮」都能包含，但年份不同 → 只允许精确年份那条
      expect(pickDoubanSubject(rows, '盗梦空间', wantYear: '1999')?.id, '1');
    });

    test('非列表输入返回 null', () {
      expect(pickDoubanSubject(null, '盗梦空间'), isNull);
    });
  });

  group('parseDoubanRating', () {
    test('正常条目：分数/票数/上限/封面都取到', () {
      final DoubanRating? got = parseDoubanRating(
        <String, Object?>{
          'id': '3541415',
          'title': '盗梦空间',
          'url': 'https://movie.douban.com/subject/3541415/',
          'rating': <String, Object?>{'value': 9.4, 'count': 2371710, 'max': 10},
          'pic': <String, Object?>{'normal': 'p.jpg', 'large': 'p_l.jpg'},
        },
        'movie',
        now: now,
      );
      expect(got, isNotNull);
      expect(got!.value, 9.4);
      expect(got.votes, 2371710);
      expect(got.max, 10);
      expect(got.coverUrl, 'p_l.jpg');
      expect(got.hasScore, isTrue);
      expect(got.expiresAt.difference(now), const Duration(hours: 6));
    });

    test('暂无评分：value 为 null，hasScore=false（不是 0 分）', () {
      final DoubanRating? got = parseDoubanRating(
        <String, Object?>{
          'id': '1',
          'title': '新片',
          'rating': <String, Object?>{'value': 0, 'count': 0},
        },
        'movie',
        now: now,
      );
      expect(got, isNotNull);
      expect(got!.value, isNull);
      expect(got.hasScore, isFalse);
    });

    test('缺 id/title：解析失败', () {
      expect(parseDoubanRating(<String, Object?>{'id': '1'}, 'movie', now: now), isNull);
    });
  });

  group('DoubanClient（注入 fetcher，不联网）', () {
    test('联想命中后取详情：得到真实分数', () async {
      final List<String> calls = <String>[];
      final DoubanClient client = DoubanClient(
        clock: () => now,
        fetcher: (String url) async {
          calls.add(url);
          if (url.contains('subject_suggest')) {
            return (
              status: 200,
              body: <Map<String, Object?>>[
                <String, Object?>{
                  'id': '3541415',
                  'title': '盗梦空间',
                  'year': '2010',
                  'type': 'movie',
                },
              ],
            );
          }
          return (
            status: 200,
            body: <String, Object?>{
              'id': '3541415',
              'title': '盗梦空间',
              'rating': <String, Object?>{'value': 9.4, 'count': 2371710},
            },
          );
        },
      );

      final DoubanRating? rating = await client.ratingFor(
        '盗梦空间',
        year: '2010',
      );
      expect(rating?.value, 9.4);
      expect(calls.length, 2);
      expect(calls[1], contains('/movie/3541415'));
    });

    test('联想 403：短路 10 分钟，不再打联想接口', () async {
      int suggestCalls = 0;
      final DoubanClient client = DoubanClient(
        clock: () => now,
        fetcher: (String url) async {
          if (url.contains('subject_suggest')) {
            suggestCalls++;
            return (status: 403, body: null);
          }
          return (status: 200, body: null);
        },
      );

      expect(await client.ratingFor('盗梦空间'), isNull);
      expect(await client.ratingFor('沙丘'), isNull);
      expect(suggestCalls, 1);
    });

    test('连续 3 次 403 熔断：之后直接返回 null，不发请求', () async {
      String current = 'a';
      int doubanCalls = 0;
      final DoubanClient client = DoubanClient(
        clock: () => now,
        fetcher: (String url) async {
          doubanCalls++;
          if (url.contains('subject_suggest')) {
            return (
              status: 200,
              body: <Map<String, Object?>>[
                <String, Object?>{'id': '1', 'title': current, 'type': 'movie'},
              ],
            );
          }
          return (status: 403, body: null);
        },
      );

      for (final String name in <String>['a', 'b', 'c']) {
        current = name;
        expect(await client.ratingFor(name), isNull);
      }
      expect(client.breakerOpen, isTrue);
      final int before = doubanCalls;
      expect(await client.ratingFor('d'), isNull);
      expect(doubanCalls, before);
    });

    test('缓存命中：同一个片名只请求一次', () async {
      int calls = 0;
      final DoubanClient client = DoubanClient(
        clock: () => now,
        fetcher: (String url) async {
          calls++;
          if (url.contains('subject_suggest')) {
            return (
              status: 200,
              body: <Map<String, Object?>>[
                <String, Object?>{'id': '7', 'title': '寻色中国', 'type': 'tv'},
              ],
            );
          }
          return (
            status: 200,
            body: <String, Object?>{
              'id': '7',
              'title': '寻色中国',
              'rating': <String, Object?>{'value': 8.1, 'count': 5000},
            },
          );
        },
      );

      await client.ratingFor('寻色中国');
      await client.ratingFor('寻色中国');
      expect(calls, 2);
    });
  });
}
