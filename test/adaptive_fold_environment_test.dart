import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType, Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';

void main() {
  group('P0-B 折叠环境：姿态语义', () {
    test('无 displayFeatures → unknown（不是 flat）', () {
      final FoldEnvironment env =
          FoldEnvironment.fromDisplayFeatures(const <DisplayFeature>[]);
      expect(env.posture, FoldPosture.unknown);
      expect(env.available, isFalse);
      expect(env.source, FoldSource.none);
      expect(env.hasHinge, isFalse);
    });

    test('flat：fold feature、bounds 退化、postureFlat', () {
      final FoldEnvironment env = FoldEnvironment.fromDisplayFeatures(
        <DisplayFeature>[
          const DisplayFeature(
            bounds: Rect.zero,
            type: DisplayFeatureType.fold,
            state: DisplayFeatureState.postureFlat,
          ),
        ],
      );
      expect(env.posture, FoldPosture.flat);
      expect(env.available, isTrue);
      expect(env.hinge, isNull, reason: '退化 bounds 不应被当成铰链矩形');
      expect(env.hingeAxis, isNull);
    });

    test('FOLDED：桥报告的 posture 直接映射，不猜窗口宽度', () {
      final FoldEnvironment env = FoldEnvironment.fromPlatformSnapshot(
        <String, Object>{
          'density': 2.625,
          'posture': 'FOLDED',
          'features': const <Object>[],
        },
      );
      expect(env.posture, FoldPosture.folded);
      expect(env.available, isTrue);
      expect(env.source, FoldSource.platformChannel);
    });

    test('halfOpened：半展开被保留为独立状态', () {
      final FoldEnvironment env = FoldEnvironment.fromDisplayFeatures(
        <DisplayFeature>[
          const DisplayFeature(
            bounds: Rect.fromLTRB(353.5, 0, 377.5, 822.9),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureHalfOpened,
          ),
        ],
      );
      expect(env.posture, FoldPosture.halfOpened);
      expect(env.separating, isTrue);
      expect(env.hingeThickness, closeTo(24, 0.01));
      expect(env.hingeAxis, HingeAxis.vertical);
    });

    test('桥未给 posture（UNKNOWN）→ available=false，不伪造 flat', () {
      final FoldEnvironment env = FoldEnvironment.fromPlatformSnapshot(
        <String, Object>{
          'density': 2.625,
          'posture': 'UNKNOWN',
          'features': const <Object>[],
        },
      );
      expect(env.posture, FoldPosture.unknown);
      expect(env.available, isFalse);
    });
  });

  group('P0-B 折叠环境：铰链几何', () {
    test('竖向铰链：px → dp，轴向 vertical', () {
      final FoldEnvironment env = FoldEnvironment.fromPlatformSnapshot(
        <String, Object>{
          'density': 2.625,
          'posture': 'HALF_OPEN',
          'features': <Object>[
            <String, Object>{
              'kind': 'FoldingFeature',
              'type': 'HINGE',
              'state': 'HALF_OPENED',
              'orientation': 'VERTICAL',
              'isSeparating': true,
              'occlusionType': 'NONE',
              'left': 928,
              'top': 0,
              'right': 991,
              'bottom': 2160,
            },
          ],
        },
      );
      expect(env.hinge, isNotNull);
      expect(env.hinge!.left, closeTo(928 / 2.625, 0.01));
      expect(env.hingeThickness, closeTo(63 / 2.625, 0.01));
      expect(env.hingeAxis, HingeAxis.vertical);
      expect(env.separating, isTrue);
    });

    test('横向铰链：轴向 horizontal，厚度取高度', () {
      final FoldEnvironment env = FoldEnvironment.fromDisplayFeatures(
        <DisplayFeature>[
          const DisplayFeature(
            bounds: Rect.fromLTRB(0, 536, 707, 560),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureHalfOpened,
          ),
        ],
      );
      expect(env.hingeAxis, HingeAxis.horizontal);
      expect(env.hingeThickness, closeTo(24, 0.01));
    });

    test('铰链尺寸变化会被如实反映（不做缓存）', () {
      FoldEnvironment at(int widthPx) => FoldEnvironment.fromPlatformSnapshot(
            <String, Object>{
              'density': 2.0,
              'posture': 'HALF_OPEN',
              'features': <Object>[
                <String, Object>{
                  'kind': 'FoldingFeature',
                  'type': 'HINGE',
                  'orientation': 'VERTICAL',
                  'isSeparating': true,
                  'left': 700,
                  'top': 0,
                  'right': 700 + widthPx,
                  'bottom': 1600,
                },
              ],
            },
          );
      expect(at(20).hingeThickness, closeTo(10, 0.01));
      expect(at(60).hingeThickness, closeTo(30, 0.01));
    });

    test('无铰链信息但姿态可用：hasHinge=false 且不参与避让', () {
      final FoldEnvironment env = FoldEnvironment.fromPlatformSnapshot(
        <String, Object>{
          'density': 2.625,
          'posture': 'FLAT',
          'features': const <Object>[],
        },
      );
      expect(env.posture, FoldPosture.flat);
      expect(env.hasHinge, isFalse);
      expect(env.hingeThickness, isNull);
    });
  });

  group('P0-B 折叠环境：posture 变化与来源优先级', () {
    test('posture 变化：flat → halfOpened → folded 各自可表达', () {
      FoldEnvironment flat() => FoldEnvironment.fromDisplayFeatures(
            <DisplayFeature>[
              const DisplayFeature(
                bounds: Rect.zero,
                type: DisplayFeatureType.fold,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          );
      FoldEnvironment half() => FoldEnvironment.fromDisplayFeatures(
            <DisplayFeature>[
              const DisplayFeature(
                bounds: Rect.fromLTRB(350, 0, 374, 800),
                type: DisplayFeatureType.fold,
                state: DisplayFeatureState.postureHalfOpened,
              ),
            ],
          );
      FoldEnvironment folded() => FoldEnvironment.fromPlatformSnapshot(
            <String, Object>{'density': 2.625, 'posture': 'FOLDED'},
          );

      expect(flat().posture, FoldPosture.flat);
      expect(half().posture, FoldPosture.halfOpened);
      expect(folded().posture, FoldPosture.folded);
      expect(<FoldPosture>{flat().posture, half().posture, folded().posture}.length, 3);
    });

    test('resolve：平台桥可用时优先于 MediaQuery', () {
      final FoldEnvironment env = FoldEnvironment.resolve(
        platformSnapshot: <String, Object>{
          'density': 2.0,
          'posture': 'HALF_OPEN',
          'features': <Object>[
            <String, Object>{
              'kind': 'FoldingFeature',
              'type': 'HINGE',
              'orientation': 'VERTICAL',
              'isSeparating': true,
              'left': 400,
              'top': 0,
              'right': 440,
              'bottom': 1600,
            },
          ],
        },
        displayFeatures: <DisplayFeature>[
          const DisplayFeature(
            bounds: Rect.zero,
            type: DisplayFeatureType.fold,
            state: DisplayFeatureState.postureFlat,
          ),
        ],
      );
      expect(env.source, FoldSource.platformChannel);
      expect(env.posture, FoldPosture.halfOpened);
      expect(env.hingeThickness, closeTo(20, 0.01));
    });

    test('resolve：桥不可用 → 回退 MediaQuery', () {
      final FoldEnvironment env = FoldEnvironment.resolve(
        platformSnapshot: <String, Object>{
          'density': 2.0,
          'posture': 'UNKNOWN',
        },
        displayFeatures: <DisplayFeature>[
          const DisplayFeature(
            bounds: Rect.zero,
            type: DisplayFeatureType.fold,
            state: DisplayFeatureState.postureFlat,
          ),
        ],
      );
      expect(env.source, FoldSource.mediaQuery);
      expect(env.posture, FoldPosture.flat);
    });

    test('resolve：两者都没有 → unavailable', () {
      final FoldEnvironment env = FoldEnvironment.resolve();
      expect(env, FoldEnvironment.unavailable);
      expect(env.available, isFalse);
    });

    test('遮挡型折痕标记 occluded，供页面避让', () {
      final FoldEnvironment env = FoldEnvironment.fromPlatformSnapshot(
        <String, Object>{
          'density': 2.0,
          'posture': 'HALF_OPEN',
          'features': <Object>[
            <String, Object>{
              'kind': 'FoldingFeature',
              'type': 'HINGE',
              'orientation': 'VERTICAL',
              'isSeparating': true,
              'occlusionType': 'FULL',
              'left': 400,
              'top': 0,
              'right': 440,
              'bottom': 1600,
            },
          ],
        },
      );
      expect(env.occluded, isTrue);
    });
  });
}
