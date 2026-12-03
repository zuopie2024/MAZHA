/// SOURCE-P2-06-2.1：假 Spider + 可注入时钟的端到端测试。
///
/// 这里验证的是**协调器真的按健康度做事**，而不是"Store 里的字段变了"：
/// 每个用例都走真实 `AggregateSearchCoordinator.run(...)`，只是把
/// 站源调用换成可编排的替身、把时钟换成一次赋值。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 可编排的假 Spider：按 siteKey 决定这次调用是命中、空、超时、异常还是网络错误。
class FakeSpider {
  FakeSpider(this.behaviour);

  /// siteKey → 本次行为。
  final Map<String, Future<List<Vod>> Function()> behaviour;

  /// 每个站源被调用的次数（用来证明"降级后真的不发请求"）。
  final Map<String, int> calls = <String, int>{};

  Future<List<Vod>> search(String siteKey, String keyword) {
    calls[siteKey] = (calls[siteKey] ?? 0) + 1;
    return behaviour[siteKey]!();
  }
}

Vod _vod(String id, String name) => Vod(
  vodId: id,
  vodName: name,
  vodPic: '',
  vodRemarks: '',
  vodYear: '2026',
);

SourceDescriptor _desc(String key, {int type = 3, bool requiresLogin = false}) {
  return SourceDescriptor(
    site: TvBoxSite(
      key: key,
      name: key,
      type: type,
      api: 'csp_$key',
      ext: requiresLogin ? '{"Cloud-drive":"1"}' : null,
      searchable: 1,
      quickSearch: 0,
      filterable: 0,
      playerType: 0,
    ),
    requiresLogin: requiresLogin,
  );
}

