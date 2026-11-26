import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/dev/player_studio/a5_gestures.dart';

/// A5-R4 手势仲裁器单测：方向判定 / 单状态锁定 / 边界 clamp / 冲突与取消。
void main() {
  const Size stage = Size(905.1, 368.8);
  const double duration = 212; // 03:32

  GestureArbiter make() => GestureArbiter();

  bool start(
    GestureArbiter a, {
    Offset at = const Offset(450, 180),
    bool locked = false,
    double seconds = 131,
    double brightness = 1,
    double volume = 0.7,
  }) =>
      a.begin(
        at,
        stage: stage,
        locked: locked,
        currentSeconds: seconds,
        durationSeconds: duration,
        brightness: brightness,
        volume: volume,
      );

  test('1) 向右滑识别为 seek 且为快进', () {
    final GestureArbiter a = make();
    expect(start(a), isTrue);
    final GestureFrame? f = a.update(const Offset(560, 182), multPointer: false);
    expect(f, isNotNull);
    expect(f!.kind, GestureKind.seek);
    expect(f.deltaSeconds, greaterThan(0));
  });

  test('2) 向左滑为快退', () {
    final GestureArbiter a = make();
    start(a);
    final GestureFrame f = a.update(const Offset(340, 180), multPointer: false)!;
    expect(f.kind, GestureKind.seek);
    expect(f.deltaSeconds, lessThan(0));
    expect(f.targetSeconds, lessThan(131));
  });

  test('3) 左半区上滑提高亮度', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(200, 220), brightness: 0.5);
    final GestureFrame f = a.update(const Offset(202, 140), multPointer: false)!;
    expect(f.kind, GestureKind.brightness);
    expect(f.level, greaterThan(0.5));
  });

  test('4) 左半区下滑降低亮度', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(200, 140), brightness: 0.5);
    final GestureFrame f = a.update(const Offset(198, 220), multPointer: false)!;
    expect(f.kind, GestureKind.brightness);
    expect(f.level, lessThan(0.5));
  });

  test('5) 右半区上滑提高音量', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(760, 220), volume: 0.4);
    final GestureFrame f = a.update(const Offset(758, 150), multPointer: false)!;
    expect(f.kind, GestureKind.volume);
    expect(f.level, greaterThan(0.4));
  });

  test('6) 右半区下滑降低音量', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(760, 150), volume: 0.4);
    final GestureFrame f = a.update(const Offset(762, 230), multPointer: false)!;
    expect(f.kind, GestureKind.volume);
    expect(f.level, lessThan(0.4));
  });

  test('7) 亮度 0% / 100% 边界 clamp', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(200, 200), brightness: 0.2);
    final GestureFrame low = a.update(const Offset(200, 340), multPointer: false)!;
    expect(low.level, 0);
    a.cancel();
    start(a, at: const Offset(200, 200), brightness: 0.9);
    final GestureFrame high = a.update(const Offset(200, 60), multPointer: false)!;
    expect(high.level, 1);
  });

  test('8) 音量 0% 时静音，100% clamp', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(760, 200), volume: 0.3);
    final GestureFrame zero = a.update(const Offset(760, 340), multPointer: false)!;
    expect(zero.level, 0);
    expect(zero.muted, isTrue);
    a.cancel();
    start(a, at: const Offset(760, 200), volume: 0.3);
    final GestureFrame full = a.update(const Offset(760, 60), multPointer: false)!;
    expect(full.level, 1);
    expect(full.muted, isFalse);
  });

  test('9) seek 不越过起点与终点', () {
    final GestureArbiter a = make();
    start(a, seconds: 5);
    expect(a.update(const Offset(100, 180), multPointer: false)!.targetSeconds, 0);
    a.cancel();
    start(a, seconds: 205);
    expect(
      a.update(const Offset(1200, 180), multPointer: false)!.targetSeconds,
      duration,
    );
  });

  test('10) 单次手势只产生一种状态（先横后纵仍为 seek）', () {
    final GestureArbiter a = make();
    start(a);
    final GestureFrame f1 = a.update(const Offset(560, 180), multPointer: false)!;
    expect(f1.kind, GestureKind.seek);
    final GestureFrame f2 = a.update(const Offset(560, 300), multPointer: false)!;
    expect(f2.kind, GestureKind.seek);
  });

  test('11) 纵向滑动不误触发 seek', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(200, 200));
    final GestureFrame f = a.update(const Offset(206, 120), multPointer: false)!;
    expect(f.kind, isNot(GestureKind.seek));
  });

  test('12) 横向滑动不误触发亮度/音量', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(200, 200));
    final GestureFrame f = a.update(const Offset(340, 206), multPointer: false)!;
    expect(f.kind, GestureKind.seek);
  });

  test('13) 未离开死区前不产生 HUD 帧', () {
    final GestureArbiter a = make();
    start(a);
    expect(a.update(const Offset(455, 184), multPointer: false), isNull);
  });

  test('14) 锁定状态禁止手势', () {
    final GestureArbiter a = make();
    expect(start(a, locked: true), isFalse);
    expect(a.update(const Offset(600, 180), multPointer: false), isNull);
  });

  test('15) 取消后状态释放', () {
    final GestureArbiter a = make();
    start(a);
    a.update(const Offset(600, 180), multPointer: false);
    a.cancel();
    expect(a.kind, GestureKind.none);
    expect(a.isActive, isFalse);
    expect(a.update(const Offset(700, 180), multPointer: false), isNull);
  });

  test('16) 顶部操作行与底部时间轴区域不能起手', () {
    final GestureArbiter a = make();
    expect(start(a, at: const Offset(400, 20)), isFalse);
    expect(start(a, at: const Offset(400, 330)), isFalse);
  });

  test('17) 多指移动不累加数值', () {
    final GestureArbiter a = make();
    start(a, at: const Offset(200, 220), brightness: 0.5);
    expect(a.update(const Offset(200, 140), multPointer: true), isNull);
    expect(a.update(const Offset(200, 140), multPointer: false)!.level, greaterThan(0.5));
  });

  test('18) 连续多次手势后无残留状态', () {
    final GestureArbiter a = make();
    for (int i = 0; i < 3; i++) {
      start(a, at: const Offset(760, 200), volume: 0.5);
      a.update(const Offset(760, 120), multPointer: false);
      a.end(const Offset(760, 120), multPointer: false);
      expect(a.kind, GestureKind.none);
    }
    start(a, at: const Offset(760, 200), volume: 0.5);
    final GestureFrame f = a.update(const Offset(760, 120), multPointer: false)!;
    expect(f.level, closeTo(0.5 + 80 * 0.0055, 0.02));
  });
}
