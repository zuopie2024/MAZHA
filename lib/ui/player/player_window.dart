import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Orientation;

/// 设备的**物理姿态**（来自系统 WindowManager 的 FoldingFeature）。
///
/// 这是「机器现在是折着、摊平、还是半开」的事实，**不是**窗口大小推出来的。
/// 取不到系统特征时必须是 [unknown]，不得用窗口尺寸倒推成 folded。
enum PlayerPhysicalPosture {
  /// 完全折叠（内屏不可见）。
  folded,

  /// 完全展平。
  flat,

  /// 半折叠（桌面 / L 形），系统会给出真实的折痕 bounds。
  halfOpen,

  /// 系统没给可用特征：可能是不支持折叠的机型，也可能是外屏这类不派发
  /// DisplayFeature 的表面。**unknown ≠ folded，也 ≠ flat。**
  unknown;

  String get label => switch (this) {
    PlayerPhysicalPosture.folded => 'FOLDED',
    PlayerPhysicalPosture.flat => 'FLAT',
    PlayerPhysicalPosture.halfOpen => 'HALF_OPEN',
    PlayerPhysicalPosture.unknown => 'UNKNOWN',
  };
}

/// 姿态信息的来源，用来区分「系统说的」和「我们猜的」。
enum PostureSource {
  /// 系统 WindowInfoTracker 的 FoldingFeature。
  windowManager,

  /// 没拿到：MediaQuery.displayFeatures 为空 / 通道不可用。
  none;

  String get label => switch (this) {
    PostureSource.windowManager => 'window-manager',
    PostureSource.none => 'none',
  };
}

/// 四态档位的**判定依据**。
enum LayoutSource {
  /// 由物理姿态 + 窗口方向推出（唯一可信的物理分类）。
  posture,

  /// 姿态未知时按窗口尺寸回退推出——只用于渲染，不声称是物理分类。
  windowFallback;

  String get label => switch (this) {
    LayoutSource.posture => 'posture',
    LayoutSource.windowFallback => 'window-fallback',
  };
}

/// 折叠特征的轴向。
///
/// `vertical` = 折线竖直，把窗口分成左右两半（书本式）；
/// `horizontal` = 折线水平，把窗口分成上下两半（桌面式）。
/// 只按字段名推断是不够的：类型、轴向、窗口方向是三件事，必须分别记录。
enum HingeAxis {
  vertical,
  horizontal,
  none;

  String get label => name;
}

/// 播放器窗口布局四态（A/B/C/D）。
///
/// **判定来源已修正（UI-2C-4-R1）**：A/B/C/D 现在由「物理姿态 + 窗口方向」
/// 决定，不再用窗口宽度阈值代替物理折叠状态：
/// - FLAT + 竖屏 → C，FLAT + 横屏 → D；
/// - FOLDED + 竖屏 → A，FOLDED + 横屏 → B；
/// - HALF_OPEN 按方向取 C/D，并带真实铰链避让；
/// - UNKNOWN → 只能按窗口尺寸回退（[LayoutSource.windowFallback]），
///   并**不声称**这是物理分类。
///
/// 回退规则（仅姿态未知时使用，逐条沿用 UI-1 定稿阈值）：
/// 竖屏宽度 ≥ 1000 → C 否则 A；横屏宽高比 ≥ 2.0 → B 否则 D。
enum PlayerLayoutState {
  foldedPortrait,
  foldedLandscape,
  unfoldedPortrait,
  unfoldedLandscape;

  /// 与 UI-1 的 A/B/C/D 一一对应，便于日志与截图比对。
  String get label => switch (this) {
    PlayerLayoutState.foldedPortrait => 'A',
    PlayerLayoutState.foldedLandscape => 'B',
    PlayerLayoutState.unfoldedPortrait => 'C',
    PlayerLayoutState.unfoldedLandscape => 'D',
  };
}

/// 折叠特征的观测结果（几何层面，与物理姿态分开）。
enum FoldPresence {
  /// 观测到一条非退化的折叠特征（铰链 / 折痕分隔带）。
  hinge,

  /// 没有观测到任何**可用**折叠特征（含空列表、含 0×0 的退化 bounds）。
  unknown,
}

/// 当前播放窗口的真实信息。
@immutable
class PlayerWindowInfo {
  const PlayerWindowInfo({
    required this.size,
    required this.orientation,
    required this.layout,
    required this.fold,
    required this.railWidth,
    required this.leftPaneWidth,
    required this.rightPaneWidth,
    this.hingeBounds,
    this.fallbackReason = '',
    this.hingeNote = '',
    this.railOnRight = true,
    this.source = 'mediaquery',
    this.physicalSize,
    this.posture = PlayerPhysicalPosture.unknown,
    this.postureSource = PostureSource.none,
    this.postureNote = '',
    this.layoutSource = LayoutSource.windowFallback,
    this.hingeAxis = HingeAxis.none,
  });

  /// 当前应用窗口的可用尺寸（不是屏幕分辨率，也不是由型号推断）。
  final Size size;

