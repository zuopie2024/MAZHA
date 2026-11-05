import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/ui/player/player_window.dart' show PlayerPhysicalPosture;
import 'package:path_provider/path_provider.dart';

import 'fold_probe_bridge.dart';
import 'fold_probe_hub.dart';
import 'fold_probe_models.dart';

/// UI-2C-4 补充：四步物理姿态。
///
/// 顺序按任务书：C（展开竖屏）→ D（展开横屏）→ A（折叠竖屏）→ B（折叠横屏）
/// → 半折叠（L 形，UI-2C-4-R1 增补，用来验证 HALF_OPEN 姿态）。
enum FoldTestStep {
  unfoldedPortrait,
  unfoldedLandscape,
  foldedPortrait,
  foldedLandscape,
  halfOpen,
}

extension FoldTestStepText on FoldTestStep {
  int get order => index + 1;

  String get title => switch (this) {
        FoldTestStep.unfoldedPortrait => '展开 · 竖屏（C）',
        FoldTestStep.unfoldedLandscape => '展开 · 横屏（D/B）',
        FoldTestStep.foldedPortrait => '折叠 · 竖屏（A）',
        FoldTestStep.foldedLandscape => '折叠 · 横屏（A）',
        FoldTestStep.halfOpen => '半折叠 · L 形（HALF_OPEN）',
      };

  String get instruction => switch (this) {
        FoldTestStep.unfoldedPortrait =>
          '请将设备完全展开，并保持竖屏。确认后点击『已展开·竖屏』。',
        FoldTestStep.unfoldedLandscape =>
          '请保持设备完全展开，将设备旋转至横屏。确认后点击『已展开·横屏』。',
        FoldTestStep.foldedPortrait =>
          '请将设备完全折叠，保持外屏竖屏状态。确认后点击『已折叠·竖屏』。',
        FoldTestStep.foldedLandscape =>
          '请保持设备折叠，将设备旋转至横屏。确认后点击『已折叠·横屏』。',
        FoldTestStep.halfOpen =>
          '请把设备摆成 L 形（半折叠，像笔记本那样停在中间角度），'
              '不要掰平也不要合上。确认后点击『半折叠·L 形』。',
      };

  String get confirmLabel => switch (this) {
        FoldTestStep.unfoldedPortrait => '已展开·竖屏',
        FoldTestStep.unfoldedLandscape => '已展开·横屏',
        FoldTestStep.foldedPortrait => '已折叠·竖屏',
        FoldTestStep.foldedLandscape => '已折叠·横屏',
        FoldTestStep.halfOpen => '半折叠·L 形',
      };

  /// 人工确认的姿态（只记录，不冒充系统识别）。
  String get manualPose => switch (this) {
        FoldTestStep.unfoldedPortrait => 'unfolded/portrait',
        FoldTestStep.unfoldedLandscape => 'unfolded/landscape',
        FoldTestStep.foldedPortrait => 'folded/portrait',
        FoldTestStep.foldedLandscape => 'folded/landscape',
        FoldTestStep.halfOpen => 'halfOpen/portrait',
      };

  /// 期望的布局档位（由 UI-2C-4-CONTINUE 规则推出，不是伪造）。
  /// - 合盖只有一套布局：竖屏/横屏都是 A；
  /// - 展开竖屏 → C；
  /// - 展开横屏 → 侧栏放得下 D，否则 B（本机 822×707dp 侧栏放得下 → D）；
  /// - 半折叠没有定稿档位：只要求落在展开系（B/C/D）之一。
  String get expectedLayout => switch (this) {
        FoldTestStep.unfoldedPortrait => 'C',
        FoldTestStep.unfoldedLandscape => 'D/B',
        FoldTestStep.foldedPortrait => 'A',
        FoldTestStep.foldedLandscape => 'A',
        FoldTestStep.halfOpen => 'B/C/D',
      };
}

/// 一步的完整记录：系统真值 + 播放器真值 + 人工确认，三者分开存。
@immutable
class FoldStepRecord {
  const FoldStepRecord({
    required this.index,
    required this.step,
    required this.at,
    required this.manualPose,
    required this.systemPose,
    required this.sysBefore,
    required this.sysAfter,
    required this.events,
    required this.playerBefore,
    required this.playerAfter,
    required this.anomalies,
  });

  final int index;
  final FoldTestStep step;
  final DateTime at;
  final String manualPose;

  /// 系统侧推导出的姿态；拿不到折叠特征时是 `unknown(foldingFeature=unavailable)`。
  final String systemPose;

  final FoldSnapshot? sysBefore;
  final FoldSnapshot? sysAfter;

  /// 2 秒稳定观察窗口内 `WindowInfoTracker` 推来的事件。
  final List<FoldSnapshot> events;

  final PlayerProbeSnapshot? playerBefore;
  final PlayerProbeSnapshot? playerAfter;
  final List<String> anomalies;

