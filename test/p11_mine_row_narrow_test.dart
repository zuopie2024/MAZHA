import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/mine/mine_row.dart';
import 'package:material_ui/material_ui.dart';

/// 「我的」行在窄屏大字号下的排布。
///
/// 真机 defect（2026-12-03，369dp 折叠外屏 × 2.0 字号）：
/// 行尾的「未登录 / 重新授权」+ 箭头把标题挤到只剩一个字符宽，
/// 「网盘账号」被排成一行一个字（竖排）。修法：字号 ≥1.6 倍时改成
/// 「标题一行、行尾值与动作一行」的堆叠布局。
void main() {
  Widget row() => Padding(
    padding: const EdgeInsets.all(12),
    child: MineRow(
      glyph: AppGlyphs.profiles,
      label: '网盘账号',
      trailing: '未登录',
      actionLabel: '重新授权',
      onTap: () {},
      onAction: () {},
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    double scale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: Scaffold(body: row()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('369dp × 2.0 字号：标题完整两行内显示，行尾值掉到第二行', (WidgetTester tester) async {
    await pump(tester, size: const Size(369, 400), scale: 2.0);

    final Finder title = find.text('网盘账号');
    expect(title, findsOneWidget);
    final Size titleSize = tester.getSize(title);
    // 标题拿到整行宽度：横向明显长于纵向，不再是"一个字的宽度"。
    expect(titleSize.width, greaterThan(titleSize.height));
    expect(titleSize.width, greaterThan(60));

    // 「未登录」在标题下方：它的顶部不应高于标题底部太多（同一列，第二段）。
    final double titleBottom = tester.getTopLeft(title).dy + titleSize.height;
    final double trailingTop = tester.getTopLeft(find.text('未登录')).dy;
    expect(trailingTop, greaterThanOrEqualTo(titleBottom - 1));

    expect(tester.takeException(), isNull);
  });

  testWidgets('393dp × 1.0 字号：仍是原来的单行布局', (WidgetTester tester) async {
    await pump(tester, size: const Size(393, 400));

    final Size titleSize = tester.getSize(find.text('网盘账号'));
    expect(titleSize.height, lessThan(40));
    expect(titleSize.width, greaterThan(titleSize.height));

    // 单行布局里行尾值与标题在同一基线上（顶部接近）。
    final double titleTop = tester.getTopLeft(find.text('网盘账号')).dy;
    final double trailingTop = tester.getTopLeft(find.text('未登录')).dy;
    expect((trailingTop - titleTop).abs(), lessThan(12));

    expect(tester.takeException(), isNull);
  });
}
