import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_store.dart';

/// SOURCE-P2-08B1：播放诊断记录器（单例 + 可注入实例，便于测试）。
///
/// 职责只有三件：
/// 1. 维护一次播放会话的 `sid` / `ep`；
/// 2. 把事件按白名单序列化成一行 JSON 并交给 [DiagFileStore]（串行、失败静默）；
/// 3. 在内存保留最近 [maxMemory] 条，并提供按 `host_domain + ±3 s` 的
///    **近似**关联（标 `corr=time`，绝不当作精确会话链）。
class PlaybackDiag {
  PlaybackDiag({
    DiagFileStore? store,
    this.maxMemory = 500,
    this.correlationWindow = const Duration(seconds: 3),
    DateTime Function()? clock,
    Random? random,
    this.appVersion = '',
    this.configVersion = '',
  })  : store = store ?? DiagFileStore(),
        _clock = clock ?? DateTime.now,
        _random = random ?? Random.secure();

  static PlaybackDiag instance = PlaybackDiag();

  final DiagFileStore store;
  final int maxMemory;
  final Duration correlationWindow;
  final DateTime Function() _clock;
  final Random _random;

  /// `versionName+versionCode`（由调用方注入，缺省空串）。
  final String appVersion;

  /// 配置指纹前 12 字符（如 `fp2:caa8f739`）。
  ///
  /// 配置比诊断器晚就绪（订阅是异步的），所以这里可在运行期补写一次；
  /// 只影响后续事件，不回溯改写已落盘记录。
  String configVersion;

  /// 由配置指纹处调用（幂等，值相同则什么都不做）。
  void configureConfig(String version) {
    if (version.isEmpty || version == configVersion) {
      return;
    }
    configVersion = version;
  }

  /// 总开关：关闭后 `emit` 直接返回，不写盘也不进内存。
  bool enabled = true;

  String _sid = '';
  int _ep = 0;
  String _site = '';
  String _flag = '';
  DateTime? _sessionStartedAt;

  /// 最近一条「Dart 侧」事件时间，用于代理事件的 ±窗口近似关联。
  DateTime? _lastEventAt;

  /// 已经记过 `playback_released` 的会话 id（同一会话只记一次）。
  String _releasedSid = '';

  final List<Map<String, Object?>> _recent = <Map<String, Object?>>[];

  /// 因白名单丢弃的键总数（诊断自身健康度）。
  int droppedKeys = 0;

  /// 因关闭开关被丢弃的事件数。
  int skippedWhenDisabled = 0;

  String get sid => _sid;
  int get ep => _ep;
  DateTime? get sessionStartedAt => _sessionStartedAt;

  /// 最近事件（拷贝，最多 [maxMemory] 条）。
  List<Map<String, Object?>> get recent =>
      List<Map<String, Object?>>.unmodifiable(_recent);

  /// 开启一次播放会话：生成新 `sid`，`ep` 归零。
  ///
  /// P2-08B2-1：如果上一次会话还没被显式释放（播放页退出后仍被 keep-alive 保留），
  /// 这里先用 `session_replaced` 补一条 `playback_released`——保证任何 `sid`
  /// 都不会留下「有开始没结束」的悬空会话；若上次已释放，则不重复记录。
  String startSession({String site = '', String flag = ''}) {
    if (_sid.isNotEmpty && _releasedSid != _sid) {
      _endSession('session_replaced');
    }
    _sid = newSessionId(_random);
    _ep = 0;
    _site = site;
    _flag = flag;
    _sessionStartedAt = _clock();
    return _sid;
  }

  /// 结束当前会话并记一次 `playback_released`（同一会话只记一次）。
  ///
  /// [reason]：`dispose`（页面真正销毁）/ `session_replaced`（新会话顶掉旧会话）。
  DiagRecord? endSession(String reason) => _endSession(reason);

