import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/player_layout_decision.dart';
import 'package:m3_catvod/ui/player/player_window.dart';

void main() {
  PlayerLayoutDecision decide({
    required PlayerPhysicalPosture posture,
    Size size = const Size(707, 823),
    EdgeInsets insets = EdgeInsets.zero,
    FoldPresence fold = FoldPresence.unknown,
    HingeAxis hinge = HingeAxis.none,
    Rect? bounds,
  }) =>
      PlayerLayoutDecision.resolve(
        posture: posture,
        windowSize: size,
        insets: insets,
        fold: fold,
        hingeAxis: hinge,
        hingeBounds: bounds,
      );

  group('五种形态', () {
    test('完整展开竖屏 → expandedPortrait，不镜像', () {
      final PlayerLayoutDecision d =
          decide(posture: PlayerPhysicalPosture.flat, size: const Size(707, 823));
      expect(d.form, PlayerForm.expandedPortrait);
      expect(d.controls, PlayerControlLayout.portrait);
      expect(d.showMirror, isFalse);
    });

    test('完整展开横屏 → expandedLandscape，不镜像', () {
      final PlayerLayoutDecision d =
          decide(posture: PlayerPhysicalPosture.flat, size: const Size(823, 707));
      expect(d.form, PlayerForm.expandedLandscape);
      expect(d.controls, PlayerControlLayout.landscape);
      expect(d.showMirror, isFalse);
    });

    test('半折叠 + 水平铰链 → 上下分区，镜像在下', () {
      final PlayerLayoutDecision d = decide(
        posture: PlayerPhysicalPosture.halfOpen,
        size: const Size(822.9, 707.0),
        fold: FoldPresence.hinge,
        hinge: HingeAxis.horizontal,
        bounds: const Rect.fromLTWH(0, 353.5, 822.9, 2),
      );
      expect(d.form, PlayerForm.halfFoldHorizontal);
      expect(d.controls, PlayerControlLayout.splitBottom);
      expect(d.mirrorAxis, Axis.horizontal);
      expect(d.showMirror, isTrue);
      expect(d.hingeAssumed, isFalse);
    });

    test('半折叠 + 垂直铰链 → 左右分区，镜像在侧', () {
      final PlayerLayoutDecision d = decide(
        posture: PlayerPhysicalPosture.halfOpen,
        size: const Size(823, 707),
        fold: FoldPresence.hinge,
        hinge: HingeAxis.vertical,
        bounds: const Rect.fromLTWH(411, 0, 2, 707),
      );
      expect(d.form, PlayerForm.halfFoldVertical);
      expect(d.controls, PlayerControlLayout.splitSide);
      expect(d.mirrorAxis, Axis.vertical);
      // P8.3/P8.4 规范：纵向折叠线是左右分区，**不使用上下倒影**。
      expect(d.showMirror, isFalse);
    });

    test('外屏（folded）竖/横都不镜像', () {
      expect(
        decide(posture: PlayerPhysicalPosture.folded, size: const Size(369, 905)).form,
        PlayerForm.coverPortrait,
      );
      final PlayerLayoutDecision land =
          decide(posture: PlayerPhysicalPosture.folded, size: const Size(905, 369));
      expect(land.form, PlayerForm.coverLandscape);
      expect(land.showMirror, isFalse);
    });
  });

  group('未知信息的降级', () {
    test('半折叠但系统不给铰链几何 → 按书本式横折降级，并标记为推定', () {
      final PlayerLayoutDecision d = decide(
        posture: PlayerPhysicalPosture.halfOpen,
        size: const Size(822.9, 707.0),
      );
      expect(d.form, PlayerForm.halfFoldHorizontal);
      expect(d.showMirror, isTrue);
      expect(d.hingeAssumed, isTrue);
      expect(d.reason, contains('hinge unknown'));
    });

    test('姿态未知 → 只按窗口方向，不猜半折叠', () {
      final PlayerLayoutDecision d =
          decide(posture: PlayerPhysicalPosture.unknown, size: const Size(400, 900));
      expect(d.form, PlayerForm.expandedPortrait);
      expect(d.showMirror, isFalse);
    });

    test('窄窗口不等于半折叠', () {
      final PlayerLayoutDecision d =
          decide(posture: PlayerPhysicalPosture.flat, size: const Size(320, 800));
      expect(d.showMirror, isFalse);
      expect(d.form, PlayerForm.expandedPortrait);
    });
  });

  group('其它约束', () {
    test('可用尺寸扣掉系统 Insets', () {
      final PlayerLayoutDecision d = decide(
        posture: PlayerPhysicalPosture.flat,
        size: const Size(707, 823),
        insets: const EdgeInsets.only(top: 32, bottom: 24),
      );
      expect(d.availableSize.height, closeTo(823 - 56, 0.001));
      expect(d.availableSize.width, closeTo(707, 0.001));
    });

    test('同样输入必须给同样输出（确定性）', () {
      final PlayerLayoutDecision a =
          decide(posture: PlayerPhysicalPosture.halfOpen);
      final PlayerLayoutDecision b =
          decide(posture: PlayerPhysicalPosture.halfOpen);
      expect(a.form, b.form);
      expect(a.mirrorAxis, b.mirrorAxis);
      expect(a.controls, b.controls);
      expect(a.splitRatio, b.splitRatio);
    });

    test('视频始终保比例（不拉伸）', () {
      expect(decide(posture: PlayerPhysicalPosture.halfOpen).keepVideoAspect, isTrue);
      expect(
        decide(posture: PlayerPhysicalPosture.flat, size: const Size(823, 707))
            .keepVideoAspect,
        isTrue,
      );
    });
  });

  test('真实半折叠 + Jetpack 报来纵向铰链 → 左右分区、不用上下倒影', () {
    final PlayerLayoutDecision d = PlayerLayoutDecision.resolve(
      posture: PlayerPhysicalPosture.halfOpen,
      windowSize: const Size(707, 822.9),
      probeHingeAxis: Axis.vertical,
      probeHingeBounds: const Rect.fromLTWH(352, 0, 2, 822.9),
    );
    expect(d.form, PlayerForm.halfFoldVertical);
    expect(d.controls, PlayerControlLayout.splitSide);
    expect(d.mirrorAxis, Axis.vertical);
  });

  test('真实半折叠 + Jetpack 报来横向铰链 → 上下分区 + 倒影', () {
    final PlayerLayoutDecision d = PlayerLayoutDecision.resolve(
      posture: PlayerPhysicalPosture.halfOpen,
      windowSize: const Size(822.9, 707.0),
      probeHingeAxis: Axis.horizontal,
      probeHingeBounds: const Rect.fromLTWH(0, 353.5, 822.9, 2),
    );
    expect(d.form, PlayerForm.halfFoldHorizontal);
    expect(d.controls, PlayerControlLayout.splitBottom);
    expect(d.showMirror, isTrue);
    expect(d.mirrorAxis, Axis.horizontal);
  });

  test('Jetpack 没报铰链时仍然是真实的半折叠（不因缺 bounds 退化）', () {
    final PlayerLayoutDecision d = PlayerLayoutDecision.resolve(
      posture: PlayerPhysicalPosture.halfOpen,
      windowSize: const Size(822.9, 707.0),
    );
    expect(d.form, PlayerForm.halfFoldHorizontal);
    expect(d.showMirror, isTrue);
    expect(d.hingeAssumed, isTrue);
  });
}
