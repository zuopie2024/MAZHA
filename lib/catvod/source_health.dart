/// 站源健康度与动态准入（SOURCE-P2-06-2）。
///
/// 目标：让"这个站源现在还值不值得参与聚合搜索"变成一个**可解释、可审计**的
/// 判断，而不是只看一份静态白名单。
///
/// 边界（有意为之）：
/// - 纯 Dart 状态机，不碰 UI、不碰 Spider 内核、不碰 `SpiderTaskScheduler`；
/// - 只决定「参与资格」和「排序」，不改变并发数、单源 9 s、整体 15 s、
///   Java 前台 10 s 预算，也不改变 BUSY 快速返回；
/// - 静态能力声明（配置里的 `searchable`、`ext` 等）与运行期健康度**分开**：
///   配置说"能搜"，健康度只说"最近搜得动不动"；
/// - 人工隔离优先级最高，自动恢复永远解不开人工隔离。
///
/// 统计口径（与 P2-05-R2 的状态语义对齐）：
/// - `EMPTY` 不计失败（站点答了，只是没这部片）；
/// - `BUSY` 不计失败（调度器占用，不是站点问题）；
/// - `NOT_PARTICIPATING` / `QUALITY_ISOLATED` 不计失败；
/// - `NEEDS_AUTH` 记认证态，不算运行故障；
/// - `TIMEOUT` 计真实超时，`FAILED` 计真实执行异常。
library;

/// 站源准入状态。
///
/// 与「静态能力」分开：一个 `searchable=1` 的站点也可能是 [unhealthy]。
enum SourceHealthState {
  /// 已验证可用（最近有真实命中）。
  verified,

  /// 需要认证（网盘未登录/授权失效）。
  authRequired,

  /// 待验证（新站源、配置变更后重置、或半开试探中）。
  candidate,

  /// 暂时不健康（连续超时/连续异常），不参与聚合。
  unhealthy,

  /// 特殊用途，不参与普通影视搜索（如直播、教育类）。
  special,
}

/// 播放链路验证等级（只增不减；不反过来影响搜索成功率）。
enum PlaybackLevel {
  notTested,
  playUrlReturned,
  playUrlResolved,
  playerPrepared,
  playbackStarted,
}

/// 连续真实超时达到该次数 → 降级。
const int kHealthTimeoutThreshold = 3;

/// 连续真实执行异常达到该次数 → 降级。
const int kHealthFailureThreshold = 3;

/// 半开试探成功后，需要连续多少次成功才回到 [SourceHealthState.verified]。
const int kHealthRecoveryPromotions = 2;

/// 降级后多久允许半开试探。
const Duration kHealthHalfOpenAfter = Duration(hours: 24);

/// 一次搜索调用的结果分类（与 `SourceSearchStatus` 一一映射，但保持解耦）。
enum HealthOutcome {
  hasResults,
  empty,
  timeout,
  failed,
  busy,
  needsAuth,
  notParticipating,
  qualityIsolated,
}

/// 单个站源的健康记录。
///
/// 所有字段都是可序列化的原始类型，方便后续落盘；当前阶段只在内存里维护。
class SourceHealthRecord {
  SourceHealthRecord({
    required this.siteKey,
    required this.configVersion,
    this.state = SourceHealthState.candidate,
    this.manualIsolated = false,
    this.manualReason,
    this.lastSearchSuccessAt,
    this.lastDetailSuccessAt,
    this.lastEmptyAt,
    this.lastBusyAt,
    this.lastNeedsAuthAt,
    this.consecutiveTimeouts = 0,
    this.consecutiveFailures = 0,
    this.consecutiveFaults = 0,
    this.consecutiveSuccesses = 0,
    this.searchSuccessCount = 0,
    this.detailSuccessCount = 0,
    this.playback = PlaybackLevel.notTested,
    this.unhealthySince,
    this.lastChangeReason = 'initial',
    this.updatedAt,
  });

  final String siteKey;

  /// 这条记录绑定在哪份配置指纹上。配置一变，记录不再直接套用。
  String configVersion;

  SourceHealthState state;

