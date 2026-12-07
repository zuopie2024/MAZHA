import 'dart:math' as math;

import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter/widgets.dart';

import 'player_attitude.dart';
import 'player_window.dart';

/// 播放器要呈现的**形态**。
///
/// 与 [PlayerLayoutState] 的区别：后者描述窗口/导航骨架（由窗口启发式得出），
/// 这里描述**播放器自己怎么摆**，并且把「物理姿态」「物理方向」「窗口方向」
/// 当作三个独立输入，而不是互相顶替。
enum PlayerForm {
  /// A. 完整展开竖屏。
  expandedPortrait,

  /// B. 完整展开横屏（真正吃满横向空间，不是把竖屏转 90°）。
  expandedLandscape,

  /// C. 半折叠 + 横向使用（或铰链横跨窗口宽度）：横向画布内部的上下分区。
  halfFoldHorizontal,

  /// D. 半折叠 + 竖向使用（铰链纵贯窗口高度）：左右分区。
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

  /// 横屏整屏：控件贴边，进度条更宽。
  landscape,

  /// 半折叠（上下分区）：控件只落在下半区。
  splitBottom,

  /// 半折叠（左右分区）：控件只落在侧边分区。
  splitSide,
}

/// 窗口（应用画布）自己的宽高关系。**不等于**设备物理方向。
enum PlayerWindowOrientation { portrait, landscape }

/// 一次决策需要的全部输入。字段都是「谁给的」写清楚的实测值。
@immutable
class PlayerPostureInput {
  const PlayerPostureInput({
    required this.physicalPosture,
    required this.windowSize,
    this.attitude = DeviceAttitude.unknown,
    this.windowOrientation,
    this.displayRotationDegrees = -1,
    this.insets = EdgeInsets.zero,
    this.foldingState = 'UNAVAILABLE',
    this.foldingLineOrientation = 'UNAVAILABLE',
    this.isSeparating = false,
    this.hingeBounds,
    this.sensorAvailable = false,
  });

  /// 来自 Jetpack `FoldingFeature.state`（halfOpen/flat/folded/unknown）。
  final PlayerPhysicalPosture physicalPosture;

  /// 应用窗口尺寸（dp，当前方向）。
  final Size windowSize;

  /// 加速度计判定的物理方向（[DeviceAttitude]），不是窗口方向。
  final DeviceAttitude attitude;

  /// 显式给的窗口方向；不给则按 [windowSize] 推。
  final PlayerWindowOrientation? windowOrientation;

  /// Android `Display.getRotation()` 的度数（0/90/180/270），-1 = 取不到。
  final int displayRotationDegrees;

  final EdgeInsets insets;

  /// 折叠特征原始状态字符串（只用于日志/诊断）。
  final String foldingState;

  /// 折叠线方向（相对窗口）：HORIZONTAL / VERTICAL / UNAVAILABLE。
  final String foldingLineOrientation;

  final bool isSeparating;

  /// 有效铰链矩形（非零）；系统常给 0×0，此时为 null。
  final Rect? hingeBounds;

  /// 是否真的收到过传感器数据。false ⇒ 方向只能降级到窗口/系统旋转。
  final bool sensorAvailable;

  PlayerWindowOrientation get resolvedWindowOrientation =>
      windowOrientation ??
      (windowSize.width >= windowSize.height
          ? PlayerWindowOrientation.landscape
          : PlayerWindowOrientation.portrait);

  bool get hasValidHinge => hingeBounds != null && !hingeBounds!.isEmpty;
}

