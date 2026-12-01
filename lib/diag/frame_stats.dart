import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

import 'package:m3_catvod/diag/diag_log.dart';

/// 一帧的耗时摘要（微秒）。
class FrameSummary {
  const FrameSummary({
    required this.frames,
    required this.p50,
    required this.p90,
    required this.p99,
    required this.worst,
    required this.janky,
  });

  /// 统计了多少帧。
  final int frames;

  /// 三分位与最坏值，单位微秒（含 build + raster 的总和）。
  final int p50;
  final int p90;
  final int p99;
  final int worst;

  /// 超过两帧预算（默认 60Hz 下的 33.4ms）的帧数。
  final int janky;

  double get jankyPercent => frames == 0 ? 0 : janky * 100 / frames;

  double get p90Ms => p90 / 1000;
  double get p50Ms => p50 / 1000;
  double get p99Ms => p99 / 1000;
  double get worstMs => worst / 1000;

  @override
  String toString() =>
      'frames=$frames p50=${p50Ms.toStringAsFixed(1)}ms '
      'p90=${p90Ms.toStringAsFixed(1)}ms p99=${p99Ms.toStringAsFixed(1)}ms '
      'worst=${worstMs.toStringAsFixed(1)}ms '
      'janky=$janky(${jankyPercent.toStringAsFixed(1)}%)';
}

/// 纯函数：把每帧总耗时（微秒）汇总成摘要。
///
/// 抽出来是为了能在单测里用构造数据验证分位数与 jank 判定，
/// 而不是只看真机日志里的一行数字。
FrameSummary summarizeFrames(
  List<int> totalMicros, {
  int budgetMicros = 16667,
}) {
  if (totalMicros.isEmpty) {
    return const FrameSummary(
      frames: 0,
      p50: 0,
      p90: 0,
      p99: 0,
      worst: 0,
      janky: 0,
    );
  }
  final List<int> sorted = List<int>.of(totalMicros)..sort();
  int at(double q) {
    final int index = ((sorted.length - 1) * q).round().clamp(
      0,
      sorted.length - 1,
    );
    return sorted[index];
  }

  // 两帧预算：一帧扛不住还能靠下一帧补，超过就是肉眼可感的卡顿。
  final int jankBudget = budgetMicros * 2;
  return FrameSummary(
    frames: sorted.length,
    p50: at(0.5),
    p90: at(0.9),
    p99: at(0.99),
    worst: sorted.last,
    janky: sorted.where((int us) => us > jankBudget).length,
  );
}

/// 采集 UI 线程 build 与光栅化耗时，按窗口汇总后写进设备日志。
///
/// 默认关闭：只有带 `--dart-define=M3_FRAME_STATS=true` 构建的包才会采集，
/// 避免正式包里多一条常驻回调。日志走 `sourceLog`（落 `files/source_03_b.log`），
/// 用 `adb shell cat ...` 就能读，不依赖 logcat 缓冲。
class FrameStats {
  FrameStats({this.window = const Duration(seconds: 3)});

  final Duration window;

  bool _running = false;
  final List<int> _buffer = <int>[];

  /// 本轮窗口里超预算帧的 build/raster 明细（最多 5 条）。
  final List<String> _slow = <String>[];
  DateTime? _windowStart;
  Timer? _timer;

  static bool get enabled => const bool.fromEnvironment('M3_FRAME_STATS');

  void start() {
    if (_running || !enabled) {
      return;
    }
    _running = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _windowStart = DateTime.now();
    _startedAt = _windowStart;
    sourceLog('FRAME_STATS start window=${window.inMilliseconds}ms');
    _markFirstFrame();
  }

  DateTime? _startedAt;
  bool _firstFrameLogged = false;

  /// 单独记下**第一帧**的 build / raster 拆分，并标出相对启动的耗时。
  ///
  /// 汇总窗口里的 `worst` 只知道「有一记长帧」，不知道长在哪；启动卡顿的
  /// 修法在 build 与 raster 上是两回事，所以这里把两者分开记一次。
  void _markFirstFrame() {
    SchedulerBinding.instance.addTimingsCallback((List<FrameTiming> timings) {
      if (_firstFrameLogged || timings.isEmpty) {
        return;
      }
      _firstFrameLogged = true;
      final FrameTiming t = timings.first;
      final DateTime? started = _startedAt;
      final int sinceStartMs = started == null
          ? -1
          : DateTime.now().difference(started).inMilliseconds;
      sourceLog(
        'FRAME_STATS first_frame '
        'build=${(t.buildDuration.inMicroseconds / 1000).toStringAsFixed(1)}ms '
        'raster=${(t.rasterDuration.inMicroseconds / 1000).toStringAsFixed(1)}ms '
        'total=${(t.totalSpan.inMicroseconds / 1000).toStringAsFixed(1)}ms '
        'vsync_overhead=${(t.vsyncOverhead.inMicroseconds / 1000).toStringAsFixed(1)}ms '
        'since_start=${sinceStartMs}ms',
      );
    });
  }

  void stop() {
    if (!_running) {
      return;
    }
    _running = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _timer?.cancel();
    _timer = null;
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final FrameTiming timing in timings) {
      // build + raster 才是用户可感的一帧；两者并行时取较大值更接近真实占用，
      // 这里按 Flutter 官方 recommended 口径用 totalSpan。
      _buffer.add(timing.totalSpan.inMicroseconds);
      // 只有超过两帧预算的帧才留明细，避免日志被刷爆。
      if (timing.totalSpan.inMicroseconds > 33334 && _slow.length < 5) {
        _slow.add(
          'build=${(timing.buildDuration.inMicroseconds / 1000).toStringAsFixed(1)}ms '
          'raster=${(timing.rasterDuration.inMicroseconds / 1000).toStringAsFixed(1)}ms '
          'total=${(timing.totalSpan.inMicroseconds / 1000).toStringAsFixed(1)}ms',
        );
      }
    }
    final DateTime? start = _windowStart;
    if (start == null) {
      return;
    }
    if (DateTime.now().difference(start) < window) {
      return;
    }
    _flush();
  }

  void _flush() {
    if (_buffer.isEmpty) {
      _windowStart = DateTime.now();
      return;
    }
    final FrameSummary summary = summarizeFrames(_buffer);
    sourceLog('FRAME_STATS $summary');
    for (int i = 0; i < _slow.length; i++) {
      sourceLog('FRAME_STATS slow[$i] ${_slow[i]}');
    }
    _slow.clear();
    _buffer.clear();
    _windowStart = DateTime.now();
  }

  /// 真机脚本里用来「立刻拿到当前窗口」。
  void flushNow() => _flush();

  void resetForTest() {
    _buffer.clear();
    _windowStart = DateTime.now();
    _timer?.cancel();
    _timer = null;
    _running = false;
  }

  /// 让 `math` 在裁剪后仍被引用（保留 round 语义的显式依赖）。
  static int percentileIndex(int length, double q) =>
      math.max(0, ((length - 1) * q).round());
}
