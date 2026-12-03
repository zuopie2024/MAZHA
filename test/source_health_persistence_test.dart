/// SOURCE-P2-06-2.2：健康度持久化与生命周期治理。
///
/// 这些用例锁死四件事：
/// 1. 自动健康度跨重启不丢（含 unhealthy 与 24 h 半开窗口）；
/// 2. 人工隔离是"人的决定"，重启、配置变化、自动恢复都解不开；
/// 3. 数据坏了/写失败了只能降级，不能让已知的 unhealthy 变回健康；
/// 4. 记录有清理策略，不会无限增长。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/health_persistence.dart';
import 'package:m3_catvod/catvod/source_health.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

const String _fp1 = 'fp2:aaaa.1111';
const String _fp2 = 'fp2:bbbb.2222';

DateTime base = DateTime.utc(2026, 11, 10, 12);

SourceHealthStore _store(
  MemoryHealthPersistence disk, {
  String fingerprint = _fp1,
  DateTime? now,
}) {
  return SourceHealthStore(
    configVersion: fingerprint,
    persistence: disk,
    clock: () => now ?? base,
    logger: (_) {},
  );
}

Vod _vod(String id) => Vod(vodId: id, vodName: '片$id', vodPic: '', vodRemarks: '');

SourceDescriptor _desc(String key) => SourceDescriptor(
  site: TvBoxSite(
    key: key,
    name: key,
    type: 3,
    api: 'csp_$key',
    ext: null,
    searchable: 1,
    quickSearch: 0,
    filterable: 0,
    playerType: 0,
  ),
  requiresLogin: false,
);