  bool get ok => anomalies.isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'step': step.name,
        'title': step.title,
        'at': at.toIso8601String(),
        'manualPose': manualPose,
        'systemPose': systemPose,
        'expectedLayout': step.expectedLayout,
        'layoutBefore': playerBefore?.layout,
        'layoutAfter': playerAfter?.layout,
        'sysBefore': sysBefore?.toJson(),
        'sysAfter': sysAfter?.toJson(),
        'eventsInWindow': events.map((FoldSnapshot e) => e.toJson()).toList(),
        'playerBefore': playerBefore?.toJson(),
        'playerAfter': playerAfter?.toJson(),
        'anomalies': anomalies,
        'result': ok ? 'PASS' : 'CHECK',
      };
}

/// 测试会话：负责采集、判异、写 JSONL。
class FoldTestSession extends ChangeNotifier {
  final List<FoldStepRecord> records = <FoldStepRecord>[];
  final List<Map<String, dynamic>> _lines = <Map<String, dynamic>>[];

  StreamSubscription<FoldSnapshot>? _sub;
  int _seq = 0;
  bool _busy = false;
  bool _started = false;
  String? _exportPath;
  final List<FoldSnapshot> _window = <FoldSnapshot>[];

  bool get busy => _busy;
  bool get started => _started;
  bool get finished => records.length == FoldTestStep.values.length;
  FoldTestStep? get current =>
      finished ? null : FoldTestStep.values[records.length];
  String? get exportPath => _exportPath;
  int get lineCount => _lines.length;

  List<String> get allAnomalies =>
      <String>[for (final FoldStepRecord r in records) ...r.anomalies];

  Future<void> start() async {
    if (_started) {
      return;
    }
    _started = true;
    _log('session-start', <String, dynamic>{
      'channelAvailable': FoldProbeBridge.instance.available,
      'hubAttached': FoldProbeHub.instance.attached,
    });
    _sub = FoldProbeBridge.instance.events().listen((FoldSnapshot s) {
      _window.add(s);
      _log('stream-window', s.toJson());
      notifyListeners();
    });
    notifyListeners();
    // 首帧系统信息：让用户一进来就能看到 current 真值。
    final FoldSnapshot? now = await FoldProbeBridge.instance.snapshot();
    _window.clear();
    _log('session-snapshot', now?.toJson() ?? <String, dynamic>{
      'foldingFeature': 'unavailable',
    });
    notifyListeners();
  }

  /// 确认当前步骤：采 before → 稳定观察 2s → 采 after → 判异 → 落记录。
  Future<void> confirmStep() async {
    if (_busy || finished) {
      return;
    }
    final FoldTestStep step = current!;
    _busy = true;
    notifyListeners();

    final PlayerProbeSnapshot? playerBefore = FoldProbeHub.instance.read();
    final FoldSnapshot? sysBefore = await FoldProbeBridge.instance.snapshot();
    _log('confirm-before', <String, dynamic>{
      'index': step.order,
      'step': step.name,
      'sys': sysBefore?.toJson(),
      'player': playerBefore?.toJson(),
    });

    _window.clear();
    await Future<void>.delayed(const Duration(seconds: 2));

    final PlayerProbeSnapshot? playerAfter = FoldProbeHub.instance.read();
    final FoldSnapshot? sysAfter = await FoldProbeBridge.instance.snapshot();
    final List<FoldSnapshot> window = List<FoldSnapshot>.of(_window);

    final List<String> anomalies = _evaluate(
      step: step,
      playerBefore: playerBefore,
      playerAfter: playerAfter,
      sysAfter: sysAfter,
    );

    final FoldStepRecord record = FoldStepRecord(
      index: step.order,
      step: step,
      at: DateTime.now(),
      manualPose: step.manualPose,
      systemPose: _systemPose(sysAfter),
      sysBefore: sysBefore,
      sysAfter: sysAfter,
      events: window,
      playerBefore: playerBefore,
      playerAfter: playerAfter,
      anomalies: anomalies,
    );
    records.add(record);
    _log('confirm-after', record.toJson());
    for (final String anomaly in anomalies) {
      _log('anomaly', <String, dynamic>{
        'index': step.order,
        'detail': anomaly,
      });
    }

    _busy = false;
    notifyListeners();
    if (finished) {
      await export();
    }
  }

