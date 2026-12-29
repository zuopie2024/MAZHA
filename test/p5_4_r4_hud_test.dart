import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/goo.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/material_glass_components.dart';
import 'package:m3_catvod/ui/player/controller/player_snapshot.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/player/stage_v2/aspect_cycle.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_hud_buttons.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_hud_surface.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_hud_tokens.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_level_slider.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_more_sheet.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_player_stage.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_progress.dart';

/// P5-4-R4：播放器 HUD 第二轮深化。
/// 覆盖：选集独立胶囊 / 更多面板去重 / 中央控制组透明玻璃 / 比例延时串行 /
/// 全局动态强调色 / 竖向亮度音量 Slider / 手势仲裁（侧别在拖动开始时锁定）。
Widget _host(
  Widget child, {
  bool disableAnimations = false,
  bool glass = false,
  ThemeData? theme,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? ThemeData(useMaterial3: true, brightness: Brightness.dark),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Material(
        color: Colors.transparent,
        child: LiquidGlassScope(
          enabled: glass,
          quality: LiquidGlassQuality.standard,
          child: Center(child: child),
        ),
      ),
    ),
  );
}

String _src(String path) => File(path).readAsStringSync();

void main() {
  setUp(() {
    ExpressiveHaptics.resetForTest();
  });

  group('A 选集胶囊（右下，独立入口）', () {
    testWidgets('A1 沿用更多面板同一图标 grid_view_rounded + 文字「选集」', (
      WidgetTester tester,
    ) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(PlayerEpisodesCapsule(onTap: () => taps++)),
      );
      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
      expect(find.text('选集'), findsOneWidget);
      expect(find.bySemanticsLabel('选集'), findsOneWidget);
      await tester.tap(find.byType(PlayerEpisodesCapsule));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('A2 是横向椭圆胶囊：高 40、圆角 = 高/2，热区 ≥48', (WidgetTester tester) async {
      await tester.pumpWidget(_host(PlayerEpisodesCapsule(onTap: () {})));
      expect(
        tester.getSize(find.byType(PlayerEpisodesCapsule)).height,
        greaterThanOrEqualTo(PlayerHudTokens.minTapTarget),
      );
      final PlayerHudSurface surface = tester.widget<PlayerHudSurface>(
        find.byType(PlayerHudSurface),
      );
      expect(
        surface.borderRadius,
        BorderRadius.circular(PlayerHudTokens.capsuleHeight / 2),
      );
      expect(PlayerHudTokens.capsuleRadius, PlayerHudTokens.capsuleHeight / 2);
    });

    test('A3 与锁定胶囊同族（同一 PlayerHudSurface / 同一胶囊半径）', () {
      final String buttons = _src(
        'lib/ui/player/stage_v2/ref_hud_buttons.dart',
      );
      expect(
        'PlayerHudTokens.capsuleRadius'.allMatches(buttons).length,
        greaterThanOrEqualTo(2),
        reason: '锁定与选集都走同一个胶囊半径 Token',
      );
    });
  });

  group('B 更多面板去重', () {
    test('B1 RefMoreAction 不再有 episodes', () {
      expect(
        RefMoreAction.values.map((RefMoreAction a) => a.name).toList(),
        <String>['quality', 'speed', 'switchLine', 'refreshSession', 'reparse'],
      );
    });

    test('B2 更多面板不再渲染选集入口', () {
      final String sheet = _src('lib/ui/player/stage_v2/ref_more_sheet.dart');
      expect(sheet.contains("label: '选集'"), isFalse);
      expect(sheet.contains('grid_view_rounded'), isFalse);
      expect(sheet.contains('episodes'), isFalse);
      expect(sheet.contains('RefMoreAction.episodes'), isFalse);
    });
  });

  group('C 中央相连控制组：真正的透明液态玻璃', () {
    testWidgets('C1 播放态整组共用一个 HUD 表面（不是三块底色）', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          PlayerPlaybackGroup(
            playing: true,
            buffering: false,
            onPlayPause: () {},
            onSeekBy: (_) {},
          ),
          glass: true,
        ),
      );
      expect(find.byType(GooSurface), findsOneWidget);
      expect(find.byType(PlayerHudSurface), findsNothing);
      expect(find.byType(MaterialGlassMediaControls), findsOneWidget);
    });

    testWidgets('C2 玻璃开启：中央段不是不透明实底（alpha 0.12 薄膜）', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          PlayerPlaybackGroup(
            playing: true,
            buffering: false,
            onPlayPause: () {},
            onSeekBy: (_) {},
          ),
          glass: true,
        ),
      );
      final BuildContext ctx = tester.element(find.byType(PlayerPlaybackGroup));
      final ColorScheme scheme = Theme.of(ctx).colorScheme;
      final Color fill = PlayerPlaybackGroup.heroFill(scheme, glass: true);
      expect(fill.a, lessThan(0.3), reason: '玻璃下中央段必须有透明度');
      expect(fill.a, PlayerPlaybackGroup.heroFilmAlpha);
      expect(
        PlayerPlaybackGroup.heroForeground(scheme, glass: true),
        scheme.primary,
      );
    });

    test('C3 玻璃关闭：回退 M3 正常容器（primary 实底 + onPrimary 图标）', () {
      const ColorScheme scheme = ColorScheme.dark(
        primary: Color(0xFFEE6677),
        onPrimary: Color(0xFFFFFFFF),
      );
      final Color fill = PlayerPlaybackGroup.heroFill(scheme, glass: false);
      expect(fill, scheme.primary);
      expect(fill.a, 1.0);
      expect(
        PlayerPlaybackGroup.heroForeground(scheme, glass: false),
        scheme.onPrimary,
      );
    });

    test('C4 玻璃材质来自全局 Scope，播放器不读本地档位', () {
      final String surface = _src(
        'lib/ui/player/stage_v2/ref_hud_surface.dart',
      );
      expect(surface.contains('LiquidGlassScope.of(context)'), isTrue);
      final String buttons = _src(
        'lib/ui/player/stage_v2/ref_hud_buttons.dart',
      );
      expect(buttons.contains('PlayerLiquidGlassMode'), isFalse);
    });
  });

  group('D 画面比例（右上 Toolbar，延时 + 串行）', () {
    test('D1 状态过渡延时在 150~200ms 之间', () {
      final int ms = kAspectTransitionDelay.inMilliseconds;
      expect(ms, greaterThanOrEqualTo(150));
      expect(ms, lessThanOrEqualTo(200));
    });

    test('D2 舞台：串行防重入 + 先反馈后应用 + 仍走真实应用与回读', () {
      final String stage = _src('lib/ui/player/widgets/player_stage.dart');
      final int body = stage.indexOf('Future<void> _cycleAspect()');
      expect(body, greaterThan(0));
      final int delay = stage.indexOf('kAspectTransitionDelay', body);
      final int apply = stage.indexOf('_applyAspectMode(', body);
      expect(delay, greaterThan(body));
      expect(apply, greaterThan(delay), reason: '先等状态过渡，再应用真实比例');
      expect(stage.contains('_aspectPending'), isTrue);
      expect(stage.contains('_aspectCycling'), isTrue);
    });

    testWidgets('D3 Toolbar 比例段接收真实生效档位（图标随档位变）', (WidgetTester tester) async {
      for (final MapEntry<String, IconData> e in <String, IconData>{
        '自适应': Icons.fit_screen_rounded,
        '16:9': Icons.crop_16_9_rounded,
        '4:3': Icons.crop_7_5_rounded,
        '充满': Icons.fullscreen_rounded,
      }.entries) {
        await tester.pumpWidget(
          _host(
            PlayerHudToolbar(
              onSubtitle: () {},
              onAudio: () {},
              onAspect: () {},
              onMore: () {},
              aspectLabel: e.key,
            ),
          ),
        );
        expect(find.byIcon(e.value), findsOneWidget, reason: e.key);
      }
    });

    test('D4 比例仍在右上 Toolbar 内，底部不再有比例按钮', () {
      final String stage = _src('lib/ui/player/stage_v2/ref_player_stage.dart');
      final int toolbar = stage.indexOf('PlayerHudToolbar(');
      expect(toolbar, greaterThan(0));
      final String toolbarBlock = stage.substring(
        toolbar,
        (toolbar + 900).clamp(0, stage.length),
      );
      expect(toolbarBlock.contains('onAspect:'), isTrue);
      expect(stage.contains('PlayerAspectButton('), isFalse);
    });
  });

  group('E 全局动态强调色', () {
    test('E1 Token 只从 ColorScheme 取强调色与前景', () {
      const ColorScheme scheme = ColorScheme.dark(
        primary: Color(0xFF112233),
        onPrimary: Color(0xFFFFFFFF),
      );
      expect(PlayerHudTokens.accent(scheme), scheme.primary);
      expect(PlayerHudTokens.onAccent(scheme), scheme.onPrimary);
      expect(PlayerHudTokens.foreground(scheme), scheme.onSurface);
    });

    testWidgets('E2 进度条强调色跟随 Theme.colorScheme，不读媒体调色板', (
      WidgetTester tester,
    ) async {
      const ColorScheme scheme = ColorScheme.dark(
        primary: Color(0xFF0A84FF),
        tertiary: Color(0xFF0A84FF),
      );
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            child: RefProgressBar(
              position: const Duration(seconds: 30),
              duration: const Duration(seconds: 100),
              buffered: const Duration(seconds: 50),
              onSeek: (_) {},
            ),
          ),
          theme: ThemeData(useMaterial3: true, colorScheme: scheme),
        ),
      );
      final PlayerProgressPainter painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((CustomPaint p) => p.painter)
          .whereType<PlayerProgressPainter>()
          .first;
      // R6：进度条已播放段改为单一纯色（取消渐变端色），仍由全局 ColorScheme 派发。
      expect(painter.accent, scheme.primary);
      expect(painter.accentOn, scheme.onPrimary);
      expect(painter.trackColor, PlayerHudTokens.track(scheme));
      expect(painter.bufferedColor, PlayerHudTokens.buffered(scheme));
    });

    test('E3 HUD 与进度条不再使用媒体 PlayerPalette 作控件色', () {
      final String progress = _src('lib/ui/player/stage_v2/ref_progress.dart');
      expect(progress.contains('palette'), isFalse);
      final String buttons = _src(
        'lib/ui/player/stage_v2/ref_hud_buttons.dart',
      );
      expect(buttons.contains('PlayerPalette'), isFalse);
      expect(buttons.contains('pal.primary'), isFalse);
    });
  });

  group('F 亮度 / 音量竖向 Slider', () {
    testWidgets('F1 亮度：显示百分比 + 竖向轨道 + 语义', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const PlayerLevelSlider(
            kind: PlayerLevelKind.brightness,
            value: 0.42,
          ),
        ),
      );
      expect(find.text('42%'), findsOneWidget);
      expect(find.bySemanticsLabel('屏幕亮度 42%'), findsOneWidget);
      final PlayerLevelSliderPainter p = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((CustomPaint c) => c.painter)
          .whereType<PlayerLevelSliderPainter>()
          .first;
      expect(p.value, closeTo(0.42, 0.001));
      final Size s = tester.getSize(
        find.byWidgetPredicate(
          (Widget w) =>
              w is CustomPaint && w.painter is PlayerLevelSliderPainter,
        ),
      );
      expect(s.height, greaterThan(s.width), reason: '竖向 Slider');
      expect(s.height, PlayerHudTokens.levelSliderHeight);
    });

    testWidgets('F2 音量：图标随数值变化，0 用静音图标', (WidgetTester tester) async {
      expect(
        PlayerLevelSlider.iconFor(PlayerLevelKind.volume, 0),
        Icons.volume_off_rounded,
      );
      expect(
        PlayerLevelSlider.iconFor(PlayerLevelKind.volume, 0.3),
        Icons.volume_down_rounded,
      );
      expect(
        PlayerLevelSlider.iconFor(PlayerLevelKind.volume, 0.8),
        Icons.volume_up_rounded,
      );
      await tester.pumpWidget(
        _host(const PlayerLevelSlider(kind: PlayerLevelKind.volume, value: 0)),
      );
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('F3 材质走 PlayerHudSurface（跟随全局玻璃设置）', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const PlayerLevelSlider(kind: PlayerLevelKind.brightness, value: 0.5),
          glass: false,
        ),
      );
      expect(find.byType(PlayerHudSurface), findsOneWidget);
      expect(find.byType(LiquidGlass), findsNothing);
      await tester.pumpWidget(
        _host(
          const PlayerLevelSlider(kind: PlayerLevelKind.brightness, value: 0.5),
          glass: true,
        ),
      );
      expect(find.byType(LiquidGlass), findsOneWidget);
    });
  });

  group('G 手势仲裁（PlayerGestureLayer）', () {
    testWidgets('G1 竖滑一开始就交给调用方侧别判定并给出宽度', (WidgetTester tester) async {
      final List<String> log = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: PlayerGestureLayer(
                  child: const SizedBox.expand(),
                  onTap: () {},
                  onDoubleTap: () {},
                  onLongPressStart: () {},
                  onLongPressEnd: () {},
                  onHorizontalDragUpdate: (_) {},
                  onHorizontalDragEnd: () {},
                  onVerticalDragUpdate: (DragUpdateDetails d) =>
                      log.add('u:${d.primaryDelta!.round()}'),
                  onVerticalDragEnd: () => log.add('end'),
                  onVerticalDragStart: (DragStartDetails d, double w) =>
                      log.add('s:${d.localPosition.dx.round()}:${w.round()}'),
                  onHorizontalDragStart: () => log.add('hs'),
                ),
              ),
            ),
          ),
        ),
      );

      final TestGesture left = await tester.startGesture(const Offset(60, 150));
      await left.moveBy(const Offset(0, -30));
      await tester.pump();
      await left.moveBy(const Offset(0, -10));
      await tester.pump();
      await left.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(log.first, 's:60:400');
      expect(log.any((String s) => s.startsWith('u:')), isTrue);
      expect(log.contains('end'), isTrue);

      log.clear();
      final TestGesture right = await tester.startGesture(
        const Offset(340, 150),
      );
      await right.moveBy(const Offset(0, -20));
      await tester.pump();
      await right.moveBy(const Offset(0, -10));
      await tester.pump();
      await right.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(log.first, 's:340:400');
    });

    testWidgets('G2 横滑走自己的 start 回调，不与竖滑混用', (WidgetTester tester) async {
      final List<String> log = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 300,
                child: PlayerGestureLayer(
                  child: const SizedBox.expand(),
                  onTap: () {},
                  onDoubleTap: () {},
                  onLongPressStart: () {},
                  onLongPressEnd: () {},
                  onHorizontalDragStart: () => log.add('hs'),
                  onHorizontalDragUpdate: (_) {},
                  onHorizontalDragEnd: () => log.add('he'),
                  onVerticalDragUpdate: (_) {},
                  onVerticalDragEnd: () {},
                  onVerticalDragStart: (_, __) => log.add('vs'),
                ),
              ),
            ),
          ),
        ),
      );
      final TestGesture g = await tester.startGesture(const Offset(200, 150));
      await g.moveBy(const Offset(80, 0));
      await tester.pump();
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(log, <String>['hs', 'he']);
    });

    test('G3 舞台以 drag start 的侧别锁定整次手势（不在 update 里重判）', () {
      final String stage = _src('lib/ui/player/widgets/player_stage.dart');
      final int start = stage.indexOf('onVerticalDragStart:');
      final int end = stage.indexOf('onVerticalDragCancel:', start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final String block = stage.substring(start, end);
      expect(block.contains('details.localPosition.dx < width / 2'), isTrue);
      expect(
        block.contains('final bool isLeft =\n'),
        isFalse,
        reason: 'update 阶段不应再从位置重判侧别',
      );
      expect(block.contains('onVerticalDragStart:'), isTrue);
      expect(block.contains('_screenBrightness'), isTrue);
      expect(block.contains('ScreenBrightness.set('), isTrue);
      // R7：音量手势走真实系统音量（SystemVolumeController），不再改播放器增益。
      expect(block.contains('_systemVolume?.set('), isTrue);
      expect(
        block.contains('_facade.setVolume('),
        isFalse,
        reason: '竖滑音量不得再写播放器增益',
      );
      // 侧别判定只在 begin 时发生一次，独立状态机守护同一条规则。
      final String gesture = _src(
        'lib/ui/player/controller/player_level_gesture.dart',
      );
      expect(gesture.contains('dx < width / 2'), isTrue);
    });

    testWidgets('G4 舞台层序：视频手势层在上，竖滑到达视频 / 点击兜底在下', (WidgetTester tester) async {
      final List<String> log = <String>[];
      final ValueNotifier<PlayerSnapshot> snapshot =
          ValueNotifier<PlayerSnapshot>(
            const PlayerSnapshot(
              isInitialized: true,
              isPlaying: true,
              position: Duration(seconds: 38),
              duration: Duration(minutes: 92, seconds: 28),
              aspectRatio: 16 / 9,
            ),
          );
      addTearDown(snapshot.dispose);
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 300,
            child: RefPlayerStage(
              mode: RefStageMode.full,
              video: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => log.add('video-tap'),
                onVerticalDragStart: (_) => log.add('video-vstart'),
                onVerticalDragUpdate: (_) => log.add('video-vdrag'),
                child: const SizedBox.expand(),
              ),
              mirror: const SizedBox.expand(),
              snapshot: snapshot,
              palette: ValueNotifier<PlayerPalette>(PlayerPalette.fallback),
              controlsVisible: false,
              locked: false,
              title: '测试片',
              episodeLabel: '第 1 集',
              onBack: () {},
              onPlayPause: () {},
              onSeekBy: (_) {},
              onSeek: (_) {},
              onToggleLock: () {},
              onSubtitle: () {},
              onAudio: () {},
              onSettings: () {},
              onAspect: () {},
              onEpisodes: () {},
              aspectLabel: '自适应',
              onTapSurface: () => log.add('surface'),
            ),
          ),
        ),
      );

      final TestGesture g = await tester.startGesture(const Offset(200, 150));
      await g.moveBy(const Offset(0, -40));
      await tester.pump();
      await g.moveBy(const Offset(0, -20));
      await tester.pump();
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(log, contains('video-vstart'));
      expect(log, contains('video-vdrag'));
      expect(log, isNot(contains('surface')));

      log.clear();
      await tester.tapAt(const Offset(200, 150));
      await tester.pump(const Duration(milliseconds: 300));
      expect(log, contains('video-tap'));
    });
  });

  group('H 按压反馈与 Reduce Motion', () {
    test('H1 所有按钮统一走 _PressScale + ExpressiveHaptics，不各自实现震动', () {
      final String buttons = _src(
        'lib/ui/player/stage_v2/ref_hud_buttons.dart',
      );
      expect(buttons.contains('class _PressScale'), isTrue);
      expect(buttons.contains('ExpressiveHaptics.play('), isTrue);
      expect(
        RegExp(r'HapticFeedback\.').allMatches(buttons).isEmpty,
        isTrue,
        reason: '不得绕过 ExpressiveHaptics 直接调系统触觉',
      );
      expect(buttons.contains('reduceMotionOf(context)'), isTrue);
    });

    testWidgets('H2 Reduce Motion 下按压不再缩放但点击仍生效', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _host(
          PlayerLockCapsule(locked: false, onTap: () => taps++),
          disableAnimations: true,
        ),
      );
      final AnimatedScale scale = tester.widget<AnimatedScale>(
        find.byType(AnimatedScale).first,
      );
      expect(scale.duration, Duration.zero);
      await tester.tap(find.byType(PlayerLockCapsule));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('H3 按下时形变与热区分离：外层尺寸不随缩放改变', (WidgetTester tester) async {
      await tester.pumpWidget(_host(PlayerEpisodesCapsule(onTap: () {})));
      final Size before = tester.getSize(find.byType(PlayerEpisodesCapsule));
      final TestGesture g = await tester.startGesture(
        tester.getCenter(find.byType(PlayerEpisodesCapsule)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      final Size during = tester.getSize(find.byType(PlayerEpisodesCapsule));
      expect(during.width, before.width);
      expect(during.height, before.height);
      await g.up();
      await tester.pump();
    });
  });

  group('I 源码守卫（R4 底线）', () {
    test('I1 中央控制组不再用媒体色画实底', () {
      final String buttons = _src(
        'lib/ui/player/stage_v2/ref_hud_buttons.dart',
      );
      expect(buttons.contains('heroFill(scheme, glass: glass)'), isTrue);
      expect(buttons.contains('heroFilmAlpha = 0.12'), isTrue);
      expect(buttons.contains('heroForeground(scheme, glass: glass)'), isTrue);
    });

    test('I2 舞台把比例状态与选集回调真接到了 HUD', () {
      final String stage = _src('lib/ui/player/stage_v2/ref_player_stage.dart');
      expect(stage.contains('aspectPending: aspectPending'), isTrue);
      expect(stage.contains('onEpisodes:'), isTrue);
      expect(stage.contains('PlayerEpisodesCapsule('), isTrue);
    });

    test('I3 播放页把 onEpisodes 接到真实选集面板', () {
      final String stage = _src('lib/ui/player/widgets/player_stage.dart');
      expect(stage.contains('onEpisodes:'), isTrue);
      expect(stage.contains('_openLibrary()'), isTrue);
    });

    test('I4 亮度桥存在且注册在 documents.attach 之后', () {
      final String bridge = _src(
        'android/app/src/main/kotlin/com/m3catvod/ScreenBrightnessBridge.kt',
      );
      expect(bridge.contains('mazha/screen_brightness'), isTrue);
      expect(bridge.contains('screenBrightness'), isTrue);
      final String main = _src(
        'android/app/src/main/kotlin/com/m3catvod/MainActivity.kt',
      );
      final int docs = main.indexOf('documents.attach(');
      final int reg = main.indexOf('ScreenBrightnessBridge(');
      expect(docs, greaterThan(0));
      expect(reg, greaterThan(docs));
    });
  });
}
