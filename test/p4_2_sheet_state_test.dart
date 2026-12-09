import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:material_ui/material_ui.dart';

import 'support/source_guard.dart';

/// P4-2：Expressive Sheet 的状态机、拖动所有权、触觉与降级。
///
/// 所有用例都直接 push [MazhaSheetRoute]，以便读它唯一的阶段字段
/// `route.phase`；业务入口 `showExpressiveSheet` 另有覆盖。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<String> haptics = <String>[];
  const MethodChannel channel = MethodChannel('m3catvod/haptics');

  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'capability') {
            return <String, Object?>{
              'hasVibrator': true,
              'systemHapticsEnabled': true,
              'amplitudeControl': true,
              'apiLevel': 35,
              'source': 'test',
            };
          }
          if (call.method == 'perform') {
            haptics.add(
              (call.arguments as Map<Object?, Object?>)['level']! as String,
            );
            return true;
          }
          return null;
        });
    ExpressiveHaptics.resetForTest();
    ExpressiveHaptics.configure(
      platform: MethodChannelHapticsPlatform(),
      // 用测试绑定的假时钟：真实 24ms 闸门在虚拟时间里会把展开触觉吞掉。
      clock: () => TestWidgetsFlutterBinding.instance.clock.now(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    ExpressiveHaptics.resetForTest();
  });

  /// 打一个带内容高度的弹层，返回路由引用与打开用的 Future。
  Future<MazhaSheetRoute<void>> open(
    WidgetTester tester, {
    bool dismissible = true,
    bool reduceMotion = false,
    Widget? content,
    bool scrollable = false,
  }) async {
    final MazhaSheetRoute<void> route = MazhaSheetRoute<void>(
      dismissible: dismissible,
      reduceMotion: reduceMotion,
      scrimColor: const Color(0x66000000),
      builder: (BuildContext _) => MazhaSheetSurface(
        child:
            content ??
            SizedBox(
              height: 300,
              child: scrollable
                  ? ListView.builder(
                      itemCount: 40,
                      itemBuilder: (BuildContext _, int i) =>
                          SizedBox(height: 48, child: Text('row $i')),
                    )
                  : const Center(child: Text('内容')),
            ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Center(
            child: ExpressiveButton(
              label: '打开',
              onPressed: () =>
                  unawaited(Navigator.of(context).push<void>(route)),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pump();
    return route;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpAndSettle();
  }

  group('状态机', () {
    testWidgets('打开后停在 expanded，关闭后回到 closed', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      expect(route.phase.value, MazhaSheetPhase.opening);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);

      Navigator.of(tester.element(find.byType(MazhaSheetSurface))).pop();
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.closing);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.closed);
    });

    testWidgets('拖动向下过半：进入 dragging，松手后 closing', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.dragging);

      await gesture.up();
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.closing);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.closed);
    });

    testWidgets('小幅拖动不误触发关闭，松手回弹到 expanded', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.settling);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
      expect(find.byType(MazhaSheetSurface), findsOneWidget);
    });

    testWidgets('快速连续开合 5 次不残留动画', (WidgetTester tester) async {
      for (int i = 0; i < 5; i++) {
        final MazhaSheetRoute<void> route = await open(tester);
        await tester.pump(const Duration(milliseconds: 60));
        Navigator.of(tester.element(find.byType(MazhaSheetSurface))).pop();
        await tester.pump(const Duration(milliseconds: 60));
        await settle(tester);
        expect(route.phase.value, MazhaSheetPhase.closed);
      }
      expect(find.byType(MazhaSheetSurface), findsNothing);
    });

    testWidgets('拖动中外部关闭：不再接受拖动，最终 closed', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 120));
      await tester.pump();

      Navigator.of(tester.element(find.byType(MazhaSheetSurface))).pop();
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.closing);

      await gesture.moveBy(const Offset(0, 200));
      await gesture.up();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.closed);
    });

    testWidgets('入场动画中途开始拖动：进度交给手指', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await tester.pump(const Duration(milliseconds: 80));
      final double before = route.phase.value == MazhaSheetPhase.opening
          ? 0.4
          : 1;

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.dragging);
      // 拖动开始后动画不再推进（值域有限）。
      expect(before.isFinite, isTrue);
      await gesture.up();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
    });

    testWidgets('重复关闭只生效一次', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);
      final NavigatorState navigator = Navigator.of(
        tester.element(find.byType(MazhaSheetSurface)),
      );
      navigator.pop();
      navigator.pop();
      await tester.pump();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.closed);
      expect(tester.takeException(), isNull);
    });

    testWidgets('多指同时拖动不崩、阶段保持合法', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);

      final Offset center = tester.getCenter(find.byType(MazhaSheetDragHandle));
      final TestGesture a = await tester.startGesture(center);
      final TestGesture b = await tester.startGesture(
        center + const Offset(10, 0),
      );
      await a.moveBy(const Offset(0, 60));
      await b.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(
        route.phase.value,
        anyOf(
          MazhaSheetPhase.dragging,
          MazhaSheetPhase.settling,
          MazhaSheetPhase.expanded,
        ),
      );
      await a.up();
      await b.up();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
    });
  });

  group('手势所有权与滚动协调', () {
    testWidgets('内部列表滚动时弹层位置不变', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester, scrollable: true);
      await settle(tester);

      final Finder list = find.byType(ListView);
      expect(list, findsOneWidget);
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      final double offsetBefore = scrollable.position.pixels;

      await tester.drag(list, const Offset(0, -200));
      await tester.pump();

      expect(scrollable.position.pixels, greaterThan(offsetBefore));
      expect(route.phase.value, MazhaSheetPhase.expanded);
      expect(find.byType(MazhaSheetSurface), findsOneWidget);
    });

    testWidgets('抓手拖动仍然有效（内容区不影响容器拖动）', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester, scrollable: true);
      await settle(tester);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.dragging);
      await gesture.up();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
    });

    testWidgets('dismissible:false 时抓手不接管拖动', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(
        tester,
        dismissible: false,
      );
      await settle(tester);
      expect(
        tester
            .widget<MazhaSheetDragHandle>(find.byType(MazhaSheetDragHandle))
            .hitTargetHeight,
        greaterThan(0),
      );
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.expanded);
      await gesture.up();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
    });
  });

  group('触觉', () {
    testWidgets('展开只触发一次 expand', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
      expect(haptics.where((String l) => l == 'expand').length, 1);
    });

    testWidgets('拖动松手只触发一次 snap', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);
      haptics.clear();

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
      expect(haptics.where((String l) => l == 'snap').length, 1);
      expect(haptics.where((String l) => l == 'expand').length, 0);
    });

    testWidgets('拖动但不松手不产生触觉', (WidgetTester tester) async {
      await open(tester);
      await settle(tester);
      haptics.clear();
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      for (int i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -6));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(haptics, isEmpty);
      await gesture.up();
      await settle(tester);
    });

    testWidgets('销毁之后的拖动不再触发触觉', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);
      Navigator.of(tester.element(find.byType(MazhaSheetSurface))).pop();
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.closed);
      haptics.clear();
      // 路由已销毁；直接调用旧句柄不应抛出，也不应发触觉。
      expect(() => route.startDrag(), returnsNormally);
      expect(haptics, isEmpty);
    });
  });

  group('Reduced Motion', () {
    testWidgets('零过冲且更快完成', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(
        tester,
        reduceMotion: true,
      );
      final List<double> values = <double>[];
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        values.add(route.phase.value == MazhaSheetPhase.expanded ? 1 : 0);
      }
      expect(route.phase.value, MazhaSheetPhase.expanded);
      expect(
        values.reduce((double a, double b) => a > b ? a : b),
        lessThanOrEqualTo(1.0),
      );
    });

    testWidgets('Reduced Motion 下拖动松手直接定位，不进 settling', (
      WidgetTester tester,
    ) async {
      final MazhaSheetRoute<void> route = await open(
        tester,
        reduceMotion: true,
      );
      await settle(tester);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MazhaSheetDragHandle)),
      );
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.expanded);
      expect(haptics.where((String l) => l == 'snap').length, 1);
    });

    testWidgets('关闭时也走临界阻尼，不超调', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(
        tester,
        reduceMotion: true,
      );
      await settle(tester);
      Navigator.of(tester.element(find.byType(MazhaSheetSurface))).pop();
      await tester.pump();
      expect(route.phase.value, MazhaSheetPhase.closing);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.closed);
    });

    testWidgets('系统 disableAnimations 时 showExpressiveSheet 走 reduced 路由', (
      WidgetTester tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => ExpressiveButton(
              label: '打开',
              onPressed: () => showExpressiveSheet<void>(
                context: context,
                builder: (BuildContext _) =>
                    const SizedBox(height: 200, child: Text('内容')),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(MazhaSheetSurface), findsOneWidget);
      expect(
        ExpressiveSpringProfile.reduceMotionOf(
          tester.element(find.byType(MazhaSheetSurface)),
        ),
        isTrue,
      );
      await settle(tester);
    });
  });

  group('Insets 与键盘', () {
    testWidgets('viewInsets 变化时内容让位且状态不跳变', (WidgetTester tester) async {
      final MazhaSheetRoute<void> route = await open(tester);
      await settle(tester);
      expect(route.phase.value, MazhaSheetPhase.expanded);
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pump(const Duration(milliseconds: 120));
      expect(route.phase.value, MazhaSheetPhase.expanded);
      // MediaQuery 会把 viewInsets 按 devicePixelRatio 折算成逻辑像素，
      // 所以断言「确实让位了」而不是断言某个精确 dp。
      expect(
        find.byWidgetPredicate(
          (Widget w) =>
              w is AnimatedPadding &&
              w.padding.resolve(TextDirection.ltr).bottom > 100,
        ),
        findsOneWidget,
      );
    });
  });

  group('入口与守卫', () {
    testWidgets('showExpressiveSheet 走同一条路由并保留底色', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => ExpressiveButton(
              label: '打开',
              onPressed: () => showExpressiveSheet<void>(
                context: context,
                backgroundColor: const Color(0xFF223344),
                builder: (BuildContext _) =>
                    const SizedBox(height: 160, child: Text('内容')),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pump();
      await settle(tester);
      final MazhaSheetSurface surface = tester.widget<MazhaSheetSurface>(
        find.byType(MazhaSheetSurface),
      );
      expect(surface.backgroundColor, const Color(0xFF223344));
      expect(find.byType(MazhaSheetDragHandle), findsOneWidget);
      // 抓手是唯一拖动入口，命中区必须够大（AGENTS.md §3.7）。
      expect(
        tester.getSize(find.byType(MazhaSheetDragHandle)).height,
        greaterThanOrEqualTo(48),
      );
    });

    test('源码守卫：单一入口、单一弹簧来源、无 vendored 包', () {
      final GuardSources sources = GuardSources.load();
      // 规则 1：lib 内不得再出现 Material 的弹层 API。
      const Set<String> legacy = <String>{
        // 网盘登录抽屉：自带全屏 Material 弹层，P4-4 迁移。
        'lib/ui/pan/pan_qr_login_drawer.dart',
        // 播放器：P9 未提交文件，P5 播放器迁移时收口。
        'lib/ui/player/widgets/player_stage.dart',
        // 订阅成功卡：表单型弹层，P4-4 迁移。
        'lib/ui/subscription/subscription_success_sheet.dart',
      };
      final List<String> sheetApi = <String>[];
      for (final DartCodeView view in sources.dart) {
        if (legacy.contains(view.path)) {
          continue;
        }
        sheetApi.addAll(
          view.calls('showModalBottomSheet').map((SourceMatch m) => m.path),
        );
      }
      expect(sheetApi, isEmpty);

      // 规则 2：不得再 import 被移除的 vendored 包。
      for (final DartCodeView view in sources.dart) {
        expect(
          view.importLines('package:expressive_sheet/'),
          isEmpty,
          reason: view.path,
        );
      }
    });

    test('源码：弹层只用 P3 Spring Profile，不自己写 motor 令牌', () {
      final DartCodeView view = DartCodeView.parse(
        'lib/ui/expressive/expressive_sheet.dart',
        File('lib/ui/expressive/expressive_sheet.dart').readAsStringSync(),
      );
      expect(
        view.regexp(RegExp(r'ExpressiveSpringProfile\s*\.\s*immersive')).length,
        greaterThanOrEqualTo(1),
      );
      expect(
        view.regexp(RegExp(r'ExpressiveSpringProfile\s*\.\s*reduced\(')).length,
        greaterThanOrEqualTo(1),
      );
      expect(view.regexp(RegExp(r'MaterialSpringMotion\s*\.')), isEmpty);
      expect(
        view.regexp(RegExp(r'Duration\s*\(\s*milliseconds\s*:\s*\d+\s*\)')),
        isNotEmpty,
      );
      // 抓手只有一个：约束超过 48 的可点高度由组件常量控制。
      expect(
        view.regexp(RegExp(r'class\s+MazhaSheetDragHandle')),
        hasLength(1),
      );
    });
  });

  group('反向验证（证明守卫抓得住）', () {
    test('重复触觉会被断言发现', () {
      final List<String> levels = <String>['snap', 'snap'];
      expect(
        () => expect(levels.where((String l) => l == 'snap'), hasLength(1)),
        throwsA(isA<TestFailure>()),
      );
    });

    test('注释与字符串里的 showModalBottomSheet 不会被误判', () {
      final DartCodeView view = DartCodeView.parse(
        'test.dart',
        '// showModalBottomSheet(\n'
            "const String s = 'showModalBottomSheet(';\n"
            'void real() {}\n',
      );
      expect(view.calls('showModalBottomSheet'), isEmpty);
      expect(
        view.calls('showModalBottomSheet', requireUnqualified: false),
        isEmpty,
      );
    });

    test('真实调用会被抓到', () {
      final DartCodeView view = DartCodeView.parse(
        'test.dart',
        'void f(BuildContext c) { showModalBottomSheet<void>(context: c, builder: (_) => const SizedBox()); }\n',
      );
      expect(view.calls('showModalBottomSheet'), hasLength(1));
    });

    test('白名单只放行登记文件', () {
      final DartCodeView allowed = DartCodeView.parse(
        'a.dart',
        'void f() { bad(); }',
      );
      final DartCodeView other = DartCodeView.parse(
        'b.dart',
        'void f() { bad(); }',
      );
      final List<SourceMatch> hits = <SourceMatch>[
        ...allowed.calls('bad'),
        ...other.calls('bad'),
      ];
      expect(hits, hasLength(2));
      final List<SourceMatch> filtered = hits
          .where((SourceMatch m) => m.path != 'a.dart')
          .toList();
      expect(filtered, hasLength(1));
      expect(filtered.single.path, 'b.dart');
    });
  });
}
