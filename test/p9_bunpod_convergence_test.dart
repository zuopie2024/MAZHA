import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';
/// Bunpod 收敛守卫（P9 第 4–8 阶段）。
///
/// 只禁"没用 Adapter"的写法会漏掉真正的问题：页面自己拼一套弹层、自己弹
/// Material SnackBar、自己包 RefreshIndicator，看起来都能跑，但交互机制各不相同。
/// 这里直接对 `lib/**` 做源码级扫描，锁三件事：
/// 1. 轻提示只有一个入口（`ExpressiveFeedback` → Bunpod 的堆叠 Snack）；
/// 2. 底部弹层只有一个入口（`showExpressiveSheet` → Bunpod 的弹簧 route）；
/// 3. 下拉刷新只有一个入口（`ExpressiveRefresh` → Bunpod 的 RefreshIndicator）。
///
/// 允许保留的例外都是"结构不同、不能套同一个壳"的地方，逐条写在 [_snackExceptions]
/// 等白名单里，新增例外必须同时写理由，否则测试失败。
const Set<String> _snackExceptions = <String>{
  // Adapter 自身：它就是唯一允许碰 Material SnackBar/ScaffoldMessenger 的地方。
  'lib/ui/expressive/expressive_feedback.dart',
  'lib/ui/expressive/expressive_snack.dart',
};

const Map<String, String> _sheetExceptions = <String, String>{
  'lib/ui/expressive/expressive_sheets.dart': '唯一入口；dismissible:false 时退回 Material route',
  'lib/ui/player/widgets/player_stage.dart': '更多设置是播放器内的锚定面板，需要自定义 barrier 与暗色表面',
  'lib/ui/pan/pan_qr_login_drawer.dart': '二维码抽屉是右侧锚定卡片，不是底部弹层',
  'lib/ui/subscription/subscription_success_sheet.dart': '成功页是 isDismissible:false + 透明背景的全屏彩带',
};

const Set<String> _refreshExceptions = <String>{'lib/ui/expressive/expressive_refresh.dart'};

Iterable<File> _dartFiles() {
  final Directory dir = Directory('lib');
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((File f) => f.path.endsWith('.dart'));
}

String _rel(File f) => f.path.replaceAll('\\', '/');