  /// 人工隔离（优先级最高，自动恢复不得解除）。
  bool manualIsolated;
  String? manualReason;

  DateTime? lastSearchSuccessAt;
  DateTime? lastDetailSuccessAt;
  DateTime? lastEmptyAt;
  DateTime? lastBusyAt;
  DateTime? lastNeedsAuthAt;
  DateTime? unhealthySince;
  DateTime? updatedAt;

  int consecutiveTimeouts;
  int consecutiveFailures;

  /// 连续真实故障数（超时 + 异常，**不分类别**）。
  ///
  /// 单看某一种会漏掉"超时、异常交替"这种站点：它一样连续不可用，
  /// 所以阈值判定用这个总和，lastChangeReason 里再说明是哪一类占多数。
  int consecutiveFaults;
  int consecutiveSuccesses;
  int searchSuccessCount;
  int detailSuccessCount;

  PlaybackLevel playback;

  /// 最近一次状态变化的原因（`consecutive_timeouts(3)` 之类），用于来源列表展示。
  String lastChangeReason;

  /// 是否还能参与聚合搜索：人工隔离或 [SourceHealthState.unhealthy] 时不参与。
  ///
  /// 唯一的例外是**半开试探**：降级满 24 h 之后允许再放一次，用来判断能不能
  /// 逐级恢复（[SourceHealthStore.canHalfOpen]）。
  ///
  /// [SourceHealthState.authRequired] 仍然参与——网盘源需要把
  /// `needsAuth` 状态如实反馈给用户，而不是被悄悄排除。
  bool canParticipateAt({DateTime? now}) {
    if (manualIsolated) {
      return false;
    }
    if (state != SourceHealthState.unhealthy) {
      return true;
    }
    final since = unhealthySince;
    if (since == null) {
      return true;
    }
    return (now ?? DateTime.now()).difference(since) >= kHealthHalfOpenAfter;
  }

  bool get canParticipate => canParticipateAt();

  /// 排序权重：越小越优先。
  int get rank => switch (state) {
    SourceHealthState.verified => 0,
    SourceHealthState.candidate => 1,
    SourceHealthState.authRequired => 2,
    SourceHealthState.special => 3,
    SourceHealthState.unhealthy => 4,
  };

  /// 给 UI 的一句话说明（不参与任何运行逻辑）。
  String get displayReason {
    if (manualIsolated) {
      return '人工隔离${manualReason == null ? '' : '：$manualReason'}';
    }
    return lastChangeReason;
  }
}

/// 站源健康度仓库。
///
/// 一个实例只服务一份「当前有效配置」；`bindConfigVersion` 负责在配置变化时
/// 把记录降级为 [SourceHealthState.candidate] 并清空连续计数，避免把旧配置下
/// 的结论直接套到新配置上（例如某站 `ext` 换了，就不该继续沿用它的超时计数）。
class SourceHealthStore {
  SourceHealthStore({
    this.configVersion = '',
    Map<String, SourceHealthRecord>? records,
  }) {
    if (records != null) {
      _records.addAll(records);
    }
  }

  final Map<String, SourceHealthRecord> _records = <String, SourceHealthRecord>{};

  /// 当前绑定的配置指纹（[bindConfigVersion] 会改写它）。
  String configVersion;

  /// 只读快照（测试与诊断用）。
  Map<String, SourceHealthRecord> get records =>
      Map<String, SourceHealthRecord>.unmodifiable(_records);

  int get recordCount => _records.length;

  /// 绑定一份新的配置指纹。
  ///
  /// 版本不同 → 所有记录回到 [SourceHealthState.candidate]、计数清零、原因记
  /// `config_changed`；**人工隔离保持原样**。版本相同 → 什么都不做。
  void bindConfigVersion(String version, {DateTime? now}) {
    if (version == configVersion) {
      return;
    }
    configVersion = version;
    final at = now ?? DateTime.now();
    for (final record in _records.values) {
      record
        ..configVersion = version
        ..consecutiveTimeouts = 0
        ..consecutiveFailures = 0
        ..consecutiveSuccesses = 0
        ..unhealthySince = null
        ..lastChangeReason = 'config_changed'
        ..updatedAt = at;
      if (record.manualIsolated) {
        continue;
      }
      if (record.state == SourceHealthState.unhealthy ||
          record.state == SourceHealthState.verified) {
        record.state = SourceHealthState.candidate;
      }
    }
  }

