import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

/// P3-2：四级语义档案、减少动效、中断与反向、连击与重复触发的行为测试。

/// 取出 `ExpressivePressSurface` / `MotionPressable` 当前帧的四角圆角半径。
///
/// 必须走 `BorderRadiusGeometry.resolve`：`RoundedSuperellipseBorder` 存的是
/// 几何基类，直接 `.topLeft` 编译不过。
double _radiusOf(WidgetTester tester, Type surfaceType) {
  final ClipPath clip = tester.widget<ClipPath>(
    find.descendant(
      of: find.byType(surfaceType),
      matching: find.byType(ClipPath),
    ),
  );
  final RoundedSuperellipseBorder border =
      (clip.clipper! as ShapeBorderClipper).shape as RoundedSuperellipseBorder;
  return border.borderRadius.resolve(TextDirection.ltr).topLeft.x;
}

/// `SpringDescription.damping` 是**阻尼系数 c**，不是 ratio。
/// ratio = c / (2·√(m·k))；这里按 ratio 反推，便于断言「这条弹簧有多软」。
double _ratioOf(SpringDescription s) =>
    s.damping / (2 * math.sqrt(s.mass * s.stiffness));

void main() {
  // 每个用例从「干净模块状态」开始：上一例注入的通道实现不能漏到下一例，
  // 否则那一例的触觉会挂在已经拆掉的通道上（测试尾部报 timersPending）。
  setUp(ExpressiveHaptics.configure);

  group('四级 Spring Profile：参数与语义映射', () {
    test('四级参数直接来自 motor 1.1.0 的 MaterialSpringMotion 构造', () {
      // 不允许「随手填一组 duration / stiffness / damping」：这里是 motor 的
      // 具名构造，值就是上游物理量。
      final Map<ExpressiveMotionTier, (double, double)> expected =
          <ExpressiveMotionTier, (double, double)>{
            ExpressiveMotionTier.light: (0.6, 800),
            ExpressiveMotionTier.standard: (0.9, 1400),
            ExpressiveMotionTier.emphasis: (0.8, 380),
            ExpressiveMotionTier.immersive: (0.9, 700),
          };
      for (final ExpressiveMotionTier tier in ExpressiveMotionTier.values) {
        final (double damping, double stiffness) = expected[tier]!;
        final MaterialSpringMotion motion =
            ExpressiveSpringProfile.spatial(tier) as MaterialSpringMotion;
        expect(motion.damping, damping, reason: '${tier.name} damping');
        expect(motion.stiffness, stiffness, reason: '${tier.name} stiffness');
      }
    });

    test('四级互不相同：不存在两个等级共用一组弹簧', () {
      final Set<String> signatures = <String>{
        for (final ExpressiveMotionTier tier in ExpressiveMotionTier.values)
          '${ExpressiveSpringProfile.physics(tier).damping}'
              '/${ExpressiveSpringProfile.physics(tier).stiffness}',
      };
      expect(signatures.length, 4, reason: '四个等级必须是四组不同参数');
    });

    test('刚度阶梯与语义一致：标准 > 轻量 > 沉浸 > 强调', () {
      double k(ExpressiveMotionTier tier) =>
          ExpressiveSpringProfile.physics(tier).stiffness;
      expect(k(ExpressiveMotionTier.standard), 1400);
      expect(k(ExpressiveMotionTier.light), 800);
      expect(k(ExpressiveMotionTier.immersive), 700);
      expect(k(ExpressiveMotionTier.emphasis), 380);
      expect(
        k(ExpressiveMotionTier.standard),
        greaterThan(k(ExpressiveMotionTier.light)),
      );
      expect(
        k(ExpressiveMotionTier.light),
        greaterThan(k(ExpressiveMotionTier.immersive)),
      );
      expect(
        k(ExpressiveMotionTier.immersive),
        greaterThan(k(ExpressiveMotionTier.emphasis)),
      );
    });

    test('收敛时间符合物理：标准档最短、强调档最长', () {
      final double light = ExpressiveSpringProfile.settleSeconds(
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.light),
      );
      final double standard = ExpressiveSpringProfile.settleSeconds(
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.standard),
      );
      final double emphasis = ExpressiveSpringProfile.settleSeconds(
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.emphasis),
      );
      final double immersive = ExpressiveSpringProfile.settleSeconds(
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.immersive),
      );
      // 刚度越高、阻尼越接近临界，收敛越快。
      expect(standard, lessThan(light), reason: '标准档比轻量档更硬更快');
      expect(immersive, lessThan(emphasis), reason: '沉浸档比强调档更快');
      expect(light, lessThan(0.6), reason: '轻量反馈必须"点一下就回"');
      expect(emphasis, lessThan(1.2), reason: '强调档可以慢，但不能超过 1.2 s');
    });

    test('强调档有回弹、标准档几乎没有（语义差异真实存在）', () {
      final double emphasisOver = ExpressiveSpringProfile.overshoot(
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.emphasis),
      );
      final double standardOver = ExpressiveSpringProfile.overshoot(
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.standard),
      );
      expect(emphasisOver, greaterThan(0.01), reason: '强调档应当看得到回弹');
      expect(standardOver, lessThan(0.005), reason: '标准档应当几乎不过冲');
      expect(emphasisOver, greaterThan(standardOver * 5));
    });

    test('spatialLadder 与枚举顺序一致，效果轴独立且 ratio 恒为 1', () {
      expect(ExpressiveSpringProfile.spatialLadder.length, 4);
      for (int i = 0; i < 4; i++) {
        expect(
          identical(
            ExpressiveSpringProfile.spatialLadder[i],
            ExpressiveSpringProfile.spatial(ExpressiveMotionTier.values[i]),
          ),
          isTrue,
          reason: '第 $i 项必须是 ${ExpressiveMotionTier.values[i].name}',
        );
      }
      for (final SpringMotion effects in <SpringMotion>[
        ExpressiveSpringProfile.effectsFast,
        ExpressiveSpringProfile.effects,
        ExpressiveSpringProfile.effectsSlow,
      ]) {
        expect((effects as MaterialSpringMotion).damping, 1.0);
      }
    });

    test('每一种等级都有中文语义名与可追溯的 MD3 令牌名', () {
      expect(ExpressiveMotionTier.light.label, '轻量反馈');
      expect(ExpressiveMotionTier.standard.label, '标准交互');
      expect(ExpressiveMotionTier.emphasis.label, '强调交互');
      expect(ExpressiveMotionTier.immersive.label, '沉浸转场');
      expect(ExpressiveMotionTier.light.token, 'expressiveSpatialFast');
      expect(ExpressiveMotionTier.standard.token, 'standardSpatialFast');
      expect(ExpressiveMotionTier.emphasis.token, 'expressiveSpatialDefault');
      expect(ExpressiveMotionTier.immersive.token, 'standardSpatialDefault');
    });

    test('兼容别名指向同一组弹簧（旧调用无需改页面）', () {
      expect(
        identical(ExpressiveMotion.spatialFast, ExpressiveSpringProfile.light),
        isTrue,
      );
      expect(
        identical(
          ExpressiveMotion.spatialDefault,
          ExpressiveSpringProfile.emphasis,
        ),
        isTrue,
      );
      expect(
        identical(
          ExpressiveMotion.spatialSlow,
          ExpressiveSpringProfile.immersive,
        ),
        isTrue,
      );
      expect(
        identical(ExpressiveSprings.press, ExpressiveSpringProfile.light),
        isTrue,
      );
      expect(
        identical(ExpressiveSprings.enter, ExpressiveSpringProfile.emphasis),
        isTrue,
      );
      expect(
        identical(ExpressiveSprings.exit, ExpressiveSpringProfile.standard),
        isTrue,
      );
      expect(
        identical(ExpressiveSprings.effects, ExpressiveSpringProfile.effects),
        isTrue,
      );
    });
  });

  group('Reduced Motion', () {
    test('减少动效档是临界阻尼：零过冲、比正常档收敛更快', () {
      for (final ExpressiveMotionTier tier in ExpressiveMotionTier.values) {
        final SpringDescription reduced =
            ExpressiveSpringProfile.reducedPhysics(tier);
        expect(
          _ratioOf(reduced),
          closeTo(1.0, 1e-9),
          reason: '${tier.name} 减少动效档必须是 ratio = 1 的临界阻尼',
        );
        expect(
          ExpressiveSpringProfile.overshoot(reduced),
          0.0,
          reason: '${tier.name} 减少动效档不得回弹',
        );
        final double reducedSettle = ExpressiveSpringProfile.settleSeconds(
          reduced,
        );
        final double normalSettle = ExpressiveSpringProfile.settleSeconds(
          ExpressiveSpringProfile.physics(tier),
        );
        expect(
          reducedSettle,
          lessThan(normalSettle),
          reason: '${tier.name} 减少动效档应更快收尾',
        );
        expect(reducedSettle, lessThan(0.5), reason: '必须快速明确地结束');
      }
    });

    test('motionFor(reduce: true) 返回临界阻尼 SpringMotion，false 返回语义档', () {
      for (final ExpressiveMotionTier tier in ExpressiveMotionTier.values) {
        final SpringMotion normal = ExpressiveSpringProfile.motionFor(
          tier,
          reduce: false,
        );
        final SpringMotion reduced = ExpressiveSpringProfile.motionFor(
          tier,
          reduce: true,
        );
        expect(
          identical(normal, ExpressiveSpringProfile.spatial(tier)),
          isTrue,
        );
        expect(
          reduced,
          isNot(isA<MaterialSpringMotion>()),
          reason: '减少动效档不是 MaterialSpringMotion，而是临界阻尼 SpringMotion',
        );
        expect(
          _ratioOf(reduced.description),
          closeTo(1.0, 1e-9),
          reason: '减少动效档必须是临界阻尼',
        );
      }
    });

    testWidgets('系统开启减少动效时：按压仍然收角，但没有回弹', (WidgetTester tester) async {
      final List<double> radii = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Center(
              child: ExpressivePressSurface(
                restRadius: 20,
                semanticsLabel: '测试',
                onTap: () {},
                child: const SizedBox(width: 80, height: 48),
              ),
            ),
          ),
        ),
      );
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(ExpressivePressSurface)),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        radii.add(_radiusOf(tester, ExpressivePressSurface));
      }
      await gesture.up();
      // 仍有反馈：确实收角了。
      expect(radii.last, lessThan(20), reason: '减少动效不等于取消反馈');
      // 但不回弹：半径序列单调不增（允许相等），不存在「收进去又弹回来」。
      for (int i = 1; i < radii.length; i++) {
        expect(
          radii[i],
          lessThanOrEqualTo(radii[i - 1] + 0.001),
          reason: '减少动效下不得出现回弹（第 $i 帧 ${radii[i]} > ${radii[i - 1]}）',
        );
      }
    });

    testWidgets('ExpressiveSpringValue 在减少动效下不跳变、也不使用回弹弹簧', (
      WidgetTester tester,
    ) async {
      final List<double> values = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: ExpressiveSpringValue(
              value: 1,
              builder: (BuildContext context, double t) {
                values.add(t);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(values, isNotEmpty);
      // 单调推进到 1，不允许越过 1（过冲）后再回来。
      for (int i = 1; i < values.length; i++) {
        expect(values[i], greaterThanOrEqualTo(values[i - 1] - 0.001));
        expect(values[i], lessThanOrEqualTo(1.0 + 0.001));
      }
      expect(values.last, closeTo(1.0, 0.02));
    });
  });

  group('中断、反向与连续操作', () {
    testWidgets('反向切换：半程折返后仍然收敛到新目标，不会卡在中间', (WidgetTester tester) async {
      double latest = -1;
      Widget build(double value) => MaterialApp(
        home: Center(
          child: ExpressiveSpringValue(
            value: value,
            builder: (BuildContext context, double t) {
              latest = t;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      await tester.pumpWidget(build(0));
      await tester.pump();
      await tester.pumpWidget(build(1));
      await tester.pump(const Duration(milliseconds: 90)); // 半程
      final double half = latest;
      expect(half, greaterThan(0.05));
      expect(half, lessThan(0.98));

      await tester.pumpWidget(build(0)); // 折返
      for (int i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(latest, closeTo(0.0, 0.02), reason: '折返后必须收敛回 0');
    });

    testWidgets('快速连续按压 20 次：最终状态一致、触觉次数等于按下次数', (WidgetTester tester) async {
      // P3-4 起触觉统一走 m3catvod/haptics 语义通道（press 级）。这里统计的是
      // 「真的下发到原生的次数」，用来验证连点不会变成触觉轰炸。
      const MethodChannel hapticsChannel = MethodChannel('m3catvod/haptics');
      int haptics = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        hapticsChannel,
        (MethodCall call) async {
          if (call.method == 'capability') {
            return <String, Object?>{
              'hasVibrator': true,
              'systemHapticsEnabled': true,
              'apiLevel': 34,
              'source': 'android',
            };
          }
          if (call.method == 'perform') haptics++;
          return true;
        },
      );
      // 测试环境没有引擎，默认走 Flutter 兜底；这里显式注入通道实现，
      // 好让「语义 → 原生通道」这条链路仍然被验证。
      ExpressiveHaptics.configure(platform: MethodChannelHapticsPlatform());
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          hapticsChannel,
          null,
        ),
      );

      int taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: MotionPressable(
              restRadius: ExpressiveTokens.cornerMd,
              pressedRadius: 8,
              onTap: () => taps++,
              child: const SizedBox(width: 80, height: 48),
            ),
          ),
        ),
      );

      for (int i = 0; i < 20; i++) {
        // `tester.tap` 会走完整的 tapDown→tapUp，触觉挂在 tapDown 上；
        // 直接 startGesture/up 在测试时钟里可能拿不到 onTapDown。
        await tester.tap(find.byType(MotionPressable));
        await tester.pump(const Duration(milliseconds: 16));
      }
      for (int i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(taps, 20, reason: '20 次都得真的点到');
      // 20 次连点（间隔 16ms）必须被限流：press 级 60ms 一条，全局 24ms 一道闸。
      expect(haptics, greaterThanOrEqualTo(1), reason: '连点至少有反馈，不能全吞掉');
      expect(haptics, lessThanOrEqualTo(6), reason: '连点不能变成触觉轰炸');
      expect(
        _radiusOf(tester, MotionPressable),
        closeTo(ExpressiveTokens.cornerMd, 0.01),
        reason: '连击结束后必须回到静止圆角',
      );
    });

    testWidgets('重复触发同一个值不会无限重建（状态一致性 + 重建次数上限）', (WidgetTester tester) async {
      int builds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: ExpressiveSpringValue(
              value: 1,
              builder: (BuildContext context, double t) {
                builds++;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      for (int i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final int afterSettle = builds;
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(builds - afterSettle, lessThanOrEqualTo(2), reason: '停在目标后不得持续重建');
      expect(afterSettle, lessThanOrEqualTo(60), reason: '单次 0→1 不应超过 60 帧');
    });
  });

  group('特殊弹簧白名单', () {
    test('Dock 的 11 条特例全部登记，数值与迁移前逐位一致', () {
      expect(ExpressiveDockSprings.all.length, 11);
      // Dock 是逐帧数值弹簧，参数经真机调过，必须逐位保留。
      expect(ExpressiveDockSprings.press.stiffness, 311);
      expect(_ratioOf(ExpressiveDockSprings.press), closeTo(0.593, 1e-9));
      expect(ExpressiveDockSprings.follow.stiffness, 1024);
      expect(_ratioOf(ExpressiveDockSprings.follow), closeTo(0.9, 1e-9));
      expect(ExpressiveDockSprings.jelly.stiffness, 100);
      expect(_ratioOf(ExpressiveDockSprings.jelly), closeTo(0.4, 1e-9));
      for (final SpringDescription spring in ExpressiveDockSprings.all) {
        final double settle = ExpressiveSpringProfile.settleSeconds(spring);
        expect(settle, greaterThan(0.0));
        // jelly(100/0.4) 是全表最软的一条，收敛 ~2 s；其余都更短。
        expect(settle, lessThan(2.2), reason: '弹簧最慢不得超过 2.2 s');
      }
    });

    test('白名单是唯一允许低阻尼（< 0.6）的地方 —— 只用于品牌果冻/落定', () {
      final List<SpringDescription> lowRatio = ExpressiveDockSprings.all
          .where((SpringDescription s) => _ratioOf(s) < 0.6)
          .toList(growable: false);
      expect(lowRatio.length, 2, reason: 'jelly(0.4) 与 press(0.593)');
      expect(lowRatio.contains(ExpressiveDockSprings.jelly), isTrue);
      expect(lowRatio.contains(ExpressiveDockSprings.press), isTrue);
    });
  });
}
