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
  Widget defaultRow() => Padding(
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
    Widget? row,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: Scaffold(body: row ?? defaultRow()),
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

  testWidgets('369dp × 2.0：只有行尾值、没有动作按钮时，第二段只放行尾值', (
    WidgetTester tester,
  ) async {
    // P11 第 10 节留下的 NOT TESTED 之一：`actionLabel` 为空、只有 trailing 的堆叠形态。
    // 真机上「网盘账号」是唯一同时有 trailing 与 action 的行，这个形态以前没有用例。
    await pump(
      tester,
      size: const Size(369, 400),
      scale: 2.0,
      row: Padding(
        padding: const EdgeInsets.all(12),
        child: MineRow(
          glyph: AppGlyphs.profiles,
          label: '数据与同步',
          trailing: '整包备份',
          onTap: () {},
        ),
      ),
    );

    final Finder title = find.text('数据与同步');
    expect(title, findsOneWidget);
    expect(tester.getSize(title).width, greaterThan(60));

    // 行尾值掉到标题下方，且**没有**第二个按钮占位（找不到「重新授权」）。
    final double titleBottom =
        tester.getTopLeft(title).dy + tester.getSize(title).height;
    expect(tester.getTopLeft(find.text('整包备份')).dy,
        greaterThanOrEqualTo(titleBottom - 1));
    expect(find.text('重新授权'), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('369dp × 2.0：既不 trailing 也没有 action 时，不画空第二行', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      size: const Size(369, 400),
      scale: 2.0,
      row: Padding(
        padding: const EdgeInsets.all(12),
        child: MineRow(
          glyph: AppGlyphs.profiles,
          label: '仅标题',
          onTap: () {},
        ),
      ),
    );

    // 只有标题一行：行高应当明显小于「标题 + 第二段」的形态（≤ 2 行文本高度）。
    final Size title = tester.getSize(find.text('仅标题'));
    final Size card = tester.getSize(find.byType(MineRow));
    expect(card.height, lessThan(title.height * 3));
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
