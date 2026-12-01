import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/playback_guard.dart';

const Duration _tick = Duration(seconds: 2);
const int _slowBytes = 1 * 1024 * 1024; // 0.5 MB/s，低于 2.5 MB/s 阈值
const int _fastBytes = 40 * 1024 * 1024; // 20 MB/s

PlaybackGuardAction _feed(
  PlaybackGuard guard, {
  required int times,
  required int bytes,
  required bool buffering,
  bool isDriveCdn = true,
  bool isJarSpider = true,
  bool alreadyRetried = false,
}) {
  PlaybackGuardAction last = PlaybackGuardAction.none;
  for (int i = 0; i < times; i++) {
    last = guard.recordSample(
      bytes: bytes,
      elapsed: _tick,
      buffering: buffering,
      isDriveCdn: isDriveCdn,
      isJarSpider: isJarSpider,
      alreadyRetried: alreadyRetried,
    );
  }
  return last;
}

void main() {
  test('采样窗口未满时只累计、不计样本', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = guard.recordSample(
      bytes: _slowBytes,
      elapsed: const Duration(milliseconds: 900),
      buffering: true,
      isDriveCdn: true,
      isJarSpider: true,
      alreadyRetried: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.samples, 0);
  });

  test('高码率且不缓冲：一直不换路', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = _feed(
      guard,
      times: 6,
      bytes: _fastBytes,
      buffering: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.samples, 6);
    expect(guard.lowSpeedSamples, 0);
    expect(guard.stallSamples, 0);
  });

  test('网盘直链持续低速 + 持续缓冲：第 4 个样本触发换壳内取流', () {
    final PlaybackGuard guard = PlaybackGuard();
    expect(
      _feed(guard, times: 3, bytes: _slowBytes, buffering: true),
      PlaybackGuardAction.none,
      reason: '样本不够 4 个时不该动',
    );
    expect(
      _feed(guard, times: 1, bytes: _slowBytes, buffering: true),
      PlaybackGuardAction.switchToChunk,
    );
    expect(guard.samples, 4);
    expect(guard.lowSpeedSamples, 4);
    expect(guard.stallSamples, 4);
  });

  test('低速但播放没有缓冲（在解码/暂停）：不换路', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = _feed(
      guard,
      times: 5,
      bytes: _slowBytes,
      buffering: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.stallSamples, 0);
  });

  test('非网盘直链：即使低速缓冲也不换', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = _feed(
      guard,
      times: 6,
      bytes: _slowBytes,
      buffering: true,
      isDriveCdn: false,
    );
    expect(action, PlaybackGuardAction.none);
  });

  test('非 jar 蜘蛛：即使低速缓冲也不换', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = _feed(
      guard,
      times: 6,
      bytes: _slowBytes,
      buffering: true,
      isJarSpider: false,
    );
    expect(action, PlaybackGuardAction.none);
  });

  test('已经重试过一次就不再换', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = _feed(
      guard,
      times: 6,
      bytes: _slowBytes,
      buffering: true,
      alreadyRetried: true,
    );
    expect(action, PlaybackGuardAction.none);
  });

  test('中途恢复高速会打断「连续低速」计数', () {
    final PlaybackGuard guard = PlaybackGuard();
    _feed(guard, times: 3, bytes: _slowBytes, buffering: true);
    _feed(guard, times: 1, bytes: _fastBytes, buffering: false);
    expect(guard.lowSpeedSamples, 0);
    expect(guard.stallSamples, 0);
    // 连续计数从 0 重新累计；但「样本总数 ≥ 4」是累计量，因此第 3 个低速样本时
    // stall=3、low=3、samples=7 已满足策略 → 触发换壳内取流（上游语义一致）。
    final PlaybackGuardAction first = _feed(
      guard,
      times: 2,
      bytes: _slowBytes,
      buffering: true,
    );
    expect(first, PlaybackGuardAction.none, reason: '连续计数只到 2，还不够 3');
    expect(guard.lowSpeedSamples, 2);
    final PlaybackGuardAction third = _feed(
      guard,
      times: 1,
      bytes: _slowBytes,
      buffering: true,
    );
    expect(third, PlaybackGuardAction.switchToChunk);
    expect(guard.lowSpeedSamples, 3);
  });

  test('reset 清空累计与平滑器', () {
    final PlaybackGuard guard = PlaybackGuard();
    _feed(guard, times: 5, bytes: _slowBytes, buffering: true);
    guard.reset();
    expect(guard.samples, 0);
    expect(guard.stallSamples, 0);
    expect(guard.lowSpeedSamples, 0);
    expect(guard.smoothedBytesPerSecond, 0);
  });

  test('平滑速率取 EWMA 平均，快照跟随', () {
    final PlaybackGuard guard = PlaybackGuard();
    _feed(guard, times: 1, bytes: 20 * 1024 * 1024, buffering: false);
    _feed(guard, times: 1, bytes: 4 * 1024 * 1024, buffering: false);
    // 首样本 10 MB/s，第二样本 2 MB/s → 0.3 权重 ≈ 7.6 MB/s
    expect(guard.smoothedBytesPerSecond, greaterThan(7 * 1024 * 1024));
    final PlaybackGuardSnapshot snapshot = PlaybackGuardSnapshot.of(guard);
    expect(snapshot.samples, 2);
    expect(snapshot.smoothedBytesPerSecond, guard.smoothedBytesPerSecond);
  });

  test('elapsed 为 0 时忽略（避免除零）', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = guard.recordSample(
      bytes: _slowBytes,
      elapsed: Duration.zero,
      buffering: true,
      isDriveCdn: true,
      isJarSpider: true,
      alreadyRetried: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.samples, 0);
  });
}
