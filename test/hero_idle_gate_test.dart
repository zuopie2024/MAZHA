import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/discover/immersive_hero.dart';

void main() {
  test('静止到点时触发一次，重复 start 不会叠加', () async {
    int fired = 0;
    final HeroIdleGate gate = HeroIdleGate(
      delay: const Duration(milliseconds: 40),
      onIdle: () => fired++,
    );
    gate.start();
    gate.start();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(fired, 1);
    gate.dispose();
  });

  test('用户一操作就重新计时，不会在 10 秒内误触发', () async {
    int fired = 0;
    final HeroIdleGate gate = HeroIdleGate(
      delay: const Duration(milliseconds: 70),
      onIdle: () => fired++,
    );
    gate.start();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    gate.touch(); // 用户在 40ms 时滑了一下
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(fired, 0, reason: '重新计时后还没到点');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fired, 1);
    gate.dispose();
  });

  test('dispose 之后不再触发', () async {
    int fired = 0;
    final HeroIdleGate gate = HeroIdleGate(
      delay: const Duration(milliseconds: 40),
      onIdle: () => fired++,
    );
    gate.start();
    gate.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(fired, 0);
    expect(gate.running, isFalse);
  });
}
