// P5-2：Spring / Morph / 按压状态的统一入口与降档。
//
// 这一组测试钉住四件事：
// 1) 时长只有一处来源（`ExpressiveSpringProfile.durationFor`），页面里不再写死毫秒；
// 2) Reduce Motion 不是跳变也不是原时长：走 `reducedDuration`（更快、单向），
//    图标形变在这种偏好下只淡入淡出、不再缩放；
// 3) 进度条触觉只有一个出口（`ExpressiveHaptics.play`），两端 snap、刻度内 selection，
//    同刻度不重发、禁用不发；
// 4) 按压/释放回弹仍由弹簧驱动（grab 0 → 1 → 0），减少动效下同样能到达目标值。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/player/controller/player_snapshot.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_player_stage.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_progress.dart';
import 'package:material_ui/material_ui.dart';

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

Widget _app(Widget child, {bool reduce = false}) {
  return MaterialApp(
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFB3261E)),
    ),
    builder: (BuildContext context, Widget? kid) {
      final MediaQueryData data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(disableAnimations: reduce),
        child: kid ?? const SizedBox.shrink(),
      );
    },
    home: Scaffold(body: Center(child: child)),
  );
}

Future<void> _settle(WidgetTester tester, {int frames = 24}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

PlayerSnapshot _snap() => const PlayerSnapshot(
  isInitialized: true,
  isPlaying: true,
  position: Duration(seconds: 38),
  duration: Duration(minutes: 92, seconds: 28),
  aspectRatio: 16 / 9,
  size: Size(1920, 1080),
);

Widget _stage() {
  return RefPlayerStage(
    mode: RefStageMode.full,
    video: const ColoredBox(color: Color(0xFF102030)),
    mirror: const ColoredBox(color: Color(0xFF405060)),
    snapshot: ValueNotifier<PlayerSnapshot>(_snap()),
    palette: ValueNotifier<PlayerPalette>(PlayerPalette.fallback),
    controlsVisible: true,
    locked: false,
    title: '测试片',
    episodeLabel: '第 1 集',
    onBack: () {},
    onPlayPause: () {},
    onSeekBy: (int _) {},
    onSeek: (Duration _) {},
    onToggleLock: () {},
    onSubtitle: () {},
    onAudio: () {},
    onSettings: () {},
    onDisplayMode: () {},
    onTapSurface: () {},
  );
}

Widget _bar({
  required bool enabled,
  required ValueChanged<Duration> onSeek,
  ValueChanged<bool>? onDragging,
}) {
  return SizedBox(
    width: 400,
    child: RefProgressBar(
      position: const Duration(minutes: 10),
      duration: const Duration(minutes: 100),
      palette: PlayerPalette.fallback,
      onSeek: onSeek,
      onDraggingChanged: onDragging,
      enabled: enabled,
    ),
  );
}

double _grabOf(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(RefProgressBar),
      matching: find.byType(CustomPaint),
    ).first,
  );
  final dynamic painter = paint.painter;
  return (painter.grab as double);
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

  // ------------------------------------------------- 1. 时长唯一来源

  group('durationFor：当前上下文该用多长', () {
    testWidgets('正常动效：light = 120ms、standard = 200ms', (WidgetTester tester) async {
      late Duration light;
      late Duration standard;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (BuildContext context) {
              light = ExpressiveSpringProfile.durationFor(context);
              standard = ExpressiveSpringProfile.durationFor(
                context,
                tier: ExpressiveMotionTier.standard,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(light, AppMotion.instant);
      expect(light, const Duration(milliseconds: 120));
      expect(standard, AppMotion.fast);
      expect(standard, const Duration(milliseconds: 200));
    });

    testWidgets('Reduce Motion：走 reducedDuration，不是原时长', (
      WidgetTester tester,
    ) async {
      late Duration light;
      late Duration standard;
      late Duration emphasis;
      await tester.pumpWidget(
        _app(
          reduce: true,
          Builder(
            builder: (BuildContext context) {
              light = ExpressiveSpringProfile.durationFor(context);
              standard = ExpressiveSpringProfile.durationFor(
                context,
                tier: ExpressiveMotionTier.standard,
              );
              emphasis = ExpressiveSpringProfile.durationFor(
                context,
                tier: ExpressiveMotionTier.emphasis,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(light, AppMotion.instant);
      expect(standard, AppMotion.instant);
      expect(standard, isNot(AppMotion.fast));
      expect(emphasis, AppMotion.fast);
    });
  });

  // ------------------------------------------------- 2. 控制层显隐

  group('播放器控制层：显隐时长来自 profile', () {
    testWidgets('正常动效 = standard 时长（不再是写死的 180ms）', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app(_stage()));
      final Iterable<AnimatedOpacity> all = tester.widgetList<AnimatedOpacity>(
        find.descendant(
          of: find.byType(RefPlayerStage),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(all, isNotEmpty);
      expect(
        all.any(
          (AnimatedOpacity w) =>
              w.duration ==
              ExpressiveSpringProfile.duration(ExpressiveMotionTier.standard),
        ),
        isTrue,
      );
      expect(
        all.any((AnimatedOpacity w) => w.duration == const Duration(milliseconds: 180)),
        isFalse,
      );
    });

    testWidgets('Reduce Motion 显隐降档到 reducedDuration', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_stage(), reduce: true));
      final Iterable<AnimatedOpacity> all = tester.widgetList<AnimatedOpacity>(
        find.descendant(
          of: find.byType(RefPlayerStage),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(
        all.any(
          (AnimatedOpacity w) => w.duration == ExpressiveSpringProfile.reducedDuration(
            ExpressiveMotionTier.standard,
          ),
        ),
        isTrue,
      );
    });
  });

  // ------------------------------------------------- 3. 图标形变

  group('图标 Morph：时长 + 曲线 + 减少动效下不缩放', () {
    testWidgets('AnimatedSwitcher 用 profile 时长与登记曲线', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_stage()));
      final Iterable<AnimatedSwitcher> all = tester.widgetList<AnimatedSwitcher>(
        find.descendant(
          of: find.byType(RefPlayerStage),
          matching: find.byType(AnimatedSwitcher),
        ),
      );
      expect(all, isNotEmpty);
      final AnimatedSwitcher sw = all.first;
      expect(sw.duration, ExpressiveSpringProfile.duration(ExpressiveMotionTier.light));
      expect(sw.switchInCurve, AppMotion.enter);
      expect(sw.switchOutCurve, AppMotion.exit);
    });

    testWidgets('正常动效：形变带缩放（0.86 → 1）', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_stage()));
      expect(
        find.descendant(
          of: find.byType(RefPlayerStage),
          matching: find.byType(ScaleTransition),
        ),
        findsWidgets,
      );
    });

    testWidgets('Reduce Motion：形变只剩淡入淡出，没有缩放', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_stage(), reduce: true));
      final Finder switcher = find
          .descendant(
            of: find.byType(RefPlayerStage),
            matching: find.byType(AnimatedSwitcher),
          )
          .first;
      expect(
        find.descendant(of: switcher, matching: find.byType(ScaleTransition)),
        findsNothing,
      );
      expect(
        find.descendant(of: switcher, matching: find.byType(FadeTransition)),
        findsWidgets,
      );
    });
  });

  // ------------------------------------------------- 4. 触觉唯一出口

  group('进度条触觉：两端 snap、刻度内 selection、同刻度不重发', () {
    testWidgets('拖动跨三个刻度只发三次（拖动手势在首次 move 时才成立）', (
      WidgetTester tester,
    ) async {
      final List<Duration> seeks = <Duration>[];
      await tester.pumpWidget(
        _app(_bar(enabled: true, onSeek: seeks.add)),
      );
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      final TestGesture g = await tester.startGesture(origin + const Offset(2, 14));
      await tester.pump(const Duration(milliseconds: 60));
      expect(haptics, isEmpty, reason: '按下本身不成立拖动，故不发触觉');
      await g.moveTo(origin + const Offset(45, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.moveTo(origin + const Offset(85, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.moveTo(origin + const Offset(125, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.up();
      await _settle(tester);
      expect(haptics, <String>[
        ExpressiveHapticLevel.selection.name,
        ExpressiveHapticLevel.selection.name,
        ExpressiveHapticLevel.selection.name,
      ]);
      expect(seeks, hasLength(1));
    });

    testWidgets('拖到最左端与最右端都按 snap 收束', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(_bar(enabled: true, onSeek: (Duration _) {})),
      );
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      final TestGesture g = await tester.startGesture(origin + const Offset(300, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.moveTo(origin + const Offset(2, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.moveTo(origin + const Offset(300, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.moveTo(origin + const Offset(400, 14));
      await tester.pump(const Duration(milliseconds: 60));
      await g.up();
      await _settle(tester);
      expect(haptics, <String>[
        ExpressiveHapticLevel.snap.name,
        ExpressiveHapticLevel.selection.name,
        ExpressiveHapticLevel.snap.name,
      ]);
    });

    testWidgets('同一刻度内反复移动不重复触发', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_bar(enabled: true, onSeek: (Duration _) {})));
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      final TestGesture g = await tester.startGesture(origin + const Offset(45, 14));
      await tester.pump(const Duration(milliseconds: 40));
      await g.moveTo(origin + const Offset(50, 14));
      await tester.pump(const Duration(milliseconds: 40));
      await g.moveTo(origin + const Offset(55, 14));
      await tester.pump(const Duration(milliseconds: 40));
      await g.up();
      await _settle(tester);
      expect(haptics, <String>[ExpressiveHapticLevel.selection.name]);
    });

    testWidgets('禁用态不发任何触觉、也不拖出 seek', (WidgetTester tester) async {
      final List<Duration> seeks = <Duration>[];
      await tester.pumpWidget(_app(_bar(enabled: false, onSeek: seeks.add)));
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      final TestGesture g = await tester.startGesture(origin + const Offset(200, 14));
      await tester.pump(const Duration(milliseconds: 40));
      await g.moveTo(origin + const Offset(320, 14));
      await tester.pump(const Duration(milliseconds: 40));
      await g.up();
      await _settle(tester);
      expect(haptics, isEmpty);
      expect(seeks, isEmpty);
    });

    testWidgets('点击最左端只发一次 snap（收束档）', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_bar(enabled: true, onSeek: (Duration _) {})));
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      await tester.tapAt(origin + const Offset(1, 14));
      await _settle(tester);
      expect(haptics, <String>[ExpressiveHapticLevel.snap.name]);
    });
  });

  // ------------------------------------------------- 5. 按压 / 释放回弹

  group('进度条按压回弹：grab 弹簧 0 → 1 → 0', () {
    testWidgets('按下弹到 1，松手弹回 0', (WidgetTester tester) async {
      await tester.pumpWidget(_app(_bar(enabled: true, onSeek: (Duration _) {})));
      expect(_grabOf(tester), 0);
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      final TestGesture g = await tester.startGesture(origin + const Offset(120, 14));
      await tester.pump(const Duration(milliseconds: 16));
      await g.moveTo(origin + const Offset(170, 14));
      await _settle(tester);
      expect(_grabOf(tester), closeTo(1, 0.02));
      await g.up();
      await _settle(tester, frames: 40);
      expect(_grabOf(tester), closeTo(0, 0.02));
    });

    testWidgets('Reduce Motion 下仍能到 1（临界阻尼，不是跳变也不是不动）', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app(_bar(enabled: true, onSeek: (Duration _) {}), reduce: true));
      final Offset origin = tester.getTopLeft(find.byType(RefProgressBar));
      final TestGesture g = await tester.startGesture(origin + const Offset(120, 14));
      await tester.pump(const Duration(milliseconds: 16));
      await g.moveTo(origin + const Offset(170, 14));
      await _settle(tester);
      expect(_grabOf(tester), closeTo(1, 0.05));
      await g.up();
      await _settle(tester, frames: 40);
      expect(_grabOf(tester), closeTo(0, 0.05));
    });
  });

  // ------------------------------------------------- 6. 反向守卫

  group('反向守卫：不许绕开统一入口', () {
    String read(String path) => File(path).readAsStringSync();

    test('播放器层不得再写死动效毫秒或用旧档位常量做形变时长', () {
      final String src = read('lib/ui/player/stage_v2/ref_player_stage.dart');
      expect(src.contains('Duration(milliseconds: 180)'), isFalse);
      expect(src.contains('ExpressiveTokens.durationFast'), isFalse);
      expect(src.contains('ExpressiveSpringProfile.durationFor('), isTrue);
      expect(src.contains('AppMotion.enter'), isTrue);
      expect(src.contains('AppMotion.exit'), isTrue);
    });

    test('进度条触觉只能走 ExpressiveHaptics.play', () {
      final String src = read('lib/ui/player/stage_v2/ref_progress.dart');
      expect(src.contains('ExpressiveHaptics.play('), isTrue);
      expect(src.contains('ExpressiveHaptics.snap()'), isFalse);
      expect(src.contains('ExpressiveHaptics.selection()'), isFalse);
      expect(src.contains('unawaited('), isTrue);
    });

    test('时长入口只能有一处定义（不许页面再自建 durationFor）', () {
      final String profile = read('lib/ui/expressive/expressive_spring_profile.dart');
      expect('durationFor('.allMatches(profile), isNotEmpty);
      for (final String path in <String>[
        'lib/ui/player/stage_v2/ref_player_stage.dart',
        'lib/ui/player/stage_v2/ref_progress.dart',
        'lib/ui/player/stage_v2/ref_more_sheet.dart',
        'lib/ui/player/stage_v2/ref_glyph.dart',
      ]) {
        expect(
          read(path).contains('static Duration durationFor'),
          isFalse,
          reason: '$path 不应自建时长入口',
        );
      }
    });
  });
}