/// 播放器布局决策的唯一入口。
///
/// 三条独立的概念，**绝不互相顶替**：
/// - 物理姿态（折叠状态）：`HALF_OPENED` 只说明设备折着，不代表横着拿；
/// - 折叠线方向：`FoldingFeature.orientation` 是铰链相对**窗口**的方向，不是屏幕方向；
/// - 物理方向：加速度计（[DeviceAttitude]）才是「人怎么拿」，窗口方向是结果而非原因。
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
    this.requestedOrientations = const <DeviceOrientation>[],
    this.fallbackReason,
    this.confidence = 1.0,
    this.attitude = DeviceAttitude.unknown,
  });

  final PlayerForm form;
  final Size availableSize;
  final PlayerControlLayout controls;

  /// 是否画真实视频镜像（只有上下分区才画）。
  final bool showMirror;

  /// 分区方向：[Axis.horizontal] = 上下分区，[Axis.vertical] = 左右分区。
  final Axis mirrorAxis;

  final double splitRatio;
  final String reason;
  final bool hingeAssumed;

  /// 播放器要求窗口进入的方向；空列表 = 交还系统（不干预）。
  final List<DeviceOrientation> requestedOrientations;

  /// 降级原因（传感器缺失、系统不给铰链几何…），进日志。
  final String? fallbackReason;

  /// 0–1：这一拍结论有多可信（有几何 + 有传感器 = 1.0）。
  final double confidence;

  final DeviceAttitude attitude;

  bool get isSplit =>
      form == PlayerForm.halfFoldHorizontal || form == PlayerForm.halfFoldVertical;

  bool get keepVideoAspect => true;

  bool get wantsLandscapeWindow =>
      form == PlayerForm.expandedLandscape ||
      form == PlayerForm.coverLandscape ||
      (isSplit && attitude == DeviceAttitude.landscape);

  @override
  String toString() =>
      'PlayerLayoutDecision(${form.name}, mirror=$showMirror, '
      'axis=${mirrorAxis.name}, controls=${controls.name}, '
      'attitude=${attitude.name}, orient=${requestedOrientations.map((DeviceOrientation o) => o.name).join("/")}, '
      'reason=$reason${hingeAssumed ? ", hingeAssumed" : ""})';

  /// 由完整姿态输入解析出唯一形态（纯函数）。
  static PlayerLayoutDecision resolvePosture(
    PlayerPostureInput input, {
    double splitRatio = 0.5,
  }) {
    final Size available = Size(
      (input.windowSize.width - input.insets.horizontal).clamp(0, double.infinity),
      (input.windowSize.height - input.insets.vertical).clamp(0, double.infinity),
    );
    final double ratio = splitRatio.clamp(0.35, 0.7);
    final PlayerWindowOrientation windowOrientation = input.resolvedWindowOrientation;

    // 物理方向优先；传感器不可用/平放时降级到窗口方向，并记录降级原因。
    final bool attitudeUsable = input.attitude != DeviceAttitude.unknown;
    final bool landscapeHold = attitudeUsable
        ? input.attitude == DeviceAttitude.landscape
        : windowOrientation == PlayerWindowOrientation.landscape;
    final String? fallback = attitudeUsable
        ? (input.hasValidHinge ? null : 'no-hinge-geometry')
        : (input.sensorAvailable ? 'attitude-flat' : 'no-sensor');
    final double confidence = (attitudeUsable ? 0.6 : 0.3) +
        (input.hasValidHinge ? 0.4 : 0.0);

    // 物理方向未知（平放/无传感器）时**不干预系统方向**：交还用户的方向锁，
    // 只在真的读出「人怎么拿」之后才要求窗口跟过去。
    List<DeviceOrientation> orientationsFor(bool landscape) {
      if (!attitudeUsable) {
        return const <DeviceOrientation>[];
      }
      return landscape
          ? const <DeviceOrientation>[
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const <DeviceOrientation>[DeviceOrientation.portraitUp];
    }

    // 1) 合盖（外屏）：永远不镜像。
    if (input.physicalPosture == PlayerPhysicalPosture.folded) {
      return PlayerLayoutDecision(
        form: landscapeHold ? PlayerForm.coverLandscape : PlayerForm.coverPortrait,
        availableSize: available,
        controls:
            landscapeHold ? PlayerControlLayout.landscape : PlayerControlLayout.portrait,
        showMirror: false,
        mirrorAxis: Axis.horizontal,
        splitRatio: ratio,
        reason: 'posture=folded + hold=${landscapeHold ? "landscape" : "portrait"} -> cover',
        requestedOrientations: orientationsFor(landscapeHold),
        fallbackReason: fallback,
        confidence: confidence,
        attitude: input.attitude,
      );
    }

    // 2) 真实半折叠：分区方向看**折叠线相对窗口**的方向，不看手持方向。
    if (input.physicalPosture == PlayerPhysicalPosture.halfOpen) {
      final String line = input.foldingLineOrientation.toUpperCase();
      final bool verticalLine = line.contains('VERTICAL');
      final bool lineKnown = line.contains('HORIZONTAL') || verticalLine;
      if (verticalLine) {
        return PlayerLayoutDecision(
          form: PlayerForm.halfFoldVertical,
          availableSize: available,
          controls: PlayerControlLayout.splitSide,
          showMirror: false,
          mirrorAxis: Axis.vertical,
          splitRatio: ratio,
          reason: 'posture=halfOpen + foldLine=vertical (side by side, no mirror)',
          requestedOrientations: orientationsFor(landscapeHold),
          fallbackReason: fallback,
          confidence: confidence,
          attitude: input.attitude,
        );
      }
      // P8.5 §2：半折叠**竖屏**不显示倒影，按正常播放器呈现。
      // 倒影是「半折叠 + 横向使用」的专属体验，不是所有折叠状态的默认装饰。
      if (!landscapeHold) {
        return PlayerLayoutDecision(
          form: PlayerForm.expandedPortrait,
          availableSize: available,
          controls: PlayerControlLayout.portrait,
          showMirror: false,
          mirrorAxis: Axis.horizontal,
          splitRatio: ratio,
          reason: 'posture=halfOpen + hold=portrait -> flat portrait (no mirror)',
          requestedOrientations: orientationsFor(false),
          fallbackReason: fallback,
          confidence: confidence,
          attitude: input.attitude,
        );
      }
      return PlayerLayoutDecision(
        form: PlayerForm.halfFoldHorizontal,
        availableSize: available,
        controls: PlayerControlLayout.splitBottom,
        showMirror: true,
        mirrorAxis: Axis.horizontal,
        splitRatio: ratio,
        reason: lineKnown
            ? 'posture=halfOpen + foldLine=horizontal -> top video / bottom mirror'
            : 'posture=halfOpen + hinge unknown -> assume horizontal (hingeAssumed)',
        hingeAssumed: !lineKnown,
        // 半折叠时窗口必须跟随手持方向：横向拿 ⇒ 横向画布里的上下分区。
        requestedOrientations: orientationsFor(landscapeHold),
        fallbackReason: fallback,
        confidence: lineKnown ? confidence : math.min(confidence, 0.5),
        attitude: input.attitude,
      );
    }

    // 3) 摊平 / 未知：纯方向决定，横屏是**独立布局**，不是半折叠。
    return PlayerLayoutDecision(
      form: landscapeHold ? PlayerForm.expandedLandscape : PlayerForm.expandedPortrait,
      availableSize: available,
      controls:
          landscapeHold ? PlayerControlLayout.landscape : PlayerControlLayout.portrait,
      showMirror: false,
      mirrorAxis: Axis.horizontal,
      splitRatio: ratio,
      reason: 'posture=${input.physicalPosture.name} + '
          'hold=${landscapeHold ? "landscape" : "portrait"} -> expanded',
      requestedOrientations: orientationsFor(landscapeHold),
      fallbackReason: fallback,
      confidence: confidence,
      attitude: input.attitude,
    );
  }

  /// 兼容旧调用面：窗口模型 + 可选 probe 几何。
  static PlayerLayoutDecision resolve({
    Axis? probeHingeAxis,
    Rect? probeHingeBounds,
    required PlayerPhysicalPosture posture,
    required Size windowSize,
    EdgeInsets insets = EdgeInsets.zero,
    FoldPresence fold = FoldPresence.unknown,
    HingeAxis hingeAxis = HingeAxis.none,
    Rect? hingeBounds,
    double splitRatio = 0.5,
    DeviceAttitude attitude = DeviceAttitude.unknown,
  }) {
    final Rect? effectiveBounds = probeHingeBounds ?? hingeBounds;
    final HingeAxis effectiveAxis = switch (probeHingeAxis) {
      Axis.vertical => HingeAxis.vertical,
      Axis.horizontal => HingeAxis.horizontal,
      null => hingeAxis,
    };
    return resolvePosture(
      PlayerPostureInput(
        physicalPosture: posture,
        windowSize: windowSize,
        insets: insets,
        attitude: attitude,
        foldingLineOrientation: effectiveAxis == HingeAxis.vertical
            ? 'VERTICAL'
            : effectiveAxis == HingeAxis.horizontal
                ? 'HORIZONTAL'
                : 'UNAVAILABLE',
        isSeparating:
            effectiveBounds != null || fold == FoldPresence.hinge,
        hingeBounds: effectiveBounds,
        sensorAvailable: attitude != DeviceAttitude.unknown,
      ),
      splitRatio: splitRatio,
    );
  }

  /// 播放器只调这一个。
  static PlayerLayoutDecision of(
    PlayerWindowInfo window, {
    EdgeInsets insets = EdgeInsets.zero,
    double splitRatio = 0.5,
    Axis? probeHingeAxis,
    Rect? probeHingeBounds,
    DeviceAttitude attitude = DeviceAttitude.unknown,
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
        attitude: attitude,
      );
}