  DiagRecord? _endSession(String reason) {
    if (_sid.isEmpty || _releasedSid == _sid) {
      return null;
    }
    final DateTime started = _sessionStartedAt ?? _clock();
    final int ms = _clock().difference(started).inMilliseconds;
    final String released = _sid;
    _releasedSid = released;
    // 释放后清空当前会话：此后到达的 Dart/代理事件不再借用已结束的 sid，
    // 统一记 `sid=-`；下一条 `startSession` 才会生成新的 sid。
    _sid = '';
    return emit(
      DiagEvent.playbackReleased,
      stage: DiagStage.release,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'reason': reason,
        'streams_open': 0,
        'ms': ms < 0 ? 0 : ms,
      },
      sidOverride: released,
    );
  }

  /// 会话内重建（刷新/重试/切集）：`ep + 1`，`sid` 不变。
  int nextEpoch() => ++_ep;

  /// 追加事件。返回 null 表示被丢弃（关闭/白名单全丢），否则返回记录。
  DiagRecord? emit(
    DiagEvent evt, {
    DiagStage stage = DiagStage.playback,
    DiagOutcome outcome = DiagOutcome.unobserved,
    Map<String, Object?> payload = const <String, Object?>{},
    String? site,
    String? flag,
    DateTime? at,
    String? sidOverride,
  }) {
    if (!enabled) {
      skippedWhenDisabled++;
      return null;
    }
    final DiagRecord record = DiagRecord(
      evt: evt,
      sid: (sidOverride != null && sidOverride.isNotEmpty)
          ? sidOverride
          : (_sid.isEmpty ? '-' : _sid),
      ep: _ep,
      stage: stage,
      outcome: outcome,
      ts: at ?? _clock(),
      site: site ?? _site,
      flag: flag ?? _flag,
      app: appVersion,
      cfg: configVersion,
      payload: payload,
    );
    droppedKeys += record.droppedKeys;
    final Map<String, Object?> json = record.toJson();
    _lastEventAt = record.ts;
    _recent.add(json);
    if (_recent.length > maxMemory) {
      _recent.removeRange(0, _recent.length - maxMemory);
    }
    // 失败已在 store 内吞掉并计数，这里不 await、不抛。
    unawaited(store.append(jsonEncode(json)));
    return record;
  }

  /// 代理侧事件（P2-08B2-1）：master / variant / segment。
  ///
  /// 代理线程只知道上游主机与自己的时间，不知道 `sid`，所以这里只能做
  /// **时间近似**：与最近一条 Dart 侧事件相差不超过 [correlationWindow] 时，
  /// 复用当前 `sid` 并标 `corr=time`；否则写明 `sid=-`、`outcome=unobserved`，
  /// 绝不伪造关联。
  DiagRecord? emitProxy(
    DiagEvent evt, {
    required String host,
    int? status,
    int? bytes,
    int? count,
    int? ms,
    bool? range,
    bool? hasMap,
    bool? hasKey,
    bool? byterange,
    String? ctClass,
    DateTime? at,
  }) {
    if (!enabled) {
      skippedWhenDisabled++;
      return null;
    }
    final DateTime when = at ?? _clock();
    final DateTime? last = _lastEventAt;
    final bool matched = _sid.isNotEmpty &&
        last != null &&
        when.difference(last).inMilliseconds.abs() <=
            correlationWindow.inMilliseconds;

    final Map<String, Object?> payload = <String, Object?>{};
    final String hostDomain = registrableDomain(host);
    switch (evt) {
      case DiagEvent.hlsMasterReceived:
        payload['host_domain'] = hostDomain;
        payload['bytes'] = bytes ?? -1;
        payload['variant_count'] = count ?? 0;
        break;
      case DiagEvent.hlsVariantReceived:
        payload['host_domain'] = hostDomain;
        payload['bytes'] = bytes ?? -1;
        payload['segments'] = count ?? 0;
        payload['has_map'] = hasMap ?? false;
        payload['has_key'] = hasKey ?? false;
        payload['byterange'] = byterange ?? false;
        break;
      case DiagEvent.hlsSegmentReceived:
        payload['host_domain'] = hostDomain;
        payload['status'] = status ?? 0;
        payload['bytes'] = bytes ?? -1;
        payload['has_range'] = range ?? false;
        payload['ct_class'] = ctClass ?? 'other';
        break;
      default:
        return null;
    }
    payload['ms'] = ms ?? 0;
    payload['corr'] = 'time';

    final DiagRecord record = DiagRecord(
      evt: evt,
      sid: matched ? _sid : '-',
      ep: _ep,
      stage: DiagStage.proxy,
      outcome: matched ? DiagOutcome.success : DiagOutcome.unobserved,
      ts: when,
      site: _site,
      flag: _flag,
      app: appVersion,
      cfg: configVersion,
      payload: payload,
    );
    droppedKeys += record.droppedKeys;
    final Map<String, Object?> json = record.toJson();
    _recent.add(json);
    if (_recent.length > maxMemory) {
      _recent.removeRange(0, _recent.length - maxMemory);
    }
    unawaited(store.append(jsonEncode(json)));
    return record;
  }

  /// 代理事件（B1 无 sid）：按 `host_domain + ±[correlationWindow]` 近似归并。
  ///
  /// 返回的每条都带上 `corr=time`，调用方必须把它当**近似**关联，
  /// 不得据此判断「这条分片属于这次播放」。只用于统计。
  List<Map<String, Object?>> matchByTime({
    required String hostDomain,
    required DateTime at,
  }) {
    final DateTime from = at.subtract(correlationWindow);
    final DateTime to = at.add(correlationWindow);
    return _recent
        .where((Map<String, Object?> e) {
          if (e['host_domain'] != hostDomain) {
            return false;
          }
          final DateTime? ts = DateTime.tryParse('${e['ts']}');
          if (ts == null) {
            return false;
          }
          final DateTime local = ts.toLocal();
          return !local.isBefore(from) && !local.isAfter(to);
        })
        .map((Map<String, Object?> e) => <String, Object?>{...e, 'corr': 'time'})
        .toList(growable: false);
  }

  /// 等所有待写事件落盘（测试/退出时用）。
  Future<void> flush() => store.drain();

  /// SOURCE-P2-08B2-2：清空内存副本（设置页「清空记录」用）。
  ///
  /// 只动内存，不动文件、不动会话状态 —— 文件由 [DiagFileStore.clear] 负责，
  /// 两者一起调用才是「清空记录」的完整语义。
  void clearMemory() {
    _recent.clear();
    _lastEventAt = null;
  }

  /// 释放：排空队列并停止接受写入。
  Future<void> dispose() async {
    enabled = false;
    await store.close();
  }
}