void main() {
  /// 固定时间轴：模拟"现在"，可以由用例推进。
  late DateTime now;

  setUp(() => now = DateTime.utc(2026, 11, 10, 12));

  AggregateSearchCoordinator makeCoordinator(
    SourceHealthStore store,
    FakeSpider spider, {
    Duration perSource = const Duration(milliseconds: 60),
  }) {
    return AggregateSearchCoordinator(
      search: spider.search,
      health: store,
      perSourceTimeout: perSource,
      overallBudget: const Duration(seconds: 2),
      clock: () => now,
      logger: (_) {},
    );
  }

  Future<SearchSession> runOnce(
    AggregateSearchCoordinator coordinator,
    SourceHealthStore store, {
    String keyword = '飞虎',
    String version = 'fp2:v1',
    List<SourceDescriptor>? sources,
  }) {
    final list = sources ?? [_desc('A')];
    return coordinator
        .run(keyword: keyword, configVersion: version, sources: list)
        .lastWhere((s) => s.done);
  }

  group('降级与恢复（端到端）', () {
    test('1) 连续 3 次 TIMEOUT → unhealthy，且第 4 次不再发请求', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      // 站源自己超时（不是前台预算到点）。前台预算到点只能证明这一轮没等到，
      // 会被记成 unknown（见 aggregate_search_coordinator.dart 的 P3-2/N2 规则），
      // 本用例要验的是「站点连续坏三次会被降级」，所以必须抛真实的 SiteTimeout。
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(
          Exception('站点 8s 内没有响应（SiteTimeout）'),
        ),
      });
      final coordinator = makeCoordinator(store, spider);

      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(minutes: 1));
        final session = await runOnce(coordinator, store);
        expect(
          session.sources.single.status,
          anyOf(SourceSearchStatus.timeout, SourceSearchStatus.searching),
        );
      }
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);

      final callsBefore = spider.calls['A']!;
      now = now.add(const Duration(minutes: 1));
      final blocked = await runOnce(coordinator, store);
      expect(spider.calls['A'], callsBefore, reason: '降级后不得再打扰站点');
      expect(blocked.sources.single.status, SourceSearchStatus.unhealthy);
      expect(blocked.statusSummary, contains('1 暂时不可用'));
    });

    test('2) 连续 3 次执行异常 → unhealthy', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(StateError('spider boom')),
      });
      final coordinator = makeCoordinator(store, spider);

      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);
      expect(store.recordOf('A').lastChangeReason, 'consecutive_failures(3)');
    });

    test('3) TIMEOUT 与 FAILED 交替累计 3 次 → unhealthy', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      var round = 0;
      final spider = FakeSpider({
        'A': () {
          round += 1;
          if (round.isEven) {
            return Future<List<Vod>>.error(StateError('boom'));
          }
          return Future<List<Vod>>.error(
            Exception('站点 8s 内没有响应（SiteTimeout）'),
          );
        },
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.consecutiveFaults, 3);
      expect(record.lastChangeReason, 'consecutive_faults(3)');
    });

    test('4) EMPTY 不触发降级', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({'A': () async => <Vod>[]});
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 5; i++) {
        final session = await runOnce(coordinator, store);
        expect(session.sources.single.status, SourceSearchStatus.empty);
      }
      expect(store.recordOf('A').state, SourceHealthState.candidate);
      expect(store.recordOf('A').consecutiveFaults, 0);
    });

    test('5) BUSY 不触发降级，也不算命中', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(
          Exception('源站忙：上一次请求仍在执行，请稍后重试'),
        ),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 4; i++) {
        final session = await runOnce(coordinator, store);
        expect(session.sources.single.status, SourceSearchStatus.busy);
      }
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.candidate);
      expect(record.searchSuccessCount, 0);
      expect(record.consecutiveFaults, 0);
    });

    test('6) NETWORK_ERROR 计入真实故障并单独记账', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(
          Exception('SocketException: Connection refused'),
        ),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        final session = await runOnce(coordinator, store);
        expect(session.sources.single.status, SourceSearchStatus.networkError);
      }
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.networkErrorCount, 3);
      expect(record.lastChangeReason, 'consecutive_network_errors(3)');
    });

    test('7) JS 源的空结果记为 UNKNOWN，不冒充 EMPTY', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({'A': () async => <Vod>[]});
      final coordinator = makeCoordinator(store, spider);
      final session = await runOnce(
        coordinator,
        store,
        sources: [_desc('A', type: 4)],
      );
      expect(session.sources.single.status, SourceSearchStatus.unknown);
      final record = store.recordOf('A');
      expect(record.unknownCount, 1);
      expect(record.lastEmptyAt, isNull);
      expect(record.consecutiveFaults, 0);
    });

    test('8) NEEDS_AUTH 进入认证态且仍然参与搜索', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({'A': () async => <Vod>[]});
      final coordinator = makeCoordinator(store, spider);
      final session = await runOnce(
        coordinator,
        store,
        sources: [_desc('A', requiresLogin: true)],
      );
      expect(session.sources.single.status, SourceSearchStatus.needsAuth);
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.authRequired);
      expect(store.canParticipate('A'), isTrue);
    });

    test('9) 未满 30 分钟的成功不能解除隔离', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      var healthy = false;
      final spider = FakeSpider({
        'A': () => healthy
            ? Future.value([_vod('1', '飞虎')])
            : Future<List<Vod>>.error(StateError('boom')),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);

      // 10 分钟后"站点恢复"，但半开窗口（30 分钟）没到，仍不放行。
      healthy = true;
      now = now.add(const Duration(minutes: 10));
      final session = await runOnce(coordinator, store);
      expect(session.sources.single.status, SourceSearchStatus.unhealthy);
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);
      expect(store.canParticipateAt('A', now: now), isFalse);
    });

    test('10) 满 30 分钟后的一次成功只进半开 candidate', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      var healthy = false;
      final spider = FakeSpider({
        'A': () => healthy
            ? Future.value([_vod('1', '飞虎')])
            : Future<List<Vod>>.error(StateError('boom')),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }

      healthy = true;
      now = now.add(const Duration(minutes: 31));
      final session = await runOnce(coordinator, store);
      expect(session.sources.single.status, SourceSearchStatus.hasResults);
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.candidate);
      expect(record.lastChangeReason, 'half_open_success');
    });

    test('11) 半开成功后仍需能力证据才逐级恢复 verified', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      var healthy = false;
      final spider = FakeSpider({
        'A': () => healthy
            ? Future.value([_vod('1', '飞虎')])
            : Future<List<Vod>>.error(StateError('boom')),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }
      healthy = true;
      now = now.add(const Duration(minutes: 31));
      await runOnce(coordinator, store, keyword: '飞虎');

      // 详情能力由 providers 接线，这里直接模拟详情回源成功。
      store.recordDetail('A', success: true, vodId: '1', now: now);
      await runOnce(coordinator, store, keyword: '奥德赛');
      expect(store.recordOf('A').state, SourceHealthState.verified);
    });

    test('12) 半开再次失败 → 继续保持不健康并重置 30 分钟计时', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(StateError('boom')),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }
      now = now.add(const Duration(minutes: 31));
      await runOnce(coordinator, store);
      final record = store.recordOf('A');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.unhealthySince, now);
      expect(
        store.canHalfOpen(
          'A',
          now: now.add(const Duration(minutes: 10)),
        ),
        isFalse,
      );
    });

    test('13) 人工隔离优先：自动恢复不解除人工隔离', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      store.isolateManually('A', '人工观察');
      final spider = FakeSpider({'A': () async => [_vod('1', '飞虎')]});
      final coordinator = makeCoordinator(store, spider);

      now = now.add(const Duration(days: 3));
      final session = await runOnce(coordinator, store);
      expect(session.sources.single.status, SourceSearchStatus.unhealthy);
      expect(store.recordOf('A').manualIsolated, isTrue);
      expect(store.canParticipate('A'), isFalse);
      expect(spider.calls['A'], isNull);
    });

    test('14) 配置指纹变化：自动健康重置、人工隔离保留', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(StateError('boom')),
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store);
      }
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);
      store.isolateManually('B', '人工');

      store.bindConfigVersion('fp2:v2', now: now);
      expect(store.recordOf('A').state, SourceHealthState.candidate);
      expect(store.recordOf('A').consecutiveFaults, 0);
      expect(store.recordOf('B').manualIsolated, isTrue);
    });

    test('15) 不同 siteKey 的健康记录互不影响', () async {
      final store = SourceHealthStore(configVersion: 'fp2:v1');
      final spider = FakeSpider({
        'A': () => Future<List<Vod>>.error(StateError('boom')),
        'B': () async => [_vod('2', '飞虎')],
      });
      final coordinator = makeCoordinator(store, spider);
      for (var i = 0; i < 3; i++) {
        await runOnce(coordinator, store, sources: [_desc('A'), _desc('B')]);
      }
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);
      expect(store.recordOf('B').state, SourceHealthState.candidate);
      expect(store.recordOf('B').consecutiveFaults, 0);
      expect(store.canParticipate('B'), isTrue);
    });
  });
}