  final Orientation orientation;
  final PlayerLayoutState layout;
  final FoldPresence fold;

  /// 物理姿态（系统 WindowManager 给的事实）。
  final PlayerPhysicalPosture posture;
  final PostureSource postureSource;

  /// 姿态取不到的说明；空串表示拿到了。
  final String postureNote;

  /// [layout] 是怎么来的：物理姿态推的，还是窗口尺寸回退的。
  final LayoutSource layoutSource;

  /// 非退化折叠特征的轴向。
  final HingeAxis hingeAxis;

  /// 折叠特征（分隔带）的窗口内 bounds；没观测到就是 null。
  final Rect? hingeBounds;

  /// 有竖向折叠特征时，窗口被它切出来的左右两块可用宽度；没有特征时都是 0。
  final double leftPaneWidth;
  final double rightPaneWidth;

  /// 展开横屏下的侧栏宽度：<800 → 0、800–999 → 360、1000–1199 → 380、≥1200 → 400。
  final double railWidth;

  /// 侧栏放右侧还是左侧（仅在 [railWidth] > 0 时有意义）。
  final bool railOnRight;

  /// 侧栏判定的回退理由；空串表示没触发。
  final String fallbackReason;

  /// 折叠特征缺失 / 不受支持的说明。
  final String hingeNote;

  /// 窗口数据来源标记：`fullscreen` 或 `inset`（分屏 / 自由窗口）。
  final String source;

  /// 同一个渲染视图的物理尺寸，用来判断 [size] 是不是整块显示面。
  final Size? physicalSize;

  bool get isLandscape => size.width >= size.height;

  /// 只有姿态可信时才算「真正的展开态」。
  bool get isExpanded =>
      layoutSource == LayoutSource.posture &&
      (layout == PlayerLayoutState.unfoldedPortrait ||
          layout == PlayerLayoutState.unfoldedLandscape);

  bool get usesSideRail => railWidth > 0;
  bool get hasHinge => fold == FoldPresence.hinge && hingeBounds != null;

  /// 姿态是否可信（决定 UI 能不能自称 A/B/C/D）。
  bool get postureKnown => posture != PlayerPhysicalPosture.unknown;

  /// 控制层要避开的沟槽宽度（UI-1：铰链宽 + 24，夹在 24–96）。
  ///
  /// 只对**竖向**铰链有意义：横向铰链要把窗口上下切开，现有布局没有纵向避让，
  /// 这种情况下 [hingeNote] 会写 `hinge-horizontal:unsupported-avoidance`，
  /// 而不是拿一个水平宽度去当左右内边距用。
  double get hingeGutter {
    if (hingeAxis != HingeAxis.vertical || hingeBounds == null) {
      return 0;
    }
    return (hingeBounds!.width + 24).clamp(24, 96);
  }

  /// 扣掉侧栏后真正可用的宽度。
  double get contentWidth => size.width - railWidth;

  /// 侧栏宽度档位（UI-1 定稿规则，原样复用）。
  static double railWidthFor(double width) {
    if (width < 800) {
      return 0;
    }
    if (width < 1000) {
      return 360;
    }
    if (width < 1200) {
      return 380;
    }
    return 400;
  }

