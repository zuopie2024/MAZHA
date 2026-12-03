import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/home/vod_page_merge.dart';

Vod _v(String id, [String name = '片']) => Vod(vodId: id, vodName: name);

void main() {
  test('两页没有重叠时原样拼接，顺序不变', () {
    final List<Vod> base = <Vod>[_v('1', 'A'), _v('2', 'B')];
    final List<Vod> merged = mergePageUnique(base, <Vod>[_v('3', 'C')]);
    expect(merged.map((Vod v) => v.vodId).toList(), <String>['1', '2', '3']);
  });

  test('下一页重复上一页的作品只保留第一次出现的那条', () {
    final List<Vod> base = <Vod>[_v('1', 'A'), _v('2', 'B'), _v('7', '红色恋人')];
    final List<Vod> merged = mergePageUnique(base, <Vod>[
      _v('7', '红色恋人'),
      _v('8', '新片'),
    ]);
    expect(merged.map((Vod v) => v.vodId).toList(), <String>['1', '2', '7', '8']);
    expect(merged.where((Vod v) => v.vodName == '红色恋人').length, 1);
  });

  test('同一页里自己重复也去掉后一条', () {
    final List<Vod> merged = mergePageUnique(<Vod>[_v('1')], <Vod>[_v('5'), _v('5')]);
    expect(merged.map((Vod v) => v.vodId).toList(), <String>['1', '5']);
  });

  test('vodId 为空的条目无法判定身份，一律保留（宁留勿丢）', () {
    final List<Vod> merged = mergePageUnique(<Vod>[_v('1')], <Vod>[_v(''), _v('')]);
    expect(merged.length, 3);
    expect(merged.map((Vod v) => v.vodId).toList(), <String>['1', '', '']);
  });

  test('空页不改变原列表', () {
    final List<Vod> base = <Vod>[_v('1'), _v('2')];
    expect(mergePageUnique(base, const <Vod>[]), same(base));
  });

  test('重复追加同一页不会让列表变长', () {
    final List<Vod> base = <Vod>[_v('1'), _v('2')];
    final List<Vod> once = mergePageUnique(base, <Vod>[_v('1'), _v('2')]);
    final List<Vod> twice = mergePageUnique(once, <Vod>[_v('1'), _v('2')]);
    expect(once.length, 2);
    expect(twice.length, 2);
  });
}
