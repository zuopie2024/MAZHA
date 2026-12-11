import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';

import 'support/dart_source.dart';

/// P5-3-1：播放器六类面板的统一容器。
///
/// 这里要证明的不是「长得像面板」，而是六类面板共用的**行为契约**：
/// 只有一根抓手、一条 P4-2 弹簧路由、一套触觉语义、一个关闭出口。
void main() {
  final List<String> haptics = <String>[];

  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('m3catvod/haptics'), (
          MethodCall call,
        ) async {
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
            haptics.add('${call.arguments['level']}');
          }
          return null;
        });
    ExpressiveHaptics.resetForTest();
    ExpressiveHaptics.configure(
      platform: MethodChannelHapticsPlatform(),
      clock: () => TestWidgetsFlutterBinding.instance.clock.now(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('m3catvod/haptics'), null);
    ExpressiveHaptics.resetForTest();
  });

  testWidgets('打开面板：标题、摘要与骨架都到位，抓手只有一个', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => unawaited(
                showPlayerPanel<void>(
                  context: context,
                  title: '更多设置',
                  summary: '低频功能都收在这里',
                  child: Column(
                    children: <Widget>[
                      PlayerPanelSection('播放'),
                      PlayerPanelRow(label: '选集', onTap: () {}),
                      PlayerPanelRow(label: '画面比例', onTap: () {}, trailing: '16:9'),
                    ],
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await _settle(tester);

    expect(find.text('更多设置'), findsOneWidget);
    expect(find.text('低频功能都收在这里'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
    expect(find.text('选集'), findsOneWidget);
    expect(find.text('16:9'), findsOneWidget);
    // 整条路由只允许一根抓手（P4-2 的 MazhaSheetDragHandle）与一层表面。
    expect(find.byType(MazhaSheetDragHandle), findsOneWidget);
    expect(find.byType(MazhaSheetSurface), findsOneWidget);
  });

  testWidgets('关闭键：点击后路由结束，返回值是 null', (WidgetTester tester) async {
    bool? result;
    bool done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => unawaited(
                showPlayerPanel<bool>(
                  context: context,
                  title: '音轨',
                  child: PlayerPanelRow(label: '中文 2.0', onTap: () {}),
                ).then((bool? value) {
                  result = value;
                  done = true;
                }),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await _settle(tester);
    expect(find.text('音轨'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await _settle(tester);

    expect(done, isTrue);
    expect(result, isNull);
    expect(find.text('中文 2.0'), findsNothing);
  });

  testWidgets('系统返回：与关闭键同一条出口', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => unawaited(
                showPlayerPanel<void>(
                  context: context,
                  title: '字幕',
                  child: PlayerPanelRow(label: '中文', onTap: () {}),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await _settle(tester);
    expect(find.text('字幕'), findsOneWidget);

    final NavigatorState navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.maybePop();
    await _settle(tester);

    expect(find.text('字幕'), findsNothing);
  });

  testWidgets('dismissible:false：下滑不关、遮罩不关，返回键与关闭键仍是同一出口', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => unawaited(
                showPlayerPanel<void>(
                  context: context,
                  title: '清晰度',
                  dismissible: false,
                  child: PlayerPanelRow(label: '自动', onTap: () {}),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await _settle(tester);

    // 抓手仍然在（几何一致），但这条路由不可拖动关闭。
    await tester.drag(find.byType(MazhaSheetDragHandle), const Offset(0, 260));
    await _settle(tester);
    expect(find.text('清晰度'), findsOneWidget, reason: '不可滑动关闭的面板不该被下滑带走');

    await tester.tap(find.byIcon(Icons.close_rounded));
    await _settle(tester);
    expect(find.text('清晰度'), findsNothing);
  });

  testWidgets('行语义：选中播报 selected，禁用播报不可用且点不动', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              PlayerPanelRow(label: '国语', detail: 'AAC 2.0', selected: true, onTap: () => taps++),
              PlayerPanelRow(label: '粤语', detail: 'AAC 2.0', onTap: () => taps++),
              PlayerPanelRow(
                label: '5.1 环绕',
                enabled: false,
                disabledReason: '这条线路没有环绕音轨',
                onTap: () => taps++,
              ),
            ],
          ),
        ),
      ),
    );

    final SemanticsHandle handle = tester.ensureSemantics();

    final SemanticsNode selected = tester.getSemantics(find.bySemanticsLabel(RegExp('国语')));
    expect(selected.hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(selected.hasFlag(SemanticsFlag.isButton), isTrue);

    final SemanticsNode plain = tester.getSemantics(find.bySemanticsLabel(RegExp('粤语')));
    expect(plain.hasFlag(SemanticsFlag.isSelected), isFalse);

    final SemanticsNode off = tester.getSemantics(
      find.bySemanticsLabel(RegExp('这条线路没有环绕音轨')),
    );
    expect(off.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(off.hasFlag(SemanticsFlag.isButton), isFalse);

    await tester.tap(find.text('国语'));
    await tester.tap(find.text('粤语'));
    await tester.pump();
    expect(taps, 2);

    await tester.tap(find.text('5.1 环绕'));
    await tester.pump();
    expect(taps, 2, reason: '禁用行不响应点击');

    handle.dispose();
  });

  testWidgets('触觉语义：只有真正可点的行发声，选中走 selection、动作走 press', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              PlayerPanelRow(label: '国语', onTap: () {}),
              PlayerPanelRow(
                label: '英文',
                hapticLevel: ExpressiveHapticLevel.press,
                onTap: () {},
              ),
              PlayerPanelRow(label: '禁用项', enabled: false, onTap: () {}),
              PlayerPanelRow(label: '忙碌项', busy: true, onTap: () {}),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('国语'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(haptics, <String>['selection']);

    await tester.tap(find.text('英文'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(haptics, <String>['selection', 'press']);

    await tester.tap(find.text('禁用项'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.text('忙碌项'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 60));
    expect(haptics.length, 2, reason: '禁用与忙碌都不发触觉');
  });

  testWidgets('长内容：滚动发生在主体里，抓手仍在且面板不溢出', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => unawaited(
                showPlayerPanel<void>(
                  context: context,
                  title: '选集',
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < 30; i++)
                        PlayerPanelRow(label: '第 ${i + 1} 集', onTap: () {}),
                    ],
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(MazhaSheetDragHandle), findsOneWidget);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    final ScrollableState scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, greaterThan(0), reason: '主体确实滚动了');
    expect(find.byType(MazhaSheetDragHandle), findsOneWidget, reason: '滚动不影响抓手');
  });

  testWidgets('Reduced Motion：开与关依然可用，不靠动画表达状态', (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => unawaited(
                showPlayerPanel<void>(
                  context: context,
                  title: 'HDR',
                  child: const PlayerPanelNote('底层没有 HDR 能力接口'),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('HDR'), findsOneWidget);
    expect(find.text('底层没有 HDR 能力接口'), findsOneWidget);

    // Reduced Motion 下状态切换不依赖补间：返回后有限帧内必须收干净。
    tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await _settle(tester, frames: 60);
    expect(find.text('底层没有 HDR 能力接口'), findsNothing);
  });

  test('配色：面板各前景色对底色对比度 ≥ 4.5:1', () {
    const Color surface = PlayerPanelPalette.surface;
    final Map<String, Color> colors = <String, Color>{
      'title': PlayerPanelPalette.title,
      'label': PlayerPanelPalette.label,
      'detail': PlayerPanelPalette.detail,
      'section': PlayerPanelPalette.section,
      'accent': PlayerPanelPalette.accent,
    };
    colors.forEach((String name, Color color) {
      final double ratio = _contrast(color, surface);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: '$name 对面板底色的对比度只有 $ratio');
    });
    final Color row = _composite(PlayerPanelPalette.rowSurface, surface);
    expect(
      _contrast(PlayerPanelPalette.label, row),
      greaterThanOrEqualTo(4.5),
      reason: '行底色不能把正文压到不可读',
    );
  });

  group('源码守卫', () {
    late List<DartCodeView> lib;

    setUpAll(() {
      lib = <DartCodeView>[];
      for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) {
          continue;
        }
        final String rel = entity.path.replaceAll('\\', '/');
        lib.add(DartCodeView.parse(rel, entity.readAsStringSync()));
      }
      expect(lib.length, greaterThan(200), reason: '扫描面太小说明路径写错了');
    });

    test('容器入口只有一处定义，调用方只有播放器自己的面板', () {
      final List<String> references = <String>[];
      for (final DartCodeView view in lib) {
        if (view.identifiers('showPlayerPanel').isNotEmpty) {
          references.add(view.path);
        }
      }
      references.sort();
      // P5-3-2：`player_episodes_panel.dart` 是播放器自己的第二个面板入口，
      // 它和舞台一样属"播放器内部"，不是页面级调用方。
      // P5-3-3：音轨 / 字幕两个面板同理，也是播放器内部入口。
      // P5-3-4：清晰度面板同理。
      // P5-3-4-α-UI：画面比例面板同理（右上角入口的唯一表面）。
      expect(references, <String>[
        'lib/ui/player/panels/player_aspect_panel.dart',
        'lib/ui/player/panels/player_audio_panel.dart',
        'lib/ui/player/panels/player_episodes_panel.dart',
        'lib/ui/player/panels/player_panel.dart',
        'lib/ui/player/panels/player_quality_panel.dart',
        'lib/ui/player/panels/player_subtitle_panel.dart',
        'lib/ui/player/widgets/player_stage.dart',
      ]);
      final DartCodeView definition = lib.firstWhere(
        (DartCodeView v) => v.path == 'lib/ui/player/panels/player_panel.dart',
      );
      expect(definition.calls('showPlayerPanel').length, 1, reason: '入口函数只能定义一次');
    });

    test('面板容器不直接用 Material 色板', () {
      final DartCodeView view = lib.firstWhere(
        (DartCodeView v) => v.path == 'lib/ui/player/panels/player_panel.dart',
      );
      expect(view.text.contains('Colors.'), isFalse, reason: '面板配色必须走 PlayerPanelPalette');
    });

    test('lib 的 panels 目录里不得再出现第二套 sheet 或页面路由', () {
      final List<String> offenders = <String>[];
      for (final DartCodeView view in lib) {
        if (!view.path.startsWith('lib/ui/player/panels/')) {
          continue;
        }
        for (final String id in <String>[
          'showModalBottomSheet',
          'ApplicationSidePanel',
          'MaterialPageRoute',
        ]) {
          if (view.calls(id).isNotEmpty) {
            offenders.add('${view.path} → $id');
          }
        }
      }
      expect(offenders, isEmpty, reason: '这些位置绕过了统一面板入口：$offenders');
    });

    test('面板容器只借用 P4-2 路由，不自带弹簧', () {
      final DartCodeView view = lib.firstWhere(
        (DartCodeView v) => v.path == 'lib/ui/player/panels/player_panel.dart',
      );
      expect(view.calls('showMazhaSheet').isNotEmpty, isTrue);
      expect(view.calls('MazhaSheetSurface').isNotEmpty, isTrue);
      expect(view.calls('SpringSimulation').isEmpty, isTrue, reason: '弹簧只能来自 P4-2 路由');
      expect(view.calls('ExpressiveSpringProfile').isEmpty, isTrue);
    });
  });
}

Future<void> _settle(WidgetTester tester, {int frames = 40}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

double _contrast(Color a, Color b) {
  final double la = _luminance(a);
  final double lb = _luminance(b);
  final double hi = math.max(la, lb);
  final double lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

Color _composite(Color fg, Color bg) {
  final double a = fg.a;
  return Color.from(
    alpha: 1,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
}