  SourceHealthRecord recordOf(String siteKey) => _records.putIfAbsent(
    siteKey,
    () => SourceHealthRecord(siteKey: siteKey, configVersion: configVersion),
  );

  bool canParticipate(String siteKey) => recordOf(siteKey).canParticipate;

  /// 带时间轴的参与判定（半开试探窗口按 [now] 计算）。
  bool canParticipateAt(String siteKey, {DateTime? now}) =>
      recordOf(siteKey).canParticipateAt(now: now);

  /// 参与排序：`verified` 在前，`unhealthy` 排最后（正常情况已被排除）。
  List<String> rank(Iterable<String> siteKeys) {
    final keys = List<String>.of(siteKeys);
    keys.sort((a, b) {
      final byRank = recordOf(a).rank.compareTo(recordOf(b).rank);
      return byRank != 0 ? byRank : a.compareTo(b);
    });
    return keys;
  }

  /// 记录一次搜索调用的结果，并推进状态机。
  ///
  /// 返回值是本次是否**发生了变化**，方便调用方决定要不要打日志。
  bool recordSearch(String siteKey, HealthOutcome outcome, {DateTime? now}) {
    // 没参与就不是站点的表现：连记录都不碰（不留 updatedAt 痕迹）。
    if (outcome == HealthOutcome.notParticipating ||
        outcome == HealthOutcome.qualityIsolated) {
      return false;
    }
    final record = recordOf(siteKey);
    final at = now ?? DateTime.now();
    final before = record.state;
    final beforeReason = record.lastChangeReason;
    record.updatedAt = at;

    switch (outcome) {
      case HealthOutcome.hasResults:
        record
          ..consecutiveTimeouts = 0
          ..consecutiveFailures = 0
          ..consecutiveFaults = 0
          ..searchSuccessCount += 1
          ..consecutiveSuccesses += 1
          ..lastSearchSuccessAt = at;
        _promoteAfterSuccess(record, at);
      case HealthOutcome.empty:
        // 站点答了但没这部片：证明可达，清连续失败；不计成功也不计失败。
        record
          ..consecutiveTimeouts = 0
          ..consecutiveFailures = 0
          ..consecutiveFaults = 0
          ..lastEmptyAt = at;

      case HealthOutcome.timeout:
        record
          ..consecutiveTimeouts += 1
          ..consecutiveFaults += 1
          ..consecutiveSuccesses = 0;
        if (record.consecutiveFaults >= kHealthTimeoutThreshold) {
          record
            ..state = SourceHealthState.unhealthy
            ..unhealthySince = at
            ..lastChangeReason = record.consecutiveTimeouts >=
                    kHealthTimeoutThreshold
                ? 'consecutive_timeouts(${record.consecutiveTimeouts})'
                : 'consecutive_faults(${record.consecutiveFaults})';
        }
      case HealthOutcome.failed:
        record
          ..consecutiveFailures += 1
          ..consecutiveFaults += 1
          ..consecutiveSuccesses = 0;
        if (record.consecutiveFaults >= kHealthFailureThreshold) {
          record
            ..state = SourceHealthState.unhealthy
            ..unhealthySince = at
            ..lastChangeReason = record.consecutiveFailures >=
                    kHealthFailureThreshold
                ? 'consecutive_failures(${record.consecutiveFailures})'
                : 'consecutive_faults(${record.consecutiveFaults})';
        }
      case HealthOutcome.busy:
        // 调度器占用，与站点无关：只留痕，不动计数。
        record.lastBusyAt = at;
      case HealthOutcome.needsAuth:
        record
          ..lastNeedsAuthAt = at
          ..consecutiveTimeouts = 0
          ..consecutiveFailures = 0
          ..consecutiveFaults = 0
          ..consecutiveSuccesses = 0;
        if (!record.manualIsolated) {
          record
            ..state = SourceHealthState.authRequired
            ..lastChangeReason = 'needs_auth';
        }
      case HealthOutcome.notParticipating:
      case HealthOutcome.qualityIsolated:
        // 没参与就不是站点的表现，什么都不记。
        break;
    }

    return record.state != before || record.lastChangeReason != beforeReason;
  }

