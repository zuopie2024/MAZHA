import 'dart:ui' show Rect, Size;

import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';
import 'package:m3_catvod/adaptive/layout_decision.dart';

void main() {
  group('P0-A 布局决策：窗口尺寸', () {
    test('小窗口 → 单栏 compact', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(368.8, 905.1),
        requirement: LayoutRequirement.listDetail,
      );
      expect(d.paneCount, 1);
      expect(d.densityTier, DensityTier.compact);
      expect(d.shortHeight, isFalse);
      expect(d.contentSize.width, closeTo(368.8, 0.01));
    });

    test('中等窗口 707dp → 双栏 standard', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(707.0, 822.9),
        requirement: LayoutRequirement.listDetail,
      );
      expect(d.paneCount, 2, reason: '2×300 + 24 = 624 ≤ 707');
      expect(d.densityTier, DensityTier.standard);
      expect(d.paneWidth, closeTo((707.0 - 24) / 2, 0.01));
    });

    test('大窗口 1280dp → 三栏 spacious（≥1240 边界）', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(1280, 800),
        requirement: LayoutRequirement.threePane,
      );
      expect(d.paneCount, 3, reason: '3×280 + 2×24 = 888 ≤ 1280');
      expect(d.densityTier, DensityTier.spacious);
    });

    test('1100dp → 三栏 comfortable（900–1239 边界）', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(1100, 800),
        requirement: LayoutRequirement.threePane,
      );
      expect(d.paneCount, 3);
      expect(d.densityTier, DensityTier.comfortable);
    });

    test('超宽窗口 1800dp → 仍受 maxPanes 限制，档位 spacious', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(1800, 900),
        requirement: LayoutRequirement.threePane,
      );
      expect(d.paneCount, 3);
      expect(d.densityTier, DensityTier.spacious);
    });

    test('短高度窗口 → shortHeight 且降为 compact 密度档', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(905.1, 368.8),
        requirement: LayoutRequirement.listDetail,
      );
      expect(d.shortHeight, isTrue);
      expect(d.densityTier, DensityTier.compact);
      expect(d.contentSize.height, closeTo(368.8, 0.01));
    });
  });

  group('P0-A 布局决策：连续变化与 Insets', () {
    test('连续改变宽度：栏数单调不减，且每次都由同一公式算出', () {
      int previous = 0;
      for (double w = 280; w <= 1400; w += 20) {
        final LayoutDecision d = decideLayout(
          windowSize: Size(w, 900),
          requirement: LayoutRequirement.listDetail,
        );
        expect(d.paneCount, greaterThanOrEqualTo(previous));
        expect(d.paneCount, lessThanOrEqualTo(2));
        expect(
          d.paneCount,
          w >= 300 * 2 + 24 ? 2 : 1,
          reason: 'W=$w 应满足 2×300+24 门槛',
        );
        previous = d.paneCount;
      }
    });

    test('连续改变高度：只在 480dp 阈值处翻转 shortHeight', () {
      for (double h = 300; h <= 700; h += 10) {
        final LayoutDecision d = decideLayout(
          windowSize: Size(900, h),
          requirement: LayoutRequirement.listDetail,
        );
        expect(d.shortHeight, h < 480, reason: 'H=$h');
      }
    });

    test('Insets 变化：内容区变窄后可能退回单栏', () {
      final LayoutDecision wide = decideLayout(
        windowSize: const Size(700, 900),
        requirement: LayoutRequirement.listDetail,
        insets: EdgeInsets.zero,
      );
      final LayoutDecision inset = decideLayout(
        windowSize: const Size(700, 900),
        requirement: LayoutRequirement.listDetail,
        insets: const EdgeInsets.symmetric(horizontal: 100),
      );
      expect(wide.paneCount, 2);
      expect(inset.contentSize.width, closeTo(500, 0.01));
      expect(inset.paneCount, 1, reason: '500 < 624');
    });

    test('Insets 大于窗口时不产生负内容区', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(200, 200),
        requirement: LayoutRequirement.single,
        insets: const EdgeInsets.all(400),
      );
      expect(d.contentSize.width, greaterThanOrEqualTo(0));
      expect(d.contentSize.height, greaterThanOrEqualTo(0));
      expect(d.paneCount, 1);
    });
  });

  group('P0-A 布局决策：与设备标识无关', () {
    test('同一窗口尺寸 → 同一决策（不含隐藏状态）', () {
      final LayoutDecision a = decideLayout(
        windowSize: const Size(905.1, 368.8),
        requirement: LayoutRequirement.listDetail,
      );
      final LayoutDecision b = decideLayout(
        windowSize: const Size(905.1, 368.8),
        requirement: LayoutRequirement.listDetail,
      );
      expect(a.debugLabel, b.debugLabel);
      expect(a.paneCount, b.paneCount);
      expect(a.gutter, b.gutter);
    });

    test('折叠信息不可用时仍按窗口给出结论（不抛错、不降级为 0 栏）', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(707.0, 822.9),
        requirement: LayoutRequirement.listDetail,
        fold: FoldEnvironment.unavailable,
      );
      expect(d.fold.available, isFalse);
      expect(d.paneCount, 2);
      expect(d.hingeAvoidance, isFalse);
      expect(d.reasons.join(' '), contains('fold=unavailable'));
    });

    test('页面要求单栏时，即使窗口再宽也只有 1 栏', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(1600, 1000),
        requirement: LayoutRequirement.single,
      );
      expect(d.paneCount, 1);
      expect(d.paneWidth, closeTo(1600, 0.01));
    });

    test('沉浸页不占 gutter', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(905.1, 368.8),
        requirement: LayoutRequirement.immersive,
      );
      expect(d.paneCount, 1);
      expect(d.gutter, 0);
    });
  });

  group('P0-A 布局决策：铰链避让', () {
    const FoldEnvironment verticalHinge = FoldEnvironment(
      posture: FoldPosture.halfOpened,
      source: FoldSource.platformChannel,
      available: true,
      hinge: Rect.fromLTRB(353.5, 0, 377.5, 822.9),
      hingeAxis: HingeAxis.vertical,
      separating: true,
    );

    test('竖向铰链 → 双栏 + gutter 等于铰链厚度', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(707.0, 822.9),
        requirement: LayoutRequirement.listDetail,
        fold: verticalHinge,
      );
      expect(d.paneCount, 2);
      expect(d.hingeAvoidance, isTrue);
      expect(d.gutter, closeTo(24, 0.01));
      expect(d.hingeRegion, isNotNull);
      expect(d.reasons.join(' '), contains('hinge-avoid'));
    });

    test('横向铰链（桌面式）→ 记录横向避让与保留区', () {
      const FoldEnvironment tabletop = FoldEnvironment(
        posture: FoldPosture.halfOpened,
        source: FoldSource.mediaQuery,
        available: true,
        hinge: Rect.fromLTRB(0, 536, 707.0, 560),
        hingeAxis: HingeAxis.horizontal,
        separating: true,
      );
      final LayoutDecision d = decideLayout(
        windowSize: const Size(707.0, 822.9),
        requirement: LayoutRequirement.listDetail,
        fold: tabletop,
      );
      expect(d.hingeAvoidance, isTrue);
      expect(d.hingeAxis, HingeAxis.horizontal);
      expect(d.reasons.join(' '), contains('horizontal (tabletop)'));
    });

    test('展平姿态（无折痕）→ 不避让', () {
      const FoldEnvironment flat = FoldEnvironment(
        posture: FoldPosture.flat,
        source: FoldSource.mediaQuery,
        available: true,
      );
      final LayoutDecision d = decideLayout(
        windowSize: const Size(707.0, 822.9),
        requirement: LayoutRequirement.listDetail,
        fold: flat,
      );
      expect(d.hingeAvoidance, isFalse);
      expect(d.gutter, 24);
    });

    test('单栏页面不因铰链改 gutter', () {
      final LayoutDecision d = decideLayout(
        windowSize: const Size(707.0, 822.9),
        requirement: LayoutRequirement.single,
        fold: verticalHinge,
      );
      expect(d.hingeAvoidance, isFalse);
      expect(d.paneCount, 1);
    });
  });
}
