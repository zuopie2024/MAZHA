// 移植自 MisaTV lib/services/player/drive_slow_switch.dart（GPL-3.0，与本项目同协议）
// 与 lib/services/player/network_speed_smoother.dart：把「网盘直链低速 → 换 /chunk
// 取流」的判定抽成纯函数，播放页只负责采样与执行换路。
import 'dart:math' as math;

/// 网盘直链持续低速时是否切换到壳内 `/chunk` 取流。
///
/// 背景（上游 2026-11-18 日志）：夸克/UC/百度直链即使能初始化，也可能长期只有
/// 1~2 MB/s，大 mkv 一直缓冲；壳内 serve host 的 `/chunk` 是另一条取流路径，
/// 同片实测能到 5~19 MB/s。
class DriveSlowSwitchPolicy {
  const DriveSlowSwitchPolicy._();

  /// 起播 / 尾部索引 / 首次 seek 的宽限期，期间不采样。
  static const Duration warmup = Duration(seconds: 8);

  /// 采样间隔。
  static const Duration sampleInterval = Duration(seconds: 2);

  /// 至少累计多少个样本才允许判定（4 个 ≈ 宽限期后 8 秒）。
  static const int minSamples = 4;

  /// 其中至少多少个样本处于 buffering。
  static const int minStallSamples = 3;

  /// 其中至少多少个样本低于低速阈值。
  static const int minLowSpeedSamples = 3;

  /// 低于该速率视为低速：按 1080p 高码率够用的下限取 2.5 MB/s。
  static const double lowSpeedBytesPerSecond = 2.5 * 1024 * 1024;

  static bool shouldSwitch({
    required int samples,
    required int stallSamples,
    required int lowSpeedSamples,
    required bool isDriveCdn,
    required bool isJarSpider,
    required bool alreadyRetried,
  }) {
    if (!isDriveCdn || !isJarSpider || alreadyRetried) {
      return false;
    }
    return samples >= minSamples &&
        stallSamples >= minStallSamples &&
        lowSpeedSamples >= minLowSpeedSamples;
  }
}

/// 码率采样平滑：EWMA + 峰值保持，避免单帧抖动直接触发换路。
class NetworkSpeedSmoother {
  NetworkSpeedSmoother({this.alpha = 0.3});

  /// 新样本权重（0~1）。越小越平滑、越迟钝。
  final double alpha;

  double _average = 0;
  double _peak = 0;
  int _samples = 0;

  double get average => _average;
  double get peak => _peak;
  int get samples => _samples;
  bool get hasSamples => _samples > 0;

  /// 吃进一个「每秒字节数」样本。
  void add(double bytesPerSecond) {
    final double value = bytesPerSecond.isFinite
        ? math.max(0, bytesPerSecond)
        : 0;
    if (_samples == 0) {
      _average = value;
      _peak = value;
    } else {
      _average = _average * (1 - alpha) + value * alpha;
      _peak = math.max(_peak, value);
    }
    _samples++;
  }

  /// 峰值跌破阈值说明整段都没快过，可用来区分「一直慢」和「偶发卡顿」。
  bool get peakBelowLowSpeed =>
      _peak > 0 && _peak < DriveSlowSwitchPolicy.lowSpeedBytesPerSecond;

  void reset() {
    _average = 0;
    _peak = 0;
    _samples = 0;
  }
}
