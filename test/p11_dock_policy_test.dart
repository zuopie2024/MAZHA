import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/ui/shell/app_shell.dart';

/// P11：窄屏下纵向浮动 dock 会压住列表（320dp 实测盖住第三列卡片）。
/// 这条策略是纯函数，直接按宽度 / 内屏 / 导航模式三要素断言，不靠截图。
void main() {
  test('窗口够宽 + 内屏 + 纵向导航 → 浮动 dock', () {
    expect(
      verticalDockFor(innerDisplay: true, width: 707, navMode: 'vertical'),
      isTrue,
    );
    expect(
      verticalDockFor(innerDisplay: true, width: 600, navMode: 'vertical'),
      isTrue,
    );
  });

  test('窄窗口一律不浮动（320dp / 450dp / 599dp）', () {
    for (final double width in <double>[320, 450, 599]) {
      expect(
        verticalDockFor(innerDisplay: true, width: width, navMode: 'vertical'),
        isFalse,
        reason: '$width dp 仍然浮动会压住内容',
      );
    }
  });

  test('用户选了横向导航或当前是外屏 → 不浮动', () {
    expect(
      verticalDockFor(innerDisplay: true, width: 900, navMode: 'horizontal'),
      isFalse,
    );
    expect(
      verticalDockFor(innerDisplay: false, width: 900, navMode: 'vertical'),
      isFalse,
    );
  });
}
