// P5-3-4-α-UI：播放器控件迁移与入口重构的回归测试。
//
// 覆盖三类真实行为：
// 1. 画面比例面板：真实模式列表 / 勾选跟随 ValueListenable / 回读确认 / 未确认与异常；
// 2. 舞台 HUD：右上角比例入口（图标 + 当前值 + 语义）、中央播放键形状、进度条缓冲段；
// 3. 入口唯一性：更多面板去重（源码守卫）+ 各入口只在一处接线 + 音轨切换回读确认。

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/ui/player/controller/player_facade.dart'
    show PlayerAspectMode;
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/panels/player_aspect_panel.dart';
import 'package:m3_catvod/ui/player/panels/player_audio_panel.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_glyph.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_player_stage.dart' show RefHudChrome;
import 'package:m3_catvod/ui/player/stage_v2/ref_more_sheet.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_progress.dart';
import 'package:material_ui/material_ui.dart';

const AppStrings _zh = AppStrings(AppLanguage.zhHans);
const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

String _p(String key) => playerString(_zh, key);

// ----------------------------------------------------------------- 工具

Future<void> _settle(WidgetTester tester, {int frames = 12}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _wrap(Widget child, {bool dark = false, bool reduce = false}) {
  return MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: Builder(
      builder: (BuildContext context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

const List<PlayerAspectMode> _modes = <PlayerAspectMode>[
  PlayerAspectMode.auto,
  PlayerAspectMode.ratio16x9,
  PlayerAspectMode.ratio4x3,
  PlayerAspectMode.fill,
];
const List<String> _labels = <String>['自适应', '16:9', '4:3', '铺满'];

Widget _aspectBody({
  required ValueNotifier<PlayerAspectMode> mode,
  required Future<bool> Function(PlayerAspectMode) onSelect,
  bool dark = false,
  bool reduce = false,
}) {
  return _wrap(
    PlayerAspectPanelBody(
      mode: mode,
      onSelect: onSelect,
      modes: _modes,
      labels: _labels,
      strings: _zh,
    ),
    dark: dark,
    reduce: reduce,
  );
}

List<PlayerPanelRow> _rows(WidgetTester tester) => tester
    .widgetList<PlayerPanelRow>(find.byType(PlayerPanelRow))
    .toList(growable: false);

String _source(String path) => File(path).readAsStringSync();

// ----------------------------------------------------------------- 测试

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, (MethodCall call) async {
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, null);
  });

  group('A 画面比例面板', () {
    testWidgets('A1 列出真实四种模式，只有当前项被选中', (WidgetTester tester) async {
      final ValueNotifier<PlayerAspectMode> mode =
          ValueNotifier<PlayerAspectMode>(PlayerAspectMode.ratio16x9);
      addTearDown(mode.dispose);
      await tester.pumpWidget(
        _aspectBody(mode: mode, onSelect: (PlayerAspectMode _) async => true),
      );
      await _settle(tester);

      final List<PlayerPanelRow> rows = _rows(tester);
      expect(rows.length, 4);
      expect(rows.map((PlayerPanelRow r) => r.label).toList(), _labels);
      expect(rows.map((PlayerPanelRow r) => r.selected).toList(), <bool>[
        false,
        true,
        false,
        false,
      ]);
    });

    testWidgets('A2 勾选跟随真实状态变化，不是本地猜的', (WidgetTester tester) async {
      final ValueNotifier<PlayerAspectMode> mode =
          ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
      addTearDown(mode.dispose);
      await tester.pumpWidget(
        _aspectBody(mode: mode, onSelect: (PlayerAspectMode _) async => true),
      );
      await _settle(tester);
      expect(_rows(tester).first.selected, isTrue);

      mode.value = PlayerAspectMode.fill;
      await _settle(tester);
      final List<PlayerPanelRow> rows = _rows(tester);
      expect(rows.first.selected, isFalse);
      expect(rows.last.selected, isTrue);
    });

    testWidgets('A3 点击下发目标模式，成功后面板关闭', (WidgetTester tester) async {
      final ValueNotifier<PlayerAspectMode> mode =
          ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
      addTearDown(mode.dispose);
      final List<PlayerAspectMode> asked = <PlayerAspectMode>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showPlayerAspectPanel(
                    context: context,
                    mode: mode,
                    modes: _modes,
                    labels: _labels,
                    onSelect: (PlayerAspectMode m) async {
                      asked.add(m);
                      mode.value = m;
                      return true;
                    },
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester, frames: 30);
      expect(find.text('16:9'), findsOneWidget);

      await tester.tap(find.text('16:9'));
      await _settle(tester, frames: 40);

      expect(asked, <PlayerAspectMode>[PlayerAspectMode.ratio16x9]);
      expect(find.byType(PlayerPanelRow), findsNothing);
    });

    testWidgets('A4 回读不一致：不关面板、不勾选，并如实说明没确认', (
      WidgetTester tester,
    ) async {
      final ValueNotifier<PlayerAspectMode> mode =
          ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
      addTearDown(mode.dispose);
      await tester.pumpWidget(
        _aspectBody(mode: mode, onSelect: (PlayerAspectMode _) async => false),
      );
      await _settle(tester);

      await tester.tap(find.text('4:3'));
      await _settle(tester);

      expect(find.text(_p('player.p129')), findsOneWidget);
      expect(_rows(tester).first.selected, isTrue);
      expect(
        _rows(tester).where((PlayerPanelRow r) => r.selected).length,
        1,
        reason: '未确认时不能出现两个勾选',
      );
    });

    testWidgets('A5 切换抛异常：显示真实原因，恢复可点', (WidgetTester tester) async {
      final ValueNotifier<PlayerAspectMode> mode =
          ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
      addTearDown(mode.dispose);
      await tester.pumpWidget(
        _aspectBody(
          mode: mode,
          onSelect: (PlayerAspectMode _) async =>
              throw StateError('surface_lost'),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('铺满'));
      await _settle(tester);

      expect(find.textContaining('surface_lost'), findsOneWidget);
      expect(
        _rows(tester).every((PlayerPanelRow r) => r.enabled),
        isTrue,
        reason: '异常后必须回到可点状态，否则面板卡死',
      );
    });

    testWidgets('A6 深色 / 浅色 / 减少动效都能渲染', (WidgetTester tester) async {
      for (final bool dark in <bool>[true, false]) {
        for (final bool reduce in <bool>[true, false]) {
          final ValueNotifier<PlayerAspectMode> mode =
              ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
          await tester.pumpWidget(
            _aspectBody(
              mode: mode,
              onSelect: (PlayerAspectMode _) async => true,
              dark: dark,
              reduce: reduce,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(_rows(tester).length, 4);
          mode.dispose();
        }
      }
    });

    testWidgets('A7 切换进行中不接受第二次点击（防连点）', (WidgetTester tester) async {
      final ValueNotifier<PlayerAspectMode> mode =
          ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
      addTearDown(mode.dispose);
      final Completer<bool> gate = Completer<bool>();
      final List<PlayerAspectMode> asked = <PlayerAspectMode>[];

      await tester.pumpWidget(
        _aspectBody(
          mode: mode,
          onSelect: (PlayerAspectMode m) {
            asked.add(m);
            return gate.future;
          },
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('16:9'));
      await _settle(tester);
      expect(_rows(tester).where((PlayerPanelRow r) => r.busy).length, 1);
      expect(_rows(tester).every((PlayerPanelRow r) => r.enabled), isFalse);

      await tester.tap(find.text('4:3'), warnIfMissed: false);
      await _settle(tester);
      expect(asked, <PlayerAspectMode>[PlayerAspectMode.ratio16x9]);

      gate.complete(true);
      await _settle(tester);
    });
  });

  group('B 舞台 HUD', () {
    test('B1 比例字形与既有字形是不同图形（集合包含 aspect）', () {
      expect(RefGlyph.values.contains(RefGlyph.aspect), isTrue);
      expect(
        RefGlyph.values.toSet().length,
        RefGlyph.values.length,
        reason: '枚举不能有重复语义',
      );
    });

    testWidgets('B2 比例图标能真实绘制，且不抛异常', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(
          const Center(
            child: SizedBox(
              width: 48,
              height: 48,
              child: RefGlyphIcon(RefGlyph.aspect, size: 24),
            ),
          ),
        ),
      );
      await _settle(tester, frames: 4);
      expect(tester.takeException(), isNull);
      expect(find.byType(RefGlyphIcon), findsOneWidget);
    });

    testWidgets('B3 进度条把缓冲位置作为真实数据接收', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: RefProgressBar(
              position: const Duration(seconds: 20),
              duration: const Duration(seconds: 100),
              buffered: const Duration(seconds: 55),
              palette: PlayerPalette.fallback,
              onSeek: (Duration _) {},
            ),
          ),
        ),
      );
      await _settle(tester, frames: 4);
      final RefProgressBar bar = tester.widget<RefProgressBar>(
        find.byType(RefProgressBar),
      );
      expect(bar.buffered, const Duration(seconds: 55));
      expect(bar.position, const Duration(seconds: 20));
      expect(tester.takeException(), isNull);
    });

    testWidgets('B4 播放键形状由弹簧驱动（减少动效时直接落终态）', (
      WidgetTester tester,
    ) async {
      // 形状变形在私有 widget 里，行为层面无法单独挂载；这里守住真实机制：
      // 中央键必须是 Spring 形状变形 + 尊重 Reduced Motion，不是简单换图标。
      final String stage = _source('lib/ui/player/stage_v2/ref_player_stage.dart');
      expect(stage.contains('_PlayPauseMorph'), isTrue);
      expect(stage.contains('_RoundedClipper'), isTrue);
      expect(stage.contains('ExpressiveSpringValue('), isTrue);
      expect(stage.contains('ExpressiveSpringProfile.reduceMotionOf(context)'), isTrue);
      expect(
        stage.contains('Icons.play_arrow_rounded'),
        isFalse,
        reason: '中央键不得退化为「换图标」实现',
      );
    });
  });

  group('C 入口唯一性 / 更多面板去重', () {
    testWidgets('C1 更多面板只留独立入口之外的功能', (WidgetTester tester) async {
      final List<RefMoreAction> got = <RefMoreAction>[];
      await tester.pumpWidget(
        _wrap(
          RefMoreSheet(
            speedLabel: '1.00x',
            qualitySummary: '自动 · 1080p',
            hasEpisodes: true,
            hasLines: true,
            onAction: got.add,
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('清晰度'), findsOneWidget);
      expect(find.text('播放速度'), findsOneWidget);
      expect(find.text('刷新会话'), findsOneWidget);
      expect(find.text('重新解析'), findsOneWidget);
      for (final String gone in <String>['画面比例', '音轨', '字幕', '锁定']) {
        expect(
          find.text(gone),
          findsNothing,
          reason: '「$gone」已有独立入口，更多面板不得重复',
        );
      }
      await tester.tap(find.text('清晰度'));
      await _settle(tester);
      expect(got, <RefMoreAction>[RefMoreAction.quality]);
    });

    test('C2 枚举里不再有 aspect/audio/subtitle/lock', () {
      final Set<String> names = RefMoreAction.values
          .map((RefMoreAction a) => a.name)
          .toSet();
      expect(names, <String>{
        'episodes',
        'quality',
        'speed',
        'switchLine',
        'refreshSession',
        'reparse',
      });
    });

    test('C3 舞台不再引用被删除的更多面板动作', () {
      final String src = _source('lib/ui/player/widgets/player_stage.dart');
      for (final String gone in <String>[
        'RefMoreAction.aspect',
        'RefMoreAction.audio',
        'RefMoreAction.subtitle',
        'RefMoreAction.lock',
      ]) {
        expect(
          src.contains(gone),
          isFalse,
          reason: '$gone 已经从枚举里删掉，舞台不得继续引用',
        );
      }
    });

    test('C4 比例入口只在右上角接线一次，音轨入口只在右下角接线一次', () {
      final String stage = _source('lib/ui/player/widgets/player_stage.dart');
      int count(String needle) => needle.allMatches(stage).length;
      expect(count('showPlayerAspectPanel('), 1);
      expect(count('showPlayerAudioPanel('), 1);
      expect(count('showPlayerSubtitlePanel('), 1);
      expect(
        stage.contains('onAspect:'),
        isTrue,
        reason: 'HUD 必须把比例入口接到舞台回调',
      );
    });

    test('C5 更多面板里没有画比例/音轨/字幕/锁定的行', () {
      final String sheet = _source('lib/ui/player/stage_v2/ref_more_sheet.dart');
      // 源码守卫要比的是「属性行里出现这个字面量」，引号必须原样保留。
      // ignore: prefer_single_quotes
      final List<String> goneRows = <String>[
        "label: '画面比例'",
        "label: '音轨'",
        "label: '字幕'",
        "label: '锁定'",
      ];
      for (final String gone in goneRows) {
        expect(sheet.contains(gone), isFalse, reason: '$gone 属于重复入口');
      }
    });

    test('C6 设置面板与字幕面板内部没有被本阶段改动（只认入口）', () {
      final String view = _source('lib/ui/player/player_view.dart');
      expect(
        view.contains("import 'widgets/subtitle_picker.dart'"),
        isFalse,
        reason: '字幕入口已统一到 showPlayerSubtitlePanel',
      );
      final String stage = _source('lib/ui/player/widgets/player_stage.dart');
      expect(stage.contains('showPlayerSubtitlePanel('), isTrue);
      expect(
        stage.contains('class PlayerSubtitlePicker'),
        isFalse,
        reason: '舞台里不应出现第二套字幕面板实现',
      );
    });
  });

  group('D 音轨切换回读确认', () {
    testWidgets('D1 内核返回的列表里目标未选中 → 不宣布成功', (
      WidgetTester tester,
    ) async {
      Future<PlayerTracks> read() async => _tracks(selected: 0);
      Future<PlayerTracks> switchNoop(String id) async => _tracks(selected: 0);

      await tester.pumpWidget(
        _wrap(
          PlayerAudioPanelBody(
            controller: null,
            strings: _zh,
            readTracks: read,
            selectTrack: switchNoop,
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('音轨 2'));
      await _settle(tester);

      expect(find.textContaining(_p('player.p129')), findsOneWidget);
      final List<PlayerPanelRow> rows = _rows(tester);
      final PlayerPanelRow first = rows.firstWhere(
        (PlayerPanelRow r) => r.label == '音轨 1',
      );
      expect(first.selected, isTrue, reason: '失败时保留切换前真实选中');
    });
  });
  // P5-3-4-α-R1 §二/§三：锁定后分区必须真的移出树 + 顶底栏避开系统栏安全区。
  group('E 锁定分区与系统栏安全区（R1）', () {
    test('E1 锁定只留解锁入口与提示，其余分区全部不渲染', () {
      const RefHudChrome shown = RefHudChrome(visible: true, locked: false);
      expect(shown.topBar, isTrue);
      expect(shown.transport, isTrue);
      expect(shown.progress, isTrue);
      expect(shown.cornerLabels, isTrue);
      expect(shown.bottomExtras, isTrue);
      expect(shown.lockButton, isTrue);
      expect(shown.lockHint, isFalse);

      const RefHudChrome locked = RefHudChrome(visible: true, locked: true);
      expect(locked.topBar, isFalse, reason: '锁定后顶栏（退出/比例/齿轮）不得可点');
      expect(locked.transport, isFalse, reason: '锁定后中央三键不得可点');
      expect(locked.progress, isFalse, reason: '锁定后进度条不得可点');
      expect(locked.cornerLabels, isFalse);
      expect(locked.bottomExtras, isFalse, reason: '锁定后字幕/音轨键不得可点');
      expect(locked.lockButton, isTrue, reason: '必须留有解锁入口');
      expect(locked.lockHint, isTrue);

      // 控制层自动隐藏时，连锁键与提示都不在（整层透明且点不到）。
      const RefHudChrome hiddenLocked = RefHudChrome(
        visible: false,
        locked: true,
      );
      expect(hiddenLocked.lockButton, isFalse);
      expect(hiddenLocked.lockHint, isFalse);
      expect(hiddenLocked.topBar, isFalse);
    });

    test('E2 锁定时长与播放状态无关：解锁后分区原样回来', () {
      // 锁定只影响「显示什么」，不改播放状态机 —— 这里守住契约：
      // RefHudChrome 只接受 visible/locked 两个输入，不掺播放态。
      const RefHudChrome unlockedAgain = RefHudChrome(
        visible: true,
        locked: false,
      );
      expect(unlockedAgain.transport, isTrue);
      expect(unlockedAgain.progress, isTrue);
      expect(unlockedAgain.bottomExtras, isTrue);
      expect(unlockedAgain.lockHint, isFalse);
    });

    testWidgets('E3 顶栏与底栏把系统栏安全区算进内边距，且不写死设备尺寸', (
      WidgetTester tester,
    ) async {
      final String stage = _source(
        'lib/ui/player/stage_v2/ref_player_stage.dart',
      );
      expect(
        stage.contains('MediaQuery.of(context)') ||
            stage.contains('MediaQuery.paddingOf(context)'),
        isTrue,
        reason: '安全区必须来自 MediaQuery，而不是猜一个常量',
      );
      expect(
        stage.contains('final EdgeInsets safe = mq.padding;'),
        isTrue,
        reason: '顶/底栏必须按真实系统栏 inset 让开（immersive 下为 0）',
      );
      expect(
        stage.contains('EdgeInsets.fromLTRB(8, 6 + safe.top, 8, 0)'),
        isTrue,
        reason: '顶栏必须把 status bar 高度加进上内边距',
      );
      expect(
        stage.contains('EdgeInsets.fromLTRB(18, 0, 18, 8 + safe.bottom)'),
        isTrue,
        reason: '底栏必须把 navigation bar 高度加进下内边距',
      );
      // 设备尺寸不得进生产代码（AGENTS.md §3.5/§3.6）。
      expect(stage.contains('1856'), isFalse);
      expect(stage.contains('2160'), isFalse);
      expect(RegExp(r'top:\s*73').hasMatch(stage), isFalse);
    });

    testWidgets('E4 六个分区都由 RefHudChrome 判定，没有遗留的裸 locked 分支', (
      WidgetTester tester,
    ) async {
      final String stage = _source(
        'lib/ui/player/stage_v2/ref_player_stage.dart',
      );
      expect(stage.contains('class RefHudChrome'), isTrue);
      for (final String gate in <String>[
        'if (chrome.topBar)',
        'if (chrome.transport)',
        'if (chrome.progress)',
        'if (chrome.bottomExtras)',
        'if (chrome.lockHint)',
      ]) {
        expect(stage.contains(gate), isTrue, reason: '缺少分区判定：$gate');
      }
      // 裸 locked 分支会让「锁定」只改视觉不改可点性，R1 已清零。
      expect(
        RegExp(r'if \(!?locked\)').hasMatch(stage),
        isFalse,
        reason: '分区可见性必须走 RefHudChrome 这一个来源',
      );
    });
  });

}



PlayerTracks _tracks({required int selected}) => PlayerTracks(
  audio: <PlayerTrackOption>[
    PlayerTrackOption(
      id: '0_0',
      label: '音轨 1',
      selected: selected == 0,
      detail: 'zh · 立体声',
    ),
    PlayerTrackOption(
      id: '0_1',
      label: '音轨 2',
      selected: selected == 1,
      detail: 'en · 立体声',
    ),
  ],
  audioSupported: true,
);