  /// 由真实窗口数据 + 物理姿态构造。
  ///
  /// [folds] 来自 `MediaQuery.displayFeaturesOf(context)`（补充用）；
  /// [posture] 来自系统 WindowInfoTracker（`FoldingFeature.state`）。
  static PlayerWindowInfo of({
    required Size size,
    required Orientation orientation,
    required List<Rect> folds,
    Size? physicalSize,
    String source = 'mediaquery',
    PlayerPhysicalPosture posture = PlayerPhysicalPosture.unknown,
    PostureSource postureSource = PostureSource.none,
    String postureNote = '',
    Rect? hingeOverride,
    HingeAxis hingeAxisOverride = HingeAxis.none,
  }) {
    // 方向判定与 UI-1 一致：用窗口自身的长边关系；`MediaQuery.orientation`
    // 在正方形窗口上可能给出相反结果。
    final bool landscape = size.width >= size.height;
    final double ratio = size.height <= 0 ? 0 : size.width / size.height;

    // ---- 分类：先看物理姿态，姿态未知才回退窗口尺寸 ----
    // 长期约束（m22409 原则 4/5/6）：FOLDED / FLAT / HALF_OPEN / UNKNOWN 独立建模；
    // HALF_OPEN **不强行映射成 A/B/C/D 的物理判定**，只按实际窗口空间安全回退，
    // 并在 [layoutSource] 上如实标成 windowFallback。
    final PlayerLayoutState layout;
    final LayoutSource layoutSource;
    switch (posture) {
      case PlayerPhysicalPosture.flat:
        layout = landscape
            ? PlayerLayoutState.unfoldedLandscape
            : PlayerLayoutState.unfoldedPortrait;
        layoutSource = LayoutSource.posture;
      case PlayerPhysicalPosture.folded:
        layout = landscape
            ? PlayerLayoutState.foldedLandscape
            : PlayerLayoutState.foldedPortrait;
        layoutSource = LayoutSource.posture;
      case PlayerPhysicalPosture.halfOpen:
      case PlayerPhysicalPosture.unknown:
        if (!landscape) {
          layout = size.width >= 1000
              ? PlayerLayoutState.unfoldedPortrait
              : PlayerLayoutState.foldedPortrait;
        } else {
          layout = ratio >= 2.0
              ? PlayerLayoutState.foldedLandscape
              : PlayerLayoutState.unfoldedLandscape;
        }
        layoutSource = LayoutSource.windowFallback;
    }

    // ---- 折叠特征几何：只接受非退化 bounds ----
    HingeAxis axis = HingeAxis.none;
    Rect? hinge = hingeOverride;
    if (hinge != null && hinge.width <= 0 && hinge.height <= 0) {
      hinge = null;
    }
    if (hinge != null) {
      axis = hingeAxisOverride != HingeAxis.none
          ? hingeAxisOverride
          : (hinge.width <= hinge.height ? HingeAxis.horizontal : HingeAxis.vertical);
    } else {
      for (final Rect f in folds) {
        // 0×0 / 退化 bounds 永远不构成有效铰链区域。
        if (f.width <= 0 || f.height <= 0) {
          continue;
        }
        if (f.width < size.width * 0.4 && f.height > size.height * 0.6) {
          hinge = f;
          axis = HingeAxis.vertical;
          break;
        }
        if (f.height < size.height * 0.4 && f.width > size.width * 0.6) {
          hinge = f;
          axis = HingeAxis.horizontal;
          break;
        }
      }
    }

    double rail = 0;
    bool onRight = true;
    String railReason = '';

    if (layout == PlayerLayoutState.unfoldedLandscape) {
      final double want = railWidthFor(size.width);
      if (want > 0) {
        final double hingeL = axis == HingeAxis.vertical ? (hinge?.left ?? 0) : 0;
        final double hingeR = axis == HingeAxis.vertical ? (hinge?.right ?? 0) : 0;
        final double rightSpan = size.width - hingeR;
        final double leftSpan = hingeL <= 0 ? size.width : hingeL;
        if (rightSpan - want >= 320) {
          rail = want;
          onRight = true;
        } else if (leftSpan - want >= 320) {
          rail = want;
          onRight = false;
        } else {
          railReason = 'rail-not-fit:span=${rightSpan.toInt()}/${leftSpan.toInt()}';
        }
      }
    }

    String hingeNote = '';
    if (hinge == null) {
      hingeNote = 'no-usable-hinge';
    } else if (axis == HingeAxis.horizontal) {
      hingeNote = 'hinge-horizontal:unsupported-avoidance';
    }

    String note = postureNote;
    if (note.isEmpty && posture == PlayerPhysicalPosture.unknown) {
      note = 'no-folding-feature:window-fallback';
    }

    return PlayerWindowInfo(
      size: size,
      orientation: orientation,
      layout: layout,
      fold: hinge == null ? FoldPresence.unknown : FoldPresence.hinge,
      hingeBounds: hinge,
      railWidth: rail,
      railOnRight: onRight,
      leftPaneWidth: axis == HingeAxis.vertical && hinge != null ? hinge.left : 0,
      rightPaneWidth:
          axis == HingeAxis.vertical && hinge != null ? size.width - hinge.right : 0,
      fallbackReason: railReason,
      hingeNote: hingeNote,
      source: source,
      physicalSize: physicalSize,
      posture: posture,
      postureSource: postureSource,
      postureNote: note,
      layoutSource: layoutSource,
      hingeAxis: axis,
    );
  }

  /// 去重用的窗口指纹：同一状态不重复打日志。
  String get tag =>
      'w=${size.width.toInt()} h=${size.height.toInt()} '
      'orient=${isLandscape ? 'landscape' : 'portrait'} '
      'src=$source'
      '${physicalSize == null ? '' : ' phys=${physicalSize!.width.toInt()}x${physicalSize!.height.toInt()}'} '
      'posture=${posture.label}(${postureSource.label})'
      '${postureNote.isEmpty ? '' : '@$postureNote'} '
      'layout=${layout.label}(${layoutSource.label}) '
      'folds=${fold.name}${hinge == null ? '' : '/${hingeAxis.label}'}'
      '${hingeBounds == null ? '' : '@${hingeBounds!.left.toInt()}+${hingeBounds!.width.toInt()}'} '
      'rail=${railWidth.toInt()}'
      '${railWidth > 0 ? (railOnRight ? 'R' : 'L') : ''}'
      '${fallbackReason.isEmpty ? '' : ' rail=$fallbackReason'}'
      '${hingeNote.isEmpty ? '' : ' hinge=$hingeNote'}';

  /// 供日志使用：拿不到别名。
  Rect? get hinge => hingeBounds;
}
