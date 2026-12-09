import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// P4 第一个迁移单元：Expressive Button 接入 P3-3 几何系统与 P3-4 触觉语义。
///
/// 这里校验的不是「当前仓库恰好通过」，而是：
/// * 按钮的静止/按压圆角必须由 Geometry Profile 计算，不得回到写死的 dp 或 `height / 2`；
/// * 可切换的图标按钮必须用 toggle 触觉语义，普通按钮仍是 press；
/// * 三种尺寸 × 五种变体的几何一致（变体只改颜色，不改形状）。
void main() {
  late List<String> performed;

  setUp(() {
    performed = <String>[];
    ExpressiveHaptics.resetForTest();
  });

  tearDown(() {
    ExpressiveHaptics.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('m3catvod/haptics'), null);
  });

  Future<void> mockHaptics(WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('m3catvod/haptics'), (
          MethodCall call,
        ) async {
          switch (call.method) {
            case 'capability':
              return <String, Object?>{
                'hasVibrator': true,
                'systemHapticsEnabled': true,
                'amplitudeControl': true,
                'apiLevel': 35,
                'source': 'android',
              };
            case 'perform':
              performed.add('${(call.arguments as Map<Object?, Object?>)['level']}');
              return true;
          }
          return null;
        });
    ExpressiveHaptics.configure(platform: MethodChannelHapticsPlatform());
  }

  double heightOf(ExpressiveButtonSize size) => switch (size) {
    ExpressiveButtonSize.small => ExpressiveTokens.controlHeightSm,
    ExpressiveButtonSize.medium => ExpressiveTokens.controlHeightMd,
    ExpressiveButtonSize.large => ExpressiveTokens.controlHeightLg,
  };

  ExpressiveSurfaceKind kindOf(ExpressiveButtonSize size) => switch (size) {
    ExpressiveButtonSize.large => ExpressiveSurfaceKind.heroButton,
    ExpressiveButtonSize.small ||
    ExpressiveButtonSize.medium => ExpressiveSurfaceKind.capsuleButton,
  };

  Future<MotionPressable> pumpButton(
    WidgetTester tester, {
    ExpressiveButtonSize size = ExpressiveButtonSize.medium,
    ExpressiveButtonVariant variant = ExpressiveButtonVariant.filled,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ExpressiveButton(
              label: '继续播放',
              size: size,
              variant: variant,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    return tester.widget<MotionPressable>(find.byType(MotionPressable));
  }

  group('按钮圆角来自 Geometry Profile', () {
    for (final ExpressiveButtonSize size in ExpressiveButtonSize.values) {
      testWidgets('${size.name}：静止圆角 = restCornerOf，按压圆角 = pressedFrom', (
        WidgetTester tester,
      ) async {
        final MotionPressable pressable = await pumpButton(tester, size: size);
        final ExpressiveSurfaceKind kind = kindOf(size);
        final double expectedRest = ExpressiveControlGeometry.restCornerOf(
          kind,
          heightOf(size),
        );
        final double expectedPressed = ExpressivePressGeometry.pressedFrom(
          expectedRest,
          level: ExpressiveControlGeometry.pressLevelOf(kind),
        );

        expect(pressable.restRadius, closeTo(expectedRest, 0.001));
        expect(pressable.pressedRadius, isNotNull);
        expect(pressable.pressedRadius!, closeTo(expectedPressed, 0.001));
        // 按压一定是收角，不会反向变圆。
        expect(pressable.pressedRadius!, lessThan(pressable.restRadius));
        // 也不能压成一个尖角：P3-3 的 25% 下限。
        expect(
          pressable.pressedRadius!,
          greaterThanOrEqualTo(pressable.restRadius * 0.25 - 0.001),
        );
      });
    }

    testWidgets('五种变体只改颜色，不改几何', (WidgetTester tester) async {
      final Set<double> rests = <double>{};
      final Set<double> presseds = <double>{};
      for (final ExpressiveButtonVariant variant
          in ExpressiveButtonVariant.values) {
        final MotionPressable pressable = await pumpButton(
          tester,
          variant: variant,
        );
        rests.add(pressable.restRadius);
        presseds.add(pressable.pressedRadius!);
      }
      expect(rests.length, 1);
      expect(presseds.length, 1);
    });

    testWidgets('图标按钮：小图标按钮种类的圆角 + 轻量档', (
      WidgetTester tester,
    ) async {
      const double size = 40;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ExpressiveIconButton(
                icon: const Icon(Icons.more_horiz),
                size: size,
                tooltip: '更多',
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      final MotionPressable pressable = tester.widget<MotionPressable>(
        find.byType(MotionPressable),
      );
      final double expectedRest =
          ExpressiveControlGeometry.restCornerOf(
            ExpressiveSurfaceKind.iconButton,
            size,
          );
      expect(pressable.restRadius, closeTo(expectedRest, 0.001));
      expect(
        pressable.pressedRadius!,
        closeTo(
          ExpressivePressGeometry.pressedFrom(
            expectedRest,
            level: ExpressiveControlGeometry.pressLevelOf(
              ExpressiveSurfaceKind.iconButton,
            ),
          ),
          0.001,
        ),
      );
      // 轻量档：收缩比例小于中等档（< 36%）。
      expect(
        pressable.pressedRadius! / pressable.restRadius,
        greaterThan(0.7),
      );
    });
  });

  group('按钮触觉语义', () {
    testWidgets('普通按钮按下是 press', (WidgetTester tester) async {
      await mockHaptics(tester);
      await pumpButton(tester);
      await tester.tap(find.byType(ExpressiveButton));
      await tester.pumpAndSettle();
      expect(performed, contains('press'));
      expect(performed, isNot(contains('toggle')));
    });

    testWidgets('可切换的图标按钮按下是 toggle', (WidgetTester tester) async {
      await mockHaptics(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ExpressiveIconButton(
                icon: const Icon(Icons.favorite_border),
                tooltip: '收藏',
                selected: true,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(ExpressiveIconButton));
      await tester.pumpAndSettle();
      expect(performed, contains('toggle'));
      expect(performed, isNot(contains('press')));
    });

    testWidgets('未选中图标按钮仍是 press', (WidgetTester tester) async {
      await mockHaptics(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ExpressiveIconButton(
                icon: const Icon(Icons.favorite_border),
                tooltip: '收藏',
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(ExpressiveIconButton));
      await tester.pumpAndSettle();
      expect(performed, contains('press'));
    });

    testWidgets('禁用按钮不触发触觉', (WidgetTester tester) async {
      await mockHaptics(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: ExpressiveButton(label: '不可用', onPressed: null),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(ExpressiveButton), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(performed, isEmpty);
    });
  });

  group('源码守卫：按钮不得自己算圆角', () {
    late String source;

    setUpAll(() {
      source = File(
        'lib/ui/expressive/expressive_buttons.dart',
      ).readAsStringSync();
    });

    test('必须引用 Geometry Profile 的两个入口', () {
      expect(
        source.contains('ExpressiveControlGeometry.restCornerOf('),
        isTrue,
        reason: '静止圆角必须由 P3-3 计算',
      );
      expect(
        source.contains('ExpressivePressGeometry.pressedFrom('),
        isTrue,
        reason: '按压圆角必须由 P3-3 计算',
      );
      expect(
        source.contains('ExpressiveControlGeometry.pressLevelOf('),
        isTrue,
        reason: '按压档位必须由控件种类推导',
      );
    });

    test('不得回到写死的半径或固定 dp 按压值', () {
      expect(source.contains('radius = height / 2'), isFalse);
      expect(source.contains('restRadius: size / 2'), isFalse);
      expect(
        RegExp(
          r'pressedRadius:\s*size\s*>=|pressedRadius:\s*height\s*>=|'
          r'pressedRadius:\s*ExpressiveTokens\s*\.\s*corner',
        ).hasMatch(source),
        isFalse,
        reason: '按压圆角不允许再用三元表达式挑 token',
      );
    });

    test('触觉只走统一入口，不出现裸 HapticFeedback', () {
      expect(source.contains('HapticFeedback.'), isFalse);
      expect(
        source.contains('ExpressiveHapticLevel.'),
        isTrue,
        reason: '触觉语义必须由统一枚举声明',
      );
    });
  });
}
