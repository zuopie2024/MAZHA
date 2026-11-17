import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 造一个站源；`ext` 里带 `Cloud-drive` 表示需要登录。
TvBoxSite site(String key, {String? ext}) => TvBoxSite(
  key: key,
  name: '源$key',
  type: 3,
  api: 'csp_${key}Guard',
  ext: ext,
  searchable: 1,
);

SourceDescriptor desc(String key, {bool requiresLogin = false}) =>
    SourceDescriptor(site: site(key), requiresLogin: requiresLogin);

/// 质量隔离的源：配置里启用，但不参与普通聚合搜索。
SourceDescriptor isolatedDesc(String key, {String reason = 'E1 异常'}) =>
    SourceDescriptor(site: site(key), requiresLogin: false, isolatedReason: reason);

Vod vod(String id, String name, {String year = '', String remarks = ''}) => Vod(
  vodId: id,
  vodName: name,
  vodPic: '',
  vodRemarks: remarks,
  vodYear: year,
);

AggregateHit hit(String key, Vod v, {String version = ''}) =>
    AggregateHit(site: site(key), vod: v, configVersion: version);

/// 健康度相关的聚合行为（SOURCE-P2-06-2）。
void _healthGroup() {
  group('健康度准入', () {
    test('连续故障被降级的源不参与：标 unhealthy、不发请求、不污染命中', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('B', HealthOutcome.timeout);
      }
      final called = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          called.add(siteKey);
          return [vod('$siteKey-1', '片')];
        },
        health: store,
        logger: (_) {},
      );

      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [desc('A'), desc('B')])
          .lastWhere((s) => s.done);

      expect(called, ['A']);
      expect(session.count(SourceSearchStatus.unhealthy), 1);
      expect(session.count(SourceSearchStatus.hasResults), 1);
      final blocked = session.sources.firstWhere((s) => s.sourceKey == 'B');
      expect(blocked.status, SourceSearchStatus.unhealthy);
      expect(blocked.errorType, contains('consecutive_timeouts'));
      expect(session.statusSummary, contains('1 暂时不可用'));
    });

    test('搜索结果会回写健康度：命中只证明搜索能力，详情验证后才 verified', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async =>
            siteKey == 'A' ? [vod('1', '片')] : <Vod>[],
        health: store,
        logger: (_) {},
      );
      // 两个不同关键词命中：只拿到搜索能力，还不足以宣称站点可用。
      for (final keyword in ['x', 'y']) {
        await coordinator
            .run(keyword: keyword, configVersion: 'v1', sources: [desc('A'), desc('B')])
            .lastWhere((s) => s.done);
      }
      expect(store.recordOf('A').searchVerified, isTrue);
      expect(store.recordOf('A').detailVerified, isFalse);
      expect(store.recordOf('A').state, SourceHealthState.candidate);

      // 详情真的回源成功一次，再有一次命中，才升到 verified。
      store.recordDetail('A', success: true, vodId: '1');
      await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [desc('A')])
          .lastWhere((s) => s.done);
      expect(store.recordOf('A').state, SourceHealthState.verified);
      expect(store.recordOf('B').state, SourceHealthState.candidate);
      expect(store.recordOf('B').consecutiveTimeouts, 0);
    });

    test('BUSY 不写坏健康度', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async =>
            throw Exception('源站忙：上一次请求仍在执行，请稍后重试'),
        health: store,
        logger: (_) {},
      );
      await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [desc('A')])
          .lastWhere((s) => s.done);
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.candidate);
      expect(record.consecutiveFailures, 0);
      expect(record.consecutiveFaults, 0);
    });

    test('排序：健康度高的源先跑（不改变并发与预算）', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      // verified 需要两种能力：两个不同关键词命中 + 一次详情成功。
      store.recordSearch('A', HealthOutcome.hasResults, keyword: 'kw-a');
      store.recordSearch('A', HealthOutcome.hasResults, keyword: 'kw-b');
      store.recordDetail('A', success: true, vodId: 'v1');
      store.recordSearch('A', HealthOutcome.hasResults, keyword: 'kw-a');
      expect(store.recordOf('A').state, SourceHealthState.verified);

      final order = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          order.add(siteKey);
          return <Vod>[];
        },
        concurrency: 1,
        health: store,
        logger: (_) {},
      );
      await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v1',
            sources: [desc('B'), desc('A')],
          )
          .lastWhere((s) => s.done);
      expect(order, ['A', 'B']);
    });
  });
}

