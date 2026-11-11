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
  String startSession({String site = '', String flag = ''}) {
    _sid = newSessionId(_random);
    _ep = 0;
    _site = site;
    _flag = flag;
    _sessionStartedAt = _clock();
    return _sid;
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
  }) {
    if (!enabled) {
      skippedWhenDisabled++;
      return null;
    }
    final DiagRecord record = DiagRecord(
      evt: evt,
      sid: _sid.isEmpty ? '-' : _sid,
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
    _recent.add(json);
    if (_recent.length > maxMemory) {
      _recent.removeRange(0, _recent.length - maxMemory);
    }
    // 失败已在 store 内吞掉并计数，这里不 await、不抛。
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

  /// 释放：排空队列并停止接受写入。
  Future<void> dispose() async {
    enabled = false;
    await store.close();
  }
}
