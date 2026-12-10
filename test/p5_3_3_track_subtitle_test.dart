// P5-3-3：音轨与字幕面板（统一 PlayerPanel 外壳）的行为契约。
//
// 这份测试刻意分三层：
// 1) 音轨/字幕面板本体的真实状态机（注入假内核，覆盖选中、切换、pending、失败、
//    空态、竞态），面板必须把「内核回什么」原样映射到界面，不允许先画成成功；
// 2) 统一外壳（唯一抓手、拖动关闭、深浅色、字号放大、Reduced Motion）；
// 3) 源码守卫：生产链路只能有一个音轨面板、一个字幕面板，旧的侧滑外壳与整页
//    SubtitlePicker 不得再被生产代码调用（类本身保留给 p8n/p8o 的历史测试）。
import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/providers/subtitle_providers.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_icon_button.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/panels/player_audio_panel.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';
import 'package:m3_catvod/ui/player/panels/player_subtitle_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'support/source_guard.dart';

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');
const AppStrings _zh = AppStrings(AppLanguage.zhHans);

// ----------------------------------------------------------------- 工具

Future<void> _settle(WidgetTester tester, {int frames = 20}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 面板退场是弹簧动画，关不关要逐帧等到它真的消失。
Future<void> _waitGone(
  WidgetTester tester,
  Finder finder, {
  int frames = 160,
}) async {
  for (int i = 0; i < frames; i++) {
    if (finder.evaluate().isEmpty) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _wrap(
  Widget child, {
  bool dark = false,
  bool reduce = false,
  double textScale = 1,
}) {
  return MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: Builder(
      builder: (BuildContext context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduce,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

Widget _audioBody({
  required PlayerTracksReader reader,
  PlayerTrackSwitcher? switcher,
  bool dark = false,
  bool reduce = false,
  double textScale = 1,
}) {
  return _wrap(
    PlayerAudioPanelBody(
      controller: null,
      strings: _zh,
      readTracks: reader,
      selectTrack: switcher,
    ),
    dark: dark,
    reduce: reduce,
    textScale: textScale,
  );
}

Widget _subtitleBody({
  required SubtitleService service,
  String initialQuery = '',
  String? currentLanguage,
  int currentCueCount = 0,
  Future<void> Function(SubtitleOffer offer)? onPick,
  Future<void> Function()? onDisable,
  bool dark = false,
  bool reduce = false,
  double textScale = 1,
}) {
  return ProviderScope(
    child: _wrap(
      PlayerSubtitlePanelBody(
        service: service,
        initialQuery: initialQuery,
        currentLanguage: currentLanguage,
        currentCueCount: currentCueCount,
        onPick: onPick,
        onDisable: onDisable,
      ),
      dark: dark,
      reduce: reduce,
      textScale: textScale,
    ),
  );
}

PlayerTracks _tracks({
  List<PlayerTrackOption> audio = const <PlayerTrackOption>[],
  bool audioSupported = true,
  String audioError = '',
}) {
  return PlayerTracks(
    audio: audio,
    audioSupported: audioSupported,
    audioError: audioError,
  );
}

List<PlayerTrackOption> _twoTracks({int selected = 0}) {
  return <PlayerTrackOption>[
    PlayerTrackOption(
      id: 'a1',
      label: '中文 AAC',
      detail: 'zh · 2ch',
      selected: selected == 0,
    ),
    PlayerTrackOption(
      id: 'a2',
      label: 'English AAC',
      detail: 'en · 6ch',
      selected: selected == 1,
    ),
  ];
}

/// 把 [PlayerPanelRow] 第 [index] 行的语义判断挑出来（selected / enabled）。
SemanticsData _rowSemantics(WidgetTester tester, int index) {
  final SemanticsNode node = tester.getSemantics(
    find.byType(PlayerPanelRow).at(index),
  );
  return node.getSemanticsData();
}

bool _selected(WidgetTester tester, int index) =>
    _rowSemantics(tester, index).flagsCollection.isSelected == Tristate.isTrue;

bool _enabled(WidgetTester tester, int index) =>
    _rowSemantics(tester, index).flagsCollection.isEnabled != Tristate.isFalse;

/// 假字幕站：只覆盖 search/load，行为和真站一致（抛错就抛错，不吞）。
class _FakeService extends SubtitleService {
  _FakeService({
    this.offers = const <SubtitleOffer>[],
    this.searchError,
  }) : super(
         fetcher: (String url) async =>
             const SubtitleResponse(status: 200, body: ''),
       );

  final List<SubtitleOffer> offers;
  final Object? searchError;

  final List<String> searches = <String>[];
  final List<String> loads = <String>[];

  /// 置为非空时 search 挂起，等测试手动 complete（用来抓 pending 帧）。
  Completer<List<SubtitleOffer>>? pendingSearch;

  @override
  Future<List<SubtitleOffer>> search(String keyword) async {
    searches.add(keyword);
    final Completer<List<SubtitleOffer>>? gate = pendingSearch;
    if (gate != null) {
      return gate.future;
    }
    if (searchError != null) {
      throw searchError!;
    }
    return offers;
  }

  @override
  Future<SubtitleTrack> load(SubtitleOffer offer) async {
    loads.add(offer.url);
    return SubtitleTrack(
      language: offer.language,
      cues: const <SubtitleCue>[],
      sourceUrl: offer.url,
    );
  }
}

void main() {
  final List<String> haptics = <String>[];
  late TestWidgetsFlutterBinding binding;

  setUpAll(() {
    binding = TestWidgetsFlutterBinding.ensureInitialized();
  });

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
            haptics.add(
              (call.arguments as Map<Object?, Object?>)['level']! as String,
            );
            return true;
          }
          return null;
        });
    ExpressiveHaptics.resetForTest();
    ExpressiveHaptics.configure(
      clock: () => binding.clock.now(),
      platform: MethodChannelHapticsPlatform(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, null);
    ExpressiveHaptics.resetForTest();
  });

  // ================================================================ 音轨 A

  group('音轨面板：真实轨道与真实切换', () {
    testWidgets('A1 逐条渲染，内核标 selected 的那条带选中语义', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(reader: () async => _tracks(audio: _twoTracks(selected: 1))),
      );
      await _settle(tester);

      expect(find.text('中文 AAC'), findsOneWidget);
      expect(find.text('English AAC'), findsOneWidget);
      expect(_selected(tester, 0), isFalse);
      expect(_selected(tester, 1), isTrue);
      // 选中行不可再点（已经不是「切换」而是当前态）。
      expect(_enabled(tester, 1), isTrue);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });

    testWidgets('A2 点击未选中轨道：用真实 id 调一次内核，选中位跟回包走', (WidgetTester tester) async {
      final List<String> asked = <String>[];
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          switcher: (String id) async {
            asked.add(id);
            return _tracks(audio: _twoTracks(selected: 1));
          },
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('English AAC'));
      await _settle(tester);

      expect(asked, <String>['a2']);
      expect(_selected(tester, 0), isFalse);
      expect(_selected(tester, 1), isTrue);
    });

    testWidgets('A3 切换中：目标行有 spinner 且语义说「正在加载」，其它行不可点', (
      WidgetTester tester,
    ) async {
      final Completer<PlayerTracks> gate = Completer<PlayerTracks>();
      int calls = 0;
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          switcher: (String id) {
            calls++;
            return gate.future;
          },
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('English AAC'));
      await _settle(tester, frames: 6);

      final Finder pendingRow = find.byType(PlayerPanelRow).at(1);
      expect(
        find.descendant(
          of: pendingRow,
          matching: find.byType(ExpressiveLoadingIndicator),
        ),
        findsOneWidget,
      );
      expect(
        _rowSemantics(tester, 1).label,
        contains(playerString(_zh, 'player.p87')),
      );

      // 其它行这时点不动（避免连点打内核）。
      await tester.tap(find.text('中文 AAC'));
      await _settle(tester, frames: 6);
      expect(calls, 1);

      gate.complete(_tracks(audio: _twoTracks(selected: 1)));
      await _settle(tester);
    });

    testWidgets('A4 切换失败：如实报错，不把目标行画成选中', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          switcher: (String id) async =>
              _tracks(audio: _twoTracks(), audioError: 'player_not_ready'),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('English AAC'));
      await _settle(tester);

      expect(find.textContaining('player_not_ready'), findsOneWidget);
      expect(_selected(tester, 0), isTrue);
      expect(_selected(tester, 1), isFalse);
    });

    testWidgets('A5 快速连点：pending 期间只打一次内核', (WidgetTester tester) async {
      final Completer<PlayerTracks> gate = Completer<PlayerTracks>();
      final List<String> asked = <String>[];
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          switcher: (String id) {
            asked.add(id);
            return gate.future;
          },
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('English AAC'));
      await _settle(tester, frames: 4);
      await tester.tap(find.text('English AAC'));
      await _settle(tester, frames: 4);

      expect(asked, <String>['a2']);
      gate.complete(_tracks(audio: _twoTracks(selected: 1)));
      await _settle(tester);
    });

    testWidgets('A6 内核不支持音频轨：只说事实，不给假选项', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audioSupported: false),
        ),
      );
      await _settle(tester);

      expect(find.byType(PlayerPanelRow), findsNothing);
      expect(
        find.textContaining(playerString(_zh, 'player.p94')),
        findsOneWidget,
      );
    });

    testWidgets('A7 读失败：错误原文照实显示', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audioError: 'player_not_ready'),
        ),
      );
      await _settle(tester);

      expect(find.textContaining('player_not_ready'), findsOneWidget);
      expect(find.byType(PlayerPanelRow), findsNothing);
    });

    testWidgets('A8 空轨道：空态文案', (WidgetTester tester) async {
      await tester.pumpWidget(_audioBody(reader: () async => _tracks()));
      await _settle(tester);

      expect(find.text(playerString(_zh, 'player.p50')), findsOneWidget);
    });

    testWidgets('A9 只有一条轨：列出来 + 说明它是单轨源', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(
            audio: <PlayerTrackOption>[
              const PlayerTrackOption(
                id: 'a1',
                label: '中文 AAC',
                selected: true,
              ),
            ],
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('中文 AAC'), findsOneWidget);
      expect(find.text(playerString(_zh, 'player.p51')), findsOneWidget);
    });

    testWidgets('A10 触觉：可切换行点一次响一次；当前行点了不响', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          switcher: (String id) async => _tracks(audio: _twoTracks(selected: 1)),
        ),
      );
      await _settle(tester);
      expect(haptics, isEmpty);

      await tester.tap(find.text('English AAC'));
      await _settle(tester);
      // 按下给一次按压反馈、落定给一次选中反馈，两级都来自 MAZHA Haptics；
      // 关键是「不重复同值」且最后一击是选中确认。
      expect(haptics.last, 'toggle', reason: 'haptics=$haptics');
      expect(
        haptics.where((String h) => h == 'toggle').length,
        1,
        reason: 'haptics=$haptics',
      );

      haptics.clear();
      await tester.tap(find.text('中文 AAC'));
      await _settle(tester, frames: 4);
      expect(haptics.last, 'toggle', reason: 'haptics=$haptics');

      haptics.clear();
      await tester.tap(find.text('English AAC'));
      await _settle(tester, frames: 4);
      expect(haptics, isEmpty);

      // 卸载面板，避免还没跑完的 spring 让 binding 报悬空 timer。
      await tester.pumpWidget(const SizedBox.shrink());
      // sourceLog 会排一个 200ms 的落盘定时器，也要放它跑完。
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('A11 编码/声道只在 detail 里；内核没给的采样率不出现', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _audioBody(reader: () async => _tracks(audio: _twoTracks())),
      );
      await _settle(tester);

      expect(find.text('zh · 2ch'), findsOneWidget);
      expect(find.textContaining('采样率'), findsNothing);
    });

    testWidgets('A12 面板销毁后回包不炸', (WidgetTester tester) async {
      final Completer<PlayerTracks> gate = Completer<PlayerTracks>();
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          switcher: (String id) => gate.future,
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('English AAC'));
      await _settle(tester, frames: 4);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      gate.complete(_tracks(audio: _twoTracks(selected: 1)));
      await _settle(tester);

      expect(tester.takeException(), isNull);
    });
  });

  // ================================================================ 字幕 B

  group('字幕面板：真实链路与能力边界', () {
    testWidgets('B1 有字幕：当前行选中并给出条数', (WidgetTester tester) async {
      await tester.pumpWidget(
        _subtitleBody(
          service: _FakeService(),
          currentLanguage: '简中',
          currentCueCount: 12,
        ),
      );
      await _settle(tester);

      expect(find.text('简中'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(_selected(tester, 0), isTrue);
    });

    testWidgets('B2 无字幕：当前行为空、关闭字幕禁用并说明原因', (WidgetTester tester) async {
      await tester.pumpWidget(
        _subtitleBody(service: _FakeService(), onDisable: () async {}),
      );
      await _settle(tester);

      expect(find.text(playerString(_zh, 'player.p100')), findsWidgets);
      // 关闭字幕行：禁用且把原因拼进可读文案。
      final SemanticsData data = _rowSemantics(tester, 1);
      expect(data.flagsCollection.isEnabled, Tristate.isFalse);
      expect(data.label, contains(playerString(_zh, 'player.p100')));
    });

    testWidgets('B3 关闭字幕：调一次真实回调，点一次只响一次', (WidgetTester tester) async {
      int disabled = 0;
      await tester.pumpWidget(
        _subtitleBody(
          service: _FakeService(),
          currentLanguage: '简中',
          currentCueCount: 8,
          onDisable: () async {
            disabled++;
          },
        ),
      );
      await _settle(tester);

      await tester.tap(find.text(playerString(_zh, 'player.p101')));
      await _settle(tester);

      expect(disabled, 1);
      expect(haptics, <String>['toggle']);
    });

    testWidgets('B4 检索成功 → 列表；点候选把真实 offer 交给播放器', (
      WidgetTester tester,
    ) async {
      final _FakeService service = _FakeService(
        offers: <SubtitleOffer>[
          const SubtitleOffer(
            title: '偏爱之恋2.S01E01.srt',
            language: '简中',
            url: 'https://sub.example/a.srt',
            size: '38KB',
            downloads: 1200,
          ),
        ],
      );
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _subtitleBody(
          service: service,
          onPick: (SubtitleOffer offer) async {
            picked.add(offer.url);
          },
        ),
      );
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, '偏爱之恋2');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);

      expect(service.searches, <String>['偏爱之恋2']);
      expect(find.textContaining('偏爱之恋2.S01E01.srt'), findsOneWidget);

      // 检索键自己也会响一次（图标按钮的按压反馈），候选行的触觉要单独计。
      haptics.clear();
      await tester.tap(find.textContaining('偏爱之恋2.S01E01.srt'));
      await _settle(tester);

      expect(picked, <String>['https://sub.example/a.srt']);
      expect(haptics.last, 'toggle', reason: 'haptics=$haptics');
    });

    testWidgets('B5 检索中显示进度，不提前给空结果', (WidgetTester tester) async {
      final _FakeService service = _FakeService();
      service.pendingSearch = Completer<List<SubtitleOffer>>();
      await tester.pumpWidget(_subtitleBody(service: service));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, 'x');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester, frames: 4);

      expect(find.text(playerString(_zh, 'player.p105')), findsOneWidget);
      expect(find.text(playerString(_zh, 'player.p106')), findsNothing);

      service.pendingSearch!.complete(const <SubtitleOffer>[]);
      await _settle(tester);
      expect(find.text(playerString(_zh, 'player.p106')), findsOneWidget);
    });

    testWidgets('B6 检索失败：错误脱敏后显示', (WidgetTester tester) async {
      await tester.pumpWidget(
        _subtitleBody(
          service: _FakeService(
            searchError: StateError('boom token=abc123secret'),
          ),
        ),
      );
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, 'x');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);

      expect(find.textContaining('加载失败'), findsOneWidget);
      expect(find.textContaining('abc123secret'), findsNothing);
    });

    testWidgets('B7 检索无结果：空态而不是空白', (WidgetTester tester) async {
      await tester.pumpWidget(_subtitleBody(service: _FakeService()));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, 'zzqqxx404');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);

      expect(find.text(playerString(_zh, 'player.p106')), findsOneWidget);
    });

    testWidgets('B8 直链非法：只提示，不打内核', (WidgetTester tester) async {
      final _FakeService service = _FakeService();
      await tester.pumpWidget(
        _subtitleBody(
          service: service,
          onPick: (SubtitleOffer offer) async {},
        ),
      );
      await _settle(tester);

      await tester.enterText(find.byType(TextField).last, 'ftp://x/a.srt');
      await tester.tap(find.byIcon(Icons.link_rounded));
      await _settle(tester);

      expect(find.text(playerString(_zh, 'player.p108')), findsOneWidget);
      expect(service.loads, isEmpty);
    });

    testWidgets('B9 直链合法：原样交给播放器', (WidgetTester tester) async {
      final List<String> picked = <String>[];
      await tester.pumpWidget(
        _subtitleBody(
          service: _FakeService(),
          onPick: (SubtitleOffer offer) async {
            picked.add(offer.url);
          },
        ),
      );
      await _settle(tester);

      await tester.enterText(find.byType(TextField).last, 'https://x/a.srt');
      await tester.tap(find.byIcon(Icons.link_rounded));
      await _settle(tester);

      expect(picked, <String>['https://x/a.srt']);
    });

    testWidgets('B10 快速两次检索：旧回包不覆盖新结果', (WidgetTester tester) async {
      final _FakeService service = _FakeService();
      final Completer<List<SubtitleOffer>> first = Completer<List<SubtitleOffer>>();
      service.pendingSearch = first;
      await tester.pumpWidget(_subtitleBody(service: service));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, 'old');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester, frames: 4);

      // 第二次检索：换成直接返回新结果。
      service.pendingSearch = null;
      await tester.enterText(find.byType(TextField).first, 'new');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);

      // 旧请求此时才回包，必须被序号丢弃。
      first.complete(<SubtitleOffer>[
        const SubtitleOffer(
          title: 'OLD.srt',
          language: '英文',
          url: 'https://sub.example/old.srt',
        ),
      ]);
      await _settle(tester);

      expect(find.textContaining('OLD.srt'), findsNothing);
      expect(find.text(playerString(_zh, 'player.p106')), findsOneWidget);
    });

    testWidgets('B11 字号步进写 provider；到上限后 + 禁用', (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _wrap(
            PlayerSubtitlePanelBody(
              service: _FakeService(),
              initialQuery: '',
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(container.read(subtitleSettingsProvider).fontScale, 1.0);
      await tester.tap(find.byIcon(Icons.add_rounded).first);
      await _settle(tester);
      expect(container.read(subtitleSettingsProvider).fontScale, closeTo(1.1, 1e-6));

      await tester.runAsync(() async {
        for (int i = 0; i < 8; i++) {
          await container
              .read(subtitleSettingsProvider.notifier)
              .setFontScale(1.7 + i * 0.1);
        }
      });
      await _settle(tester);
      expect(container.read(subtitleSettingsProvider).fontScale, 1.8);
      final ExpressiveIconButton addButton = tester.widget<ExpressiveIconButton>(
        find.ancestor(
          of: find.byIcon(Icons.add_rounded).first,
          matching: find.byType(ExpressiveIconButton),
        ),
      );
      expect(addButton.onPressed, isNull);
    });

    testWidgets('B12 延迟步进写 provider 并显示方向', (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _wrap(
            PlayerSubtitlePanelBody(
              service: _FakeService(),
              initialQuery: '',
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('0.0s'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add_rounded).last);
      await _settle(tester);

      expect(container.read(subtitleSettingsProvider).delayMs, 500);
      expect(
        find.text(
          playerStringf(
            _zh,
            'player.p82',
            <String, String>{'seconds': '0.5'},
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('B13 语言偏好写 provider', (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _wrap(
            PlayerSubtitlePanelBody(
              service: _FakeService(),
              initialQuery: '',
            ),
          ),
        ),
      );
      await _settle(tester);

      // 语言在面板底部，先滚到可见位置再点（滚动容器在测试视口里会截断）。
      await tester.scrollUntilVisible(
        find.text('英文'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('英文'));
      await _settle(tester, frames: 4);
      await tester.tap(find.text('英文'));
      await _settle(tester);

      expect(
        container.read(subtitleSettingsProvider).language,
        SubtitleLanguagePreference.english,
      );
    });

    testWidgets('B14 内嵌字幕能力缺失如实写出来（不做假开关）', (WidgetTester tester) async {
      await tester.pumpWidget(_subtitleBody(service: _FakeService()));
      await _settle(tester);

      expect(find.textContaining('内嵌字幕'), findsOneWidget);
      // 没有任何「内嵌轨道」的可点行：注记是 Note，不是 Row。
      expect(find.byType(PlayerPanelRow), findsNWidgets(6));
    });

    testWidgets('B15 没有 onPick：候选不可点且说明原因，不装成可用', (
      WidgetTester tester,
    ) async {
      final _FakeService service = _FakeService(
        offers: <SubtitleOffer>[
          const SubtitleOffer(
            title: 'A.srt',
            language: '简中',
            url: 'https://sub.example/a.srt',
          ),
        ],
      );
      await tester.pumpWidget(_subtitleBody(service: service));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, 'x');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);

      final Finder offerRow = find.ancestor(
        of: find.text('A.srt'),
        matching: find.byType(PlayerPanelRow),
      );
      expect(offerRow, findsOneWidget);
      final SemanticsNode node = tester.getSemantics(offerRow);
      expect(node.getSemanticsData().flagsCollection.isEnabled, Tristate.isFalse);
      expect(
        node.getSemanticsData().label,
        contains(playerString(_zh, 'player.p87')),
      );
    });
  });

  // ================================================================ 共同 C

  group('统一外壳与全局约束', () {
    testWidgets('C1 音轨面板只有一个抓手，拖动它才关', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (BuildContext context) => Center(
              child: TextButton(
                onPressed: () => unawaited(
                  showPlayerAudioPanel(
                    context: context,
                    controller: null,
                    readTracks: () async => _tracks(audio: _twoTracks()),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester, frames: 40);

      expect(find.byType(MazhaSheetDragHandle), findsOneWidget);
      expect(find.text('中文 AAC'), findsOneWidget);

      await tester.drag(find.byType(MazhaSheetDragHandle), const Offset(0, 700));
      await _waitGone(tester, find.byType(MazhaSheetDragHandle));
      expect(find.byType(MazhaSheetDragHandle), findsNothing);
    });

    testWidgets('C2 深色/浅色都渲染，面板底色是同一个设计决定', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(reader: () async => _tracks(audio: _twoTracks())),
      );
      await _settle(tester);
      final Color light = PlayerPanelPalette.surface;

      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          dark: true,
        ),
      );
      await _settle(tester);

      expect(PlayerPanelPalette.surface, light);
      expect(find.text('中文 AAC'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('C3 字号放大 1.6 不溢出', (WidgetTester tester) async {
      await tester.pumpWidget(
        _audioBody(
          reader: () async => _tracks(audio: _twoTracks()),
          textScale: 1.6,
        ),
      );
      await _settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('English AAC'), findsOneWidget);
    });

    testWidgets('C4 Reduced Motion 下仍能打开并关闭', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (BuildContext context) => Center(
              child: TextButton(
                onPressed: () => unawaited(
                  showPlayerAudioPanel(
                    context: context,
                    controller: null,
                    readTracks: () async => _tracks(audio: _twoTracks()),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          reduce: true,
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester, frames: 40);
      expect(find.byType(MazhaSheetDragHandle), findsOneWidget);

      await tester.drag(find.byType(MazhaSheetDragHandle), const Offset(0, 700));
      await _waitGone(tester, find.byType(MazhaSheetDragHandle));
      expect(find.byType(MazhaSheetDragHandle), findsNothing);
    });
  });

  // ================================================================ 源码守卫

  group('源码守卫：只有一套音轨 / 一套字幕面板', () {
    late GuardSources sources;

    setUpAll(() async {
      sources = GuardSources.load(
        extraFiles: <String>[
          'lib/ui/player/panels/player_audio_panel.dart',
          'lib/ui/player/panels/player_subtitle_panel.dart',
          'lib/ui/player/panels/player_track_panel.dart',
          'lib/ui/player/widgets/player_stage.dart',
          'lib/ui/player/player_view.dart',
        ],
      );
    });

    test('C5 音轨面板走统一外壳，且没有第二套拖拽/圆角', () {
      final DartCodeView audio = sources.viewOf(
        'lib/ui/player/panels/player_audio_panel.dart',
      )!;
      expect(audio.text, contains('showPlayerPanel<void>('));
      expect(audio.text, isNot(contains('DraggableScrollableSheet')));
      expect(audio.text, isNot(contains('showModalBottomSheet')));
      expect(audio.text, isNot(contains('BorderRadius.vertical')));
      expect(audio.text, isNot(contains('ExpressiveHaptics.')));
    });

    test('C6 字幕面板走统一外壳，且旧的整页检索不再被生产调用', () {
      final DartCodeView subtitle = sources.viewOf(
        'lib/ui/player/panels/player_subtitle_panel.dart',
      )!;
      expect(subtitle.text, contains('showPlayerPanel<void>('));
      expect(subtitle.text, isNot(contains('DraggableScrollableSheet')));
      // 生产代码里不应再 new 出整页 SubtitlePicker（类本身留给历史测试）。
      for (final DartCodeView view in sources.dart) {
        if (view.path.contains('/dev/')) {
          continue;
        }
        // 类自己的定义文件会命中构造函数，不算调用点。
        if (view.path.endsWith('widgets/subtitle_picker.dart')) {
          continue;
        }
        expect(
          view.calls('SubtitlePicker'),
          isEmpty,
          reason: '${view.path} 仍在 new 整页 SubtitlePicker',
        );
      }
    });

    test('C7 舞台把音轨与字幕都接到统一面板，且字幕面板拿到真实状态', () {
      final DartCodeView stage = sources.viewOf(
        'lib/ui/player/widgets/player_stage.dart',
      )!;
      expect(stage.text, contains('showPlayerAudioPanel('));
      expect(stage.text, contains('showPlayerSubtitlePanel('));
      expect(stage.text, contains('currentCueCount: widget.subtitleCues'));
      expect(stage.text, contains('currentLanguage: widget.subtitleLanguage'));
      expect(stage.text, contains('onDisable: widget.onDisableSubtitle'));
      // 音轨入口不再走自研侧滑外壳。
      expect(stage.text, isNot(contains('showPlayerEpisodesSheet')));
    });

    test('C8 播放页提供真实「关闭字幕」，并清掉手选记忆', () {
      final DartCodeView view = sources.viewOf(
        'lib/ui/player/player_view.dart',
      )!;
      expect(view.text, contains('Future<void> _disableSubtitle()'));
      expect(view.text, contains('_subtitleCarry.forget()'));
      expect(view.text, contains('onDisableSubtitle: _disableSubtitle'));
      final DartCodeView carry = sources.viewOf(
        'lib/ui/player/controller/subtitle_carry.dart',
      )!;
      expect(carry.text, contains('void forget()'));
    });
  });
}
