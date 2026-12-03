import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/ui/discover/douban_board_state.dart';

DoubanHot _hot(String id, {String title = '片', String rate = ''}) =>
    DoubanHot(id: id, title: title, rate: rate, coverUrl: '', url: '');

void main() {
  group('mergeDoubanHot', () {
    test('没有重叠时保持顺序并在尾部追加', () {
      final List<DoubanHot> merged = mergeDoubanHot(<DoubanHot>[
        _hot('a'),
        _hot('b'),
      ], <DoubanHot>[_hot('c'), _hot('d')]);
      expect(merged.map((DoubanHot h) => h.id).toList(), <String>[
        'a',
        'b',
        'c',
        'd',
      ]);
    });

    test('新页里与已加载重复的条目被丢掉，位置不变', () {
      final List<DoubanHot> merged = mergeDoubanHot(<DoubanHot>[
        _hot('a'),
        _hot('b'),
      ], <DoubanHot>[_hot('b'), _hot('c')]);
      expect(merged.map((DoubanHot h) => h.id).toList(), <String>[
        'a',
        'b',
        'c',
      ]);
    });

    test('同一页内部的重复也只留一条', () {
      final List<DoubanHot> merged = mergeDoubanHot(const <DoubanHot>[], <DoubanHot>[
        _hot('x'),
        _hot('x'),
        _hot('y'),
      ]);
      expect(merged.map((DoubanHot h) => h.id).toList(), <String>['x', 'y']);
    });

    test('id 为空的条目一律保留（宁留勿丢）', () {
      final List<DoubanHot> merged = mergeDoubanHot(const <DoubanHot>[], <DoubanHot>[
        _hot(''),
        _hot(''),
        _hot('a'),
      ]);
      expect(merged.length, 3);
    });

    test('新页为空时返回同一个列表实例', () {
      final List<DoubanHot> base = <DoubanHot>[_hot('a')];
      expect(identical(mergeDoubanHot(base, const <DoubanHot>[]), base), isTrue);
    });
  });

  group('doubanBoardOutcome', () {
    test('满页且都是新条目 → 还能继续翻', () {
      final DoubanBoardOutcome outcome = doubanBoardOutcome(
        loaded: const <DoubanHot>[],
        received: List<DoubanHot>.generate(20, (int i) => _hot('p1-$i')),
        limit: 20,
      );
      expect(outcome.items.length, 20);
      expect(outcome.exhausted, isFalse);
    });

    test('不满一页 → 到底', () {
      final DoubanBoardOutcome outcome = doubanBoardOutcome(
        loaded: const <DoubanHot>[],
        received: List<DoubanHot>.generate(7, (int i) => _hot('only-$i')),
        limit: 20,
      );
      expect(outcome.items.length, 7);
      expect(outcome.exhausted, isTrue);
    });

    test('整页都是重复条目 → 到底（再翻也不会有新内容）', () {
      final List<DoubanHot> loaded = List<DoubanHot>.generate(
        20,
        (int i) => _hot('dup-$i'),
      );
      final DoubanBoardOutcome outcome = doubanBoardOutcome(
        loaded: loaded,
        received: List<DoubanHot>.generate(20, (int i) => _hot('dup-$i')),
        limit: 20,
      );
      expect(outcome.items.length, 20);
      expect(outcome.exhausted, isTrue);
    });

    test('部分重叠时只算新增条数，但满页仍继续', () {
      final List<DoubanHot> loaded = List<DoubanHot>.generate(
        20,
        (int i) => _hot('old-$i'),
      );
      final DoubanBoardOutcome outcome = doubanBoardOutcome(
        loaded: loaded,
        received: <DoubanHot>[...loaded.take(5), ...List<DoubanHot>.generate(15, (int i) => _hot('new-$i'))],
        limit: 20,
      );
      expect(outcome.items.length, 35);
      expect(outcome.exhausted, isFalse);
    });
  });

  group('repairDoubanText（豆瓣榜单里的半条字节串）', () {
    test('把 b\'\\xe4\\xb8\\x80\' 还原成「一」', () {
      expect(repairDoubanText(r"权力的游戏 第 b'\xe4\xb8\x80'季"), '权力的游戏 第一季');
    });

    test('没有 \\x 转义的正常标题原样返回', () {
      const String raw = '两京十五日';
      expect(repairDoubanText(raw), raw);
    });

    test('裸 \\xHH 串（没有 b\'\' 外壳）也能还原', () {
      expect(repairDoubanText(r'\xe4\xb8\x80\xe5\x88\xb0\xe5\xba\x95'),
          '一到底');
    });

    test('坏字节不抛异常，变成替换符', () {
      final String out = repairDoubanText(r'\xff\xfe');
      expect(out, isNotEmpty);
      expect(out, isNot(contains(r'\x')));
    });

    test('parseDoubanHotList 会顺手修掉脏标题', () {
      final List<DoubanHot> rows = parseDoubanHotList(<String, Object?>{
        'subjects': <Object?>[
          <String, Object?>{
            'id': '26302614',
            'title': r"权力的游戏 第 b'\xe4\xb8\x80'季",
            'rate': '9.5',
          },
        ],
      });
      expect(rows.single.title, '权力的游戏 第一季');
      expect(rows.single.hasScore, isTrue);
    });
  });

  group('DoubanClient.hotList 的翻页游标', () {    test('start 会进 page_start，且第二页不会命中第一页缓存', () async {
      final List<String> urls = <String>[];
      final DoubanClient client = DoubanClient(
        fetcher: (String url) async {
          urls.add(url);
          return (status: 200, body: <String, Object?>{'subjects': <Object?>[]});
        },
      );
      await client.hotList(limit: 20);
      await client.hotList(limit: 20, start: 20);
      expect(urls.length, 2);
      expect(urls.first, contains('page_start=0'));
      expect(urls.last, contains('page_start=20'));
      expect(urls.last, contains('page_limit=20'));
    });

    test('start 为负数时按 0 处理，不把负游标发给豆瓣', () async {
      final List<String> urls = <String>[];
      final DoubanClient client = DoubanClient(
        fetcher: (String url) async {
          urls.add(url);
          return (status: 200, body: <String, Object?>{'subjects': <Object?>[]});
        },
      );
      await client.hotList(start: -5);
      expect(urls.single, contains('page_start=0'));
      expect(urls.single, isNot(contains('page_start=-5')));
    });

    test('tv 走 type=movie，默认 tag 换成「综艺」（type=tv 上游恒 0 条）', () async {
      final List<String> urls = <String>[];
      final DoubanClient client = DoubanClient(
        fetcher: (String url) async {
          urls.add(url);
          return (status: 200, body: <String, Object?>{'subjects': <Object?>[]});
        },
      );
      await client.hotList(type: 'tv');
      expect(urls.single, contains('type=movie'));
      expect(urls.single, isNot(contains('type=tv')));
      expect(urls.single, contains(Uri.encodeQueryComponent('综艺')));
    });

    test('hotListFeed 把非 200 标成 failed，200 空表标成没失败', () async {
      final DoubanClient bad = DoubanClient(
        fetcher: (String url) async => (status: 429, body: null),
      );
      final ({List<DoubanHot> items, bool failed}) denied = await bad
          .hotListFeed();
      expect(denied.items, isEmpty);
      expect(denied.failed, isTrue);

      final DoubanClient ok = DoubanClient(
        fetcher: (String url) async =>
            (status: 200, body: <String, Object?>{'subjects': <Object?>[]}),
      );
      final ({List<DoubanHot> items, bool failed}) empty = await ok
          .hotListFeed();
      expect(empty.items, isEmpty);
      expect(empty.failed, isFalse);
    });
  });

  group('榜单页排布', () {
    test('369dp 三列、707dp 五列，都不是写死机型宽度', () {
      // 369dp 是外屏逻辑宽度；可用宽 = 宽 - 左右 16dp 内边距。
      expect(doubanBoardColumns(369 - 32), 3);
      expect(doubanBoardColumns(707 - 32), 5);
    });

    test('窗口窄到放不下一张卡时仍给一列，不返回 0', () {
      expect(doubanBoardColumns(90), 1);
      expect(doubanBoardColumns(0), 1);
      expect(doubanBoardColumns(double.nan), 1);
    });

    test('字号越大单卡越高，1.0× 与 2.0× 的差值正好是两行片名与分数的增量', () {
      final double one = doubanBoardTileHeight(
        tileWidth: 108,
        textScale: 1,
      );
      final double two = doubanBoardTileHeight(
        tileWidth: 108,
        textScale: 2,
      );
      // 海报高 108 / (2/3) = 162，1.0× 时标签区 ≈ 6 + 30 + 14.85 + 2。
      expect(one, closeTo(162 + 6 + 30 + 14.85 + 2, 0.01));
      expect(two - one, closeTo(30 + 14.85, 0.01));
      expect(two, greaterThan(one));
    });

    test('非法字号按 1.0× 处理，避免 NaN 高度把网格撑坏', () {
      expect(
        doubanBoardTileHeight(tileWidth: 100, textScale: double.nan),
        doubanBoardTileHeight(tileWidth: 100, textScale: 1),
      );
    });
  });
}
