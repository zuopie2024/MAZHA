import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/detail/source_line_summary.dart';

/// P5：换源菜单要能回答「这个源有几条线路、现在播的是哪一条」。
///
/// 背景：菜单以前只写站源名 + 站源备注，而播放器顶栏写的是线路名；
/// 同一个站源可能有多条线路（自检线路A / 自检线路B），选完才发现集数对不上。
EpisodeGroup _line(String flag, int episodes, {String? label}) {
  return EpisodeGroup(
    flag: flag,
    label: label,
    episodes: <Episode>[
      for (int i = 0; i < episodes; i++)
        Episode(name: '第${i + 1}集', url: 'https://example.com/$flag/$i.m3u8'),
    ],
  );
}

void main() {
  group('switchLineSummary', () {
    test('单线路：线路数 + 集数 + 备注', () {
      expect(
        switchLineSummary(
          groups: <EpisodeGroup>[_line('线路A', 3)],
          remarks: '自检样本',
        ),
        '1 条线路 · 3 集 · 自检样本',
      );
    });

    test('多线路：线路数按真实分组数，集数取第一条线路', () {
      expect(
        switchLineSummary(
          groups: <EpisodeGroup>[_line('线路A', 3), _line('线路B', 5)],
        ),
        '2 条线路 · 3 集',
      );
    });

    test('标出当前线路时用站源给的显示名，不自造', () {
      expect(
        switchLineSummary(
          groups: <EpisodeGroup>[
            _line('线路A', 3),
            _line('线路B', 5, label: 'B 线路'),
          ],
          currentFlag: '线路B',
        ),
        '2 条线路 · 3 集 · 当前线路 B 线路',
      );
    });

    test('当前线路不在列表里时不硬标（宁可不显示）', () {
      expect(
        switchLineSummary(
          groups: <EpisodeGroup>[_line('线路A', 3)],
          currentFlag: '线路X',
        ),
        '1 条线路 · 3 集',
      );
    });

    test('没有线路时只给备注，绝不编「1 条线路」', () {
      expect(
        switchLineSummary(
          groups: const <EpisodeGroup>[],
          remarks: '更新至HD',
        ),
        '更新至HD',
      );
      expect(switchLineSummary(groups: const <EpisodeGroup>[]), '');
    });

    test('空线路（episodes 为空）不计入线路数', () {
      expect(
        switchLineSummary(
          groups: <EpisodeGroup>[
            _line('空线路', 0),
            _line('线路B', 4),
          ],
        ),
        '1 条线路 · 4 集',
      );
    });
  });
}
