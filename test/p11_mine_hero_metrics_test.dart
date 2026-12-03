import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/mine/mine_view.dart';
import 'package:material_ui/material_ui.dart';

/// 「我的」页 Hero 卡的三列统计：窄屏大字号时不能把数值截成省略号。
///
/// 真机 defect（2026-12-03，369dp 折叠外屏 × 2.0 字号）：三列挤一行，
/// 「1485 ms」显示成「1485…」。修法：字号 ≥1.6 倍改成两行（2 + 1）。
void main() {
  Future<void> pump(WidgetTester tester, {required Size size, double scale = 1}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: const Scaffold(body: MineView()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('369dp × 2.0 字号：三列统计改成两行，内核掉到下一行', (WidgetTester tester) async {
    await pump(tester, size: const Size(369, 1400), scale: 2.0);

    final Finder urls = find.text('订阅地址');
    final Finder kernel = find.text('内核');
    expect(urls, findsOneWidget);
    expect(kernel, findsOneWidget);
    // 堆叠分支：内核那一列的顶部明显低于「订阅地址」（同一行时两者只差几像素）。
    final double urlsTop = tester.getTopLeft(urls).dy;
    final double kernelTop = tester.getTopLeft(kernel).dy;
    expect(kernelTop - urlsTop, greaterThan(20));
    expect(tester.takeException(), isNull);
  });

  testWidgets('393dp × 1.0 字号：仍是一行三列', (WidgetTester tester) async {
    await pump(tester, size: const Size(393, 1400));

    final double urlsTop = tester.getTopLeft(find.text('订阅地址')).dy;
    final double kernelTop = tester.getTopLeft(find.text('内核')).dy;
    expect((kernelTop - urlsTop).abs(), lessThan(12));
    expect(tester.takeException(), isNull);
  });
}
