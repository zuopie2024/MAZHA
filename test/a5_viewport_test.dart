import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/dev/player_studio/a5_gestures.dart';
import 'package:m3_catvod/dev/player_studio/viewport_profile.dart';
import 'package:m3_catvod/ui/immersive.dart';

/// A5-R5：视口 Profile、模拟视口、HUD 契约与沉浸式的自动化验收。
///
/// 纪律：这些用例只证明**代码行为**，不替代真机观感；
/// 每次验收仍须记录真实窗口尺寸、刷新率采样与折叠状态。
void main() {
  group('ViewportProfile 选择（只看窗口尺寸）', () {
    test('1) 外屏横屏 → outerLandscape', () {
      final ViewportSpec s = resolveViewport(const Size(905.1, 368.8));
      expect(s.profile, ViewportProfile.outerLandscape);
      expect(s.supportsPortrait, isFalse);
      expect(s.reference, kOuterLandscape);
    });

    test('2) 外屏竖屏 → outerPortraitUnsupported（不提供竖屏布局）', () {
      final ViewportSpec s = resolveViewport(const Size(368.8, 905.1));
      expect(s.profile, ViewportProfile.outerPortraitUnsupported);
      expect(s.supportsPortrait, isFalse);
    });

    test('3) 内屏竖屏 → innerPortrait', () {
      expect(resolveViewport(const Size(707.0, 822.9)).profile, ViewportProfile.innerPortrait);
    });

    test('4) 内屏横屏 → innerLandscape', () {
      expect(resolveViewport(const Size(822.9, 707.0)).profile, ViewportProfile.innerLandscape);
    });

    test('5) displayId / modeId 不参与判定（同一尺寸多次解析完全一致）', () {
      final ViewportSpec a = resolveViewport(const Size(905.1, 368.8));
      final ViewportSpec b = resolveViewport(const Size(905.1, 368.8));
      expect(a.profile, b.profile);
      expect(a.controlScale, b.controlScale);
      expect(a.hudInset, b.hudInset);
      // 结构断言：分类函数只接受尺寸，没有 displayId / 刷新率参数
      expect(resolveViewport, isA<ViewportSpec Function(Size)>());
    });

    test('6) 刷新率变化不影响分类（面板属性不进模型）', () {
      // ViewportSpec 不含任何刷新率字段——用一次字段级断言防止将来被偷偷加回来。
      final ViewportSpec s = resolveViewport(const Size(707.0, 822.9));
      expect(s.profile, ViewportProfile.innerPortrait);
      expect(s.density, isA<double>());
      expect(s.toString(), isNot(contains('Hz')));
    });

    test('7) 窗口尺寸变化会重新选择 Profile（尺寸容差内保持稳定）', () {
      expect(resolveViewport(const Size(900, 370)).profile, ViewportProfile.outerLandscape);
      expect(resolveViewport(const Size(920, 360)).profile, ViewportProfile.outerLandscape);
      // 超出容差范围 → 不再是外屏（避免平板被误判）
      expect(resolveViewport(const Size(1000, 700)).profile, isNot(ViewportProfile.outerLandscape));
      expect(resolveViewport(const Size(700, 800)).profile, ViewportProfile.innerPortrait);
    });

    test('8) 未知平板尺寸给保守档，不冒充已知面板', () {
      final ViewportSpec s = resolveViewport(const Size(1280, 800));
      expect(s.profile, ViewportProfile.genericExpanded);
      expect(s.reference, isNull);
    });
  });

  group('模拟外屏视口（仅调试构建）', () {
    test('9) 使用实测参考值 905.1 × 368.8，不做取整', () {
      expect(kSimulatedOuterLandscape.width, closeTo(905.1, 0.001));
      expect(kSimulatedOuterLandscape.height, closeTo(368.8, 0.001));
      expect(kSimulatedOuterLandscape, kOuterLandscape);
      expect(kSimulatedOuterLabel, 'SIMULATED OUTER LANDSCAPE');
    });

    test('10) 模拟尺寸解析为外屏横屏 Profile，舞台严格等于该尺寸', () {
      final ViewportSpec s = resolveViewport(kSimulatedOuterLandscape);
      expect(s.profile, ViewportProfile.outerLandscape);
      final Size stage = stageForViewport(s, kSimulatedOuterLandscape);
      expect(stage, kSimulatedOuterLandscape);
    });

    test('11) 退出模拟后回到真实窗口约束', () {
      final ViewportSpec inner = resolveViewport(const Size(707.0, 822.9));
      final Size stage = stageForViewport(inner, const Size(707.0, 822.9));
      expect(stage, const Size(707, 822));
      expect(inner.profile, ViewportProfile.innerPortrait);
    });

    test('12) 模拟开关不进入 Release 构建', () {
      expect(simulatedViewportAllowed(releaseMode: true), isFalse);
      expect(simulatedViewportAllowed(releaseMode: false), isTrue);
    });
  });

  group('Seek HUD 只显示变化量', () {
    test('13) 正负号与方向一致', () {
      expect(formatSignedDelta(15), '+00:15');
      expect(formatSignedDelta(-15), '\u221200:15');
      expect(formatSignedDelta(0), '+00:00');
    });

    test('14) 格式为 MM:SS，超过一小时用 H:MM:SS', () {
      expect(formatSignedDelta(30), '+00:30');
      expect(formatSignedDelta(-59), '\u221200:59');
      expect(formatSignedDelta(3599), '+59:59');
      expect(formatSignedDelta(3600), '+1:00:00');
      expect(formatSignedDelta(-3661), '\u22121:01:01');
    });

    test('15) 不携带当前时间/目标时间/总时长等信息', () {
      final String text = formatSignedDelta(-42);
      expect(text, '\u221200:42');
      expect(RegExp(r'^\u2212\d{2}:\d{2}$').hasMatch(text), isTrue);
      expect(text.contains('/'), isFalse);
    });
  });

  group('亮度/音量 HUD 契约', () {
    test('16) 粗滑块几何：轨道高 10dp，HUD 宽度受限', () {
      expect(kA5LevelTrackHeight, 10);
      expect(kA5LevelHudWidth, 96);
      expect(kA5LevelHudOuterWidth, 84);
      expect(kA5LevelHudOuterWidth, lessThan(kA5LevelHudWidth));
    });

    test('17) 亮度/音量边界由仲裁器 clamp 在 0..1', () {
      final GestureArbiter arb = GestureArbiter();
      const Size stage = Size(905.1, 368.8);
      expect(
        arb.begin(const Offset(100, 200),
            stage: stage, locked: false, currentSeconds: 60, durationSeconds: 212, brightness: 0.5, volume: 0.5),
        isTrue,
      );
      final GestureFrame? down = arb.update(const Offset(100, 900), multPointer: false);
      expect(down!.kind, GestureKind.brightness);
      expect(down.level, 0.0);
      arb.end(const Offset(100, 900), multPointer: false);

      final GestureArbiter arb2 = GestureArbiter();
      arb2.begin(const Offset(800, 200),
          stage: stage, locked: false, currentSeconds: 60, durationSeconds: 212, brightness: 0.5, volume: 0.5);
      final GestureFrame? up = arb2.update(const Offset(800, -900), multPointer: false);
      expect(up!.kind, GestureKind.volume);
      expect(up.level, 1.0);
    });

    test('18) 三类手势互斥：方向锁定后不再改判', () {
      final GestureArbiter arb = GestureArbiter();
      arb.begin(const Offset(500, 200),
          stage: const Size(905.1, 368.8),
          locked: false,
          currentSeconds: 60,
          durationSeconds: 212,
          brightness: 1,
          volume: 0.5);
      final GestureFrame? seek = arb.update(const Offset(600, 210), multPointer: false);
      expect(seek!.kind, GestureKind.seek);
      // 继续大幅纵向移动，仍是 seek
      final GestureFrame? stillSeek = arb.update(const Offset(600, 900), multPointer: false);
      expect(stillSeek!.kind, GestureKind.seek);
    });

    test('19) 锁定状态拒绝一切手势', () {
      final GestureArbiter arb = GestureArbiter();
      expect(
        arb.begin(const Offset(500, 200),
            stage: const Size(905.1, 368.8),
            locked: true,
            currentSeconds: 60,
            durationSeconds: 212,
            brightness: 1,
            volume: 0.5),
        isFalse,
      );
      expect(arb.kind, GestureKind.none);
    });

    test('20) 手势 HUD 不改变舞台尺寸（结构断言：舞台只由 Profile 决定）', () {
      final ViewportSpec outer = resolveViewport(kSimulatedOuterLandscape);
      expect(stageForViewport(outer, kSimulatedOuterLandscape), kSimulatedOuterLandscape);
      // 同一 Profile 下反复求值结果稳定，与 HUD 是否显示无关
      expect(stageForViewport(outer, kSimulatedOuterLandscape),
          stageForViewport(outer, kSimulatedOuterLandscape));
      expect(kA5SeekHudMaxHeight, lessThanOrEqualTo(44));
    });
  });

group('沉浸式（系统状态栏）', () {
    late List<MethodCall> calls;

    setUp(() {
      calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
        calls.add(call);
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    /// Flutter 各版本对系统 UI 走两条通道：
    /// 新实现 `SystemChrome.setEnabledSystemUIMode`（Map 参数），
    /// 兼容实现 `SystemChrome.setEnabledSystemUIOverlays`（List 参数）。
    /// 这里两条都接受，只关心「到底请求了哪些 overlay」。
    List<List<String>> uiRequests() {
      final List<List<String>> out = <List<String>>[];
      for (final MethodCall c in calls) {
        if (!c.method.startsWith('SystemChrome.setEnabledSystemUI')) continue;
        final dynamic a = c.arguments;
        if (a is List) {
          out.add(a.map((dynamic e) => e.toString()).toList());
        } else if (a is Map && a['overlays'] is List) {
          out.add((a['overlays'] as List).map((dynamic e) => e.toString()).toList());
        }
      }
      return out;
    }

    testWidgets('21) 进入播放器隐藏状态栏（保留导航栏）', (WidgetTester tester) async {
      await tester.pumpWidget(const ImmersiveScope(child: SizedBox.expand()));
      await tester.pump();
      final List<List<String>> ui = uiRequests();
      expect(ui, isNotEmpty);
      expect(ui.first, <String>['SystemUiOverlay.bottom']);
      expect(ui.first.contains('SystemUiOverlay.top'), isFalse);
    });

    testWidgets('22) 退出播放器恢复系统 UI（状态栏 + 导航栏）', (WidgetTester tester) async {
      await tester.pumpWidget(const ImmersiveScope(child: SizedBox.expand()));
      await tester.pump();
      calls.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final List<List<String>> ui = uiRequests();
      expect(ui, isNotEmpty);
      expect(ui.last, containsAll(<String>['SystemUiOverlay.top', 'SystemUiOverlay.bottom']));
    });

    testWidgets('23) 生命周期回前台重新应用沉浸式', (WidgetTester tester) async {
      await tester.pumpWidget(const ImmersiveScope(child: SizedBox.expand()));
      await tester.pump();
      calls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      final List<List<String>> ui = uiRequests();
      expect(ui, isNotEmpty);
      expect(ui.last, <String>['SystemUiOverlay.bottom']);
    });

    testWidgets('24) disabled 时不改写系统 UI', (WidgetTester tester) async {
      await tester.pumpWidget(const ImmersiveScope(enabled: false, child: SizedBox.expand()));
      await tester.pump();
      expect(uiRequests(), isEmpty);
    });

    testWidgets('25) 沉浸式不改变子树布局约束（无额外 Padding/SafeArea）', (WidgetTester tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: ImmersiveScope(child: SizedBox.expand(child: ColoredBox(color: Color(0xFF000000)))),
        ),
      );
      await tester.pump();
      final Size size = tester.getSize(find.byType(ColoredBox));
      expect(size, tester.view.physicalSize / tester.view.devicePixelRatio);
    });
  });
}
