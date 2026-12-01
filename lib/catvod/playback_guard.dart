// 播放期采样与换路判定的「会话」对象。
//
// 播放页只要在已有的进度回调里调 [PlaybackGuard.recordSample]，
// 就能拿到「要不要换壳内 /chunk 取流」的结论，判定细节全在
// drive_slow_switch.dart 里，播放页不重复实现。
//
// 上游依据：MisaTV lib/services/player/drive_slow_switch.dart +
// network_speed_smoother.dart（GPL-3.0，与本项目同协议）。
import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'drive_slow_switch.dart';

/// 采样后能给出的动作。只有「换壳内取流」是这一层能决定的，
/// 换线/换内核属于失败分类（playback_failure.dart）的职责。
enum PlaybackGuardAction {
  /// 继续观看
  none,

  /// 换成壳内 `/chunk` 取流
  switchToChunk,
}

/// 播放期采样会话。
class PlaybackGuard {
  PlaybackGuard({
    NetworkSpeedSmoother? smoother,
    Duration? sampleInterval,
    double? lowSpeedBytesPerSecond,
  }) : _smoother = smoother ?? NetworkSpeedSmoother(),
       _sampleInterval =
           sampleInterval ?? DriveSlowSwitchPolicy.sampleInterval,
       _lowSpeed =
           lowSpeedBytesPerSecond ?? DriveSlowSwitchPolicy.lowSpeedBytesPerSecond;

  final NetworkSpeedSmoother _smoother;
  final Duration _sampleInterval;
  final double _lowSpeed;

  /// 已累计的有效采样数。
  int get samples => _samples;
  int _samples = 0;

  /// 连续缓冲（卡住）采样数。
  int get stallSamples => _stallSamples;
  int _stallSamples = 0;

  /// 连续低速采样数。
  int get lowSpeedSamples => _lowSpeedSamples;
  int _lowSpeedSamples = 0;

  /// 平滑后的速率（字节/秒），用于日志与诊断。
  double get smoothedBytesPerSecond => _smoother.average;

  /// 本次窗口内累计的时长与字节。
  Duration _window = Duration.zero;
  int _bytes = 0;

  /// 吞掉一次采样。
  ///
  /// [bytes] 与 [elapsed] 是**自上次调用以来**的增量；[buffering] 表示这段
  /// 时间播放器停在缓冲态。窗口未满 [DriveSlowSwitchPolicy.sampleInterval]
  /// 时只累计、不判定，返回 [PlaybackGuardAction.none]。
  PlaybackGuardAction recordSample({
    required int bytes,
    required Duration elapsed,
    required bool buffering,
    required bool isDriveCdn,
    required bool isJarSpider,
    required bool alreadyRetried,
  }) {
    if (elapsed <= Duration.zero) {
      return PlaybackGuardAction.none;
    }
    _window += elapsed;
    _bytes += math.max(0, bytes);
    if (_window < _sampleInterval) {
      return PlaybackGuardAction.none;
    }

    final double seconds = _window.inMicroseconds / Duration.microsecondsPerSecond;
    final double rate = _bytes / seconds;
    _window = Duration.zero;
    _bytes = 0;

    _samples += 1;
    _smoother.add(rate);

    if (buffering) {
      _stallSamples += 1;
    } else {
      _stallSamples = 0;
    }

    if (rate < _lowSpeed) {
      _lowSpeedSamples += 1;
    } else {
      _lowSpeedSamples = 0;
    }

    if (DriveSlowSwitchPolicy.shouldSwitch(
      samples: _samples,
      stallSamples: _stallSamples,
      lowSpeedSamples: _lowSpeedSamples,
      isDriveCdn: isDriveCdn,
      isJarSpider: isJarSpider,
      alreadyRetried: alreadyRetried,
    )) {
      return PlaybackGuardAction.switchToChunk;
    }
    return PlaybackGuardAction.none;
  }

  /// 切换线路/集数后重置累计，避免上一路的低速样本污染下一路。
  void reset() {
    _samples = 0;
    _stallSamples = 0;
    _lowSpeedSamples = 0;
    _window = Duration.zero;
    _bytes = 0;
    _smoother.reset();
  }

  @override
  String toString() =>
      'PlaybackGuard(samples: $_samples, stall: $_stallSamples, '
      'low: $_lowSpeedSamples, rate: ${smoothedBytesPerSecond.toStringAsFixed(0)} B/s)';
}

/// 供日志/诊断使用的只读快照。
@immutable
class PlaybackGuardSnapshot {
  const PlaybackGuardSnapshot({
    required this.samples,
    required this.stallSamples,
    required this.lowSpeedSamples,
    required this.smoothedBytesPerSecond,
  });

  factory PlaybackGuardSnapshot.of(PlaybackGuard guard) =>
      PlaybackGuardSnapshot(
        samples: guard.samples,
        stallSamples: guard.stallSamples,
        lowSpeedSamples: guard.lowSpeedSamples,
        smoothedBytesPerSecond: guard.smoothedBytesPerSecond,
      );

  final int samples;
  final int stallSamples;
  final int lowSpeedSamples;
  final double smoothedBytesPerSecond;
}
