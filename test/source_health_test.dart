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

/// 让一个源真正走到 `verified`：**两种能力都要有**。
///
/// 搜索侧需要两个不同关键词命中（`kSearchDistinctKeywords`），详情侧需要一次真实
/// 回源成功；只堆搜索成功次数永远进不了 verified——这正是 P2-06-2.1 的语义修正。
void promoteToVerified(SourceHealthStore store, String key, {DateTime? now}) {
  store.recordSearch(
    key,
    HealthOutcome.hasResults,
    now: now,
    keyword: 'kw-a',
  );
  store.recordSearch(
    key,
    HealthOutcome.hasResults,
    now: now,
    keyword: 'kw-b',
  );
  store.recordDetail(key, success: true, vodId: 'v1', now: now);
  store.recordSearch(
    key,
    HealthOutcome.hasResults,
    now: now,
    keyword: 'kw-a',
  );
}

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
      // 半开窗口按「注入时钟」算：无参的 canParticipate 走的是挂钟，
      // 而本文件的时间轴固定在 2026-11-10，用挂钟会误判成「已过 24 h」。
      expect(store.canParticipateAt('视界', now: t(3)), isFalse);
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
      promoteToVerified(store, '视界', now: t(0));
      expect(store.recordOf('视界').state, SourceHealthState.verified);
      final hitsBefore = store.recordOf('视界').searchSuccessCount;

      for (var i = 2; i < 6; i++) {
        store.recordSearch('视界', HealthOutcome.busy, now: t(i));
      }
      final record = store.recordOf('视界');
      expect(record.state, SourceHealthState.verified);
      expect(record.consecutiveTimeouts, 0);
      expect(record.consecutiveFailures, 0);
      expect(record.searchSuccessCount, hitsBefore);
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

  // 冷却窗口是 30 分钟（`kHealthHalfOpenAfter`）：原为 24 小时，实测一次网络抖动
  // 就能把十几个源同时打入 unhealthy、用户当天没有恢复入口，故收敛。本组用例
  // 按 30 分钟写边界，别再按 24 h 断言。
  group('恢复：30 分钟半开 + 逐级', () {
    test('未满 30 分钟不放行半开，满 30 分钟才允许参与一次试探', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      expect(store.canParticipateAt('Dm84', now: t(10)), isFalse);
      expect(store.canHalfOpen('Dm84', now: t(29)), isFalse);
      expect(store.canParticipateAt('Dm84', now: t(29)), isFalse);
      expect(store.canHalfOpen('Dm84', now: t(31)), isTrue);
      expect(store.canParticipateAt('Dm84', now: t(31)), isTrue);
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

    test('半开成功后逐级恢复：仍需搜索两个关键词 + 一次详情才算 verified', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      var cursor = 60 * 24;
      store.recordSearch('Dm84', HealthOutcome.hasResults, now: t(cursor));
      expect(store.recordOf('Dm84').state, SourceHealthState.candidate);

      cursor += 10;
      store.recordDetail('Dm84', success: true, vodId: '6287.html', now: t(cursor));
      store.recordSearch(
        'Dm84',
        HealthOutcome.hasResults,
        now: t(cursor),
        keyword: 'kw-a',
      );
      // 只有一个关键词命中：能力证据不足，仍在 candidate。
      expect(store.recordOf('Dm84').state, SourceHealthState.candidate);

      store.recordSearch(
        'Dm84',
        HealthOutcome.hasResults,
        now: t(cursor + 1),
        keyword: 'kw-b',
      );
      expect(store.recordOf('Dm84').state, SourceHealthState.verified);
      expect(store.recordOf('Dm84').lastChangeReason, 'verified_by_success');
    });

    test('冷却期内的一次成功不能解锁（防止"一次成功就放行"）', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      store.recordSearch('Dm84', HealthOutcome.hasResults, now: t(10));
      final record = store.recordOf('Dm84');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.lastChangeReason, 'success_while_unhealthy');
      expect(store.canParticipateAt('Dm84', now: t(11)), isFalse);
    });

    test('半开失败 → 重新隔离并重置 30 分钟计时', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('Dm84', HealthOutcome.timeout, now: t(0));
      }
      final probeAt = t(31);
      expect(store.canHalfOpen('Dm84', now: probeAt), isTrue);

      store.recordSearch('Dm84', HealthOutcome.timeout, now: probeAt);
      final record = store.recordOf('Dm84');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.unhealthySince, probeAt);
      expect(
        store.canHalfOpen('Dm84', now: probeAt.add(const Duration(minutes: 10))),
        isFalse,
      );
      expect(
        store.canHalfOpen('Dm84', now: probeAt.add(const Duration(minutes: 31))),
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
      promoteToVerified(store, '玩偶', now: t(0));
      expect(store.recordOf('玩偶').state, SourceHealthState.verified);
      store.recordSearch('视界', HealthOutcome.timeout, now: t(2));
      store.isolateManually('AiDj', '人工');

      store.bindConfigVersion('fp2:new', now: t(3));

      final wogg = store.recordOf('玩偶');
      expect(wogg.state, SourceHealthState.candidate);
      expect(wogg.consecutiveSuccesses, 0);
      expect(wogg.lastChangeReason, 'config_changed');
      expect(wogg.configVersion, 'fp2:new');
      // 能力证据跟着配置作废：换了 ext/type 之后"以前能搜到/能开详情"不再成立。
      expect(wogg.searchVerified, isFalse);
      expect(wogg.detailVerified, isFalse);
      expect(wogg.searchHitKeywords, isEmpty);
      expect(store.recordOf('视界').consecutiveTimeouts, 0);
      expect(store.recordOf('AiDj').manualIsolated, isTrue);
      expect(store.recordOf('AiDj').configVersion, 'fp2:new');
    });

    test('同一配置重复绑定 → 记录不动（不产生虚假的 config_changed）', () {
      final store = SourceHealthStore(configVersion: 'fp2:same');
      promoteToVerified(store, '玩偶', now: t(0));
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
      promoteToVerified(store, '玩偶', now: t(0));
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

  group('能力分层：搜索成功不等于站点可用（P2-06-2.1）', () {
    test('两个不同关键词命中但没回过详情 → candidate，原因写明缺详情证据', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('视界', HealthOutcome.hasResults, now: t(0), keyword: '飞虎');
      store.recordSearch('视界', HealthOutcome.hasResults, now: t(1), keyword: '奥德赛');
      final record = store.recordOf('视界');
      expect(record.state, SourceHealthState.candidate);
      expect(record.searchVerified, isTrue);
      expect(record.detailVerified, isFalse);
      expect(record.lastChangeReason, 'awaiting_detail_verified');
    });

    test('同一个关键词重复命中只算一次能力证据', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 4; i++) {
        store.recordSearch(
          '光影',
          HealthOutcome.hasResults,
          now: t(i),
          keyword: '飞虎',
        );
      }
      store.recordDetail('光影', success: true, vodId: '1', now: t(5));
      final record = store.recordOf('光影');
      expect(record.searchVerified, isFalse);
      expect(record.state, SourceHealthState.candidate);
      expect(record.lastChangeReason, startsWith('search_hits_incomplete'));
    });

    test('只有详情成功、没有搜索命中 → 仍然 candidate', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordDetail('奶酪', success: true, vodId: '9', now: t(0));
      final record = store.recordOf('奶酪');
      expect(record.detailVerified, isTrue);
      expect(record.searchVerified, isFalse);
      expect(record.state, SourceHealthState.candidate);
    });

    test('NETWORK_ERROR 计入真实故障：连续 3 次 → unhealthy', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      for (var i = 0; i < 3; i++) {
        store.recordSearch('拼图', HealthOutcome.networkError, now: t(i));
      }
      final record = store.recordOf('拼图');
      expect(record.state, SourceHealthState.unhealthy);
      expect(record.networkErrorCount, 3);
      expect(record.lastNetworkErrorAt, t(2));
      expect(record.lastChangeReason, 'consecutive_network_errors(3)');
    });

    test('UNKNOWN 不冒充 EMPTY、也不冒充失败：只留痕', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordSearch('dr_兔小贝', HealthOutcome.unknown, now: t(0));
      store.recordSearch('dr_兔小贝', HealthOutcome.unknown, now: t(1));
      final record = store.recordOf('dr_兔小贝');
      expect(record.unknownCount, 2);
      expect(record.lastUnknownAt, t(1));
      expect(record.lastEmptyAt, isNull);
      expect(record.consecutiveFailures, 0);
      expect(record.consecutiveFaults, 0);
      expect(record.state, SourceHealthState.candidate);
    });

    test('旧口径兼容：verified 但没有能力标记的记录降为 candidate 并留痕', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      final record = store.recordOf('拼接');
      record
        ..state = SourceHealthState.verified
        ..consecutiveSuccesses = 2;

      final demoted = store.applyLegacyCompatibility(now: t(1));

      expect(demoted, 1);
      expect(record.state, SourceHealthState.candidate);
      expect(record.legacyVerified, isTrue);
      expect(record.lastChangeReason, 'legacy_verified_needs_detail');
    });

    test('播放等级上升不会把搜索能力一起抬高', () {
      final store = SourceHealthStore(configVersion: 'fp2:a.b');
      store.recordPlayback('玩偶', PlaybackLevel.playbackStarted, now: t(0));
      final record = store.recordOf('玩偶');
      expect(record.playback, PlaybackLevel.playbackStarted);
      expect(record.searchVerified, isFalse);
      expect(record.state, SourceHealthState.candidate);
      expect(store.canParticipate('玩偶'), isTrue);
    });
  });
}
