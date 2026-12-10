// P5-3-2：播放页选集面板（PlayerEpisodesPanelBody / showPlayerEpisodesPanel）。
//
// 覆盖任务书第五节的 15 条：初始当前集 / selected 语义 / 正在播放播报 / 切集成功 /
// 切集失败 / 加载中 / 快速连续切集 / 空集数 / 长列表滚动 / 线路（季）切换 /
// Sheet 拖动关闭 / 触觉 / 深浅色 / Reduced Motion / P9 回归守卫。
//
// 三条真实状态必须由外部（播放链路）注入，面板自己不许猜：
// currentEpisodeId（已确认在播）、pendingEpisodeId（正在加载）、failedEpisodeId（切失败）。
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/player/panels/player_episodes_panel.dart';
import 'package:m3_catvod/ui/player/player_watch_status.dart';
import 'package:material_ui/material_ui.dart';

import 'support/source_guard.dart';

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

/// 造一条线路：集数名字用 `1..count`，url 用 `flag-集号`（面板按 url 精确匹配当前集）。
EpisodeGroup _line(String flag, {String? label, int count = 6}) {
  return EpisodeGroup(
    flag: flag,
    label: label ?? flag,
    episodes: <Episode>[
      for (int i = 1; i <= count; i++) Episode(name: '$i', url: '$flag-$i'),
    ],
  );
}

Widget _app(Widget child, {bool dark = false, bool reduce = false}) {
  final ThemeData theme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFB3261E),
      brightness: dark ? Brightness.dark : Brightness.light,
    ),
  );
  return MaterialApp(
    theme: theme,
    builder: (BuildContext context, Widget? inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: inner!,
    ),
    home: Scaffold(
      body: SizedBox(height: 460, child: child),
    ),
  );
}

