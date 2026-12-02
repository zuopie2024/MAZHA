import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';

/// P11 跨设备适配：底部让位。
///
/// 竖挂浮条（宽窗口）原先 `inset: 0`，页面最后一行永远被浮条压住；
/// 这里把「让多少」固定成可测的算术，别让它再退回去。
void main() {
  test('底部横栏：沿用导航条自己的 inset', () {
    expect(
      shellBottomInset(
        floating: false,
        dockHeight: 64,
        cornerMargin: 12,
        barInset: 88,
      ),
      88,
    );
  });

  test('竖挂浮条：让出浮条高度 + 角落间距，且不再为 0', () {
    expect(
      shellBottomInset(
        floating: true,
        dockHeight: 64,
        cornerMargin: 16,
        barInset: 88,
      ),
      80,
    );
  });

  test('竖挂浮条：高度取不到时至少让出角落间距，不能变成 0', () {
    expect(
      shellBottomInset(
        floating: true,
        dockHeight: double.nan,
        cornerMargin: 16,
        barInset: 88,
      ),
      16,
    );
    expect(
      shellBottomInset(
        floating: true,
        dockHeight: -4,
        cornerMargin: -8,
        barInset: 88,
      ),
      0,
    );
  });

  test('浮条让位与横栏让位互不影响（两种形态一个函数两条路）', () {
    final double bar = shellBottomInset(
      floating: false,
      dockHeight: 200,
      cornerMargin: 200,
      barInset: 88,
    );
    final double floating = shellBottomInset(
      floating: true,
      dockHeight: 64,
      cornerMargin: 16,
      barInset: 200,
    );
    expect(bar, 88);
    expect(floating, 80);
  });
}
