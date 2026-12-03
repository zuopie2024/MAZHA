import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/ui/home/prefetch_window.dart';

void main() {
  test('手机竖屏（视口 ≈ 1900）取 60%，但不越过 900 的上限', () {
    expect(prefetchWindow(1900), 900);
    expect(prefetchRatio(1900), lessThan(0.6));
  });

  test('中等视口按 60% 折算', () {
    expect(prefetchWindow(600), closeTo(360, 0.01));
    expect(prefetchWindow(1000), closeTo(600, 0.01));
  });

  test('矮视口有 280 的下限：折叠外屏也不会「一进页面就预取」', () {
    expect(prefetchWindow(300), 280);
    expect(prefetchWindow(120), 280);
  });

  test('异常视口不抛异常，退回下限', () {
    expect(prefetchWindow(0), 280);
    expect(prefetchWindow(-10), 280);
    expect(prefetchWindow(double.nan), 280);
    expect(prefetchWindow(double.infinity), 280);
  });

  test('窗口永远不超过视口本身（否则一进页面就判「到底」）', () {
    for (final double viewport in <double>[200, 300, 480, 600, 900, 1400]) {
      expect(
        prefetchWindow(viewport),
        lessThanOrEqualTo(viewport < 280 ? 280 : viewport),
      );
    }
  });
}
