// C4 纯逻辑单测：线路择优。
//
// 验证点：排序可解释、Range/时延/失败计入分数、用户手动选择优先、
// 失败到上限后不再自动选它、同分保持站源原顺序。
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/line_ranker.dart';

LineCandidate line(
  String flag, {
  int episodes = 24,
  bool media = true,
  bool? range,
  int? latency,
  int failures = 0,
  bool headers = false,
  DateTime? lastSuccessAt,
}) =>
    LineCandidate(
      flag: flag,
      name: flag,
      episodeCount: episodes,
      hasMediaHint: media,
      supportsRange: range,
      latencyMs: latency,
      failureCount: failures,
      requiresHeaders: headers,
      lastSuccessAt: lastSuccessAt,
    );

void main() {
  const LineRanker ranker = LineRanker();

  test('支持 Range + 低时延 + 有集 的线路排第一', () {
    final List<RankedLine> ranked = ranker.rank(<LineCandidate>[
      line('slow', range: false, latency: 2000),
      line('good', range: true, latency: 120),
      line('unknown'),
    ]);
    expect(ranked.first.flag, 'good');
    expect(ranked.first.score, greaterThan(ranked[1].score));
  });

  test('每个分数都有可读理由，且不含编造的维度', () {
    final RankedLine ranked = ranker
        .rank(<LineCandidate>[line('a', range: true, latency: 120)]).first;
    expect(ranked.explain, contains('a'));
    expect(ranked.explain, contains('支持 Range'));
    expect(ranked.reasons.length, greaterThanOrEqualTo(3));
    // 未探测的维度只能说「未探测」，不能当成不支持。
    final RankedLine unknown =
        ranker.rank(<LineCandidate>[line('b')]).first;
    expect(unknown.explain, contains('Range 未探测'));
  });

  test('用户手动选过的线路置顶，即使它参数更差', () {
    final List<RankedLine> ranked = ranker.rank(
      <LineCandidate>[
        line('auto', range: true, latency: 100),
        line('user', range: false, latency: 3000, headers: true),
      ],
      manualFlag: 'user',
    );
    expect(ranked.first.flag, 'user');
    expect(ranked.first.explain, contains('用户手动选择'));
  });

  test('失败次数计入分数，到上限后不再自动可选', () {
    final LineCandidate failed = line('bad', failures: 2);
    expect(ranker.autoSelectable(failed), isFalse);
    expect(ranker.autoSelectable(line('ok')), isTrue);
    final RankedLine ranked = ranker.rank(<LineCandidate>[failed]).first;
    expect(ranked.explain, contains('已失败 2 次'));
  });

  test('pickNext 跳过当前线路与失败的线路', () {
    final RankedLine? next = ranker.pickNext(
      <LineCandidate>[
        line('current', range: true, latency: 100),
        line('dead', failures: 2),
        line('next'),
      ],
      currentFlag: 'current',
    );
    expect(next, isNotNull);
    expect(next!.flag, 'next');
  });

  test('pickNext 在用户手动锁定后只认用户那条', () {
    final RankedLine? next = ranker.pickNext(
      <LineCandidate>[line('a'), line('b'), line('manual')],
      currentFlag: 'a',
      manualFlag: 'manual',
    );
    expect(next?.flag, 'manual');
    // 当前就是用户手动选的线路 → 没有可自动切换的目标。
    final RankedLine? none = ranker.pickNext(
      <LineCandidate>[line('a'), line('b')],
      currentFlag: 'a',
      manualFlag: 'a',
    );
    expect(none, isNull);
  });

  test('同分保持站源原始顺序（不引入无依据的抖动）', () {
    final List<RankedLine> ranked = ranker.rank(<LineCandidate>[
      line('first'),
      line('second'),
      line('third'),
    ]);
    expect(
      ranked.map((RankedLine r) => r.flag).toList(),
      <String>['first', 'second', 'third'],
    );
  });

  test('最近成功过加分，过期成功只陈述事实不加分', () {
    final DateTime now = DateTime(2026, 11, 19, 12);
    final RankedLine fresh = ranker
        .rank(
          <LineCandidate>[
            line('fresh', lastSuccessAt: now.subtract(const Duration(minutes: 5))),
          ],
          now: now,
        )
        .first;
    expect(fresh.explain, contains('最近成功过'));
    final RankedLine stale = ranker
        .rank(
          <LineCandidate>[
            line('stale', lastSuccessAt: now.subtract(const Duration(hours: 3))),
          ],
          now: now,
        )
        .first;
    expect(stale.explain, contains('上次成功已过去'));
    expect(stale.explain, isNot(contains('最近成功过')));
    expect(fresh.score, greaterThan(stale.score));
  });

  test('空选集与非媒体地址都被扣分并说明原因', () {
    final RankedLine empty = ranker
        .rank(<LineCandidate>[line('empty', episodes: 0, media: false)]).first;
    expect(empty.explain, contains('选集为空'));
    expect(empty.explain, contains('不是媒体地址'));
    expect(empty.score, lessThan(0));
  });
}
