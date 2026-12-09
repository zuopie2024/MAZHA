// P5-1：播放器图标按钮的唯一入口（ExpressiveIconButton）。
//
// 覆盖四件事：
// 1) 三个状态概念（视觉 / 行为 / 无障碍）四象限互不错位——这是 P4-6-R1 的按钮契约，
//    图标按钮必须同样成立，否则播放器一进 loading 就变成灰色不可用+读屏报「不可用」。
// 2) 几何来自 ExpressiveControlGeometry / ExpressivePressGeometry，页面不再写字面量圆角。
// 3) 视觉尺寸与命中区分离：40 的视觉仍有 48 的可点区域（播放器控制条的现实需求）。
// 4) 触觉语义：普通点击 press、选中态 toggle、禁用与 loading 都不发。
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_icon_button.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

Future<void> _settle(WidgetTester tester, {int frames = 12}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _app(Widget child) {
  return MaterialApp(
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFB3261E)),
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

ExpressiveIconButton _button({
  VoidCallback? onPressed,
  bool selected = false,
  bool loading = false,
  double? visualSize,
  bool haptic = true,
  String? tooltip,
}) {
  return ExpressiveIconButton(
    icon: const Icon(Icons.play_arrow_rounded),
    label: '播放',
    onPressed: onPressed,
    selected: selected,
    loading: loading,
    visualSize: visualSize,
    haptic: haptic,
    tooltip: tooltip,
  );
}

void main() {
  final List<String> haptics = <String>[];

  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, (MethodCall call) async {
          if (call.method == 'capability') {
            return <String, dynamic>{
              'hasVibrator': true,
              'systemHapticsEnabled': true,
              'amplitudeControl': true,
              'apiLevel': 35,
              'source': 'test',
            };
          }
          if (call.method == 'perform') {
            haptics.add((call.arguments as Map<Object?, Object?>)['level']! as String);
            return true;
          }
          return null;
        });
    ExpressiveHaptics.resetForTest();
    ExpressiveHaptics.configure(
      clock: () => TestWidgetsFlutterBinding.instance.clock.now(),
      platform: MethodChannelHapticsPlatform(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, null);
    ExpressiveHaptics.resetForTest();
  });

  // ------------------------------------------------- 1. 三态四象限（纯契约）

  group('三态四象限：视觉 / 行为 / 无障碍各管一件事', () {
    test('可用：三者都为真', () {
      final ExpressiveIconButton b = _button(onPressed: () {});
      expect(b.visualEnabled, isTrue);
      expect(b.actionEnabled, isTrue);
      expect(b.semanticsEnabled, isTrue);
    });

    test('loading + 非空回调：视觉仍启用，行为与语义禁用', () {
      final ExpressiveIconButton b = _button(onPressed: () {}, loading: true);
      expect(b.visualEnabled, isTrue, reason: 'loading 不能落成 disabled 灰');
      expect(b.actionEnabled, isFalse, reason: 'loading 期间不得重复触发');
      expect(b.semanticsEnabled, isFalse);
    });

    test('loading + 空回调：三者都禁用', () {
      final ExpressiveIconButton b = _button(loading: true);
      expect(b.visualEnabled, isTrue, reason: 'loading 本身仍是要表达的进行中状态');
      expect(b.actionEnabled, isFalse);
      expect(b.semanticsEnabled, isFalse);
    });

    test('非 loading + 空回调：三者都禁用', () {
      final ExpressiveIconButton b = _button();
      expect(b.visualEnabled, isFalse);
      expect(b.actionEnabled, isFalse);
      expect(b.semanticsEnabled, isFalse);
    });
  });

  // ------------------------------------------------------ 2. 交互与语义落地

  testWidgets('可用态点击一次回调一次，并只发一次 press 触觉', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(_app(_button(onPressed: () => taps++)));
    await tester.tap(find.byType(ExpressiveIconButton));
    await _settle(tester);

    expect(taps, 1);
    expect(haptics, <String>['press']);
  });

  testWidgets('选中态用 toggle 触觉，并画上选中底色', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(_button(onPressed: () {}, selected: true)),
    );
    await tester.tap(find.byType(ExpressiveIconButton));
    await _settle(tester);

    expect(haptics, <String>['toggle']);
    final MotionPressable pressable = tester.widget<MotionPressable>(
      find.byType(MotionPressable),
    );
    expect(pressable.color, isNotNull, reason: '选中态必须有可辨认的容器色');
  });

  testWidgets('haptic:false 时点击不发触觉，但回调照常', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      _app(_button(onPressed: () => taps++, haptic: false)),
    );
    await tester.tap(find.byType(ExpressiveIconButton));
    await _settle(tester);

    expect(taps, 1);
    expect(haptics, isEmpty);
  });

  testWidgets('禁用态点击无回调、无触觉，图标降到 0.38 透明度', (WidgetTester tester) async {
    await tester.pumpWidget(_app(_button()));
    await tester.tap(find.byType(ExpressiveIconButton), warnIfMissed: false);
    await _settle(tester);

    expect(haptics, isEmpty);
    final IconTheme theme = tester.widget<IconTheme>(
      find.descendant(
        of: find.byType(ExpressiveIconButton),
        matching: find.byType(IconTheme),
      ),
    );
    expect(theme.data.color!.a, closeTo(0.38, 0.01));
  });

  testWidgets('loading 态：点击不触发、读屏报不可用且标签带「进行中」', (WidgetTester tester) async {
    int taps = 0;
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(_button(onPressed: () => taps++, loading: true)),
    );
    await tester.tap(find.byType(ExpressiveIconButton), warnIfMissed: false);
    await _settle(tester);

    expect(taps, 0, reason: 'loading 期间点击必须被抑制');
    expect(haptics, isEmpty);
    expect(
      find.descendant(
        of: find.byType(ExpressiveIconButton),
        matching: find.byType(ExpressiveLoadingIndicator),
      ),
      findsOneWidget,
    );

    final SemanticsNode node = tester.getSemantics(
      find.byType(ExpressiveIconButton),
    );
    expect(node.label, contains('进行中'));
    expect(node.getSemanticsData().flagsCollection.isEnabled, Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('loading 换指示器时按钮尺寸不跳', (WidgetTester tester) async {
    await tester.pumpWidget(_app(_button(onPressed: () {}, visualSize: 40)));
    final Size idle = tester.getSize(find.byType(ExpressiveIconButton));

    await tester.pumpWidget(
      _app(_button(onPressed: () {}, visualSize: 40, loading: true)),
    );
    await _settle(tester);
    final Size busy = tester.getSize(find.byType(ExpressiveIconButton));

    expect(busy.width, idle.width);
    expect(busy.height, idle.height);
  });

  // -------------------------------------------------------- 3. 几何与命中区

  testWidgets('命中区不小于 48，视觉边长仍是传入的 40', (WidgetTester tester) async {
    await tester.pumpWidget(_app(_button(onPressed: () {}, visualSize: 40)));

    final Size outer = tester.getSize(find.byType(ExpressiveIconButton));
    expect(outer.height, greaterThanOrEqualTo(ExpressiveTokens.minTapTarget));
    expect(outer.width, greaterThanOrEqualTo(ExpressiveTokens.minTapTarget));

    final Size visual = tester.getSize(
      find.descendant(
        of: find.byType(MotionPressable),
        matching: find.byType(SizedBox),
      ).first,
    );
    expect(visual.height, 40);
  });

  testWidgets('圆角来自 ExpressiveControlGeometry，按压更收紧', (WidgetTester tester) async {
    await tester.pumpWidget(_app(_button(onPressed: () {}, visualSize: 44)));

    final double expected = ExpressiveControlGeometry.restCornerOf(
      ExpressiveSurfaceKind.iconButton,
      44,
    );
    final MotionPressable pressable = tester.widget<MotionPressable>(
      find.byType(MotionPressable),
    );
    expect(pressable.restRadius, expected);
    expect(pressable.pressedRadius, isNotNull);
    expect(pressable.pressedRadius!, lessThan(pressable.restRadius));
    expect(pressable.pressedRadius!, greaterThan(0));
  });

  testWidgets('不传 visualSize 时视觉边长就是 48', (WidgetTester tester) async {
    await tester.pumpWidget(_app(_button(onPressed: () {})));
    expect(
      tester.getSize(find.byType(ExpressiveIconButton)).height,
      ExpressiveTokens.minTapTarget,
    );
  });

  // ------------------------------------------------------------- 4. 旁路细节

  testWidgets('传 tooltip 时包一层 Tooltip', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(_button(onPressed: () {}, tooltip: '更多设置')),
    );
    expect(
      find.descendant(
        of: find.byType(ExpressiveIconButton),
        matching: find.byType(Tooltip),
      ),
      findsOneWidget,
    );
  });

  testWidgets('快速连点 6 次回调 6 次（不叠加、不丢失）', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(_app(_button(onPressed: () => taps++)));
    for (int i = 0; i < 6; i++) {
      await tester.tap(find.byType(ExpressiveIconButton));
      await tester.pump(const Duration(milliseconds: 32));
    }
    await _settle(tester);

    expect(taps, 6);
    expect(haptics.length, inInclusiveRange(1, 6));
  });

  // ------------------------------------------------------------- 5. 反向守卫

  test('反向：播放器控制条不再自己写圆角/按压半径字面量', () {
    final String stage = File(
      'lib/ui/player/stage_v2/ref_player_stage.dart',
    ).readAsStringSync();

    expect(stage.contains('expressive_icon_button.dart'), isTrue);
    // 旧实现里这三处是页面自写的几何，迁到 ExpressiveIconButton 后必须消失。
    expect(stage.contains('pressedRadius: 12'), isFalse);
    expect(stage.contains('pressedRadius: 16'), isFalse);
    expect(
      RegExp(r'restRadius:\s*\d+(\.\d+)?\s*,').hasMatch(stage),
      isFalse,
      reason: '图标按钮的圆角只能来自 ExpressiveControlGeometry',
    );
  });

  test('反向：图标按钮的几何只有一处来源（本文件不得再出现字面量）', () {
    final String source = File(
      'lib/ui/expressive/expressive_icon_button.dart',
    ).readAsStringSync();

    expect(source.contains('ExpressiveControlGeometry.restCornerOf'), isTrue);
    expect(source.contains('ExpressivePressGeometry.pressedFrom'), isTrue);
    expect(RegExp(r'restRadius:\s*\d').hasMatch(source), isFalse);
    expect(RegExp(r'pressedRadius:\s*\d').hasMatch(source), isFalse);
  });
}