void main() {
  test('轻提示只走 ExpressiveFeedback（Bunpod 堆叠 Snack）', () {
    final List<String> offenders = <String>[];
    for (final File f in _dartFiles()) {
      final String rel = _rel(f);
      if (_snackExceptions.contains(rel)) {
        continue;
      }
      final String src = f.readAsStringSync();
      if (src.contains('showSnackBar(') || src.contains('ScaffoldMessenger.')) {
        offenders.add(rel);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '这些文件还在直接弹 Material SnackBar，请改用 '
          'ExpressiveFeedback.info/success/warning/error：$offenders',
    );
  });

  test('底部弹层只走 showExpressiveSheet（Bunpod 弹簧 route）', () {
    final List<String> offenders = <String>[];
    for (final File f in _dartFiles()) {
      final String rel = _rel(f);
      if (_sheetExceptions.containsKey(rel)) {
        continue;
      }
      final String src = f.readAsStringSync();
      if (src.contains('showModalBottomSheet<')) {
        offenders.add(rel);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '这些文件还在自己开 showModalBottomSheet，请改用 showExpressiveSheet：'
          '$offenders',
    );
  });

  test('下拉刷新只走 ExpressiveRefresh（Bunpod RefreshIndicator）', () {
    final List<String> offenders = <String>[];
    for (final File f in _dartFiles()) {
      final String rel = _rel(f);
      if (_refreshExceptions.contains(rel)) {
        continue;
      }
      final String src = f.readAsStringSync();
      final RegExp direct = RegExp(r'(?<![\w.])RefreshIndicator\(');
      if (direct.hasMatch(src)) {
        offenders.add(rel);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '这些文件还在用 Material RefreshIndicator，请改用 ExpressiveRefresh：'
          '$offenders',
    );
  });

  test('白名单里的文件确实存在（避免例外表腐化）', () {
    for (final String rel in <String>[
      ..._snackExceptions,
      ..._sheetExceptions.keys,
      ..._refreshExceptions,
    ]) {
      expect(File(rel).existsSync(), isTrue, reason: '白名单指向的文件不存在：$rel');
    }
  });

  test('Adapters 真的引用了 vendored 的 Bunpod 包', () {
    const Map<String, String> mustImport = <String, String>{
      'lib/ui/expressive/expressive_snack.dart': 'package:expressive_snack/',
      'lib/ui/expressive/expressive_loading.dart': 'package:expressive_loading_indicator/',
      'lib/ui/expressive/expressive_progress.dart': 'package:material_wavy_progress_indicator/',
      'lib/ui/expressive/expressive_shape.dart': 'package:expressive_shapes/',
    };
    mustImport.forEach((String rel, String symbol) {
      final String src = File(rel).readAsStringSync();
      expect(
        DartCodeView.parse(rel, src).importLines(symbol).isNotEmpty,
        isTrue, reason: '$rel 没有复用 $symbol');
    });

    // P4-4：下拉刷新也改为 MAZHA 自研状态机（手势/阈值/阻尼沿用原机制），
    // 不再 import vendored 的 expressive_refresh_indicator，弹簧与触觉分别走
    // ExpressiveSpringProfile / ExpressiveHaptics。
    final DartCodeView refresh = DartCodeView.parse(
      'lib/ui/expressive/expressive_refresh.dart',
      File('lib/ui/expressive/expressive_refresh.dart').readAsStringSync(),
    );
    expect(refresh.importLines('package:expressive_refresh_indicator/'), isEmpty);
    expect(
      refresh.importLines('ui/expressive/expressive_spring_profile.dart'),
      isNotEmpty,
    );
    expect(
      refresh.importLines('ui/expressive/expressive_haptics.dart'),
      isNotEmpty,
    );
    // P4-2：弹层不再复用 vendored 的 route（它自带一套 Spring 参数），
    // 改用 MAZHA 自己的 MazhaSheetRoute，弹簧一律来自 ExpressiveSpringProfile。
    final DartCodeView sheet = DartCodeView.parse(
      'lib/ui/expressive/expressive_sheet.dart',
      File('lib/ui/expressive/expressive_sheet.dart').readAsStringSync(),
    );
    expect(sheet.importLines('package:expressive_sheet/'), isEmpty);
    expect(
      sheet.importLines('ui/expressive/expressive_spring_profile.dart'),
      isNotEmpty,
    );
  });

  test('播放器的弹簧与触觉来自 Adapter，而不是就地写死', () {
    final String progress = File('lib/ui/player/stage_v2/ref_progress.dart').readAsStringSync();
    final DartCodeView progressView =
        DartCodeView.parse('ref_progress.dart', progress);
    expect(progressView.calls('ExpressiveSpringValue'), isNotEmpty);
    expect(
      progressView.regexp(RegExp(r'ExpressiveHaptics\s*\.')),
      isNotEmpty,
    );

    final String stage = File('lib/ui/player/stage_v2/ref_player_stage.dart').readAsStringSync();
    final DartCodeView stageView =
        DartCodeView.parse('ref_player_stage.dart', stage);
    // P5-1：按压几何收进 ExpressiveIconButton（来自 ExpressiveControlGeometry），
    // 播放器不再自己写 16 / 12 / 14 的收角字面量。
    expect(
      stageView.importLines('ui/expressive/expressive_icon_button.dart'),
      isNotEmpty,
    );
    expect(stageView.calls('ExpressiveIconButton'), isNotEmpty);
    expect(
      stageView.regexp(RegExp(r'pressedRadius\s*:')),
      isEmpty,
      reason: '按压收角只能来自 ExpressiveControlGeometry',
    );
    // P5-2：时长不再直接取 durationFast 这类「某一档」的令牌，而是走
    // durationFor(context)——它内部按档位取令牌，并在减少动效下自动降档。
    expect(
      stageView.regexp(RegExp(r'ExpressiveSpringProfile\s*\.\s*durationFor\(')),
      isNotEmpty,
      reason: '控件层时长统一从 ExpressiveSpringProfile.durationFor 取',
    );
    expect(
      stageView.regexp(RegExp(r'ExpressiveTokens\s*\.\s*durationFast')),
      isEmpty,
      reason: '不再直接用某一档令牌绕过减少动效降档',
    );
    expect(
      stageView.regexp(RegExp(r'Duration\s*\(\s*milliseconds\s*:\s*180')),
      isEmpty,
      reason: '不再写裸 180ms',
    );
  });
}
