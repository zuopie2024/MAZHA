import 'package:flutter/widgets.dart';

import 'player_window.dart';

/// 播放器要呈现的**形态**。
///
/// 与 [PlayerLayoutState] 的区别：后者描述窗口/导航骨架（由窗口启发式得出），
/// 这里描述**播放器自己怎么摆**，并且把「物理姿态」和「方向」当作输入而不是猜测。
enum PlayerForm {
  /// A. 完整展开竖屏。
  expandedPortrait,

  /// B. 完整展开横屏。
  expandedLandscape,

  /// C. 半折叠桌面模式：水平铰链，上下分区（上视频 / 下倒影+控件）。
  halfFoldHorizontal,

  /// D. 半折叠横向持握：垂直铰链，左右分区。
  halfFoldVertical,

  /// E. 外屏竖屏。
  coverPortrait,

  /// E. 外屏横屏。
  coverLandscape,
}

/// 控件怎么排。倒影区与视频区共用同一份控件，只是容器不同。
enum PlayerControlLayout {
  /// 竖屏整屏：顶部行 + 中央三键 + 底部进度。
  portrait,

  /// 横屏整屏：左右留白更少，控件贴边，进度条更宽。
  landscape,

  /// 半折叠（水平铰链）：控件只落在下半屏。
  splitBottom,

  /// 半折叠（垂直铰链）：控件只落在侧边分区。
  splitSide,
}

/// 播放器布局决策的唯一入口。
///
/// 设计约束（P8.2）：
/// - **确定性**：同样的输入必须给出同样的输出；
/// - **不猜**：拿不到铰链几何就明说 [hingeAssumed]，不把估值当真实数据；
/// - **不把窗口窄当半折叠**：只有 `posture == halfOpen` 才可能是折叠形态；
/// - 所有判断只依赖姿态/方向/窗口约束/铰链，**不看机型、不做固定 dp 匹配**。
@immutable
class PlayerLayoutDecision {
  const PlayerLayoutDecision({
    required this.form,
    required this.availableSize,
    required this.controls,
    required this.showMirror,
    required this.mirrorAxis,
    required this.splitRatio,
    required this.reason,
    this.hingeAssumed = false,
  });

  /// 最终形态。
  final PlayerForm form;

  /// 扣掉系统 Insets 之后真正可用的空间（决定按钮密度、进度条宽度）。
  final Size availableSize;

  /// 控件排列方式。
  final PlayerControlLayout controls;

  /// 是否画下半屏（或侧边）真实视频镜像。
  final bool showMirror;

  /// 镜像与视频的分区方向：[Axis.horizontal] = 上下分区，[Axis.vertical] = 左右分区。
  final Axis mirrorAxis;

  /// 视频区占比（0.1–0.9）。
  final double splitRatio;

  /// 决策理由，直接进日志：`PLAYERWIN form=... reason=...`。
  final String reason;

  /// 铰链方向是**推定**的（系统没给），不是真实读数。
  final bool hingeAssumed;

  bool get isSplit =>
      form == PlayerForm.halfFoldHorizontal || form == PlayerForm.halfFoldVertical;

  /// 视频区应保持原始宽高比（不拉伸），镜像区永远 `BoxFit.cover` 之外不再变形。
  bool get keepVideoAspect => true;

  @override
  String toString() =>
      'PlayerLayoutDecision(${form.name}, mirror=$showMirror, '
      'axis=${mirrorAxis.name}, controls=${controls.name}, '
      'reason=$reason${hingeAssumed ? ", hingeAssumed" : ""})';