void main() {
  _healthGroup();
  group('多源并发搜索', () {
    test('多站同时命中：每条结果带自己的来源身份', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [vod('$siteKey-1', '片$siteKey')],
        concurrency: 4,
        perSourceTimeout: const Duration(seconds: 2),
        overallBudget: const Duration(seconds: 5),
        logger: (_) {},
      );
      final session = await coordinator
          .run(
            keyword: '测试',
            configVersion: 'v1',
            sources: [desc('A'), desc('B'), desc('C')],
          )
          .lastWhere((s) => s.done);

      expect(session.hits.length, 3);
      expect(session.hits.map((h) => h.sourceKey).toSet(), {'A', 'B', 'C'});
      expect(session.count(SourceSearchStatus.hasResults), 3);
      // 结果自身携带来源，不依赖"当前选中源"
      expect(session.hits.first.identity.contains('|'), isTrue);
      expect(session.hits.every((h) => h.configVersion == 'v1'), isTrue);
    });

    test('部分命中：有结果/空结果分别记账', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => siteKey == 'A' ? [vod('1', '片')] : [],
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v', sources: [desc('A'), desc('B')])
          .lastWhere((s) => s.done);

      expect(session.hits.length, 1);
      expect(session.count(SourceSearchStatus.hasResults), 1);
      expect(session.count(SourceSearchStatus.empty), 1);
      expect(session.statusSummary.contains('1 源有结果'), isTrue);
    });

    test('一个站超时不影响其它站', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          if (siteKey == 'slOW') {
            await Future<void>.delayed(const Duration(seconds: 3));
            return [vod('late', '迟到')];
          }
          return [vod('$siteKey-1', '正常')];
        },
        concurrency: 3,
        perSourceTimeout: const Duration(milliseconds: 400),
        overallBudget: const Duration(seconds: 5),
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v', sources: [desc('slOW'), desc('B')])
          .lastWhere((s) => s.done);

      expect(session.hits.map((h) => h.sourceKey), contains('B'));
      expect(session.count(SourceSearchStatus.timeout), 1);
      expect(session.hits.any((h) => h.sourceKey == 'slOW'), isFalse);
    });

    test('一个站抛异常不影响其它站，且记录错误类型', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          if (siteKey == 'Boom') {
            throw StateError('boom');
          }
          return [vod('$siteKey-1', '正常')];
        },
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v', sources: [desc('Boom'), desc('B')])
          .lastWhere((s) => s.done);

      final boom = session.sources.firstWhere((s) => s.sourceKey == 'Boom');
      expect(boom.status, SourceSearchStatus.failed);
      expect(boom.errorType.isNotEmpty, isTrue);
      expect(session.count(SourceSearchStatus.hasResults), 1);
    });

    test('新关键词作废旧会话：旧结果不再进入新会话', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          if (keyword == '旧') {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            return [vod('old', '旧片')];
          }
          return [vod('new', '新片')];
        },
        perSourceTimeout: const Duration(seconds: 2),
        overallBudget: const Duration(seconds: 4),
        logger: (_) {},
      );
      final first = coordinator.run(
        keyword: '旧',
        configVersion: 'v',
        sources: [desc('A')],
      );
      // 立刻换词：第一次会话被取消
      final second = await coordinator
          .run(keyword: '新', configVersion: 'v', sources: [desc('A')])
          .lastWhere((s) => s.done);

      expect(second.keyword, '新');
      expect(second.hits.length, 1);
      expect(second.hits.first.vodId, 'new');
      expect(first.isBroadcast, isFalse);
      await first.drain<void>();
    });

    test('需要登录的源空结果记为 needsAuth，而不是无结果', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [],
        logger: (_) {},
      );
      final session = await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v',
            sources: [desc('Pan', requiresLogin: true), desc('B')],
          )
          .lastWhere((s) => s.done);

      expect(session.count(SourceSearchStatus.needsAuth), 1);
      expect(session.count(SourceSearchStatus.empty), 1);
    });
  });

  group('去重与来源保留', () {
    test('同一部片来自多个站源：合并成一组但保留全部来源', () {
      final groups = groupAggregateHits([
        hit('A', vod('1', '界门之下', year: '2026')),
        hit('B', vod('2', '界门之下', year: '2026')),
        hit('C', vod('3', '界门之下', year: '2026')),
      ]);

      expect(groups.length, 1);
      expect(groups.first.sourceCount, 3);
      expect(groups.first.hits.map((h) => h.sourceKey).toSet(), {
        'A',
        'B',
        'C',
      });
      expect(groups.first.title, '界门之下');
    });

    test('同名不同年份不合并', () {
      final groups = groupAggregateHits([
        hit('A', vod('1', '同名片', year: '2024')),
        hit('B', vod('2', '同名片', year: '2026')),
      ]);

      expect(groups.length, 2);
    });

    test('缺年份不与已知年份合并（保守策略）', () {
      final groups = groupAggregateHits([
        hit('A', vod('1', '同名片', year: '')),
        hit('B', vod('2', '同名片', year: '2026')),
      ]);

      expect(groups.length, 2);
    });

    test('不同站源相同 vodId 不冲突（身份是 sourceKey|vodId）', () {
      final a = hit('A', vod('167204', '界门之下', year: '2026'));
      final b = hit('B', vod('167204', '界门之下', year: '2026'));

      expect(a.identity, isNot(b.identity));
      final groups = groupAggregateHits([a, b]);
      expect(groups.length, 1);
      expect(groups.first.hits.length, 2);
      expect(
        groups.first.hits.map((h) => h.identity).toSet().length,
        2,
      );
    });

    /// P3-1：缺年份时无法确认是否同一部作品，跨站源一律保留独立结果。
    test('缺年份跨站源不合并（不确定就保留）', () {
      final groups = groupAggregateHits([
        hit('A', vod('1', '无年份片')),
        hit('B', vod('2', '无年份片')),
        hit('A', vod('3', '无年份片')),
      ]);

      expect(groups.length, 2, reason: 'A 源两条同源合并，B 源独立保留');
      expect(
        groups.map((g) => g.sourceKeys.toSet()).toList(),
        [{'A'}, {'B'}],
      );
    });

    test('标题归一化处理空白与书名号', () {
      expect(normalizeTitleKey('《 界门 之下 》'), normalizeTitleKey('界门之下'));
    });
  });

  group('订阅版本与详情回源', () {
    test('订阅更新后旧结果被判失效', () {
      final stale = hit('A', vod('1', '片'), version: 'v1');
      expect(isHitStale(stale, 'v2'), isTrue);
      expect(isHitStale(stale, 'v1'), isFalse);
      expect(isHitStale(hit('A', vod('1', '片')), 'v2'), isFalse);
    });

    test('结果 → 详情参数只取自身来源与原始 id', () {
      final a = hit('A', vod('/voddetail/132339.html', '玩偶片'));
      final b = hit('B', vod('167204', '海绵片'));

      final argsA = detailArgsOf(a);
      expect(argsA.siteKey, 'A');
      expect(argsA.vodId, '/voddetail/132339.html');

      final argsB = detailArgsOf(b);
      expect(argsB.siteKey, 'B');
      expect(argsB.vodId, '167204');
      // 两个来源即便片名相同，回源参数也互不覆盖
      expect(argsA.vodId, isNot(argsB.vodId));
    });

    test('返回详情不串源：会话里仍能按来源取回各自结果', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [vod('$siteKey-id', '同名片')],
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v', sources: [desc('A'), desc('B')])
          .lastWhere((s) => s.done);

      expect(session.hitsOf('A').single.sourceKey, 'A');
      expect(session.hitsOf('B').single.sourceKey, 'B');
      expect(session.hitsOf('A').single.vodId, 'A-id');
    });
  });

  group('预算与状态摘要', () {
    test('整体预算到点：未完成的源标超时，已完成结果保留', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          if (siteKey == 'slow') {
            await Future<void>.delayed(const Duration(seconds: 2));
            return [vod('late', '迟到')];
          }
          return [vod('1', '快')];
        },
        concurrency: 2,
        perSourceTimeout: const Duration(seconds: 5),
        overallBudget: const Duration(milliseconds: 500),
        logger: (_) {},
      );
      final session = await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v',
            sources: [desc('fast'), desc('slow')],
          )
          .lastWhere((s) => s.done);

      expect(session.hits.map((h) => h.sourceKey), contains('fast'));
      expect(session.count(SourceSearchStatus.timeout), 1);
    });

    test('状态摘要把未参与、失败、超时分开计数', () {
      const session = SearchSession(
        sessionId: 1,
        keyword: 'x',
        configVersion: 'v',
        sources: [
          SourceSearchState(
            sourceKey: 'A',
            sourceName: '甲',
            status: SourceSearchStatus.hasResults,
            resultCount: 2,
          ),
          SourceSearchState(
            sourceKey: 'B',
            sourceName: '乙',
            status: SourceSearchStatus.timeout,
          ),
          SourceSearchState(
            sourceKey: 'C',
            sourceName: '丙',
            status: SourceSearchStatus.failed,
            errorType: 'StateError',
          ),
          SourceSearchState(
            sourceKey: 'D',
            sourceName: '丁',
            status: SourceSearchStatus.notParticipating,
          ),
          SourceSearchState(
            sourceKey: 'E',
            sourceName: '戊',
            status: SourceSearchStatus.needsAuth,
          ),
        ],
        hits: [],
        done: true,
        elapsedMs: 1200,
      );

      expect(session.count(SourceSearchStatus.notParticipating), 1);
      expect(session.count(SourceSearchStatus.needsAuth), 1);
      expect(session.statusSummary.contains('未参与'), isTrue);
      expect(session.statusSummary.contains('超时'), isTrue);
      expect(session.ranked.length, 1);
    });

    test('汇总行写明计划数、未参与数与预算状态', () async {
      final lines = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [vod('1', '片')],
        logger: lines.add,
      );
      await coordinator
          .run(
            keyword: '界门之下',
            configVersion: 'v',
            sources: [desc('A'), isolatedDesc('B')],
          )
          .lastWhere((s) => s.done);

      final summary = lines.firstWhere((l) => l.contains('AGG summary'));
      // planned = 真正进队列的源；隔离源以 isolated 出现，未参与源以 notpart 出现，
      // 两者都不能悄悄从汇总里消失。
      expect(summary.contains('planned=1'), isTrue);
      expect(summary.contains('isolated=1'), isTrue);
      expect(summary.contains('notpart='), isTrue);
      expect(summary.contains('budget='), isTrue);
      expect(summary.contains('max_dur='), isTrue);
      // 失败归因的全量计数：没有失败时也要有 `kinds=none` 这一格，
      // 否则事后看日志无法区分「没跑」和「跑了但全成功」。
      expect(summary.contains('kinds='), isTrue);
    });

    test('失败归因计数把 class-missing 之外的类型也算进去', () async {
      final lines = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          if (siteKey == 'A') {
            throw Exception(
              'IllegalStateException: 站点「A」的 spider 加载失败：'
              "Didn't find class \"com.github.catvod.spider.csp_X\" on path: "
              'DexPathList[[zip file "/data/user/0/com.m3catvod/files/catvod/x.jar"]]',
            );
          }
          throw StateError('boom');
        },
        logger: lines.add,
      );
      await coordinator
          .run(
            keyword: 'kw',
            configVersion: 'v',
            sources: [desc('A'), desc('B')],
          )
          .lastWhere((s) => s.done);

      final summary = lines.firstWhere((l) => l.contains('AGG summary'));
      expect(summary.contains('spider-class-missing:1'), isTrue);
      expect(summary.contains('spider-runtime-failed:1'), isTrue);
    });

    test('日志不含敏感信息：只打来源、关键词与计数', () async {
      final lines = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [vod('1', '片')],
        logger: lines.add,
      );
      await coordinator
          .run(
            keyword: '界门之下',
            configVersion: 'v',
            sources: [desc('A')],
          )
          .lastWhere((s) => s.done);

      expect(lines, isNotEmpty);
      expect(lines.any((l) => l.contains('AGG search')), isTrue);
      expect(lines.any((l) => l.contains('AGG summary')), isTrue);
      for (final line in lines) {
        final lower = line.toLowerCase();
        expect(lower.contains('cookie'), isFalse);
        expect(lower.contains('token'), isFalse);
        expect(lower.contains('password'), isFalse);
        expect(lower.contains('stoken'), isFalse);
      }
    });
  });

  group('异常隔离（SOURCE-P2-05-R2）', () {
    test('同源 abandoned 的 busy 错误映射成 busy，不是 empty/failed', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          if (siteKey == 'A') {
            throw StateError('源站忙：上一次请求仍在执行，请稍后重试');
          }
          return <Vod>[];
        },
        concurrency: 2,
        perSourceTimeout: const Duration(seconds: 2),
        overallBudget: const Duration(seconds: 5),
        logger: (_) {},
      );
      final session = await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v',
            sources: [desc('A'), desc('B')],
          )
          .lastWhere((s) => s.done);

      final a = session.sources.firstWhere((s) => s.sourceKey == 'A');
      final b = session.sources.firstWhere((s) => s.sourceKey == 'B');
      expect(a.status, SourceSearchStatus.busy);
      expect(a.errorType, 'SourceBusy');
      expect(b.status, SourceSearchStatus.empty);
      expect(session.statusSummary.contains('源忙'), isTrue);
    });

    test('质量隔离源不参与搜索、不发请求，状态为 qualityIsolated', () async {
      final called = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          called.add(siteKey);
          return [vod('$siteKey-1', '片')];
        },
        concurrency: 4,
        perSourceTimeout: const Duration(seconds: 2),
        overallBudget: const Duration(seconds: 5),
        logger: (_) {},
      );
      final session = await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v',
            sources: [
              desc('A'),
              isolatedDesc('新6V'),
              isolatedDesc('AiDj'),
            ],
          )
          .lastWhere((s) => s.done);

      expect(called, ['A']);
      expect(session.count(SourceSearchStatus.qualityIsolated), 2);
      expect(session.count(SourceSearchStatus.empty), 0);
      expect(session.count(SourceSearchStatus.failed), 0);
      expect(session.hits.length, 1);
      expect(session.statusSummary.contains('质量隔离'), isTrue);
    });

    test('全部源都被隔离时不报错，也没有命中', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [vod('1', '片')],
        logger: (_) {},
      );
      final session = await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v',
            sources: [isolatedDesc('新6V'), isolatedDesc('AiDj')],
          )
          .lastWhere((s) => s.done);

      expect(session.hits, isEmpty);
      expect(session.done, isTrue);
      expect(session.count(SourceSearchStatus.qualityIsolated), 2);
      expect(session.count(SourceSearchStatus.searching), 0);
    });

    test('15 秒整体预算到点后会话结束，慢源不再拖住 UI', () async {
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) {
          if (siteKey == 'slow') {
            return Future<List<Vod>>.delayed(
              const Duration(seconds: 30),
              () => [vod('1', '慢片')],
            );
          }
          return Future<List<Vod>>.value([vod('2', '快片')]);
        },
        concurrency: 4,
        perSourceTimeout: const Duration(seconds: 20),
        overallBudget: const Duration(seconds: 1),
        logger: (_) {},
      );
      final watch = Stopwatch()..start();
      final session = await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v',
            sources: [desc('slow'), desc('fast')],
          )
          .lastWhere((s) => s.done);
      watch.stop();

      expect(watch.elapsed.inMilliseconds < 5000, isTrue);
      expect(session.count(SourceSearchStatus.timeout), 1);
      expect(session.count(SourceSearchStatus.hasResults), 1);
    });
  });
}
