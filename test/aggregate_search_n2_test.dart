import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// P3-2 / N2：前台预算到点 ≠ 站源超时。
///
/// 6 并发的调度器里一个源可能整段时间都在排队，Java 侧 quick 失败还会再试
/// 一次。把排队时长记成「源站连续超时」会让健康度在几轮搜索后把 30 个源砍
/// 到 20 个。这里锁死两条行为：
/// - 我们自己到点（`ForegroundBudget`）→ UI 显示 timeout，健康度只留痕；
/// - 站源真的回「N 秒没有响应」（`SiteTimeout`）→ 照常计超时、保护不变。
void main() {
  TvBoxSite site(String key) => TvBoxSite(
    key: key,
    name: '源$key',
    type: 3,
    api: 'csp_${key}Guard',
    searchable: 1,
  );

  SourceDescriptor desc(String key) =>
      SourceDescriptor(site: site(key), requiresLogin: false);

  Vod vod(String id) => Vod(vodId: id, vodName: '片', vodPic: '');

  group('N2 前台预算与站源超时区分', () {
    test('排队到点只留痕：状态 timeout、健康度不计故障、仍可参与', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      for (var i = 0; i < 2; i++) {
        store.recordSearch('A', HealthOutcome.timeout);
      }
      // 再来一次真正的超时就该降级了；这次用「我的预算到点」代替。
      final never = Completer<List<Vod>>();
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) => never.future,
        health: store,
        perSourceTimeout: const Duration(milliseconds: 20),
        overallBudget: const Duration(seconds: 2),
        logger: (_) {},
      );

      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [desc('A')])
          .lastWhere((s) => s.done);

      final state = session.sources.single;
      expect(state.status, SourceSearchStatus.timeout);
      expect(state.errorType, 'ForegroundBudget');

      final record = store.recordOf('A');
      expect(record.consecutiveTimeouts, 2);
      expect(record.state, isNot(SourceHealthState.unhealthy));
      expect(store.canParticipate('A'), isTrue);
    });

    test('站源真的没有响应：照常计超时并保留降级保护', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async =>
            throw Exception('源站 8 秒没有响应（站点可能已宕机或换域名）'),
        health: store,
        logger: (_) {},
      );

      final session = await coordinator
          .run(keyword: 'x', configVersion: 'v1', sources: [desc('A')])
          .lastWhere((s) => s.done);

      final state = session.sources.single;
      expect(state.status, SourceSearchStatus.timeout);
      expect(state.errorType, 'SiteTimeout');
      expect(store.recordOf('A').consecutiveTimeouts, 1);
    });

    test('连续三次站源超时仍然降级（保护没被削弱）', () async {
      final store = SourceHealthStore(configVersion: 'v1');
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async =>
            throw Exception('源站 8 秒没有响应'),
        health: store,
        logger: (_) {},
      );
      for (var i = 0; i < 3; i++) {
        await coordinator
            .run(keyword: 'x', configVersion: 'v1', sources: [desc('A')])
            .lastWhere((s) => s.done);
      }
      expect(store.recordOf('A').state, SourceHealthState.unhealthy);
      expect(store.canParticipate('A'), isFalse);
    });
  });
}
