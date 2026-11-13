import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

TvBoxSite _site(String key) => TvBoxSite(
  key: key,
  name: '源$key',
  type: 3,
  api: 'csp_${key}Guard',
  searchable: 1,
);

SourceDescriptor _desc(String key) => SourceDescriptor(site: _site(key), requiresLogin: false);

Vod _vod(String id, String name) =>
    Vod(vodId: id, vodName: name, vodPic: '', vodRemarks: '', vodYear: '');

/// 让某个源进入「已降级且冷却到期」状态，模拟一次长间隔后的恢复窗口。
void _makeHalfOpen(SourceHealthStore store, String key) {
  for (var i = 0; i < 3; i++) {
    store.recordSearch(key, HealthOutcome.timeout);
  }
  store.recordOf(key).unhealthySince = DateTime.now().subtract(
    kHealthHalfOpenAfter + const Duration(minutes: 1),
  );
}

void main() {
  group('半开探测（P6-E-R1）', () {
    test('冷却未到期：不参与且不算 half-open', () {
      final store = SourceHealthStore(configVersion: 'v1');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('B', HealthOutcome.timeout);
      }
      expect(store.recordOf('B').state, SourceHealthState.unhealthy);
      expect(store.isHalfOpenAt('B'), isFalse);
      expect(store.canParticipateAt('B'), isFalse);
    });

    test('冷却到期：half-open 且可以参与一次', () {
      final store = SourceHealthStore(configVersion: 'v1');
      _makeHalfOpen(store, 'B');
      expect(store.isHalfOpenAt('B'), isTrue);
      expect(store.canParticipateAt('B'), isTrue);
    });

    test('探额互斥：2 分钟内只放一个探测', () {
      final store = SourceHealthStore(configVersion: 'v1');
      _makeHalfOpen(store, 'B');
      expect(store.claimHalfOpenProbe('B'), isTrue);
      expect(store.claimHalfOpenProbe('B'), isFalse);
    });

    test('超过探测间隔后可以再领一次', () {
      final store = SourceHealthStore(configVersion: 'v1');
      _makeHalfOpen(store, 'B');
      expect(store.claimHalfOpenProbe('B'), isTrue);
      store.recordOf('B').halfOpenProbeAt = DateTime.now().subtract(
        kHealthHalfOpenProbeInterval + const Duration(seconds: 1),
      );
      expect(store.claimHalfOpenProbe('B'), isTrue);
    });

    test('健康源不会进入 half-open', () {
      final store = SourceHealthStore(configVersion: 'v1');
      store.recordSearch('A', HealthOutcome.hasResults);
      expect(store.isHalfOpenAt('A'), isFalse);
      expect(store.claimHalfOpenProbe('A'), isFalse);
    });

    test('并发会话不会重复探测同一 half-open 源', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      _makeHalfOpen(store, 'B');
      final called = <String>[];

      AggregateSearchCoordinator build() => AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          called.add(siteKey);
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return [_vod('$siteKey-1', '作品')];
        },
        health: store,
        logger: (_) {},
      );

      final reports = await Future.wait([
        build()
            .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
            .lastWhere((s) => s.done),
        build()
            .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
            .lastWhere((s) => s.done),
      ]);

      expect(called.length, 1, reason: '两个并发会话只能有一个真正请求该源');
      final blocked = reports.expand((r) => r.sources).where(
        (s) => s.status == SourceSearchStatus.unhealthy,
      );
      expect(blocked, isNotEmpty, reason: '未领到名额的会话要把状态照实标成 unhealthy');
      expect(blocked.first.errorType, isNotEmpty);
    });

    test('探测成功后恢复参与', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      _makeHalfOpen(store, 'B');
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [_vod('$siteKey-1', '作品')],
        health: store,
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(session.count(SourceSearchStatus.hasResults), 1);
      expect(store.canParticipateAt('B'), isTrue);
    });

    test('探测仍失败会重新隔离', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      _makeHalfOpen(store, 'B');
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => throw Exception('boom'),
        health: store,
        logger: (_) {},
      );
      await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(store.recordOf('B').state, SourceHealthState.unhealthy);
      expect(store.isHalfOpenAt('B'), isFalse, reason: '重新隔离后重新计时');
    });

    test('展示与准入一致：被拦的源状态为 unhealthy 且带原因', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('B', HealthOutcome.timeout);
      }
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async => [_vod('$siteKey-1', '作品')],
        health: store,
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('A'), _desc('B')])
          .lastWhere((s) => s.done);
      final b = session.sources.firstWhere((s) => s.sourceKey == 'B');
      expect(b.status, SourceSearchStatus.unhealthy);
      expect(b.errorType, isNotEmpty);
      expect(session.count(SourceSearchStatus.hasResults), 1);
    });
  });

  group('SourceBusy 一次性重试（P6-E-R1）', () {
    test('首次忙、重试成功', () async {
      var calls = 0;
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls++;
          if (calls == 1) throw Exception('源站忙，请稍后再试');
          return [_vod('B-1', '作品')];
        },
        busyRetryBackoff: const Duration(milliseconds: 10),
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(calls, 2);
      expect(session.count(SourceSearchStatus.hasResults), 1);
    });

    test('两次都忙：只重试一次并记 busy', () async {
      var calls = 0;
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls++;
          throw Exception('源站忙');
        },
        busyRetryBackoff: const Duration(milliseconds: 10),
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(calls, 2);
      expect(session.count(SourceSearchStatus.busy), 1);
    });

    test('非忙异常不重试', () async {
      var calls = 0;
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls++;
          throw StateError('parse failed');
        },
        busyRetryBackoff: const Duration(milliseconds: 10),
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(calls, 1);
      expect(session.count(SourceSearchStatus.failed), 1);
    });

    test('超时不重试', () async {
      var calls = 0;
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return const <Vod>[];
        },
        perSourceTimeout: const Duration(milliseconds: 50),
        busyRetryBackoff: const Duration(milliseconds: 10),
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(calls, 1);
      expect(session.count(SourceSearchStatus.timeout), 1);
    });

    test('退避会越过整体预算时直接放弃', () async {
      var calls = 0;
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls++;
          throw Exception('源站忙');
        },
        overallBudget: const Duration(milliseconds: 300),
        busyRetryBackoff: const Duration(seconds: 5),
        logger: (_) {},
      );
      await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')])
          .lastWhere((s) => s.done);
      expect(calls, 1);
    });

    test('会话取消后不再重试', () async {
      var calls = 0;
      late AggregateSearchCoordinator coordinator;
      coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls++;
          if (calls == 1) {
            coordinator.cancel();
            throw Exception('源站忙');
          }
          return [_vod('B-1', '作品')];
        },
        busyRetryBackoff: const Duration(milliseconds: 10),
        logger: (_) {},
      );
      final stream = coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [_desc('B')]);
      await stream.drain<void>().catchError((Object _) {});
      expect(calls, 1);
    });

    test('并发上限不为重试破例', () async {
      var inFlight = 0;
      var peak = 0;
      final coordinator = AggregateSearchCoordinator(
        concurrency: 1,
        search: (siteKey, keyword) async {
          inFlight++;
          peak = inFlight > peak ? inFlight : peak;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          inFlight--;
          throw Exception('源站忙');
        },
        busyRetryBackoff: const Duration(milliseconds: 10),
        logger: (_) {},
      );
      await coordinator
          .run(
            keyword: 'x',
            configVersion: 'v1',
            sources: [_desc('A'), _desc('B'), _desc('C')],
          )
          .lastWhere((s) => s.done);
      expect(peak, 1);
    });
  });
}