  /// 由真实窗口数据 + 物理姿态解析出唯一形态。
  ///
  /// [posture] 来自系统 `FoldingFeature.state`（见 [PlayerWindowInfo.posture]）。
  /// [fold] / [hingeAxis] / [hingeBounds] 为几何补充，可能全为 unknown —— 这在
  /// 三星 Fold 上是常态（`fold=unknown hinge=none`）。
  /// [windowSize] 是应用窗口在**当前方向**下的 dp 尺寸。
  /// [insets] 是系统状态栏/导航条/刘海。
  static PlayerLayoutDecision resolve({
    /// Jetpack WindowManager 通过 `m3catvod/fold_probe` 报上来的真实铰链；
    /// MediaQuery 在三星上常常拿不到 DisplayFeature，这一路才是权威值。
    Axis? probeHingeAxis,
    Rect? probeHingeBounds,
    required PlayerPhysicalPosture posture,
    required Size windowSize,
    EdgeInsets insets = EdgeInsets.zero,
    FoldPresence fold = FoldPresence.unknown,
    HingeAxis hingeAxis = HingeAxis.none,
    Rect? hingeBounds,
    double splitRatio = 0.5,
  }) {
    final Size available = Size(
      (windowSize.width - insets.horizontal).clamp(0, double.infinity),
      (windowSize.height - insets.vertical).clamp(0, double.infinity),
    );
    final bool wide = available.width >= available.height;
    final double ratio = splitRatio.clamp(0.35, 0.7);

    // Jetpack WindowManager 的 FoldingFeature 优先于 MediaQuery（三星常不给 DisplayFeature）。
    final FoldPresence effectiveFold = probeHingeBounds != null
        ? FoldPresence.hinge
        : fold;
    final HingeAxis effectiveAxis = switch (probeHingeAxis) {
      Axis.vertical => HingeAxis.vertical,
      Axis.horizontal => HingeAxis.horizontal,
      null => hingeAxis,
    };
    final Rect? effectiveBounds = probeHingeBounds ?? hingeBounds;

    // 1) 明确合盖（外屏）：永远不镜像。
    if (posture == PlayerPhysicalPosture.folded) {
      return PlayerLayoutDecision(
        form: wide ? PlayerForm.coverLandscape : PlayerForm.coverPortrait,
        availableSize: available,
        controls:
            wide ? PlayerControlLayout.landscape : PlayerControlLayout.portrait,
        showMirror: false,
        mirrorAxis: Axis.horizontal,
        splitRatio: ratio,
        reason: 'posture=folded -> cover',
      );
    }

    // 2) 真实半折叠：分区方向由铰链决定。
    if (posture == PlayerPhysicalPosture.halfOpen) {
      final bool hasHinge =
          effectiveFold == FoldPresence.hinge && effectiveBounds != null;
      if (hasHinge) {
        final bool verticalHinge = effectiveAxis == HingeAxis.vertical;
        return PlayerLayoutDecision(
          form: verticalHinge
              ? PlayerForm.halfFoldVertical
              : PlayerForm.halfFoldHorizontal,
          availableSize: available,
          controls: verticalHinge
              ? PlayerControlLayout.splitSide
              : PlayerControlLayout.splitBottom,
          showMirror: true,
          mirrorAxis: verticalHinge ? Axis.vertical : Axis.horizontal,
          splitRatio: ratio,
          reason: 'posture=halfOpen + hinge=${verticalHinge ? "vertical" : "horizontal"}',
        );
      }
      // 系统只给姿态、不给几何（Fold6 实测）：按书本式横折的既有事实降级，
      // 但**标记为推定**，绝不冒充真实铰链读数。
      return PlayerLayoutDecision(
        form: PlayerForm.halfFoldHorizontal,
        availableSize: available,
        controls: PlayerControlLayout.splitBottom,
        showMirror: true,
        mirrorAxis: Axis.horizontal,
        splitRatio: ratio,
        reason: 'posture=halfOpen, hinge unknown -> assume horizontal',
        hingeAssumed: true,
      );
    }

    // 3) 摊平 / 未知：纯方向决定。
    final bool landscape = wide;
    return PlayerLayoutDecision(
      form:
          landscape ? PlayerForm.expandedLandscape : PlayerForm.expandedPortrait,
      availableSize: available,
      controls:
          landscape ? PlayerControlLayout.landscape : PlayerControlLayout.portrait,
      showMirror: false,
      mirrorAxis: Axis.horizontal,
      splitRatio: ratio,
      reason: 'posture=${posture.name} -> ${landscape ? "landscape" : "portrait"}',
    );
  }

  /// 直接从窗口模型解析（播放器只调这一个）。
  static PlayerLayoutDecision of(
    PlayerWindowInfo window, {
    EdgeInsets insets = EdgeInsets.zero,
    double splitRatio = 0.5,
    Axis? probeHingeAxis,
    Rect? probeHingeBounds,
  }) =>
      resolve(
        posture: window.posture,
        windowSize: window.size,
        insets: insets,
        fold: window.fold,
        hingeAxis: window.hingeAxis,
        hingeBounds: window.hingeBounds,
        splitRatio: splitRatio,
        probeHingeAxis: probeHingeAxis,
        probeHingeBounds: probeHingeBounds,
      );
}