  List<String> _evaluate({
    required FoldTestStep step,
    required PlayerProbeSnapshot? playerBefore,
    required PlayerProbeSnapshot? playerAfter,
    required FoldSnapshot? sysAfter,
  }) {
    final List<String> out = <String>[];
    if (playerAfter == null) {
      out.add('player-detached：测试页拿不到舞台快照（舞台可能被重建或未 attach）');
    } else {
      // 期望值支持组合（如 `D/B`、`B/C/D`）：命中任意一个即算匹配。
      final List<String> wanted = step.expectedLayout.split('/');
      final bool matches = wanted.contains(playerAfter.layout);
      if (!matches) {
        out.add(
          'layout-mismatch：期望 ${step.expectedLayout}，实际 ${playerAfter.layout}',
        );
      }
      // UI-2C-4-R1：分类依据必须来自物理姿态；回退（窗口尺寸 / 合盖启发式）
      // 时要留痕，那是「没说清姿态」，不能当成正常结果。
      if (playerAfter.layoutSource != 'posture') {
        out.add(
          'layout-from-${playerAfter.layoutSource}：姿态=${playerAfter.posture}，'
          '档位由回退推断得出',
        );
      }
    }

    final String sysPose = _systemPose(sysAfter);
    final String manualFold = step.manualPose.split('/').first;
    if (sysPose.startsWith('unknown')) {
      // 系统没报折叠特征是**正常现象**（完全展平时 Android 也可能不派发），
      // 只记录，不算异常，更不允许用人工姿态顶替。
      out.add('foldingFeature=unavailable：系统未提供折叠特征，本步铰链数据记 unavailable');
    } else {
      final bool sysFolded = sysPose.startsWith('folded');
      final bool manualFolded = manualFold == 'folded';
      if (sysFolded != manualFolded) {
        out.add('manual-system-mismatch：人工=$manualFold，系统=$sysPose');
      }
    }

    final FoldStepRecord? prev = records.isEmpty ? null : records.last;
    final PlayerProbeSnapshot? base = prev?.playerAfter ?? playerBefore;
    if (base != null && playerAfter != null) {
      if (base.controllerId != playerAfter.controllerId) {
        out.add('controller-recreated：${base.controllerId} → ${playerAfter.controllerId}');
      }
      if (base.facadeId != playerAfter.facadeId) {
        out.add('facade-recreated：${base.facadeId} → ${playerAfter.facadeId}');
      }
      if (base.stageId != playerAfter.stageId) {
        out.add('stage-recreated：${base.stageId} → ${playerAfter.stageId}');
      }
      if (base.urlHash != playerAfter.urlHash) {
        out.add('url-rerequested：${base.urlHash} → ${playerAfter.urlHash}');
      }
      if (base.episodeId != playerAfter.episodeId || base.flag != playerAfter.flag) {
        out.add('episode-changed：${base.flag}/${base.episodeId} → '
            '${playerAfter.flag}/${playerAfter.episodeId}');
      }
      if (base.speed != playerAfter.speed) {
        out.add('speed-changed：${base.speed} → ${playerAfter.speed}');
      }
      if (playerAfter.phase == 'initializing') {
        out.add('phase-reset：相位回到 initializing');
      }
      final int delta = playerAfter.positionMs - base.positionMs;
      if (delta < -3000) {
        out.add('position-regressed：${base.positionMs} → ${playerAfter.positionMs}');
      }
    }
    return out;
  }

  /// 系统姿态标签：直接用生产分类用的同一套 `FoldSnapshot.posture`，
  /// 不再自己猜（旧实现把 HALF_OPENED 也写成 folded，导致与人工确认误报 mismatch）。
  String _systemPose(FoldSnapshot? snapshot) {
    if (snapshot == null || !snapshot.hasFeature) {
      return 'unknown(foldingFeature=unavailable)';
    }
    final String pose = switch (snapshot.posture) {
      PlayerPhysicalPosture.flat => 'unfolded',
      PlayerPhysicalPosture.folded => 'folded',
      PlayerPhysicalPosture.halfOpen => 'halfOpen',
      PlayerPhysicalPosture.unknown => 'unknown',
    };
    if (pose == 'unknown') {
      return 'unknown(foldingFeature=unavailable)';
    }
    return '$pose/${snapshot.orientation}';
  }

  void _log(String type, Map<String, dynamic> payload) {
    _seq++;
    _lines.add(<String, dynamic>{
      'seq': _seq,
      'ts': DateTime.now().toIso8601String(),
      'type': type,
      'payload': payload,
    });
  }

  /// 落盘 JSONL：一行一个事件，报告里可以直接引用。
  ///
  /// 优先写**应用外部目录**（`/sdcard/Android/data/<pkg>/files/fold_test/`）：
  /// 这样 `adb pull` 能直接把证据取出来，不必 root、也不必 debuggable 包。
  Future<String?> export() async {
    try {
      Directory base;
      try {
        final Directory? ext = await getExternalStorageDirectory();
        base = ext ?? await getApplicationDocumentsDirectory();
      } catch (_) {
        base = await getApplicationDocumentsDirectory();
      }
      final Directory target = Directory('${base.path}/fold_test');
      if (!target.existsSync()) {
        target.createSync(recursive: true);
      }
      final String stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '')
          .replaceAll('-', '');
      final File file = File('${target.path}/fold_test_$stamp.jsonl');
      final StringBuffer buffer = StringBuffer();
      for (final Map<String, dynamic> line in _lines) {
        buffer.writeln(jsonEncode(line));
      }
      buffer.writeln(jsonEncode(<String, dynamic>{
        'seq': _seq + 1,
        'ts': DateTime.now().toIso8601String(),
        'type': 'summary',
        'payload': <String, dynamic>{
          'records': records.map((FoldStepRecord r) => r.toJson()).toList(),
          'anomalies': allAnomalies,
        },
      }));
      await file.writeAsString(buffer.toString());
      _exportPath = file.path;
      debugPrint('FOLDPROBE export ${file.path} lines=${_lines.length + 1}');
      notifyListeners();
      return file.path;
    } catch (error) {
      debugPrint('FOLDPROBE export failed: $error');
      return null;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