  /// 详情回源结果（只用于统计与展示，不改变搜索准入）。
  bool recordDetail(String siteKey, {required bool success, DateTime? now}) {
    final record = recordOf(siteKey);
    final at = now ?? DateTime.now();
    record.updatedAt = at;
    if (success) {
      record
        ..detailSuccessCount += 1
        ..lastDetailSuccessAt = at;
      return true;
    }
    return false;
  }

  /// 播放验证等级：只升不降，且**不**影响搜索计数与准入。
  bool recordPlayback(String siteKey, PlaybackLevel level, {DateTime? now}) {
    final record = recordOf(siteKey);
    if (level.index <= record.playback.index) {
      return false;
    }
    record
      ..playback = level
      ..updatedAt = now ?? DateTime.now();
    return true;
  }

  /// 人工隔离（优先级最高）。自动恢复不会解除它。
  void isolateManually(String siteKey, String reason, {DateTime? now}) {
    recordOf(siteKey)
      ..manualIsolated = true
      ..manualReason = reason
      ..lastChangeReason = 'manual_isolated'
      ..updatedAt = now ?? DateTime.now();
  }

  /// 解除人工隔离；站点回到 [SourceHealthState.candidate]，需要重新验证。
  void releaseManualIsolation(String siteKey, {DateTime? now}) {
    final record = recordOf(siteKey)
      ..manualIsolated = false
      ..manualReason = null
      ..lastChangeReason = 'manual_released'
      ..updatedAt = now ?? DateTime.now();
    if (record.state != SourceHealthState.unhealthy) {
      record.state = SourceHealthState.candidate;
    }
    record.consecutiveSuccesses = 0;
  }

  /// 半开窗口是否已到（只有到点之后才允许试探）。
  bool canHalfOpen(String siteKey, {DateTime? now}) {
    final record = recordOf(siteKey);
    if (record.state != SourceHealthState.unhealthy) {
      return false;
    }
    final since = record.unhealthySince;
    if (since == null) {
      return true;
    }
    return (now ?? DateTime.now()).difference(since) >= kHealthHalfOpenAfter;
  }

  void _promoteAfterSuccess(SourceHealthRecord record, DateTime at) {
    if (record.manualIsolated) {
      // 人工隔离优先级最高：成功只累计统计，不改状态。
      return;
    }
    switch (record.state) {
      case SourceHealthState.unhealthy:
        // 半开：只有在隔离满 24 h 之后的一次成功才算试探成功，先降到 candidate，
        // 之后还要再有 kHealthRecoveryPromotions 次连续成功才回 verified。
        if (canHalfOpen(record.siteKey, now: at)) {
          record
            ..state = SourceHealthState.candidate
            ..consecutiveSuccesses = 1
            ..unhealthySince = null
            ..lastChangeReason = 'half_open_success';
        } else {
          // 不到 24 h 的成功不算恢复（也不清隔离），保持原状。
          record.lastChangeReason = 'success_while_unhealthy';
        }
      case SourceHealthState.candidate:
        if (record.consecutiveSuccesses >= kHealthRecoveryPromotions) {
          record
            ..state = SourceHealthState.verified
            ..lastChangeReason = 'verified_by_success';
        } else {
          record.lastChangeReason =
              'candidate_success(${record.consecutiveSuccesses})';
        }
      case SourceHealthState.verified:
        record.lastChangeReason = 'search_ok';
      case SourceHealthState.authRequired:
        // 授权恢复后第一次成功先回 candidate，再按连续成功升级。
        record
          ..state = SourceHealthState.candidate
          ..consecutiveSuccesses = 1
          ..lastChangeReason = 'auth_recovered';
      case SourceHealthState.special:
        break;
    }
  }
}
