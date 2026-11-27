import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/detail/detail_accent.dart';

/// P1-V1 作品主题色：只测纯计算与回落，不联网、不取图。
///
/// 规则（与实现同源，改规则必须同时改这里）：
/// - 近乎无彩（饱和度 < 0.04）→ 回落主题色，不硬造作品色；
/// - 低饱和但有色相 → 保色相提饱和到 0.32；
/// - 暗色主题下过暗 → 提亮，保证控件可见；
/// - 缺图 / 无 URL → 回落主题色并标记原因。
void main() {
  const Color fallback = Color(0xFF3F6B4A);

  group('DetailAccent.fromSeed', () {
    test('缺图时回落主题色，并标记 fromArtwork=false', () {
      final DetailAccent accent = DetailAccent.fromSeed(
        null,
        fallback: fallback,
        brightness: Brightness.light,
      );
      expect(accent.color, fallback);
      expect(accent.fromArtwork, isFalse);
      expect(accent.degraded, 'no-image');
    });

    test('鲜明色保留作品调性，不降级', () {
      const Color vivid = Color(0xFFD4552A);
      final DetailAccent accent = DetailAccent.fromSeed(
        vivid,
        fallback: fallback,
        brightness: Brightness.light,
      );
      expect(accent.fromArtwork, isTrue);
      expect(accent.degraded, isEmpty);
      expect(accent.color, isNot(fallback));
    });

    test('近乎无彩的海报回落主题色，不硬造作品色', () {
      const Color gray = Color(0xFF9A9A98);
      final DetailAccent accent = DetailAccent.fromSeed(
        gray,
        fallback: fallback,
        brightness: Brightness.light,
      );
      expect(accent.color, fallback);
      expect(accent.fromArtwork, isFalse);
      expect(accent.degraded, 'achromatic');
    });

    test('低饱和但有色相时提饱和，保住作品调子', () {
      const Color muddy = Color(0xFF8A8378); // 饱和度约 0.07，落在需要提饱和的区间
      final DetailAccent accent = DetailAccent.fromSeed(
        muddy,
        fallback: fallback,
        brightness: Brightness.light,
      );
      expect(accent.degraded, contains('saturation-boosted'));
      expect(
        HSLColor.fromColor(accent.color).saturation,
        greaterThan(HSLColor.fromColor(muddy).saturation),
      );
      // 色相不变：提饱和不等于换调子。
      expect(
        HSLColor.fromColor(accent.color).hue,
        closeTo(HSLColor.fromColor(muddy).hue, 1),
      );
    });

    test('暗色主题下过暗但有调子的作品色被提亮', () {
      const Color dark = Color(0xFF0E1A2B);
      final DetailAccent accent = DetailAccent.fromSeed(
        dark,
        fallback: fallback,
        brightness: Brightness.dark,
      );
      expect(accent.degraded, contains('dark-lifted'));
      expect(
        accent.color.computeLuminance(),
        greaterThan(dark.computeLuminance()),
      );
    });

    test('同一输入结果稳定（可缓存、可比较）', () {
      const Color seed = Color(0xFF2E5FA3);
      final DetailAccent a = DetailAccent.fromSeed(
        seed,
        fallback: fallback,
        brightness: Brightness.light,
      );
      final DetailAccent b = DetailAccent.fromSeed(
        seed,
        fallback: fallback,
        brightness: Brightness.light,
      );
      expect(a.color, b.color);
      expect(a.degraded, b.degraded);
    });
  });

  group('DetailAccentScope', () {
    testWidgets('没有 Scope 时 colorOf 回落主题 primary', (
      WidgetTester tester,
    ) async {
      const Color primary = Color(0xFF123456);
      late Color resolved;
      await tester.pumpWidget(
        Theme(
          data: ThemeData(
            colorScheme: const ColorScheme.light(primary: primary),
          ),
          child: Builder(
            builder: (BuildContext context) {
              resolved = DetailAccentScope.colorOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(resolved, primary);
      expect(
        DetailAccentScope.maybeOf(tester.element(find.byType(SizedBox))),
        isNull,
      );
    });

    testWidgets('有 Scope 时优先用作品色', (WidgetTester tester) async {
      const Color accentColor = Color(0xFFAA3300);
      late Color resolved;
      await tester.pumpWidget(
        DetailAccentScope(
          accent: const DetailAccent(
            color: accentColor,
            fromArtwork: true,
            degraded: '',
          ),
          child: Builder(
            builder: (BuildContext context) {
              resolved = DetailAccentScope.colorOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(resolved, accentColor);
    });
  });

  group('DetailAccent.resolve 参数兜底', () {
    test('两个 URL 都为空时直接回落，不发请求', () async {
      final DetailAccent accent = await DetailAccent.resolve(
        posterUrl: '',
        backdropUrl: '',
        fallback: fallback,
        brightness: Brightness.light,
      );
      expect(accent.color, fallback);
      expect(accent.fromArtwork, isFalse);
      expect(accent.degraded, 'no-url');
    });
  });
}
