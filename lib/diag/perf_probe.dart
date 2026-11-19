import 'dart:async';
import 'dart:math' as math;

import 'package:m3_catvod/diag/diag_log.dart';

/// 主 Isolate 响应度量。
///
/// 为什么需要它：B 阶段真机出现过「点击 → `AGG plan` 相隔 52 s」，但**日志时间差
/// 本身不能证明是哪个函数阻塞的**。这里同时量三件事，互相独立：
///
/// 1. **事件循环滞后**（[maxLagMs]）：每 [tick] 定时器应准时触发，实际被推迟多久，
///    就是主 Isolate 被占住多久（CPU 计算或同步 IO 都算）。
/// 2. **命名区间耗时**（[measure]/[span]）：把可疑段落单独计时，回答「是谁」。
/// 3. **计数**：区间调用次数，用于发现「一次搜索里被调了 N 千次」这类问题。
///
/// 只做度量，不改业务；所有输出都走 [sourceLog]，与既有诊断日志同一条链路
/// （因此也会被日志批量写盘一并优化）。
class PerfProbe {
  PerfProbe._();

  static final PerfProbe instance = PerfProbe._();

  static const Duration tick = Duration(milliseconds: 50);

  Timer? _watchdog;
  DateTime? _lastTick;
  int _totalLagMs = 0;
  int _maxLagMs = 0;
  int _lateTicks = 0;
  int _ticks = 0;

  final Map<String, _Span> _spans = <String, _Span>{};

  /// 打开事件循环看门狗。重复调用无副作用。
  void startWatchdog() {
    if (_watchdog != null) {
      return;
    }
    _lastTick = DateTime.now();
    _watchdog = Timer.periodic(tick, (_) {
      final DateTime now = DateTime.now();
      final int delta = now.difference(_lastTick!).inMilliseconds;
      _lastTick = now;
      _ticks++;
      final int lag = delta - tick.inMilliseconds;
      if (lag > 0) {
        _totalLagMs += lag;
        _lateTicks++;
        _maxLagMs = math.max(_maxLagMs, lag);
      }
    });
  }

  void stopWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  /// 量一段同步/异步代码。
  Future<T> measure<T>(String name, Future<T> Function() body) async {
    final Stopwatch watch = Stopwatch()..start();
    try {
      return await body();
    } finally {
      _record(name, watch.elapsedMicroseconds);
    }
  }

  /// 同步版本（纯 CPU 段）。
  T measureSync<T>(String name, T Function() body) {
    final Stopwatch watch = Stopwatch()..start();
    try {
      return body();
    } finally {
      _record(name, watch.elapsedMicroseconds);
    }
  }

  /// 手动区间：`final s = PerfProbe.instance.begin('x'); ...; s.end();`
  PerfSpan begin(String name) => PerfSpan._(this, name, Stopwatch()..start());

  void _record(String name, int micros) {
    final _Span span = _spans.putIfAbsent(name, _Span.new);
    span.count++;
    span.totalMicros += micros;
    span.maxMicros = math.max(span.maxMicros, micros);
  }

  /// 把累计结果打一行并清零。建议在聚合搜索结束时调用一次。
  void flush(String scene) {
    final int lag = _maxLagMs;
    final int avgLag = _ticks == 0 ? 0 : _totalLagMs ~/ _ticks;
    final StringBuffer buffer = StringBuffer()
      ..write('PERF $scene lag_max=${lag}ms lag_avg=${avgLag}ms ')
      ..write('late_ticks=$_lateTicks/$_ticks');
    final List<String> names = _spans.keys.toList()..sort();
    for (final String name in names) {
      final _Span span = _spans[name]!;
      final int avg = span.count == 0 ? 0 : span.totalMicros ~/ span.count;
      buffer
        ..write(' | ')
        ..write(name)
        ..write(' n=')
        ..write(span.count)
        ..write(' total=')
        ..write(span.totalMicros ~/ 1000)
        ..write('ms avg=')
        ..write(avg ~/ 1000)
        ..write('ms max=')
        ..write(span.maxMicros ~/ 1000)
        ..write('ms');
    }
    sourceLog(buffer.toString());
    _spans.clear();
    _maxLagMs = 0;
    _totalLagMs = 0;
    _lateTicks = 0;
    _ticks = 0;
    _lastTick = DateTime.now();
  }

  /// 仅测试用。
  void resetForTest() {
    _spans.clear();
    _maxLagMs = 0;
    _totalLagMs = 0;
    _lateTicks = 0;
    _ticks = 0;
  }
}

class _Span {
  int count = 0;
  int totalMicros = 0;
  int maxMicros = 0;
}

class PerfSpan {
  PerfSpan._(this._probe, this._name, this._watch);

  final PerfProbe _probe;
  final String _name;
  final Stopwatch _watch;
  bool _ended = false;

  void end() {
    if (_ended) {
      return;
    }
    _ended = true;
    _probe._record(_name, _watch.elapsedMicroseconds);
  }
}