Future<void> _settle(WidgetTester tester, {int frames = 16}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 逐帧推进直到 [finder] 消失：面板退场是弹簧动画，固定帧数不够稳。
Future<void> _waitGone(WidgetTester tester, Finder finder, {int frames = 150}) async {
  for (int i = 0; i < frames; i++) {
    if (finder.evaluate().isEmpty) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 面板宿主：点按钮才打开真实 Sheet（拖动/关闭/触觉都走 P4-2 的 route）。
class _Host extends StatelessWidget {
  const _Host({
    required this.groups,
    required this.currentFlag,
    required this.currentEpisodeId,
    this.onSelect,
  });

  final List<EpisodeGroup> groups;
  final String currentFlag;
  final String currentEpisodeId;
  final void Function(String flag, Episode episode)? onSelect;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: () => showPlayerEpisodesPanel(
          context: context,
          groups: groups,
          currentFlag: currentFlag,
          currentEpisodeId: currentEpisodeId,
          onSelect: onSelect,
        ),
        child: const Text('open'),
      ),
    );
  }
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

  // ------------------------------------------------------- 1. 初始状态

  group('初始状态', () {
    testWidgets('只渲染当前线路的集数，当前集标成正在播放', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 5), _line('L2', count: 3)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-3',
            onSelect: (_, _) {},
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('1'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('选集 · 5 集'), findsOneWidget, reason: '小节标题要报出真实集数');
      // 当前集：播放图标只有一枚
      expect(
        find.descendant(
          of: find.byType(PlayerEpisodesPanelBody),
          matching: find.byIcon(Icons.play_arrow_rounded),
        ),
        findsOneWidget,
      );
      // 三条线路 chip 里只有当前线路是选中的
      expect(find.text('L1'), findsOneWidget);
      expect(find.text('L2'), findsOneWidget);
    });

    testWidgets('selected 语义只落在当前集，播报里带「正在播放」', (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 4)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-2',
            onSelect: (_, _) {},
          ),
        ),
      );
      await _settle(tester);

      expect(find.bySemanticsLabel(RegExp('2，正在播放')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('1，正在播放')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('3，正在播放')), findsNothing);

      final SemanticsNode current = tester.getSemantics(find.text('2'));
      // flagsCollection 的 Tristate 在测试里不便于断言，仍用已弃用的 hasFlag（等价语义）。
      // ignore: deprecated_member_use
      expect(current.hasFlag(SemanticsFlag.isSelected), isTrue);
      final SemanticsNode other = tester.getSemantics(find.text('1'));
      // ignore: deprecated_member_use
      expect(other.hasFlag(SemanticsFlag.isSelected), isFalse);
      handle.dispose();
    });

    testWidgets('观看进度进语义：看到一半与已看完都要播报', (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 3)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            watches: <String, EpisodeWatchInfo>{
              'L1-2': const EpisodeWatchInfo(
                state: EpisodeWatchState.inProgress,
                positionMs: 400,
                durationMs: 1000,
              ),
              'L1-3': const EpisodeWatchInfo(
                state: EpisodeWatchState.watched,
                positionMs: 1000,
                durationMs: 1000,
              ),
            },
            onSelect: (_, _) {},
          ),
        ),
      );
      await _settle(tester);

      expect(find.bySemanticsLabel(RegExp('2，已看到 40%')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('3，已看完')), findsOneWidget);
      handle.dispose();
    });
  });

  // ------------------------------------------------------- 2. 三种状态

  group('正在播放 / 加载中 / 切换失败', () {
    testWidgets('加载中的目标集：转圈 + 不可点 + 播报「正在加载」', (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 4)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            pendingEpisodeId: 'L1-4',
            onSelect: (String flag, Episode ep) => picked.add(ep.url),
          ),
        ),
      );
      await _settle(tester);

      expect(
        find.descendant(
          of: find.byType(PlayerEpisodesPanelBody),
          matching: find.byType(ExpressiveLoadingIndicator),
        ),
        findsOneWidget,
        reason: '加载中必须有真实进度指示，不能只换颜色',
      );
      expect(find.bySemanticsLabel(RegExp('4，正在加载')), findsOneWidget);

      await tester.tap(find.text('4'));
      await _settle(tester);
      expect(picked, isEmpty, reason: '正在加载的那一集不能重复点');
      handle.dispose();
    });

    testWidgets('切集失败：播报「切换失败」，且不会被当成正在播放', (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 3)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            failedEpisodeId: 'L1-3',
            switchError: '线路超时',
            onSelect: (_, _) {},
          ),
        ),
      );
      await _settle(tester);

      expect(find.bySemanticsLabel(RegExp('3，切换失败')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('3，正在播放')), findsNothing);
      // ignore: deprecated_member_use
      expect(tester.getSemantics(find.text('3')).hasFlag(SemanticsFlag.isSelected), isFalse);
      expect(find.textContaining('线路超时'), findsOneWidget, reason: '失败原因要落到面板上');
      expect(
        find.descendant(
          of: find.byType(PlayerEpisodesPanelBody),
          matching: find.byIcon(Icons.play_arrow_rounded),
        ),
        findsOneWidget,
        reason: '正在播放的仍然只有第 1 集',
      );
      handle.dispose();
    });

    testWidgets('当前集点击无效（不重复发起同一个任务）', (WidgetTester tester) async {
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 3)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-2',
            onSelect: (String flag, Episode ep) => picked.add(ep.url),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('2'));
      await _settle(tester);
      expect(picked, isEmpty);
    });
  });

  // ------------------------------------------------------- 3. 真实点击链路

  group('点击选集', () {
    testWidgets('点普通集：回调真实集数与线路，随后面板关闭', (WidgetTester tester) async {
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _app(
          _Host(
            groups: <EpisodeGroup>[_line('L1', count: 5)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (String flag, Episode ep) => picked.add('$flag|${ep.url}'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(find.text('选集 · 5 集'), findsOneWidget);

      await tester.tap(find.text('4'));
      await _waitGone(tester, find.text('选集 · 5 集'));

      expect(picked, <String>['L1|L1-4']);
      expect(find.text('选集 · 5 集'), findsNothing, reason: '选择即执行并关闭，不留第二个关闭入口');
    });

    testWidgets('快速连续点三集：三次回调按顺序到达，不抛异常', (WidgetTester tester) async {
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 8)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (String flag, Episode ep) => picked.add(ep.url),
          ),
        ),
      );
      await _settle(tester);
      for (final String label in <String>['3', '5', '7']) {
        await tester.tap(find.text(label));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await _settle(tester);
      expect(picked, <String>['L1-3', 'L1-5', 'L1-7']);
      expect(tester.takeException(), isNull);
    });
  });

  // ------------------------------------------------------- 4. 线路与长列表

  group('线路切换与长列表', () {
    testWidgets('切到第二条线路：列的是新线路自己的集数，回调带新 flag', (WidgetTester tester) async {
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[
              _line('L1', label: '主线', count: 5),
              _line('L2', label: '备用线', count: 3),
            ],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-2',
            onSelect: (String flag, Episode ep) => picked.add('$flag|${ep.url}'),
          ),
        ),
      );
      await _settle(tester);
      expect(find.text('选集 · 5 集'), findsOneWidget);

      await tester.tap(find.text('备用线'));
      await _settle(tester);
      expect(find.text('选集 · 3 集'), findsOneWidget, reason: '换线后集数跟着换');
      expect(find.text('4'), findsNothing, reason: '不能把旧线路的集数留在网格里');
      expect(
        find.byIcon(Icons.play_arrow_rounded),
        findsNothing,
        reason: '新线路上还没有确认在播的集，不许凭空高亮',
      );

      await tester.tap(find.text('2'));
      await _settle(tester);
      expect(picked, <String>['L2|L2-2']);
    });

    testWidgets('长列表可滚动到最后一集并点中', (WidgetTester tester) async {
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 60)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (String flag, Episode ep) => picked.add(ep.url),
          ),
        ),
      );
      await _settle(tester);
      await tester.scrollUntilVisible(find.text('60'), 220, scrollable: find.byType(Scrollable).last);
      await _settle(tester);
      await tester.tap(find.text('60'));
      await _settle(tester);
      expect(picked, <String>['L1-60']);
    });
  });

  // ------------------------------------------------------- 5. 空数据与关闭

  group('空数据与面板关闭', () {
    testWidgets('没有任何线路时不打开面板', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          const _Host(
            groups: <EpisodeGroup>[],
            currentFlag: 'L1',
            currentEpisodeId: '',
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(find.text('选集 · 0 集'), findsNothing);
      expect(find.byType(PlayerEpisodesPanelBody), findsNothing);
    });

    testWidgets('拖动抓手过半即关闭面板', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          _Host(
            groups: <EpisodeGroup>[_line('L1', count: 4)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (_, _) {},
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(find.byType(PlayerEpisodesPanelBody), findsOneWidget);

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.byType(MazhaSheetDragHandle)));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(0, 320));
      await tester.pump(const Duration(milliseconds: 32));
      await gesture.up();
      await _waitGone(tester, find.byType(PlayerEpisodesPanelBody));
      expect(find.byType(PlayerEpisodesPanelBody), findsNothing, reason: '拖过一半要关掉');
    });
  });

  // ------------------------------------------------------- 6. 触觉

  group('触觉语义', () {
    testWidgets('点线路 chip 发 toggle，点集数发 press，各一次', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[
              _line('L1', label: '主线', count: 4),
              _line('L2', label: '备用', count: 4),
            ],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (_, _) {},
          ),
        ),
      );
      await _settle(tester);
      haptics.clear();

      await tester.tap(find.text('备用'));
      await _settle(tester);
      expect(haptics, <String>['toggle'], reason: '线路选择是切换语义，且只发一次');

      haptics.clear();
      await tester.tap(find.text('3'));
      await _settle(tester);
      expect(haptics, <String>['press'], reason: '集数是普通点击');
    });

    testWidgets('正在播放与正在加载的瓦片不发触觉', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 4)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            pendingEpisodeId: 'L1-4',
            onSelect: (_, _) {},
          ),
        ),
      );
      await _settle(tester);
      haptics.clear();
      await tester.tap(find.text('1'));
      await tester.pump(const Duration(milliseconds: 8));
      await tester.tap(find.text('4'));
      await _settle(tester);
      expect(haptics, isEmpty, reason: '不可点的瓦片不该有按压反馈');
    });
  });

  // ------------------------------------------------------- 7. 主题与减动效

  group('深浅色与 Reduced Motion', () {
    testWidgets('深色下当前集用 primary 反色，文字仍可读', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          PlayerEpisodesPanelBody(
            groups: <EpisodeGroup>[_line('L1', count: 3)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (_, _) {},
          ),
          dark: true,
        ),
      );
      await _settle(tester);
      final ThemeData theme = Theme.of(tester.element(find.text('1')));
      final Text label = tester.widget<Text>(find.text('1'));
      expect(label.style?.color, theme.colorScheme.onPrimary);
      expect(find.text('选集 · 3 集'), findsOneWidget);
    });

    testWidgets('Reduced Motion 下打开与关闭都正常，不抛异常', (WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          _Host(
            groups: <EpisodeGroup>[_line('L1', count: 3)],
            currentFlag: 'L1',
            currentEpisodeId: 'L1-1',
            onSelect: (_, _) {},
          ),
          reduce: true,
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(find.byType(PlayerEpisodesPanelBody), findsOneWidget);
      await tester.tap(find.text('3'));
      await _waitGone(tester, find.byType(PlayerEpisodesPanelBody));
      expect(find.byType(PlayerEpisodesPanelBody), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // ------------------------------------------------------- 8. 源码守卫

  group('P9 回归守卫', () {
    test('旧选集面板文件已删除，且没有第二套选集面板', () {
      expect(File('lib/ui/player/panels/player_episodes_sheet.dart').existsSync(), isFalse);

      final GuardSources sources = GuardSources.load(dartRoots: const <String>['lib']);
      final List<DartCodeView> panels = sources.dart
          .where((DartCodeView v) => v.path.startsWith('lib/ui/player/panels/'))
          .toList();
      expect(panels, isNotEmpty);

      for (final DartCodeView view in panels) {
        expect(
          view.calls('DraggableScrollableSheet'),
          isEmpty,
          reason: '${view.path} 又自己写了一套可拖面板，抢 MazhaSheetRoute 的职责',
        );
        expect(
          view.importLines('expressive_sheets.dart'),
          isEmpty,
          reason: '${view.path} 绕开了 P4-2 的统一弹层',
        );
        expect(
          view.rawMatches(RegExp(r'BorderRadius\.vertical\s*\(\s*top')),
          isEmpty,
          reason: '${view.path} 又画了一层顶部圆角 → 双圆角',
        );
      }

      int definitions = 0;
      for (final DartCodeView view in sources.dart) {
        definitions += view.definitions('PlayerEpisodesPanelBody').length;
        expect(
          view.calls('showPlayerEpisodesSheet'),
          isEmpty,
          reason: '${view.path} 还在调用已删除的旧面板',
        );
      }
      expect(definitions, 1, reason: '选集面板只能有一个定义');
    });

    test('播放页两处入口都走统一面板，且传入真实三态', () {
      final GuardSources sources = GuardSources.load(dartRoots: const <String>['lib']);
      final DartCodeView stage = sources.viewOf('lib/ui/player/widgets/player_stage.dart')!;
      expect(stage.calls('showPlayerEpisodesPanel'), isNotEmpty);
      for (final String arg in <String>[
        'widget.confirmedEpisodeId',
        'widget.pendingEpisodeId',
        'widget.failedEpisodeId',
        'widget.episodeSwitchError',
      ]) {
        expect(
          stage.text.contains(arg),
          isTrue,
          reason: '播放层必须把 $arg 传给面板，否则面板只能靠猜',
        );
      }

      final DartCodeView view = sources.viewOf('lib/ui/player/player_view.dart')!;
      expect(view.calls('showPlayerEpisodesPanel'), isNotEmpty);
      expect(
        view.text.contains('_confirmedEpisodeUrl'),
        isTrue,
        reason: '「在播」必须由播放器就绪回调置位',
      );
      expect(
        view.text.contains('_markEpisodeSwitchFailed'),
        isTrue,
        reason: '失败必须回写真实原因',
      );
    });
  });
}
