import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/playback_guard.dart';

const Duration _tick = Duration(seconds: 2);

/// 每次调用向前推进缓冲前沿 [advance]，墙钟走 [_tick]。
PlaybackGuardAction _advance(
  PlaybackGuard guard, {
  required Duration from,
  required Duration advance,
  required bool buffering,
  double speed = 1,
  bool isDriveCdn = true,
  bool isJarSpider = true,
  bool alreadyRetried = false,
  int times = 1,
  Duration Function(int index, Duration cursor)? nextBuffered,
}) {
  PlaybackGuardAction last = PlaybackGuardAction.none;
  Duration cursor = from;
  for (int i = 0; i < times; i++) {
    cursor = cursor + advance;
    last = guard.recordBufferedAdvance(
      buffered: nextBuffered?.call(i, cursor) ?? cursor,
      elapsed: _tick,
      buffering: buffering,
      playbackSpeed: speed,
      isDriveCdn: isDriveCdn,
      isJarSpider: isJarSpider,
      alreadyRetried: alreadyRetried,
    );
  }
  return last;
}

void main() {
  test('首次调用只登记基准，不判定', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = guard.recordBufferedAdvance(
      buffered: const Duration(seconds: 30),
      elapsed: _tick,
      buffering: true,
      isDriveCdn: true,
      isJarSpider: true,
      alreadyRetried: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.samples, 0);
  });

  test('缓冲前沿跟不上播放（0.1 倍速增长）+ 持续缓冲：累计到阈值后换壳内取流', () {
    final PlaybackGuard guard = PlaybackGuard();
    // 基准
    _advance(
      guard,
      from: const Duration(seconds: 10),
      advance: Duration.zero,
      buffering: true,
      times: 1,
    );
    // 注意：from 必须固定，否则每次 +2s 会让「前沿相对上次」的增量变成 2.2s/2s，
    // 看起来是健康速度（这是本条测试第一版失败的真实原因）。
    final List<PlaybackGuardAction> results = <PlaybackGuardAction>[
      for (int i = 0; i < 6; i++)
        _advance(
          guard,
          from: const Duration(seconds: 10),
          advance: const Duration(milliseconds: 200),
          buffering: true,
          times: 1,
        ),
    ];
    expect(results.first, PlaybackGuardAction.none);
    expect(results.last, PlaybackGuardAction.switchToChunk);
    expect(guard.lowSpeedSamples, greaterThanOrEqualTo(3));
  });

  test('缓冲前沿同步增长（≥0.6 倍速）：不换路', () {
    final PlaybackGuard guard = PlaybackGuard();
    _advance(
      guard,
      from: const Duration(seconds: 10),
      advance: Duration.zero,
      buffering: false,
    );
    final PlaybackGuardAction action = _advance(
      guard,
      from: const Duration(seconds: 10),
      advance: _tick,
      buffering: false,
      times: 6,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.lowSpeedSamples, 0);
  });

  test('前沿完全不动（硬卡住）：缓冲采样累计且判为低速', () {
    final PlaybackGuard guard = PlaybackGuard();
    _advance(
      guard,
      from: const Duration(seconds: 60),
      advance: Duration.zero,
      buffering: true,
    );
    final PlaybackGuardAction action = _advance(
      guard,
      from: const Duration(seconds: 60),
      advance: Duration.zero,
      buffering: true,
      times: 4,
    );
    expect(action, PlaybackGuardAction.switchToChunk);
    expect(guard.stallSamples, greaterThanOrEqualTo(3));
  });

  test('回退（拖动/换集）不当作低速，只重置窗口', () {
    final PlaybackGuard guard = PlaybackGuard();
    _advance(
      guard,
      from: const Duration(seconds: 100),
      advance: Duration.zero,
      buffering: true,
    );
    final PlaybackGuardAction action = guard.recordBufferedAdvance(
      buffered: const Duration(seconds: 5), // 往前拖
      elapsed: _tick,
      buffering: true,
      isDriveCdn: true,
      isJarSpider: true,
      alreadyRetried: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.samples, 0);
  });

  test('非网盘直链 / 非 jar / 已重试：三条护栏都拦住', () {
    for (final ({bool cdn, bool jar, bool retried}) probe
        in <({bool cdn, bool jar, bool retried})>[
      (cdn: false, jar: true, retried: false),
      (cdn: true, jar: false, retried: false),
      (cdn: true, jar: true, retried: true),
    ]) {
      final PlaybackGuard guard = PlaybackGuard();
      _advance(
        guard,
        from: const Duration(seconds: 10),
        advance: Duration.zero,
        buffering: true,
        isDriveCdn: probe.cdn,
        isJarSpider: probe.jar,
        alreadyRetried: probe.retried,
      );
      final PlaybackGuardAction action = _advance(
        guard,
        from: const Duration(seconds: 10),
        advance: Duration.zero,
        buffering: true,
        isDriveCdn: probe.cdn,
        isJarSpider: probe.jar,
        alreadyRetried: probe.retried,
        times: 6,
      );
      expect(action, PlaybackGuardAction.none, reason: '$probe 不该换路');
    }
  });

  test('elapsed 为 0 时忽略', () {
    final PlaybackGuard guard = PlaybackGuard();
    final PlaybackGuardAction action = guard.recordBufferedAdvance(
      buffered: const Duration(seconds: 10),
      elapsed: Duration.zero,
      buffering: true,
      isDriveCdn: true,
      isJarSpider: true,
      alreadyRetried: false,
    );
    expect(action, PlaybackGuardAction.none);
    expect(guard.samples, 0);
  });

  test('reset 清掉缓冲基准', () {
    final PlaybackGuard guard = PlaybackGuard();
    _advance(
      guard,
      from: const Duration(seconds: 10),
      advance: _tick,
      buffering: false,
      times: 2,
    );
    guard.reset();
    expect(guard.samples, 0);
    final PlaybackGuardAction action = guard.recordBufferedAdvance(
      buffered: const Duration(seconds: 40),
      elapsed: _tick,
      buffering: false,
      isDriveCdn: true,
      isJarSpider: true,
      alreadyRetried: false,
    );
    expect(action, PlaybackGuardAction.none, reason: 'reset 后第一次只登记基准');
    expect(guard.samples, 0);
  });
}
