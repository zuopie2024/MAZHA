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
/// - `TIMEOUT` 计真实超时，`FAILED` 计真实执行异常；
/// - `NETWORK_ERROR` 计真实故障（连接被拒/域名解析失败/断网这类**确定**的网络错误）；
/// - `UNKNOWN` 不计成功也不计失败（内核把异常吞成空结果、无法判定原因时用）。
///
/// 能力分层（P2-06-2.1）：搜索、详情、播放是**三种独立能力**，
/// [SourceHealthRecord.searchVerified] / [SourceHealthRecord.detailVerified] /
/// [SourceHealthRecord.playback] 各记各的；
/// 搜索命中再多也不会把详情或播放标成已验证，播放拿不到地址也不会反过来抹掉搜索能力。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/catvod/health_persistence.dart';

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
// 冷却窗口：降级后先安静，到期进入 half-open 由一次真实请求自证。
// 原为 24 小时，实测一次网络抖动（切换网络/飞行模式）就能把十几个源
// 同时打入 unhealthy，用户当天没有任何恢复入口，故收敛到 30 分钟。
const Duration kHealthHalfOpenAfter = Duration(minutes: 30);

/// 同一源的半开探测间隔：并发会话/连续搜索不会重复探测同一站源。
const Duration kHealthHalfOpenProbeInterval = Duration(minutes: 2);

/// 搜索能力验证：至少命中过这么多个**不同关键词**才算 `searchVerified`。
const int kSearchDistinctKeywords = 2;

/// 关键词记忆上限（只用于判定"不同关键词"，不无限增长）。
const int kSearchHitKeywordMemory = 8;

/// 一次搜索调用的结果分类（与 `SourceSearchStatus` 一一映射，但保持解耦）。
enum HealthOutcome {
  hasResults,
  empty,
  timeout,
  failed,

  /// 明确的网络错误（连接被拒绝、域名解析失败、断网、连接重置）。
  ///
  /// 与 [failed] 分开统计，因为它的处置动作不同：网络错误更像环境问题，
  /// 既不代表站源坏了，也不能当成功；当前口径是**计入真实故障**。
  networkError,

