/// SOURCE-P2-06-2：站源健康度状态机的行为契约。
///
/// 这些用例就是"什么时候该降级、什么时候不该降级"的规范：
/// 阈值、半开窗口、人工隔离优先级都写死在这里，改动必须先改测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/source_health.dart';

/// 固定时间轴，避免测试依赖真实时钟。
DateTime t(int minutes) => DateTime.utc(2026, 11, 10, 12).add(
  Duration(minutes: minutes),
);

void main() {
  group('降级：只有真实故障才计数', () {
    test('连续 3 次真实超时 → unhealthy，前两次不降级', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');

      store.recordSearch('视界', HealthOutcome.timeout, now: t(0));
      expect(store.recordOf('视界').state, SourceHealthState.candidate);
      store.recordSearch('视界', HealthOutcome.timeout, now: t(1));
      expect(store.recordOf('视界').state, SourceHealthState.candidate);

      final changed = store.recordSearch('视界', HealthOutcome.timeout, now: t(2));
      expect(changed, isTrue);
      final record = store.recordOf('视界');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.consecutiveTimeouts, 3);
      expect(record.lastChangeReason, 'consecutive_timeouts(3)');
      expect(store.canParticipate('视界'), isFalse);
    });

    test('连续执行异常 → unhealthy', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < kHealthFailureThreshold; i++) {
        store.recordSearch('新6V', HealthOutcome.failed, now: t(i));
      }
      expect(store.recordOf('新6V').state, SourceHealthState.unhealthy);
      expect(store.recordOf('新6V').consecutiveFailures, 3);
      expect(store.recordOf('新6V').lastChangeReason, 'consecutive_failures(3)');
    });

    test('超时与异常交替属于"连续故障"，累计 3 次同样降级', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('光影', HealthOutcome.timeout, now: t(0));
      store.recordSearch('光影', HealthOutcome.failed, now: t(1));
      expect(store.recordOf('光影').state, SourceHealthState.candidate);
      expect(store.recordOf('光影').consecutiveFaults, 2);

      store.recordSearch('光影', HealthOutcome.timeout, now: t(2));
      final record = store.recordOf('光影');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.consecutiveFaults, 3);
      // 没有任何一类单独达到 3，原因写混合故障。
      expect(record.lastChangeReason, 'consecutive_faults(3)');
    });

    test('中间有一次成功就清零，不降级', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('光影', HealthOutcome.timeout, now: t(0));
      store.recordSearch('光影', HealthOutcome.timeout, now: t(1));
      store.recordSearch('光影', HealthOutcome.hasResults, now: t(2));
      expect(store.recordOf('光影').consecutiveFaults, 0);
      expect(store.recordOf('光影').state, SourceHealthState.candidate);
      store.recordSearch('光影', HealthOutcome.timeout, now: t(3));
      expect(store.recordOf('光影').state, SourceHealthState.candidate);
    });

    test('EMPTY 不计失败：连续多次空结果也不降级，并清掉连续故障计数', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('奶酪', HealthOutcome.timeout, now: t(0));
      store.recordSearch('奶酪', HealthOutcome.timeout, now: t(1));
      expect(store.recordOf('奶酪').consecutiveTimeouts, 2);

      // 站点答了但没片：证明可达，不累计失败，还把连续超时清零。
      store.recordSearch('奶酪', HealthOutcome.empty, now: t(2));
      expect(store.recordOf('奶酪').consecutiveTimeouts, 0);
      expect(store.recordOf('奶酪').lastEmptyAt, t(2));

      for (var i = 3; i < 8; i++) {
        store.recordSearch('奶酪', HealthOutcome.empty, now: t(i));
      }
      final record = store.recordOf('奶酪');
      expect(record.state, SourceHealthState.candidate);
      expect(record.consecutiveFailures, 0);
      expect(record.lastChangeReason, isNot(startsWith('consecutive_')));
    });

    test('BUSY 不计失败：只留痕，不动计数与状态', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('视界', HealthOutcome.hasResults, now: t(0));
      store.recordSearch('视界', HealthOutcome.hasResults, now: t(1));
      expect(store.recordOf('视界').state, SourceHealthState.verified);

      for (var i = 2; i < 6; i++) {
        store.recordSearch('视界', HealthOutcome.busy, now: t(i));
      }
      final record = store.recordOf('视界');
      expect(record.state, SourceHealthState.verified);
      expect(record.consecutiveTimeouts, 0);
      expect(record.consecutiveFailures, 0);
      expect(record.searchSuccessCount, 2);
      expect(record.lastBusyAt, t(5));
    });

    test('未参与 / 质量隔离 完全不进统计', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('AiDj', HealthOutcome.qualityIsolated, now: t(0));
      store.recordSearch('UC', HealthOutcome.notParticipating, now: t(1));
      final record = store.recordOf('AiDj');
      expect(record.state, SourceHealthState.candidate);
      expect(record.lastChangeReason, 'initial');
      expect(record.updatedAt, isNull);
      expect(store.recordOf('UC').updatedAt, isNull);
    });

    test('NEEDS_AUTH 进入认证态（不是运行故障）', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('MDrive', HealthOutcome.needsAuth, now: t(0));
      final record = store.recordOf('MDrive');
      expect(record.state, SourceHealthState.authRequired);
      expect(record.lastChangeReason, 'needs_auth');
      // 需要认证 ≠ 不可参与：还要把 needsAuth 如实返回给用户。
      expect(store.canParticipate('MDrive'), isTrue);
    });
  });

  group('恢复：24 h 半开 + 逐级', () {
    test('未满 24 h 不放行半开，满 24 h 才允许参与一次试探', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      expect(store.canParticipateAt('Dm84', now: t(60)), isFalse);
      expect(store.canHalfOpen('Dm84', now: t(60 * 23)), isFalse);
      expect(store.canParticipateAt('Dm84', now: t(60 * 23)), isFalse);
      expect(store.canHalfOpen('Dm84', now: t(60 * 24)), isTrue);
      expect(store.canParticipateAt('Dm84', now: t(60 * 24)), isTrue);
    });

    test('半开成功 → 先降为 candidate，不是直接 verified', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      final later = t(60 * 24 + 5);
      store.recordSearch('Dm84', HealthOutcome.hasResults, now: later);
      final record = store.recordOf('Dm84');
      expect(record.state, SourceHealthState.candidate);
      expect(record.lastChangeReason, 'half_open_success');
      expect(record.unhealthySince, isNull);
    });

    test('半开成功后连续成功，才逐级回到 verified', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      var cursor = 60 * 24;
      store.recordSearch('Dm84', HealthOutcome.hasResults, now: t(cursor));
      expect(store.recordOf('Dm84').state, SourceHealthState.candidate);

      cursor += 10;
      store.recordSearch('Dm84', HealthOutcome.hasResults, now: t(cursor));
      expect(store.recordOf('Dm84').state, SourceHealthState.verified);
      expect(store.recordOf('Dm84').lastChangeReason, 'verified_by_success');
    });

    test('未满 24 h 的一次成功不能解锁（防止"一次成功就放行"）', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      store.recordSearch('Dm84', HealthOutcome.hasResults, now: t(30));
      final record = store.recordOf('Dm84');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.lastChangeReason, 'success_while_unhealthy');
      expect(store.canParticipateAt('Dm84', now: t(31)), isFalse);
    });

    test('半开失败 → 重新隔离并重置 24 h 计时', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      final probeAt = t(60 * 24);
      expect(store.canHalfOpen('Dm84', now: probeAt), isTrue);

      store.recordSearch('Dm84', HealthOutcome.timeout, now: probeAt);
      final record = store.recordOf('Dm84');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.unhealthySince, probeAt);
      expect(store.canHalfOpen('Dm84', now: probeAt.add(const Duration(hours: 1))), isFalse);
      expect(
        store.canHalfOpen('Dm84', now: probeAt.add(const Duration(hours: 25))),
        isTrue,
      );
    });
  });

  group('人工隔离优先级最高', () {
    test('人工隔离后即使连续成功也不恢复、不参与', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.isolateManually('AiDj', '人工观察');
      for (var i = 0; i < 5; i++) {
        store.recordSearch('AiDj', HealthOutcome.hasResults, now: t(i));
      }
      final record = store.recordOf('AiDj');
      expect(record.manualIsolated, isTrue);
      expect(record.manualReason, '人工观察');
      expect(record.state, isNot(SourceHealthState.verified));
      expect(store.canParticipate('AiDj'), isFalse);
      expect(record.displayReason, '人工隔离：人工观察');
      // 统计照记，只是不改准入。
      expect(record.searchSuccessCount, 5);
    });

    test('解除人工隔离后回到 candidate，需要重新验证', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.isolateManually('AiDj', '人工观察');
      store.recordSearch('AiDj', HealthOutcome.hasResults, now: t(0));
      store.releaseManualIsolation('AiDj', now: t(1));
      final record = store.recordOf('AiDj');
      expect(record.manualIsolated, isFalse);
      expect(record.state, SourceHealthState.candidate);
      expect(record.consecutiveSuccesses, 0);
      expect(store.canParticipate('AiDj'), isTrue);
    });
  });

  group('配置变化与隔离', () {
    test('配置指纹变化 → 记录降级为 candidate、计数清零，人工隔离保留', () {
      final store = SourceHealthStore(configVersion: 'fp2:old');
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(0));
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(1));
      expect(store.recordOf('玩偶').state, SourceHealthState.verified);
      store.recordSearch('视界', HealthOutcome.timeout, now: t(2));
      store.isolateManually('AiDj', '人工');

      store.bindConfigVersion('fp2:new', now: t(3));

      final wogg = store.recordOf('玩偶');
      expect(wogg.state, SourceHealthState.candidate);
      expect(wogg.consecutiveSuccesses, 0);
      expect(wogg.lastChangeReason, 'config_changed');
      expect(wogg.configVersion, 'fp2:new');
      expect(store.recordOf('视界').consecutiveTimeouts, 0);
      expect(store.recordOf('AiDj').manualIsolated, isTrue);
      expect(store.recordOf('AiDj').configVersion, 'fp2:new');
    });

    test('同一配置重复绑定 → 记录不动（不产生虚假的 config_changed）', () {
      final store = SourceHealthStore(configVersion: 'fp2:same');
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(0));
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(1));
      store.bindConfigVersion('fp2:same', now: t(2));
      expect(store.recordOf('玩偶').state, SourceHealthState.verified);
      expect(store.recordOf('玩偶').lastChangeReason, 'verified_by_success');
    });

    test('不同 siteKey 的健康度互不污染', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('视界', HealthOutcome.timeout, now: t(i));
      }
      expect(store.recordOf('视界').state, SourceHealthState.unhealthy);
      expect(store.recordOf('玩偶').state, SourceHealthState.candidate);
      expect(store.recordOf('玩偶').consecutiveTimeouts, 0);
      expect(store.canParticipate('玩偶'), isTrue);
    });
  });

  group('播放等级与排序', () {
    test('播放等级只升不降，且不影响搜索计数', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(0));
      final before = store.recordOf('玩偶').searchSuccessCount;

      expect(store.recordPlayback('玩偶', PlaybackLevel.playUrlReturned, now: t(1)), isTrue);
      expect(store.recordPlayback('玩偶', PlaybackLevel.playerPrepared, now: t(2)), isTrue);
      expect(store.recordPlayback('玩偶', PlaybackLevel.playUrlReturned, now: t(3)), isFalse);
      expect(store.recordOf('玩偶').playback, PlaybackLevel.playerPrepared);
      expect(store.recordOf('玩偶').searchSuccessCount, before);
      expect(store.recordOf('玩偶').state, SourceHealthState.candidate);
    });

    test('玩偶未拿到夸克授权时不得标成 playbackStarted', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordPlayback('玩偶', PlaybackLevel.playUrlReturned);
      expect(store.recordOf('玩偶').playback, isNot(PlaybackLevel.playbackStarted));
      expect(PlaybackLevel.values.indexOf(store.recordOf('玩偶').playback), lessThan(PlaybackLevel.playbackStarted.index));
    });

    test('排序：verified 在前、unhealthy 在最后，key 原样保留', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(0));
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(1));
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(2));
      }
      final ranked = store.rank(['Dm84', '视界', '玩偶']);
      expect(ranked.first, '玩偶');
      expect(ranked.last, 'Dm84');
      expect(ranked.toSet(), {'Dm84', '视界', '玩偶'});
    });

    test('站源 key 与 vodId 是两层身份：健康度只认 siteKey', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('玩偶', HealthOutcome.hasResults, now: t(0));
      // 路径式 vodId 属于结果层，不会变成健康度的 key。
      expect(store.records.containsKey('/voddetail/134272.html'), isFalse);
      expect(store.records.containsKey('玩偶'), isTrue);
      expect(store.recordOf('玩偶').siteKey, '玩偶');
    });
  });
}
