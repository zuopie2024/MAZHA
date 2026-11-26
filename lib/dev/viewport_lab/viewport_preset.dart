import 'package:flutter/widgets.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';

/// 开发用视口预设：**样本，不是生产配置**。
///
/// 每个预设只描述「一个窗口长什么样」：逻辑尺寸、Insets、折叠姿态、折痕矩形。
/// 运行时布局一律走 `decideLayout()`，预设只用于在实验页里观察不同约束下的结果。
@immutable
class ViewportPreset {
  const ViewportPreset({
    required this.label,
    required this.size,
    this.insets = EdgeInsets.zero,
    this.posture = FoldPosture.unknown,
    this.hinge,
    this.hingeAxis,
    this.separating = true,
  });

  final String label;
  final Size size;
  final EdgeInsets insets;
  final FoldPosture posture;
  final Rect? hinge;
  final HingeAxis? hingeAxis;
  final bool separating;

  bool get isFoldable => hinge != null;

  ViewportPreset copyWith({
    String? label,
    Size? size,
    EdgeInsets? insets,
    FoldPosture? posture,
    Rect? hinge,
    HingeAxis? hingeAxis,
    bool? separating,
  }) {
    return ViewportPreset(
      label: label ?? this.label,
      size: size ?? this.size,
      insets: insets ?? this.insets,
      posture: posture ?? this.posture,
      hinge: hinge ?? this.hinge,
      hingeAxis: hingeAxis ?? this.hingeAxis,
      separating: separating ?? this.separating,
    );
  }

  /// 该预设对应的折叠环境（供热力图/避让演示使用）。
  FoldEnvironment toEnvironment() {
    if (posture == FoldPosture.unknown) return FoldEnvironment.unavailable;
    return FoldEnvironment(
      posture: posture,
      source: FoldSource.mediaQuery,
      available: true,
      hinge: hinge,
      hingeAxis: hingeAxis,
      separating: separating && hinge != null,
      detail: <String>['preset:$label'],
    );
  }

  /// 自定义视口：宽高 + 可选 Insets/折痕。
  static ViewportPreset custom({
    required double widthDp,
    required double heightDp,
    EdgeInsets insets = EdgeInsets.zero,
    FoldPosture posture = FoldPosture.unknown,
    Rect? hinge,
    HingeAxis? hingeAxis,
  }) {
    return ViewportPreset(
      label: '自定义 ${widthDp.toStringAsFixed(0)}×${heightDp.toStringAsFixed(0)}',
      size: Size(widthDp, heightDp),
      insets: insets,
      posture: posture,
      hinge: hinge,
      hingeAxis: hingeAxis,
    );
  }

  // ---- Fold6 两组样本（实测值，仅作样本） ----
  static const ViewportPreset fold6InnerPortrait = ViewportPreset(
    label: 'Fold6 内屏竖屏 707.0×822.9',
    size: Size(707.0, 822.9),
    posture: FoldPosture.flat,
  );

  static const ViewportPreset fold6OuterPortrait = ViewportPreset(
    label: 'Fold6 外屏竖屏 368.8×905.1',
    size: Size(368.8, 905.1),
    posture: FoldPosture.folded,
  );

  /// 书本式半展开：竖折痕位于窗口中部，厚 24dp。
  static const ViewportPreset fold6HalfOpened = ViewportPreset(
    label: 'Fold6 半展开（书）353.5+24+353.5',
    size: Size(707.0, 822.9),
    posture: FoldPosture.halfOpened,
    hinge: Rect.fromLTRB(353.5, 0, 377.5, 822.9),
    hingeAxis: HingeAxis.vertical,
  );

  /// 桌面式半展开：横折痕把可用内容压到上半屏。
  static const ViewportPreset fold6Tabletop = ViewportPreset(
    label: 'Fold6 桌面式 707.0×822.9（横折痕 b=536）',
    size: Size(707.0, 822.9),
    posture: FoldPosture.halfOpened,
    hinge: Rect.fromLTRB(0, 536, 707.0, 560),
    hingeAxis: HingeAxis.horizontal,
  );

  // ---- 非折叠样本 ----
  static const ViewportPreset phonePortrait = ViewportPreset(
    label: '普通手机竖屏 411×891',
    size: Size(411, 891),
    posture: FoldPosture.flat,
  );

  static const ViewportPreset phoneLandscape = ViewportPreset(
    label: '普通手机横屏 891×411',
    size: Size(891, 411),
    posture: FoldPosture.flat,
  );

  static const ViewportPreset tabletPortrait = ViewportPreset(
    label: '平板竖屏 800×1280',
    size: Size(800, 1280),
    posture: FoldPosture.flat,
  );

  static const ViewportPreset tabletLandscape = ViewportPreset(
    label: '平板横屏 1280×800',
    size: Size(1280, 800),
    posture: FoldPosture.flat,
  );

  static const ViewportPreset splitWindow = ViewportPreset(
    label: '分屏 512×768',
    size: Size(512, 768),
    posture: FoldPosture.flat,
  );

  static const ViewportPreset watchLike = ViewportPreset(
    label: '极窄 320×360',
    size: Size(320, 360),
    posture: FoldPosture.flat,
  );

  /// 实验页默认轮播顺序。
  static const List<ViewportPreset> samples = <ViewportPreset>[
    fold6InnerPortrait,
    fold6OuterPortrait,
    fold6HalfOpened,
    fold6Tabletop,
    phonePortrait,
    phoneLandscape,
    tabletPortrait,
    tabletLandscape,
    splitWindow,
    watchLike,
  ];

  @override
  String toString() => 'ViewportPreset($label, $size)';
}
