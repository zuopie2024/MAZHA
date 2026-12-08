import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_logo.dart';

/// P9.1-A4：Logo 可见宽度 = 进度条实际可用宽度 / 3。
///
/// 这里锁住三件事：
/// 1. 宽度只由「进度条可用宽度」算出来，不读屏幕宽度、不吃固定 dp；
/// 2. 高度由内容长宽比推出，**不受高度约束压缩**（旧的
///    `SizedBox(height: 34) + AspectRatio` 在窄屏/长条 Logo 上会把宽度压小）；
/// 3. 透明边界裁掉之后的包围盒决定长宽比，宽扁字标与竖长字标都不变形。
void main() {
  group('三分之一比例', () {
    test('三种进度条宽度都精确等于 1/3', () {
      expect(playerLogoVisibleWidth(900), closeTo(300, 1e-9));
      expect(playerLogoVisibleWidth(660), closeTo(220, 1e-9));
      expect(playerLogoVisibleWidth(1185.5), closeTo(395.166666, 1e-6));
    });

    test('宽度为 0 / 负数时不出图', () {
      expect(playerLogoVisibleWidth(0), 0);
      expect(playerLogoVisibleWidth(-10), 0);
    });

    test('高度 = 宽度 / 内容长宽比（宽扁、方形、竖长三种）', () {
      // 宽扁字标 3:1
      expect(playerLogoVisibleHeight(300, 3), closeTo(100, 1e-9));
      // 方形
      expect(playerLogoVisibleHeight(300, 1), closeTo(300, 1e-9));
      // 竖长 1:2
      expect(playerLogoVisibleHeight(300, 0.5), closeTo(600, 1e-9));
      // 非法比例按 1:1 兜底，不能出现 infinity/NaN
      expect(playerLogoVisibleHeight(300, 0), closeTo(300, 1e-9));
      expect(playerLogoVisibleHeight(300, double.nan), closeTo(300, 1e-9));
    });

    test('透明边界裁切后的包围盒决定长宽比', () {
      // 1000×300 画布里只有 600×90 的内容 → 600/90 = 6.67，而不是 1000/300
      expect(logoContentAspect(const Rect.fromLTWH(200, 100, 600, 90)),
          closeTo(6.666666, 1e-6));
      // 全透明退回整幅（alphaContentRectOfRgba 的职责），这里只保证不炸
      expect(logoContentAspect(Rect.zero), 1);
    });
  });

  group('PlayerLogoSlot 在真实约束下不被压扁', () {
    Future<Size> measure(WidgetTester tester, double parentWidth, double barWidth,
        double aspect) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              // 用 ConstrainedBox 给「最宽可用宽度」而不是 SizedBox(width:)：
              // SizedBox 会把宽度变成 tight 约束，子级就没法比父级窄了 —— 那是测试台的错，
              // 不是控件的错。真实树里 Column 给 logo 的也是 loose 约束。
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: parentWidth),
                child: PlayerLogoSlot(
                  barWidth: barWidth,
                  child: AspectRatio(
                    aspectRatio: aspect,
                    child: const ColoredBox(color: Color(0xFF00FF00)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // 量「真正画出来的那块内容」（ColoredBox 就是 logo 内容的替身），
      // 而不是外层槽位：槽位在父约束更窄时会被父级夹住，那不是本次要断言的东西。
      // 必须限定在 PlayerLogoSlot 内部，否则 Scaffold/Material 自带的 ColoredBox 也会命中。
      return tester.getSize(
        find.descendant(
          of: find.byType(PlayerLogoSlot),
          matching: find.byType(ColoredBox),
        ),
      );
    }

    testWidgets('宽屏：宽度就是三分之一，高度按比例', (WidgetTester tester) async {
      final Size wide = await measure(tester, 760, 900, 3);
      expect(wide.width, closeTo(300, 0.5));
      expect(wide.height, closeTo(100, 0.5));

      final Size square = await measure(tester, 600, 600, 1);
      expect(square.width, closeTo(200, 0.5));
      expect(square.height, closeTo(200, 0.5));

      // 竖长字标（3:2 竖版）——默认 800×600 的测试窗口放不下 1:2 那种极端比例，
      // 极端比例由上面的纯函数用例覆盖，这里验证「高度跟着比例走」。
      final Size tall = await measure(tester, 760, 1200, 1.5);
      expect(tall.width, closeTo(400, 0.5));
      expect(tall.height, closeTo(266.67, 1));
    });

    testWidgets('进度条很宽时也不会被固定上限截断', (WidgetTester tester) async {
      final Size size = await measure(tester, 760, 2100, 2);
      expect(size.width, closeTo(700, 1));
      expect(size.height, closeTo(350, 1));
    });

    testWidgets('进度条宽度未知（首帧）时一个像素都不画', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PlayerLogoSlot(
                barWidth: 0,
                child: AspectRatio(
                  aspectRatio: 3,
                  child: const ColoredBox(color: Color(0xFF00FF00)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(PlayerLogoSlot),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );
      expect(tester.getSize(find.byType(PlayerLogoSlot)), Size.zero);
    });
  });
}
