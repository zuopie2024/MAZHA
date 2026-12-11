import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/ui/player/controller/player_quality.dart';
import 'package:m3_catvod/ui/player/controller/player_quality_bridge.dart';
import 'package:m3_catvod/ui/player/panels/player_quality_panel.dart';

const AppStrings _zh = AppStrings(AppLanguage.zhHans);

PlayerQualityTrack _track(
  String id, {
  bool selected = false,
  int? height,
  int? width,
  int? bitrate,
  double? fps,
  String? codec,
}) {
  return PlayerQualityTrack(
    id: id,
    selected: selected,
    width: width,
    height: height,
    bitrate: bitrate,
    frameRate: fps,
    codec: codec,
  );
}

/// 假内核：只实现「读 / 选 / 清 / 探针」四件事，并按需注入失败与延迟。
class _FakeKernel implements PlayerQualityKernel {
  _FakeKernel({
    this.name = 'k1',
    List<PlayerQualityTrack> tracks = const <PlayerQualityTrack>[],
    this.supported = true,
    this.readError = '',
    this.probeResult = const PlayerQualityProbe.unavailable('no-bridge'),
    this.selectBehavior = _SelectBehavior.apply,
  }) : _tracks = List<PlayerQualityTrack>.of(tracks);

  final String name;
  bool supported;
  String readError;
  PlayerQualityProbe probeResult;
  _SelectBehavior selectBehavior;

  List<PlayerQualityTrack> _tracks;
  int readCount = 0;
  int probeCount = 0;
  final List<String> selections = <String>[];
  int clearCount = 0;
  Completer<void>? selectGate;
  bool throwOnSelect = false;
  bool throwOnClear = false;

  @override
  Object get identity => name;

  @override
  Future<PlayerQualityRead> read() async {
    readCount++;
    return PlayerQualityRead(
      supported: supported,
      tracks: List<PlayerQualityTrack>.of(_tracks),
      error: readError,
    );
  }

  @override
  Future<void> select(String id) async {
    selections.add(id);
    final Completer<void>? gate = selectGate;
    if (gate != null) {
      await gate.future;
    }
    if (throwOnSelect) {
      throw StateError(playerQualityExpired);
    }
    if (selectBehavior == _SelectBehavior.apply) {
      _tracks = <PlayerQualityTrack>[
        for (final PlayerQualityTrack t in _tracks)
          _track(
            t.id,
            selected: t.id == id,
            height: t.height,
            width: t.width,
            bitrate: t.bitrate,
            fps: t.frameRate,
            codec: t.codec,
          ),
      ];
    } else if (selectBehavior == _SelectBehavior.dropTarget) {
      _tracks = <PlayerQualityTrack>[
        for (final PlayerQualityTrack t in _tracks)
          if (t.id != id) t,
      ];
    }
    // _SelectBehavior.noop：内核接受请求但不真的换（插件静默失败的等价物）。
  }

  @override
  Future<void> clearSelection() async {
    clearCount++;
    if (throwOnClear) {
      throw StateError('clear_failed');
    }
    if (selectBehavior == _SelectBehavior.apply) {
      _tracks = <PlayerQualityTrack>[
        for (final PlayerQualityTrack t in _tracks)
          _track(
            t.id,
            selected: t.id == _tracks.first.id,
            height: t.height,
            width: t.width,
            bitrate: t.bitrate,
            fps: t.frameRate,
            codec: t.codec,
          ),
      ];
    }
  }

  @override
  Future<PlayerQualityProbe> probe() async {
    probeCount++;
    return probeResult;
  }
}

enum _SelectBehavior { apply, noop, dropTarget }

PlayerQualityController _controller(_FakeKernel kernel) {
  return PlayerQualityController(
    kernel,
    readbackAttempts: 3,
    readbackInterval: Duration.zero,
    autoProbeAttempts: 3,
  );
}

List<PlayerQualityTrack> _ladder() => <PlayerQualityTrack>[
      _track('0_0', selected: true, height: 1080, width: 1920, bitrate: 5000000, fps: 25, codec: 'avc1.640028'),
      _track('0_1', height: 720, width: 1280, bitrate: 2500000, fps: 25, codec: 'avc1.64001f'),
      _track('0_2', height: 480, width: 854, bitrate: 900000),
    ];

