import 'dart:ui' show Rect, Size;

import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/player_attitude.dart';
import 'package:m3_catvod/ui/player/player_layout_decision.dart';
import 'package:m3_catvod/ui/player/player_window.dart' show PlayerPhysicalPosture;

/// P8.4：方向识别与布局决策的回归。
///
/// 三个概念必须分开：物理姿态（折没折）、折叠线方向（铰链相对窗口）、物理方向（人怎么拿）。
void main() {
  group('classifyAttitude', () {
    test('竖直握持：重力压在 y 轴', () {
      expect(
        classifyAttitude(x: 0.4, y: 9.6, z: 1.2),
        DeviceAttitude.portrait,
      );
    });

    test('横向握持：重力压在 x 轴', () {
      expect(
        classifyAttitude(x: 9.6, y: 0.4, z: 1.2),
        DeviceAttitude.landscape,
      );
    });

    test('平放：重力压在 z 轴，方向未知（不允许猜）', () {
      expect(
        classifyAttitude(x: 0.3, y: 0.4, z: 9.7),
        DeviceAttitude.unknown,
      );
    });

    test('迟滞：横屏状态下轻微回转不会立刻切回竖屏', () {
      expect(
        classifyAttitude(x: 6.2, y: 7.4, z: 1.0, previous: DeviceAttitude.landscape),
        DeviceAttitude.landscape,
      );
      expect(
        classifyAttitude(x: 2.0, y: 9.2, z: 1.0, previous: DeviceAttitude.landscape),
        DeviceAttitude.portrait,
      );
    });

    test('抖动被稳定窗口吃掉', () {
      final DeviceAttitude settled = settleAttitude(
        samples: const <({double x, double y, double z})>[
          (x: 9.5, y: 0.5, z: 1.0),
          (x: 9.5, y: 0.5, z: 1.0),
          (x: 0.4, y: 9.5, z: 1.0),
          (x: 9.5, y: 0.5, z: 1.0),
          (x: 9.5, y: 0.5, z: 1.0),
        ],
        previous: DeviceAttitude.portrait,
        stableSamples: 3,
      );
      expect(settled, DeviceAttitude.landscape);
    });
  });

  group('resolvePosture', () {
    const Size landscapeWindow = Size(822.9, 707.0);
    const Size portraitWindow = Size(707.0, 822.9);

    PlayerPostureInput input({
      PlayerPhysicalPosture posture = PlayerPhysicalPosture.halfOpen,
      DeviceAttitude attitude = DeviceAttitude.landscape,
      Size size = landscapeWindow,
      String line = 'HORIZONTAL',
      Rect? bounds,
      bool sensor = true,
    }) =>
        PlayerPostureInput(
          physicalPosture: posture,
          windowSize: size,
          attitude: attitude,
          foldingLineOrientation: line,
          hingeBounds: bounds,
          sensorAvailable: sensor,
        );

    test('半折叠 + 横向使用：横向画布里的上下分区，要求横屏', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(input());
      expect(d.form, PlayerForm.halfFoldHorizontal);
      expect(d.controls, PlayerControlLayout.splitBottom);
      expect(d.showMirror, isTrue);
      expect(d.mirrorAxis.name, 'horizontal');
      expect(
        d.requestedOrientations,
        containsAll(<DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
      expect(d.wantsLandscapeWindow, isTrue);
    });

    test('半折叠 + 竖向持握：按竖屏播放器呈现，绝不倒影', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(attitude: DeviceAttitude.portrait, size: portraitWindow),
      );
      // P8.5：半折叠 + 竖持不再走「上下分区 + 倒影」，而是正常竖屏播放器。
      expect(d.form, PlayerForm.expandedPortrait);
      expect(d.showMirror, isFalse);
      expect(d.requestedOrientations, <DeviceOrientation>[DeviceOrientation.portraitUp]);
      expect(d.wantsLandscapeWindow, isFalse);
    });

    test('半折叠 + 纵向折叠线：左右分区，且不画上下倒影', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(line: 'VERTICAL'),
      );
      expect(d.form, PlayerForm.halfFoldVertical);
      expect(d.controls, PlayerControlLayout.splitSide);
      expect(d.showMirror, isFalse);
    });

    test('完全展开 + 横向：独立横屏布局，绝不当半折叠', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(posture: PlayerPhysicalPosture.flat),
      );
      expect(d.form, PlayerForm.expandedLandscape);
      expect(d.controls, PlayerControlLayout.landscape);
      expect(d.showMirror, isFalse);
      expect(d.isSplit, isFalse);
    });

    test('完全展开 + 纵向：竖屏布局', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(
          posture: PlayerPhysicalPosture.flat,
          attitude: DeviceAttitude.portrait,
          size: portraitWindow,
        ),
      );
      expect(d.form, PlayerForm.expandedPortrait);
      expect(d.showMirror, isFalse);
    });

    test('合盖（外屏）：覆盖布局，永不镜像', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(posture: PlayerPhysicalPosture.folded),
      );
      expect(d.form, PlayerForm.coverLandscape);
      expect(d.showMirror, isFalse);
    });

    test('传感器缺失：方向降级到窗口，并要求不干预系统方向', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(attitude: DeviceAttitude.unknown, sensor: false),
      );
      expect(d.requestedOrientations, isEmpty);
      expect(d.fallbackReason, 'no-sensor');
      expect(d.confidence, lessThan(1.0));
    });

    test('平放（attitude unknown 但传感器可用）：降级原因写清楚', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(attitude: DeviceAttitude.unknown, sensor: true),
      );
      expect(d.fallbackReason, 'attitude-flat');
      expect(d.requestedOrientations, isEmpty);
    });

    test('折叠线方向未知：按书本式横折推定，但标记 hingeAssumed', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        input(line: 'UNAVAILABLE'),
      );
      expect(d.form, PlayerForm.halfFoldHorizontal);
      expect(d.hingeAssumed, isTrue);
    });

    test('有真实铰链几何：不加 hingeAssumed、置信度更高', () {
      final PlayerLayoutDecision noGeom = PlayerLayoutDecision.resolvePosture(input());
      final PlayerLayoutDecision withGeom = PlayerLayoutDecision.resolvePosture(
        input(bounds: const Rect.fromLTWH(0, 400, 800, 2)),
      );
      expect(withGeom.hingeAssumed, isFalse);
      expect(withGeom.confidence, greaterThan(noGeom.confidence));
    });

    test('Insets 从可用空间里扣掉，不用固定尺寸', () {
      final PlayerLayoutDecision d = PlayerLayoutDecision.resolvePosture(
        PlayerPostureInput(
          physicalPosture: PlayerPhysicalPosture.flat,
          windowSize: const Size(800, 600),
          attitude: DeviceAttitude.landscape,
          insets: const EdgeInsets.only(top: 24, bottom: 16),
          sensorAvailable: true,
        ),
      );
      expect(d.availableSize.height, closeTo(560, 0.01));
    });
  });
}
