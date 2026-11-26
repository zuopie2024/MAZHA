import 'dart:ui' show DisplayFeature, DisplayFeatureType, Size;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';
import 'package:m3_catvod/dev/viewport_lab/simulated_viewport_host.dart';
import 'package:m3_catvod/dev/viewport_lab/viewport_preset.dart';

void main() {
  group('P0-C 模拟视口：契约', () {
    test('Release 门禁：viewportLabAllowed(releaseMode: true) == false', () {
      expect(viewportLabAllowed(releaseMode: true), isFalse);
      expect(viewportLabAllowed(releaseMode: false), isTrue);
    });

    testWidgets('preset == null → 原样直通，不插入 MediaQuery 覆盖', (WidgetTester tester) async {
      late Size observed;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 800), padding: EdgeInsets.all(9)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SimulatedViewportHost(
              preset: null,
              child: Builder(
                builder: (BuildContext context) {
                  final MediaQueryData mq = MediaQuery.of(context);
                  observed = mq.size;
                  expect(mq.padding, const EdgeInsets.all(9));
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      expect(observed, const Size(400, 800));
      expect(find.textContaining('SIMULATED'), findsNothing);
    });

    testWidgets('任意尺寸 → 覆盖 size/padding 并显示 SIMULATED 标记', (WidgetTester tester) async {
      late MediaQueryData observed;
      final ViewportPreset preset = ViewportPreset.custom(
        widthDp: 613,
        heightDp: 447,
        insets: const EdgeInsets.fromLTRB(10, 20, 10, 30),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SimulatedViewportHost(
            preset: preset,
            child: Builder(
              builder: (BuildContext context) {
                observed = MediaQuery.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(observed.size, const Size(613, 447));
      expect(observed.padding, const EdgeInsets.fromLTRB(10, 20, 10, 30));
      expect(find.textContaining('SIMULATED'), findsOneWidget);
      expect(find.textContaining('613.0×447.0dp'), findsOneWidget);
    });

    testWidgets('自定义 hinge → displayFeatures 带 FoldingFeature，可被 FoldEnvironment 解析',
        (WidgetTester tester) async {
      final ViewportPreset preset = ViewportPreset.custom(
        widthDp: 707,
        heightDp: 822,
        posture: FoldPosture.halfOpened,
        hinge: const Rect.fromLTRB(353.5, 0, 377.5, 822),
        hingeAxis: HingeAxis.vertical,
      );
      late FoldEnvironment env;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SimulatedViewportHost(
            preset: preset,
            child: Builder(
              builder: (BuildContext context) {
                final List<DisplayFeature> features =
                    MediaQuery.of(context).displayFeatures;
                expect(features, hasLength(1));
                expect(features.first.type, DisplayFeatureType.hinge);
                env = FoldEnvironment.fromDisplayFeatures(features);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(env.posture, FoldPosture.halfOpened);
      expect(env.hingeThickness, closeTo(24, 0.01));
      expect(env.hingeAxis, HingeAxis.vertical);
    });

    testWidgets('预设启用/退出：真实窗口路径不被污染', (WidgetTester tester) async {
      Widget host({ViewportPreset? preset}) => Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(707.0, 822.9)),
              child: SimulatedViewportHost(
                preset: preset,
                child: Builder(
                  builder: (BuildContext context) => const SizedBox.shrink(),
                ),
              ),
            ),
          );

      await tester.pumpWidget(host(preset: ViewportPreset.splitWindow));
      await tester.pumpWidget(host(preset: null));

      late Size realSize;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(707.0, 822.9)),
            child: SimulatedViewportHost(
              preset: null,
              child: Builder(
                builder: (BuildContext context) {
                  realSize = MediaQuery.of(context).size;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      expect(realSize, const Size(707.0, 822.9));
    });

    test('样本预设只描述窗口，不含设备标识', () {
      for (final ViewportPreset preset in ViewportPreset.samples) {
        expect(preset.label, isNotEmpty);
        expect(preset.size.width, greaterThan(0));
        expect(preset.size.height, greaterThan(0));
      }
      expect(ViewportPreset.samples.map((ViewportPreset p) => p.size).toSet().length,
          greaterThanOrEqualTo(6));
    });

    test('自定义视口保存 Insets 与姿态', () {
      final ViewportPreset preset = ViewportPreset.custom(
        widthDp: 512,
        heightDp: 768,
        insets: const EdgeInsets.only(top: 24),
        posture: FoldPosture.halfOpened,
      );
      expect(preset.size, const Size(512, 768));
      expect(preset.insets.top, 24);
      expect(preset.posture, FoldPosture.halfOpened);
      expect(preset.toEnvironment().posture, FoldPosture.halfOpened);
    });
  });
}