  /// 无法判定（内核把异常吞成了空结果，Dart 侧只看到"空"）。
  ///
  /// 用它而不是伪造 [empty] 或 [failed]：不计成功、不计失败，只留痕。
  unknown,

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
    this.manualIsolatedAt,
    this.manualSource,
    this.lastSearchSuccessAt,
    this.lastDetailSuccessAt,
    this.lastEmptyAt,
    this.lastBusyAt,
    this.lastNeedsAuthAt,
    this.lastUnknownAt,
    this.lastNetworkErrorAt,
    this.searchVerified = false,
    this.detailVerified = false,
    this.legacyVerified = false,
    this.unknownCount = 0,
    this.networkErrorCount = 0,
    this.detailFailureCount = 0,
    Set<String>? searchHitKeywords,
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
  }) : searchHitKeywords = searchHitKeywords ?? <String>{};

  final String siteKey;

  /// 这条记录绑定在哪份配置指纹上。配置一变，记录不再直接套用。
  String configVersion;

  SourceHealthState state;

  /// 人工隔离（优先级最高，自动恢复不得解除）。
  bool manualIsolated;
  String? manualReason;

  /// 人工隔离发生时间（与自动健康度的时间戳分开存，配置变化也不清）。
  DateTime? manualIsolatedAt;

  /// 人工隔离的来源标识（当前只有 `operator`，将来接入界面/外部策略时用它区分）。
  String? manualSource;

  DateTime? lastSearchSuccessAt;
  DateTime? lastDetailSuccessAt;
  DateTime? lastEmptyAt;
  DateTime? lastBusyAt;
  DateTime? lastNeedsAuthAt;
  DateTime? lastUnknownAt;
  DateTime? lastNetworkErrorAt;
  DateTime? unhealthySince;

  /// 最近一次半开探测名额的领取时间（用于并发互斥）。
  DateTime? halfOpenProbeAt;
  DateTime? updatedAt;

  /// 命中过结果的关键词集合（最多保留 [kSearchHitKeywordMemory] 个）。
  ///
  /// 用它把「随便命中一次」和「两个不同关键词都能命中」区分开：
  /// 只有后者才算 [searchVerified]。
  final Set<String> searchHitKeywords;

  /// 搜索能力已验证：**至少两个不同关键词**都命中过真实结果。
  bool searchVerified;

  /// 详情能力已验证：至少一次真实详情回源成功（与搜索能力独立）。
  bool detailVerified;

  /// 旧口径兼容标记：P2-06-2 里 `verified` 只代表"两次搜索命中"，
  /// 升级后这类记录会被降为 candidate，并在这里留痕，方便审计。
  bool legacyVerified;

  /// 无法判定原因的调用次数（内核吞异常留下的空结果）。
  int unknownCount;

  /// 明确网络错误次数。
  int networkErrorCount;

  /// 详情回源失败次数（只统计，不影响搜索准入）。
  int detailFailureCount;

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

  /// 是否处于 half-open：冷却已到期，但还没被一次真实请求证明健康。
  bool isHalfOpenAt({DateTime? now}) {
    if (state != SourceHealthState.unhealthy) {
      return false;
    }
    final since = unhealthySince;
    if (since == null) {
      return false;
    }
    return (now ?? DateTime.now()).difference(since) >= kHealthHalfOpenAfter;
  }

  /// 领取一次半开探测名额。
  ///
  /// 冷却到期后只有拿到名额的调用方可以真正发请求，其余并发会话看到的是
  /// "仍在探测中"，不会再打同一个源；探测间隔见 [kHealthHalfOpenProbeInterval]。
  bool claimHalfOpenProbe({DateTime? now}) {
    final at = now ?? DateTime.now();
    if (!isHalfOpenAt(now: at)) {
      return false;
    }
    final last = halfOpenProbeAt;
    if (last != null && at.difference(last) < kHealthHalfOpenProbeInterval) {
      return false;
    }
    halfOpenProbeAt = at;
    return true;
  }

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
    HealthPersistence? persistence,
    DateTime Function()? clock,
    void Function(String line)? logger,
    // 命名参数不能以下划线开头，只能在初始化列表里赋给私有字段。
    // ignore: prefer_initializing_formals
  }) : _persistence = persistence,
       _clock = clock ?? DateTime.now,
       _log = logger {
    if (records != null) {
      _records.addAll(records);
    }
  }

  final Map<String, SourceHealthRecord> _records = <String, SourceHealthRecord>{};

  /// 落盘通道（为空则纯内存，测试与"不持久化"场景都走这条）。
  final HealthPersistence? _persistence;

  /// 可注入时钟：半开窗口、时间回拨判定都用它，测试不依赖真实时间。
  final DateTime Function() _clock;

  /// 诊断日志出口（生产环境打到 flutter tag，便于 logcat 采集）。
  final void Function(String line)? _log;

  Timer? _saveTimer;
  bool _restoring = false;

  /// 最近一次恢复的概要（冷启动日志与真机核对用）。
  int restoreCount = 0;
  int restoredManualCount = 0;
  int restoredAutoCount = 0;
  int droppedAutoCount = 0;
  DateTime? lastRestoreAt;
  String lastRestoreReason = 'not_restored';

  bool get persistenceEnabled => _persistence != null;

  void _logLine(String line) {
    if (_log != null) {
      _log(line);
    } else {
      debugPrint(line);
    }
  }

  /// 冷启动恢复：读盘 → 校验版本/指纹 → 应用人工隔离 → 应用自动健康度。
  ///
  /// 任何异常都只降级（当作没有记录），**不向外抛**：启动路径上不能因为
  /// 一份坏掉的偏好文件而白屏。
  Future<void> restore() async {
    final persistence = _persistence;
    if (persistence == null) {
      lastRestoreReason = 'no_persistence';
      return;
    }
    String? raw;
    try {
      raw = await persistence.load();
    } catch (error) {
      lastRestoreReason = 'load_failed';
      _logLine('AGG health restore failed: ${error.runtimeType} (degraded)');
      return;
    }
    if (raw == null || raw.isEmpty) {
      lastRestoreReason = 'empty';
      _logLine('AGG health restore empty (first run)');
      return;
    }
    // 冷启动时真实指纹还没算出来（订阅要异步解析，甚至要走网络）。这里先采用
    // **磁盘里记的指纹**，让上次判定为 unhealthy 的源立刻生效；等真实指纹到达，
    // [bindConfigVersion] 再比对：相同则原样保留，不同则按"配置已变更"降级。
    final stored = _fingerprintOfPayload(raw);
    if (configVersion.isEmpty && stored != null && stored.startsWith('fp2:')) {
      configVersion = stored;
      _logLine('AGG health restore assumed_fp=$stored (cold start)');
    }
    restoreFromJson(raw);
  }

  /// 从 payload 里读出指纹（读不到返回 null，不做任何猜测）。
  static String? _fingerprintOfPayload(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final value = decoded['fingerprint']?.toString();
      return value == null || value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }


  int _applyManualSection(Map section, DateTime at) {
    var manual = 0;
    section.forEach((key, value) {
      if (value is! Map) {
        return;
      }
      final siteKey = key.toString();
      recordOf(siteKey)
        ..manualIsolated = true
        ..manualReason = value['r']?.toString()
        ..manualIsolatedAt = _parseTime(value['at'])
        ..manualSource = value['src']?.toString() ?? 'operator'
        ..lastChangeReason = 'manual_isolated'
        ..updatedAt = at;
      manual += 1;
    });
    restoredManualCount = manual;
    return manual;
  }

  /// 从一段 JSON 恢复。返回恢复的自动记录条数（人工隔离另外统计）。
  ///
  /// 规则：
  /// - 数据版本不认识 / JSON 损坏 → 自动段整段丢弃，人工段能读就保留；
  /// - 指纹不同（或不是 `fp2:`）→ 自动段丢弃，人工段保留；
  /// - 指纹相同 → 恢复，但要做时间异常修正与过期清理。
  int restoreFromJson(String raw, {DateTime? now}) {
    final at = now ?? _clock();
    _restoring = true;
    try {
      Map<String, dynamic> payload;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('payload is not an object');
        }
        payload = decoded;
      } catch (error) {
        lastRestoreReason = 'corrupt';
        restoreCount = 0;
        restoredManualCount = 0;
        restoredAutoCount = 0;
        droppedAutoCount = 0;
        _logLine(
          'AGG health restore failed: corrupt payload '
          '(${error.runtimeType}, ${raw.length}B) → 当作无记录',
        );
        return 0;
      }

      final version = payload['v'];
      final storedFingerprint = (payload['fingerprint'] ?? '').toString();
      final schemaOk = version == kHealthSchemaVersion;
      final fingerprintOk =
          storedFingerprint.startsWith('fp2:') &&
          storedFingerprint == configVersion;

      // ① 人工隔离：与指纹、版本无关，能解析就保留。
      final manualSection = payload['manual'];
      final manual = manualSection is Map
          ? _applyManualSection(manualSection, at)
          : 0;

      // ② 自动健康度：只有"版本对 + 指纹对"才恢复。
      var auto = 0;
      var dropped = 0;
      final autoSection = payload['auto'];
      if (autoSection is Map) {
        if (!schemaOk || !fingerprintOk) {
          dropped = autoSection.length;
        } else {
          autoSection.forEach((key, value) {
            if (value is! Map) {
              dropped += 1;
              return;
            }
            final siteKey = key.toString();
            try {
              _applyAuto(recordOf(siteKey), value, at);
              auto += 1;
            } catch (_) {
              dropped += 1;
            }
          });
        }
      }

      restoreCount = auto + manual;
      restoredManualCount = manual;
      restoredAutoCount = auto;
      droppedAutoCount = dropped;
      lastRestoreAt = at;
      lastRestoreReason = schemaOk
          ? (fingerprintOk ? 'restored' : 'fingerprint_changed')
          : 'schema_mismatch';

      _sanitizeTimes(at);
      final pruned = prune(now: at);
      _logLine(
        'AGG health restore ${fingerprintOk ? 'ok' : 'auto_dropped'} '
        'v=${version ?? '?'} schema_ok=$schemaOk '
        'fp_match=$fingerprintOk fp=$storedFingerprint '
        'auto=$auto manual=$manual dropped=$dropped pruned=$pruned '
        'records=${_records.length}',
      );
      return auto;
    } finally {
      _restoring = false;
    }
  }

  /// 序列化成可落盘的 JSON（不含任何凭据；只有状态、计数、时间戳与关键词）。
  String toJson({DateTime? now}) {
    final at = now ?? _clock();
    final manual = <String, dynamic>{};
    final auto = <String, dynamic>{};
    for (final record in _records.values) {
      if (record.manualIsolated) {
        manual[record.siteKey] = <String, dynamic>{
          'r': record.manualReason,
          'at': _writeTime(record.manualIsolatedAt),
          'src': record.manualSource ?? 'operator',
        };
      }
      // 人工隔离的站点也存自动段：解除隔离后还要继续用这些计数。
      auto[record.siteKey] = <String, dynamic>{
        'st': record.state.name,
        'up': _writeTime(record.updatedAt),
        'ls': _writeTime(record.lastSearchSuccessAt),
        'ld': _writeTime(record.lastDetailSuccessAt),
        'le': _writeTime(record.lastEmptyAt),
        'lb': _writeTime(record.lastBusyAt),
        'ln': _writeTime(record.lastNeedsAuthAt),
        'lu': _writeTime(record.lastUnknownAt),
        'lne': _writeTime(record.lastNetworkErrorAt),
        'us': _writeTime(record.unhealthySince),
        'kw': record.searchHitKeywords.toList(growable: false),
        'sv': record.searchVerified,
        'dv': record.detailVerified,
        'lg': record.legacyVerified,
        'uc': record.unknownCount,
        'nec': record.networkErrorCount,
        'df': record.detailFailureCount,
        'ct': record.consecutiveTimeouts,
        'cf': record.consecutiveFailures,
        'cfa': record.consecutiveFaults,
        'cs': record.consecutiveSuccesses,
        'soc': record.searchSuccessCount,
        'doc': record.detailSuccessCount,
        'pb': record.playback.index,
        'rs': record.lastChangeReason,
      };
    }
    return jsonEncode(<String, dynamic>{
      'v': kHealthSchemaVersion,
      'fingerprint': configVersion,
      'savedAt': at.millisecondsSinceEpoch,
      'manual': manual,
      'auto': auto,
    });
  }

  /// 立即落盘（节流窗口内的写入会合并到这里）。
  Future<void> flush() async {
    final persistence = _persistence;
    if (persistence == null) {
      return;
    }

    _saveTimer?.cancel();
    _saveTimer = null;
    final payload = toJson();
    try {
      await persistence.save(payload);
    } catch (error) {
      // 写失败只留日志：内存里的 unhealthy 绝不能被"写盘失败"改回健康。
      _logLine(
        'AGG health persist failed: ${error.runtimeType} '
        '(kept in memory, bytes=${payload.length})',
      );
    }
  }

  /// 清理过期/超额记录（人工隔离一律保留）。
  ///
  /// 返回被清掉的条数。策略：先删超过 [kHealthRecordTtl] 未更新的自动记录，
  /// 再按"最久没更新"从非人工记录里裁到 [kHealthRecordLimit] 条。
  int prune({DateTime? now}) {
    final at = now ?? _clock();
    var removed = 0;
    _records.removeWhere((key, record) {
      if (record.manualIsolated) {
        return false;
      }
      final updated = record.updatedAt;
      if (updated == null) {
        // 从没更新过的空记录没有保留价值（等于占位）。
        removed += 1;
        return true;
      }
      if (at.difference(updated) > kHealthRecordTtl) {
        removed += 1;
        return true;
      }
      return false;
    });
    if (_records.length > kHealthRecordLimit) {
      final removable = _records.values
          .where((r) => !r.manualIsolated)
          .toList()
        ..sort((a, b) {
          final at1 = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final at2 = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return at1.compareTo(at2);
        });
      var excess = _records.length - kHealthRecordLimit;
      for (final record in removable) {
        if (excess <= 0) {
          break;
        }
        _records.remove(record.siteKey);
        removed += 1;
        excess -= 1;
      }
    }
    return removed;
  }

  /// 时间异常兜底：未来时间戳、缺失的 `unhealthySince` 都要修正成"保守值"，
  /// 保证时间回拨不会让站点提前恢复。
  void _sanitizeTimes(DateTime at) {
    var clamped = 0;
    final horizon = at.add(const Duration(minutes: 1));
    for (final record in _records.values) {
      DateTime? fix(DateTime? value) {
        if (value == null) {
          return null;
        }
        if (value.isAfter(horizon)) {
          clamped += 1;
          return at;
        }
        return value;
      }

      record
        ..updatedAt = fix(record.updatedAt)
        ..lastSearchSuccessAt = fix(record.lastSearchSuccessAt)
        ..lastDetailSuccessAt = fix(record.lastDetailSuccessAt)
        ..lastEmptyAt = fix(record.lastEmptyAt)
        ..lastBusyAt = fix(record.lastBusyAt)
        ..lastNeedsAuthAt = fix(record.lastNeedsAuthAt)
        ..lastUnknownAt = fix(record.lastUnknownAt)
        ..lastNetworkErrorAt = fix(record.lastNetworkErrorAt)
        ..unhealthySince = fix(record.unhealthySince)
        ..manualIsolatedAt = fix(record.manualIsolatedAt);
      if (record.state == SourceHealthState.unhealthy &&
          record.unhealthySince == null) {
        // 不健康的记录必须有起算点，否则"满 24 h"会立刻成立。
        record
          ..unhealthySince = at
          ..lastChangeReason = 'unhealthy_since_repaired';
        clamped += 1;
      }
    }
    if (clamped > 0) {
      _logLine('AGG health restore clock_anomaly clamped=$clamped');
    }
  }

  void _applyAuto(
    SourceHealthRecord record,
    Map value,
    DateTime at,
  ) {
    record
      ..state = _stateByName(value['st']?.toString())
      ..updatedAt = _parseTime(value['up'])
      ..lastSearchSuccessAt = _parseTime(value['ls'])
      ..lastDetailSuccessAt = _parseTime(value['ld'])
      ..lastEmptyAt = _parseTime(value['le'])
      ..lastBusyAt = _parseTime(value['lb'])
      ..lastNeedsAuthAt = _parseTime(value['ln'])
      ..lastUnknownAt = _parseTime(value['lu'])
      ..lastNetworkErrorAt = _parseTime(value['lne'])
      ..unhealthySince = _parseTime(value['us'])
      ..searchVerified = value['sv'] == true
      ..detailVerified = value['dv'] == true
      ..legacyVerified = value['lg'] == true
      ..unknownCount = _readInt(value['uc'])
      ..networkErrorCount = _readInt(value['nec'])
      ..detailFailureCount = _readInt(value['df'])
      ..consecutiveTimeouts = _readInt(value['ct'])
      ..consecutiveFailures = _readInt(value['cf'])
      ..consecutiveFaults = _readInt(value['cfa'])
      ..consecutiveSuccesses = _readInt(value['cs'])
      ..searchSuccessCount = _readInt(value['soc'])
      ..detailSuccessCount = _readInt(value['doc'])
      ..lastChangeReason = value['rs']?.toString() ?? 'restored';
    final keywords = value['kw'];
    record.searchHitKeywords
      ..clear()
      ..addAll(
        keywords is List
            ? keywords
                  .map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .take(kSearchHitKeywordMemory)
            : const <String>[],
      );
    final playbackIndex = _readInt(value['pb']);
    record.playback = playbackIndex >= 0 && playbackIndex < PlaybackLevel.values.length
        ? PlaybackLevel.values[playbackIndex]
        : PlaybackLevel.notTested;
    // 人工隔离的记录：自动段恢复后状态仍由人工隔离主导（canParticipateAt 里判）。
    if (record.manualIsolated) {
      record.lastChangeReason = 'manual_isolated';
    }
    // 兜底：恢复出 verified 但没有能力证据的历史记录，降为 candidate。
    if (record.state == SourceHealthState.verified &&
        !record.searchVerified &&
        !record.detailVerified) {
      record
        ..legacyVerified = true
        ..state = SourceHealthState.candidate
        ..lastChangeReason = 'legacy_verified_needs_detail';
    }
    record.updatedAt ??= at;
  }

  static String? _writeTime(DateTime? value) =>
      value?.millisecondsSinceEpoch.toString();

  static DateTime? _parseTime(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) {
        return DateTime.fromMillisecondsSinceEpoch(parsed);
      }
    }
    return null;
  }

  static int _readInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  static SourceHealthState _stateByName(String? name) {
    for (final state in SourceHealthState.values) {
      if (state.name == name) {
        return state;
      }
    }
    return SourceHealthState.candidate;
  }

  /// 有变化就排队落盘（[kHealthSaveDebounce] 内多次变化只写一次）。
  void _touch() {
    if (_persistence == null || _restoring) {
      return;
    }

    _saveTimer?.cancel();
    _saveTimer = Timer(kHealthSaveDebounce, () {
      unawaited(flush());
    });
  }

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
    // 指纹还没算出来（订阅未解析完）：这不是"配置变了"，不能拿它当降级依据。
    if (version.isEmpty) {
      return;
    }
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
        ..consecutiveFaults = 0
        ..consecutiveSuccesses = 0
        ..unhealthySince = null
        // 能力标记跟着配置走：`ext`/`type` 变了，"上次能搜到/能打开详情"就不再可信。
        ..searchVerified = false
        ..detailVerified = false
        ..lastChangeReason = 'config_changed'
        ..updatedAt = at;
      record.searchHitKeywords.clear();
      if (record.manualIsolated) {
        continue;
      }
      if (record.state == SourceHealthState.unhealthy ||
          record.state == SourceHealthState.verified) {
        record.state = SourceHealthState.candidate;
      }
    }

    _touch();
  }

  /// 旧口径兼容：P2-06-2 的 `verified` 只代表「两次搜索命中」。
  ///
  /// 升级后这类记录不再等价于"站点可用"（详情能力未被验证过），因此统一降回
  /// [SourceHealthState.candidate]，并用 [SourceHealthRecord.legacyVerified] 留痕。
  /// 只对**确实没有**搜索/详情能力标记的历史记录生效，避免误伤新记录。
  int applyLegacyCompatibility({DateTime? now}) {
    final at = now ?? DateTime.now();
    var demoted = 0;
    for (final record in _records.values) {
      final looksLegacy = record.state == SourceHealthState.verified &&
          !record.searchVerified &&
          !record.detailVerified;
      if (!looksLegacy) {
        continue;
      }
      record
        ..legacyVerified = true
        ..state = SourceHealthState.candidate
        ..consecutiveSuccesses = 0
        ..lastChangeReason = 'legacy_verified_needs_detail'
        ..updatedAt = at;
      demoted += 1;
    }
    if (demoted > 0) {
      _touch();
    }
    return demoted;
  }

  SourceHealthRecord recordOf(String siteKey) => _records.putIfAbsent(
    siteKey,
    () => SourceHealthRecord(siteKey: siteKey, configVersion: configVersion),
  );

  bool canParticipate(String siteKey) => recordOf(siteKey).canParticipate;

  /// 带时间轴的参与判定（半开试探窗口按 [now] 计算）。
  bool canParticipateAt(String siteKey, {DateTime? now}) =>
      recordOf(siteKey).canParticipateAt(now: now);

  /// 该源是否已冷却到期、可以放行一次半开探测。
  bool isHalfOpenAt(String siteKey, {DateTime? now}) =>
      recordOf(siteKey).isHalfOpenAt(now: now);

  /// 领取半开探测名额；false 表示这一轮不应再请求它。
  bool claimHalfOpenProbe(String siteKey, {DateTime? now}) =>
      recordOf(siteKey).claimHalfOpenProbe(now: now);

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
  /// [keyword] 只用于判定「不同关键词」：同一个词连搜 100 次也不算搜索能力验证。
  /// 返回值是本次是否**发生了变化**，方便调用方决定要不要打日志。
  bool recordSearch(
    String siteKey,
    HealthOutcome outcome, {
    DateTime? now,
    String? keyword,
  }) {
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
        final trimmed = keyword?.trim() ?? '';
        if (trimmed.isNotEmpty &&
            record.searchHitKeywords.length < kSearchHitKeywordMemory) {
          record.searchHitKeywords.add(trimmed);
        }
        if (record.searchHitKeywords.length >= kSearchDistinctKeywords) {
          record.searchVerified = true;
        }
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
      case HealthOutcome.networkError:
        // 明确的网络错误：计入真实故障，但单独留一个可解释的原因。
        record
          ..networkErrorCount += 1
          ..consecutiveFailures += 1
          ..consecutiveFaults += 1
          ..consecutiveSuccesses = 0
          ..lastNetworkErrorAt = at;
        if (record.consecutiveFaults >= kHealthFailureThreshold) {
          record
            ..state = SourceHealthState.unhealthy
            ..unhealthySince = at
            ..lastChangeReason = 'consecutive_network_errors('
                '${record.networkErrorCount})';
        }
      case HealthOutcome.unknown:
        // 内核吞了异常，Dart 侧只看到"空"：既不算成功也不算失败，只留痕。
        record
          ..unknownCount += 1
          ..lastUnknownAt = at;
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

    final changed = record.state != before || record.lastChangeReason != beforeReason;
    // 计数变化也要落盘（否则重启后连续超时清零，降级判定被架空）。
    _touch();
    return changed;
  }
  /// 详情回源结果。
  ///
  /// 与搜索能力**分开**记：一次成功就把 [SourceHealthRecord.detailVerified] 置真，
  /// 失败只累加 [SourceHealthRecord.detailFailureCount]，不影响搜索准入
  /// （详情失败可能是单集数据坏，不代表这个源搜不动）。
  bool recordDetail(
    String siteKey, {
    required bool success,
    String? vodId,
    DateTime? now,
  }) {
    final record = recordOf(siteKey);
    final at = now ?? DateTime.now();
    record.updatedAt = at;
    if (success) {
      record
        ..detailSuccessCount += 1
        ..detailVerified = true
        ..lastDetailSuccessAt = at;
      _touch();
      return true;
    }
    record
      ..detailFailureCount += 1
      ..lastChangeReason = 'detail_failed${vodId == null ? '' : '($vodId)'}';
    _touch();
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
      ..updatedAt = now ?? _clock();
    _touch();
    return true;
  }

  /// 人工隔离（优先级最高）。自动恢复不会解除它。
  ///
  /// [source] 只用于追溯"谁下的手"（当前只有 `operator`），不参与任何判定。
  void isolateManually(
    String siteKey,
    String reason, {
    DateTime? now,
    String source = 'operator',
  }) {
    recordOf(siteKey)
      ..manualIsolated = true
      ..manualReason = reason
      ..manualIsolatedAt = now ?? _clock()
      ..manualSource = source
      ..lastChangeReason = 'manual_isolated'
      ..updatedAt = now ?? _clock();
    _touch();
  }

  /// 解除人工隔离；站点回到 [SourceHealthState.candidate]，需要重新验证。
  void releaseManualIsolation(String siteKey, {DateTime? now}) {
    final record = recordOf(siteKey)
      ..manualIsolated = false
      ..manualReason = null
      ..manualIsolatedAt = null
      ..manualSource = null
      ..lastChangeReason = 'manual_released'
      ..updatedAt = now ?? _clock();
    if (record.state != SourceHealthState.unhealthy) {
      record.state = SourceHealthState.candidate;
    }
    record.consecutiveSuccesses = 0;
    _touch();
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
        // 升到 verified 必须有**两种能力**：搜索（两个不同关键词）与详情回源。
        // 只靠搜索成功绝不足以宣称"这个源可用"——它可能详情一直解析不了。
        if (!record.searchVerified) {
          record.lastChangeReason =
              'search_hits_incomplete(${record.consecutiveSuccesses})';
        } else if (!record.detailVerified) {
          record.lastChangeReason = 'awaiting_detail_verified';
        } else if (record.consecutiveSuccesses >= kHealthRecoveryPromotions) {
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