void main() {
  setUp(() => base = DateTime.utc(2026, 11, 10, 12));

  group('自动健康度跨重启恢复', () {
    test('1) 同一指纹重启：计数、能力标记、状态原样回来', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      first.recordSearch('视界', HealthOutcome.hasResults, now: base, keyword: 'a');
      first.recordSearch('视界', HealthOutcome.hasResults, now: base, keyword: 'b');
      first.recordDetail('视界', success: true, vodId: '9', now: base);
      first.recordSearch('视界', HealthOutcome.hasResults, now: base, keyword: 'a');
      expect(first.recordOf('视界').state, SourceHealthState.verified);
      await first.flush();

      final second = _store(disk);
      await second.restore();
      final record = second.recordOf('视界');
      expect(record.state, SourceHealthState.verified);
      expect(record.searchVerified, isTrue);
      expect(record.detailVerified, isTrue);
      expect(record.searchSuccessCount, 3);
      expect(record.searchHitKeywords, {'a', 'b'});
      expect(second.lastRestoreReason, 'restored');
    });

    test('2) unhealthy 重启后仍然不健康', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      final second = _store(disk);
      await second.restore();
      final record = second.recordOf('Dm84');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.consecutiveFaults, 3);
      expect(record.unhealthySince!.isAtSameMomentAs(base), isTrue);
    });

    test('3) 冷却未满 30 分钟就重启：仍不放行', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      final later = base.add(const Duration(minutes: 10));
      final second = _store(disk, now: later);
      await second.restore();
      expect(second.canParticipateAt('Dm84', now: later), isFalse);
      expect(second.canHalfOpen('Dm84', now: later), isFalse);
    });

    test('4) 满 24 h 重启：允许半开试探', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      final later = base.add(const Duration(hours: 25));
      final second = _store(disk, now: later);
      await second.restore();
      expect(second.canHalfOpen('Dm84', now: later), isTrue);
      expect(second.canParticipateAt('Dm84', now: later), isTrue);
    });

    test('5) 半开成功后重启：状态是 candidate，不是 verified', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      final probeAt = base.add(const Duration(hours: 25));
      first.recordSearch('Dm84', HealthOutcome.hasResults, now: probeAt);
      expect(first.recordOf('Dm84').state, SourceHealthState.candidate);
      await first.flush();

      final second = _store(disk, now: probeAt.add(const Duration(hours: 1)));
      await second.restore();
      expect(second.recordOf('Dm84').state, SourceHealthState.candidate);
      expect(second.recordOf('Dm84').unhealthySince, isNull);
    });

    test('6) 半开失败后重启：仍不健康，且 30 分钟从失败时刻重算', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      final probeAt = base.add(const Duration(hours: 25));
      first.recordSearch('Dm84', HealthOutcome.failed, now: probeAt);
      expect(first.recordOf('Dm84').unhealthySince, probeAt);
      await first.flush();

      final second = _store(disk, now: probeAt.add(const Duration(minutes: 10)));
      await second.restore();
      expect(second.recordOf('Dm84').state, SourceHealthState.unhealthy);
      expect(
        second.canHalfOpen(
          'Dm84',
          now: probeAt.add(const Duration(minutes: 10)),
        ),
        isFalse,
      );
      expect(
        second.canHalfOpen(
          'Dm84',
          now: probeAt.add(const Duration(minutes: 31)),
        ),
        isTrue,
      );
    });
  });

  group('人工隔离的生命周期', () {
    test('7) 人工隔离跨重启保留（原因/时间/来源都不丢）', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      first.isolateManually('AiDj', '人工观察', now: base);
      await first.flush();

      final second = _store(disk);
      await second.restore();
      final record = second.recordOf('AiDj');
      expect(record.manualIsolated, isTrue);
      expect(record.manualReason, '人工观察');
      expect(record.manualIsolatedAt!.isAtSameMomentAs(base), isTrue);
      expect(record.manualSource, 'operator');
      expect(second.canParticipate('AiDj'), isFalse);
      expect(second.restoredManualCount, 1);
    });

    test('8) 自动恢复不会解除人工隔离', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      first.isolateManually('AiDj', '人工观察', now: base);
      for (var i = 0; i < 5; i++) {
        first.recordSearch('AiDj', HealthOutcome.hasResults, now: base, keyword: 'k$i');
      }
      await first.flush();

      final second = _store(disk);
      await second.restore();
      expect(second.recordOf('AiDj').manualIsolated, isTrue);
      expect(second.canParticipate('AiDj'), isFalse);
      expect(second.recordOf('AiDj').state, isNot(SourceHealthState.verified));
    });

    test('9) 解除人工隔离后，记录回到 candidate 并落盘', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      first.isolateManually('AiDj', '人工观察', now: base);
      first.releaseManualIsolation('AiDj', now: base.add(const Duration(minutes: 1)));
      await first.flush();

      final second = _store(disk);
      await second.restore();
      expect(second.recordOf('AiDj').manualIsolated, isFalse);
      expect(second.recordOf('AiDj').manualReason, isNull);
      expect(second.restoredManualCount, 0);
    });
  });

  group('配置指纹绑定', () {
    test('10) 指纹变化：自动段整段丢弃，人工段保留', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      first.recordSearch('视界', HealthOutcome.hasResults, now: base, keyword: 'a');
      first.recordSearch('视界', HealthOutcome.hasResults, now: base, keyword: 'b');
      first.isolateManually('AiDj', '人工观察', now: base);
      await first.flush();

      final second = _store(disk, fingerprint: _fp2);
      await second.restore();
      expect(second.recordOf('视界').searchSuccessCount, 0);
      expect(second.recordOf('视界').searchHitKeywords, isEmpty);
      expect(second.lastRestoreReason, 'fingerprint_changed');
      expect(second.droppedAutoCount, greaterThan(0));
      expect(second.recordOf('AiDj').manualIsolated, isTrue);
    });

    test('11) 旧格式指纹（非 fp2:）不恢复自动健康度', () async {
      final disk = MemoryHealthPersistence();
      disk.payload = jsonEncode({
        'v': 1,
        'fingerprint': '3f2d72b0.c22a73a8',
        'auto': {
          '视界': {'st': 'verified', 'sv': true, 'dv': true, 'soc': 9},
        },
        'manual': {
          'AiDj': {'r': '人工', 'at': base.millisecondsSinceEpoch, 'src': 'operator'},
        },
      });
      final store = _store(disk, fingerprint: _fp1);
      await store.restore();
      expect(store.recordOf('视界').searchSuccessCount, 0);
      expect(store.recordOf('视界').state, SourceHealthState.candidate);
      expect(store.recordOf('AiDj').manualIsolated, isTrue);
    });

    test('12) 不同 siteKey 绝不串用记录', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('视界', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      final second = _store(disk);
      await second.restore();
      expect(second.recordOf('视界').state, SourceHealthState.unhealthy);
      expect(second.recordOf('玩偶').state, SourceHealthState.candidate);
      expect(second.recordOf('玩偶').consecutiveTimeouts, 0);
      expect(second.canParticipate('玩偶'), isTrue);
    });

    test('13) 站点停用再启用（指纹变化）后不继承过期健康度', () async {
      final disk = MemoryHealthPersistence();
      final withSite = _store(disk, fingerprint: _fp1);
      for (var i = 0; i < 3; i++) {
        withSite.recordSearch('奶酪', HealthOutcome.timeout, now: base);
      }
      withSite.isolateManually('AiDj', '人工', now: base);
      await withSite.flush();

      // 用户停用 seed → 启用集合变了 → 指纹变 → 自动健康度不继承。
      final changed = _store(disk, fingerprint: _fp2);
      await changed.restore();
      expect(changed.recordOf('奶酪').state, SourceHealthState.candidate);
      expect(changed.recordOf('奶酪').consecutiveFaults, 0);
      expect(changed.recordOf('AiDj').manualIsolated, isTrue);
    });
  });

  group('损坏与异常降级', () {
    test('14) JSON 损坏：安全降级，不抛异常', () async {
      final disk = MemoryHealthPersistence(payload: '{"v":1,"auto":{"视界"');
      final store = _store(disk);
      await store.restore();
      expect(store.lastRestoreReason, 'corrupt');
      expect(store.recordCount, 0);
      expect(store.restoreCount, 0);
    });

    test('15) 读取失败：当作没有记录，不影响运行', () async {
      final disk = MemoryHealthPersistence()..failOnLoad = true;
      final store = _store(disk);
      await store.restore();
      expect(store.lastRestoreReason, 'load_failed');
      expect(store.recordCount, 0);
    });

    test('16) 数据版本不认识：自动段丢弃，人工段尽量保留', () async {
      final disk = MemoryHealthPersistence();
      disk.payload = jsonEncode({
        'v': 99,
        'fingerprint': _fp1,
        'auto': {
          '视界': {'st': 'unhealthy', 'ct': 3},
        },
        'manual': {
          'AiDj': {'r': '人工', 'at': base.millisecondsSinceEpoch},
        },
      });
      final store = _store(disk);
      await store.restore();
      expect(store.recordOf('视界').state, SourceHealthState.candidate);
      expect(store.recordOf('AiDj').manualIsolated, isTrue);
      expect(store.lastRestoreReason, 'schema_mismatch');
    });

    test('17) 写盘失败：不崩、不改内存状态（unhealthy 不能变健康）', () async {
      final disk = MemoryHealthPersistence();
      final store = _store(disk);
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      disk.failOnSave = true;
      await store.flush();
      expect(store.recordOf('Dm84').state, SourceHealthState.unhealthy);
      expect(store.canParticipateAt('Dm84', now: base), isFalse);
    });

    test('18) 部分写入（截断）不会恢复出错误状态', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      await first.flush();
      disk.corrupt();

      final second = _store(disk);
      await second.restore();
      // 截断后无法解析：宁可当"没记录"，也不能凭空造出 verified。
      expect(second.lastRestoreReason, 'corrupt');
      expect(second.recordOf('Dm84').state, SourceHealthState.candidate);
      expect(second.recordOf('Dm84').searchVerified, isFalse);
    });

    test('19) 时间回拨：未来时间戳被夹回现在，不会提前恢复', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      // 用"未来"的 now 制造一条超前的 unhealthySince。
      final future = base.add(const Duration(hours: 30));
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: future);
      }
      await first.flush();

      // 设备时间被拨回到 base。
      final second = _store(disk, now: base);
      await second.restore();
      final record = second.recordOf('Dm84');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.unhealthySince!.isAtSameMomentAs(base), isTrue);
      expect(second.canParticipateAt('Dm84', now: base), isFalse);
      expect(second.canHalfOpen('Dm84', now: base), isFalse);
    });

    test('20) 缺 unhealthySince 的记录恢复时补一个起算点', () async {
      final disk = MemoryHealthPersistence();
      disk.payload = jsonEncode({
        'v': 1,
        'fingerprint': _fp1,
        'auto': {
          'Dm84': {'st': 'unhealthy', 'ct': 3, 'up': base.millisecondsSinceEpoch},
        },
        'manual': {},
      });
      final store = _store(disk, now: base);
      await store.restore();
      expect(store.recordOf('Dm84').unhealthySince!.isAtSameMomentAs(base), isTrue);
      expect(store.canParticipateAt('Dm84', now: base), isFalse);
    });

    test('21) 敏感信息不落盘：只有状态/计数/时间/关键词', () async {
      final disk = MemoryHealthPersistence();
      final store = _store(disk);
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: base, keyword: '片名');
      await store.flush();
      final payload = disk.payload ?? '';
      for (final banned in ['token', 'cookie', 'password', 'secret', 'ext', 'quark']) {
        expect(payload.toLowerCase(), isNot(contains(banned)));
      }
      expect(payload, contains('片名'));
    });
  });

  group('清理策略', () {
    test('22) 超过 TTL 的自动记录被清理，人工隔离保留', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      first.recordSearch('旧站', HealthOutcome.hasResults, now: base);
      first.isolateManually('AiDj', '人工', now: base);
      await first.flush();

      final later = base.add(const Duration(days: 45));
      final second = _store(disk, now: later);
      await second.restore();
      expect(second.records.containsKey('旧站'), isFalse);
      expect(second.recordOf('AiDj').manualIsolated, isTrue);
    });

    test('23) 记录条数有上限，超出时淘汰最久未更新的非人工记录', () {
      final store = _store(MemoryHealthPersistence());
      for (var i = 0; i < kHealthRecordLimit + 10; i++) {
        store.recordSearch('站点$i', HealthOutcome.hasResults,
            now: base.add(Duration(minutes: i)));
      }
      store.isolateManually('人工站', '人工', now: base);
      final removed = store.prune(now: base.add(const Duration(minutes: 90)));
      expect(removed, greaterThan(0));
      expect(store.recordCount, lessThanOrEqualTo(kHealthRecordLimit + 1));
      expect(store.recordOf('人工站').manualIsolated, isTrue);
    });
  });

  group('冷启动后 coordinator 的实际准入', () {
    test('24) 恢复出的 unhealthy 源不发请求，健康的源照常参与', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('A', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      // 冷启动：先恢复，再建协调器。
      final store = _store(disk, now: base.add(const Duration(minutes: 5)));
      await store.restore();
      final calls = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls.add(siteKey);
          return siteKey == 'B' ? [_vod('1')] : <Vod>[];
        },
        health: store,
        clock: () => base.add(const Duration(minutes: 5)),
        logger: (_) {},
      );
      final session = await coordinator
          .run(keyword: 'x', configVersion: _fp1, sources: [_desc('A'), _desc('B')])
          .lastWhere((s) => s.done);

      expect(calls, ['B'], reason: 'A 已恢复为 unhealthy，冷启动后不应被调用');
      final blocked = session.sources.firstWhere((s) => s.sourceKey == 'A');
      expect(blocked.status, SourceSearchStatus.unhealthy);
      expect(session.sources.firstWhere((s) => s.sourceKey == 'B').status,
          SourceSearchStatus.hasResults);
    });

    test('25) 新配置（指纹变化）冷启动：旧 unhealthy 不再拦截', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('A', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      final store = _store(disk, fingerprint: _fp2, now: base);
      await store.restore();
      final calls = <String>[];
      final coordinator = AggregateSearchCoordinator(
        search: (siteKey, keyword) async {
          calls.add(siteKey);
          return <Vod>[];
        },
        health: store,
        clock: () => base,
        logger: (_) {},
      );
      await coordinator
          .run(keyword: 'x', configVersion: _fp2, sources: [_desc('A')])
          .lastWhere((s) => s.done);
      expect(calls, ['A'], reason: '配置变了，旧健康度不该继续拦截新配置');
    });

    test('26) 冷启动指纹未知：采用磁盘指纹立刻恢复，真实指纹不同才降级', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      first.isolateManually('AiDj', '人工观察', now: base);
      await first.flush();

      // main() 真实顺序：Store 先建（指纹还是空串）→ 再解析订阅拿到指纹。
      final store = SourceHealthStore(
        persistence: disk,
        clock: () => base,
        logger: (_) {},
      );
      await store.restore();
      expect(store.lastRestoreReason, 'restored');
      expect(store.configVersion, _fp1, reason: '采用磁盘指纹，等待真实指纹核对');
      expect(
        store.recordOf('Dm84').state,
        SourceHealthState.unhealthy,
        reason: '上次的 unhealthy 必须冷启动立刻生效',
      );
      expect(store.canParticipateAt('Dm84', now: base), isFalse);
      expect(store.recordOf('AiDj').manualIsolated, isTrue);

      // 真实指纹与磁盘一致：原样保留，不清零。
      store.bindConfigVersion(_fp1, now: base);
      expect(store.recordOf('Dm84').state, SourceHealthState.unhealthy);
      expect(store.recordOf('Dm84').consecutiveFaults, 3);

      // 真实指纹不同（配置真的变了）：自动段降级，人工隔离保留。
      store.bindConfigVersion(_fp2, now: base);
      expect(store.recordOf('Dm84').state, SourceHealthState.candidate);
      expect(store.recordOf('Dm84').consecutiveFaults, 0);
      expect(store.recordOf('AiDj').manualIsolated, isTrue);
    });

    test('27) 恢复后落盘的仍是同一指纹与同一条 unhealthy，不会被空记录覆盖', () async {
      final disk = MemoryHealthPersistence();
      final first = _store(disk);
      for (var i = 0; i < 3; i++) {
        first.recordSearch('Dm84', HealthOutcome.timeout, now: base);
      }
      await first.flush();

      final store = SourceHealthStore(persistence: disk, clock: () => base);
      await store.restore();
      await store.flush();
      final payload = jsonDecode(disk.payload!) as Map<String, dynamic>;
      expect(payload['fingerprint'], _fp1, reason: '不能用空指纹覆盖磁盘');
      final auto = payload['auto'] as Map<String, dynamic>;
      expect((auto['Dm84'] as Map)['st'], 'unhealthy');

      // 再起一次仍然恢复成 unhealthy（写回没有破坏数据）。
      final third = SourceHealthStore(persistence: disk, clock: () => base);
      await third.restore();
      expect(third.recordOf('Dm84').state, SourceHealthState.unhealthy);
    });
  });
}