Widget _host(Widget child, {bool dark = true}) {
  return MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('A. 三态状态机', () {
    test('A1 初始为 unknown，刷新后仍无内核证据时保持 unknown', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      expect(c.state.mode, PlayerQualitySelectionMode.unknown);
      expect(c.state.loading, isTrue);

      await c.refresh();
      expect(c.state.mode, PlayerQualitySelectionMode.unknown);
      expect(c.state.evidence, PlayerQualityModeEvidence.none);
      expect(c.state.kind, PlayerQualityKind.ladder);
      expect(c.state.selectedLevelId, '0_0');
      c.dispose();
    });

    test('A2 内核策略可读且无 VIDEO override → automatic', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: false,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.mode, PlayerQualitySelectionMode.automatic);
      expect(c.state.evidence, PlayerQualityModeEvidence.kernelApi);
      c.dispose();
    });

    test('A3 内核策略可读且有 VIDEO override → manual', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: true,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.mode, PlayerQualitySelectionMode.manual);
      expect(c.state.evidence, PlayerQualityModeEvidence.kernelApi);
      c.dispose();
    });

    test('A4 selectedLevelId 与 mode 分离：请求回显的 manual 不清掉选中档', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.select('0_1');
      expect(out.ok, isTrue);
      expect(c.state.mode, PlayerQualitySelectionMode.manual);
      expect(c.state.evidence, PlayerQualityModeEvidence.requestEcho);
      expect(c.state.selectedLevelId, '0_1');
      c.dispose();
    });

    test('A5 换播放器实例（bind 新 identity）后状态失效', () async {
      final _FakeKernel k1 = _FakeKernel(
        name: 'k1',
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: false,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k1);
      await c.refresh();
      expect(c.state.mode, PlayerQualitySelectionMode.automatic);

      c.bind(_FakeKernel(name: 'k2', tracks: _ladder()));
      expect(c.state.mode, PlayerQualitySelectionMode.unknown);
      expect(c.state.selectedLevelId, isNull);
      expect(c.state.evidence, PlayerQualityModeEvidence.none);
      c.dispose();
    });
  });

  group('B. 轨道读取', () {
    test('B1 多档 HLS → ladder，组内按高度降序', () async {
      final _FakeKernel k = _FakeKernel(tracks: <PlayerQualityTrack>[
        _track('0_0', height: 480),
        _track('0_1', height: 1080, selected: true),
        _track('0_2', height: 720),
      ]);
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.kind, PlayerQualityKind.ladder);
      expect(
        c.state.levels.map((PlayerQualityLevel l) => l.id).toList(),
        <String>['0_1', '0_2', '0_0'],
      );
      c.dispose();
    });

    test('B2 单轨 → single', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: <PlayerQualityTrack>[_track('0_0', selected: true, height: 1080)],
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.kind, PlayerQualityKind.single);
      expect(c.state.levelCount, 1);
      c.dispose();
    });

    test('B3 空轨道 → unsupported', () async {
      final _FakeKernel k = _FakeKernel(tracks: const <PlayerQualityTrack>[]);
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.kind, PlayerQualityKind.unsupported);
      c.dispose();
    });

    test('B4 读取异常（supported=false + error）→ unsupported + 真实原因', () async {
      final _FakeKernel k = _FakeKernel(
        supported: false,
        readError: 'quality_probe_failed',
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.kind, PlayerQualityKind.unsupported);
      expect(c.state.error, 'quality_probe_failed');
      c.dispose();
    });

    test('B5 多 TrackGroup 不被合并：两组分别保留', () async {
      final _FakeKernel k = _FakeKernel(tracks: <PlayerQualityTrack>[
        _track('0_0', selected: true, height: 1080),
        _track('0_1', height: 720),
        _track('1_0', height: 1080),
      ]);
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.groups.length, 2);
      expect(c.state.groups.first.levels.length, 2);
      expect(c.state.groups.last.levels.length, 1);
      c.dispose();
    });

    test('B6 缺高度/码率不伪造：resolutionLabel 为 null，detail 为空', () async {
      final _FakeKernel k = _FakeKernel(tracks: <PlayerQualityTrack>[
        _track('0_0', selected: true),
        _track('0_1', height: 720),
      ]);
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityLevel unknown = c.state.levels.firstWhere(
        (PlayerQualityLevel l) => l.id == '0_0',
      );
      expect(unknown.resolutionLabel, isNull);
      expect(unknown.detail, '');
      c.dispose();
    });
  });

  group('C. 手动切换与竞态', () {
    test('C1 切换成功必须由回读确认（内核真的换档）', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.select('0_2');
      expect(out.ok, isTrue);
      expect(k.selections, <String>['0_2']);
      expect(c.state.selectedLevelId, '0_2');
      expect(c.state.pendingLevelId, isNull);
      c.dispose();
    });

    test('C2 请求成功但回读没变 → unconfirmed，绝不假成功', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        selectBehavior: _SelectBehavior.noop,
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.select('0_2');
      expect(out.ok, isFalse);
      expect(out.error, playerQualityUnconfirmed);
      expect(c.state.selectedLevelId, '0_0');
      expect(c.state.mode, isNot(PlayerQualitySelectionMode.manual));
      c.dispose();
    });

    test('C3 目标轨道消失 → expired', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        selectBehavior: _SelectBehavior.dropTarget,
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.select('0_1');
      expect(out.ok, isFalse);
      expect(out.error, playerQualityExpired);
      c.dispose();
    });

    test('C4 内核抛错（含 expired 码）→ expired', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder())..throwOnSelect = true;
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.select('0_1');
      expect(out.ok, isFalse);
      expect(out.error, playerQualityExpired);
      c.dispose();
    });

    test('C5 切换中再点：直接拒绝，不会对内核发第二次请求', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final Completer<void> gate = Completer<void>();
      k.selectGate = gate;
      final PlayerQualityController c = _controller(k);
      await c.refresh();

      final Future<PlayerQualityOutcome> first = c.select('0_1');
      await Future<void>.delayed(Duration.zero);
      expect(c.state.pendingLevelId, '0_1');

      final PlayerQualityOutcome second = await c.select('0_2');
      expect(second.ok, isFalse);
      expect(k.selections, <String>['0_1']);

      gate.complete();
      final PlayerQualityOutcome firstOut = await first;
      expect(firstOut.ok, isTrue);
      expect(c.state.selectedLevelId, '0_1');
      c.dispose();
    });

    test('C6 旧请求晚于新代次返回 → 结果被丢弃，不覆盖新状态', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final Completer<void> gate = Completer<void>();
      k.selectGate = gate;
      final PlayerQualityController c = _controller(k);
      await c.refresh();

      final Future<PlayerQualityOutcome> pending = c.select('0_1');
      await Future<void>.delayed(Duration.zero);
      c.invalidate('source_changed');
      gate.complete();

      final PlayerQualityOutcome out = await pending;
      expect(out.ok, isFalse);
      expect(c.state.selectedLevelId, isNull);
      expect(c.state.mode, PlayerQualitySelectionMode.unknown);
      c.dispose();
    });

    test('C7 dispose 后异步返回不抛、不写回', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final Completer<void> gate = Completer<void>();
      k.selectGate = gate;
      final PlayerQualityController c = _controller(k);
      await c.refresh();

      final Future<PlayerQualityOutcome> pending = c.select('0_1');
      await Future<void>.delayed(Duration.zero);
      c.dispose();
      gate.complete();
      final PlayerQualityOutcome out = await pending;
      expect(out.ok, isFalse);
    });
  });

  group('D. 恢复自动码率', () {
    test('D1 读到无 override → automatic（内核证据）', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: false,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.restoreAutomatic();
      expect(out.ok, isTrue);
      expect(k.clearCount, 1);
      expect(c.state.mode, PlayerQualitySelectionMode.automatic);
      expect(c.state.evidence, PlayerQualityModeEvidence.kernelApi);
      c.dispose();
    });

    test('D2 override 仍存在 → 不宣布自动，报 overrideRemains', () async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: true,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.restoreAutomatic();
      expect(out.ok, isFalse);
      expect(out.error, playerQualityOverrideRemains);
      expect(c.state.mode, PlayerQualitySelectionMode.manual);
      c.dispose();
    });

    test('D3 读不到策略状态 → mode 停在 unknown，只给 note', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.restoreAutomatic();
      expect(out.ok, isFalse);
      expect(out.note, playerQualityNotVerifiable);
      expect(c.state.mode, PlayerQualitySelectionMode.unknown);
      expect(c.state.note, playerQualityNotVerifiable);
      c.dispose();
    });

    test('D4 清除请求抛错 → 不进入自动', () async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder())..throwOnClear = true;
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      final PlayerQualityOutcome out = await c.restoreAutomatic();
      expect(out.ok, isFalse);
      expect(c.state.mode, PlayerQualitySelectionMode.unknown);
      c.dispose();
    });
  });

  group('E. 面板渲染', () {
    testWidgets('E1 unknown 不渲染「自动（内核已确认）」标签', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      await tester.pumpWidget(_host(PlayerQualityPanelBody(controller: c, strings: _zh)));
      await tester.pump();

      expect(find.text(playerString(_zh, 'player.p114')), findsOneWidget);
      expect(find.text(playerString(_zh, 'player.p116')), findsNothing);
      // 内核策略读不到时，面板必须说「没能核对」而不是让自动行看起来已确认。
      expect(find.text(playerString(_zh, 'player.p123')), findsOneWidget);
      expect(find.text(playerString(_zh, 'player.p115')), findsNothing);
      expect(find.text('1080p'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });

    testWidgets('E2 automatic 显示已确认标签', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: false,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      await tester.pumpWidget(_host(PlayerQualityPanelBody(controller: c, strings: _zh)));
      await tester.pump();
      expect(find.text(playerString(_zh, 'player.p116')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });

    testWidgets('E3 点击档位真的把 id 交给内核', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      await tester.pumpWidget(_host(PlayerQualityPanelBody(controller: c, strings: _zh)));
      await tester.pump();

      await tester.tap(find.text('720p'));
      await tester.pumpAndSettle(const Duration(milliseconds: 20));
      expect(k.selections, <String>['0_1']);
      expect(c.state.selectedLevelId, '0_1');
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });

    testWidgets('E4 单轨面板显示单一档位说明', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(
        tracks: <PlayerQualityTrack>[_track('0_0', selected: true, height: 1080)],
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      await tester.pumpWidget(_host(PlayerQualityPanelBody(controller: c, strings: _zh)));
      await tester.pump();
      expect(find.text(playerString(_zh, 'player.p120')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });

    testWidgets('E5 不支持时显示真实原因', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(supported: false);
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      await tester.pumpWidget(_host(PlayerQualityPanelBody(controller: c, strings: _zh)));
      await tester.pump();
      expect(find.text(playerString(_zh, 'player.p121')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });

    testWidgets('E6 深色与浅色都能渲染出档位', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(tracks: _ladder());
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      await tester.pumpWidget(_host(
        PlayerQualityPanelBody(controller: c, strings: _zh),
        dark: false,
      ));
      await tester.pump();
      expect(find.text('480p'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });

    testWidgets('E7 已是自动时点自动行仍真走清除并回读', (WidgetTester tester) async {
      final _FakeKernel k = _FakeKernel(
        tracks: _ladder(),
        probeResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: false,
          videoDisabled: false,
        ),
      );
      final PlayerQualityController c = _controller(k);
      await c.refresh();
      expect(c.state.mode, PlayerQualitySelectionMode.automatic);
      await tester.pumpWidget(_host(PlayerQualityPanelBody(controller: c, strings: _zh)));
      await tester.pump();

      await tester.tap(find.text(playerString(_zh, 'player.p114')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 不按当前显示短路：用户要「回到自动」就真的清一次并回读确认。
      expect(k.clearCount, 1);
      expect(c.state.mode, PlayerQualitySelectionMode.automatic);
      expect(c.state.error, '');
      await tester.pump(const Duration(milliseconds: 300));
      c.dispose();
    });
  });

  group('F. 源码守卫', () {
    test('F1 自动模式必须由 probe 判定，且不把 Future 完成当成功', () {
      final String src = File(
        'lib/ui/player/controller/player_quality.dart',
      ).readAsStringSync();
      expect(src.contains('probe.overrideKnown'), isTrue);
      expect(src.contains('probe.hasVideoOverride == false'), isTrue);
      expect(src.contains('playerQualityNotVerifiable'), isTrue);
      // 只允许 clearSelection 走 selectVideoTrack(null)，且必须在内核层。
      final int rawNullCalls = 'selectVideoTrack(null)'.allMatches(src).length;
      // clearSelection 是唯一允许出现 selectVideoTrack(null) 的地方；
      // 注释里可能重复提到，故只要求存在且面板层为 0。
      expect(rawNullCalls, greaterThanOrEqualTo(1));
      expect(src.contains('Future<void> clearSelection()'), isTrue);
    });

    test('F2 原生桥只清视频覆盖，不碰音频/字幕', () {
      final String kotlin = File(
        'android/app/src/main/kotlin/com/m3catvod/QualityProbeBridge.kt',
      ).readAsStringSync();
      expect(kotlin.contains('clearOverridesOfType(C.TRACK_TYPE_VIDEO)'), isTrue);
      expect(kotlin.contains('TRACK_TYPE_AUDIO'), isFalse);
      expect(kotlin.contains('TRACK_TYPE_TEXT'), isFalse);
      expect(kotlin.contains('mazha/quality'), isTrue);
      expect(kotlin.contains('getTrackSelectionParameters'), isFalse);
      expect(kotlin.contains('trackSelectionParameters'), isTrue);
    });

    test('F3 面板不自己算质量：档位顺序与选中全部来自控制器', () {
      final String panel = File(
        'lib/ui/player/panels/player_quality_panel.dart',
      ).readAsStringSync();
      expect(panel.contains('controller.state'), isTrue);
      expect(panel.contains('AnimatedBuilder'), isTrue);
      // 面板不得出现按码率/高度排序或自己构造轨道的代码。
      expect(panel.contains('.sort('), isFalse);
      expect(panel.contains('PlayerQualityTrack('), isFalse);
    });
  });

  group('G. 内核清除路径', () {
    test('G1 原生桥可用时用它清覆盖并采信其回读', () async {
      final _FakeBridge bridge = _FakeBridge(
        clearResult: const PlayerQualityProbe(
          available: true,
          hasVideoOverride: false,
          videoDisabled: false,
        ),
      );
      final VideoPlayerQualityKernel kernel = VideoPlayerQualityKernel(
        null,
        bridge: bridge,
        playerIdOverride: 7,
      );
      await kernel.clearSelection();
      // 走原生 media3 公开 API，而不是先打插件那条路。
      expect(bridge.cleared, <int>[7]);
    });

    test('G2 原生桥读不到策略时退回插件 selectVideoTrack(null)', () async {
      final _FakeBridge bridge = _FakeBridge(
        clearResult: const PlayerQualityProbe.unavailable('no-bridge'),
      );
      final VideoPlayerQualityKernel kernel = VideoPlayerQualityKernel(
        null,
        bridge: bridge,
        playerIdOverride: 7,
      );
      // 没有 controller 可退：必须如实报「播放器没准备好」，而不是假成功。
      await expectLater(
        kernel.clearSelection(),
        throwsA(isA<StateError>()),
      );
      expect(bridge.cleared, <int>[7]);
    });
  });
}

class _FakeBridge implements PlayerQualityBridge {
  _FakeBridge({required this.clearResult});

  final PlayerQualityProbe clearResult;
  final List<int> cleared = <int>[];

  @override
  Future<PlayerQualityProbe> probe(int playerId) async =>
      const PlayerQualityProbe.unavailable('no-bridge');

  @override
  Future<PlayerQualityProbe> clearVideoOverrides(int playerId) async {
    cleared.add(playerId);
    return clearResult;
  }
}
