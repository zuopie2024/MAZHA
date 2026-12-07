import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show EdgeInsets, Orientation;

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

  /// 姿态未知，但窗口明显窄于该窗口的最大尺寸 → 判为合盖（折叠硬件已见过特征）。
  /// **这是回退推断，不是系统报的物理姿态**；posture 仍如实保持 unknown。
  foldedHeuristic,

  /// 姿态未知时按窗口尺寸回退推出——只用于渲染，不声称是物理分类。
  windowFallback;

  String get label => switch (this) {
    LayoutSource.posture => 'posture',
    LayoutSource.foldedHeuristic => 'folded-heuristic',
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
/// **UI-2C-4-CONTINUE 规则调整（合盖只保留一套布局）**：
/// - 合盖（任意窗口方向）→ **A**（[foldedCinema]，电影感单画面），不再有「合盖竖屏」独立布局；
/// - 展开 + 竖屏 → **C**（[expandedPortrait]）；
/// - 展开 + 横屏：侧栏放得下 → **D**（[expandedSplit]），放不下 → **B**（[expandedCinema]）。
///
/// 判定来源优先级：物理姿态（系统 FoldingFeature）> 折叠硬件窗口窄化回退 >
/// 纯窗口尺寸回退。后两者都**不声称**是物理分类，见 [LayoutSource]。
enum PlayerLayoutState {
  /// A：合盖唯一布局（横屏电影感），也用于合盖但窗口为竖屏时的同一套布局。
  foldedCinema,

  /// B：展开横屏、侧栏放不下时的沉浸式 Cinema。
  expandedCinema,

  /// C：展开竖屏，视频贴顶 + 信息区 + 真实剧集网格。
  expandedPortrait,

  /// D：展开横屏 + 自适应侧栏。
  expandedSplit;

  /// 与 UI-1 的 A/B/C/D 一一对应，便于日志与截图比对。
  String get label => switch (this) {
    PlayerLayoutState.foldedCinema => 'A',
    PlayerLayoutState.expandedCinema => 'B',
    PlayerLayoutState.expandedPortrait => 'C',
    PlayerLayoutState.expandedSplit => 'D',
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
      layoutSource != LayoutSource.windowFallback &&
      layout != PlayerLayoutState.foldedCinema;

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

  /// 是否需要"真实视频镜像"（半折叠专属）。
  ///
  /// 判据只认两件事：
  /// 1. 系统报的真实姿态是 [PlayerPhysicalPosture.halfOpen]；
  /// 2. 拿不到姿态时，几何上有**横向铰链**把窗口上下切开。
  ///
  /// 外屏（posture == folded，或仅由窗口启发式判成 foldedCinema）**一律不镜像**：
  /// 小窗口不是半折叠，只是屏幕小 —— 这一点与旧实现（`layout == foldedCinema`）相反。
  /// 2026-12-07 真机修正（P8）：只信 posture 会让普通全屏长出倒影。
  ///
  /// Fold6 实测日志：
  /// `posture=halfOpen src=windowManager fold=unknown hinge=none` ——
  /// 设备摊平放在桌上（铰链角≈180°），系统仍把 FoldingFeature.state 报成
  /// HALF_OPENED，但**没有给出任何可用的分隔带**。此时把窗口切成上下两半，
  /// 结果就是「上半屏视频 + 下半屏糊影」的错误布局。
  ///
  /// 因此判据改成：**几何上真的存在横向分隔带**才镜像。
  /// - 没有可用 hinge bounds（[hasHinge] 为假）→ 不镜像；
  /// - 分隔带是纵向（左右分屏）→ 不镜像；
  /// - 系统明确报 flat / folded → 不镜像。
  bool get wantsVideoMirror {
    if (posture == PlayerPhysicalPosture.flat ||
        posture == PlayerPhysicalPosture.folded) {
      return false;
    }
    if (!hasHinge || hingeAxis != HingeAxis.horizontal) {
      return false;
    }
    return true;
  }

  /// 扣掉侧栏后真正可用的宽度。
  double get contentWidth => size.width - railWidth;

  /// 侧栏宽度：默认 50/50 双区域（UI-2C-6-2 裁定）。
  ///
  /// `clamp(availableWidth × 0.5, 320, 560)`：
  /// - [available] 必须是**真实可用宽度**（已扣安全区与有效铰链）；
  /// - 可用宽度不足 640dp（320 侧栏 + 320 主区）时返回 0，调用方据此不进 D；
  /// - 不再使用旧 360 / 380 / 400dp 固定档位。
  static double railWidthFor(double available) {
    if (!available.isFinite || available < 640) {
      return 0;
    }
    return (available * 0.5).clamp(320.0, 560.0);
  }

  /// 由真实窗口数据 + 物理姿态构造。
  ///
  /// [folds] 来自 `MediaQuery.displayFeaturesOf(context)`（补充用）；
  /// [posture] 来自系统 WindowInfoTracker（`FoldingFeature.state`）；
  /// [maxSize] 是该窗口能拿到的最大尺寸（dp，来自 WindowMetrics 的 maximum）。
  ///
  /// [onLargestDisplay] 表示应用当前是否跑在**设备最大的那块屏**上：合盖时系统
  /// 不派发 FoldingFeature（外屏没有折痕），只能靠这条判断「设备已合盖」。
  /// null = 取不到，不做任何推断。
  static PlayerWindowInfo of({
    required Size size,
    required Orientation orientation,
    required List<Rect> folds,
    Size? physicalSize,
    Size? maxSize,
    bool? onLargestDisplay,
    double? knownUnfoldedWidth,
    double? knownUnfoldedShortest,
    String source = 'mediaquery',
    PlayerPhysicalPosture posture = PlayerPhysicalPosture.unknown,
    PostureSource postureSource = PostureSource.none,
    String postureNote = '',
    Rect? hingeOverride,
    HingeAxis hingeAxisOverride = HingeAxis.none,
    EdgeInsets safeInsets = EdgeInsets.zero,
  }) {
    // 方向判定与 UI-1 一致：用窗口自身的长边关系；`MediaQuery.orientation`
    // 在正方形窗口上可能给出相反结果。
    final bool landscape = size.width >= size.height;

    // ---- 折叠特征几何：只接受非退化 bounds（先算，侧栏要用它算可用跨度）----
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

    // ---- 侧栏候选：只对展开横屏有意义 ----
    // UI-2C-6-2：可用宽度 = 真实窗口宽 − 左右安全区；铰链区域再从对应一侧扣掉。
    // 侧栏宽度按 50/50 取，且必须同时容得下 320dp 主区，否则不进 D。
    double railWant = 0;
    bool onRight = true;
    String railReason = '';
    if (landscape) {
      final double usable = (size.width - safeInsets.horizontal).clamp(
        0.0,
        size.width,
      );
      final double hingeL = axis == HingeAxis.vertical ? (hinge?.left ?? 0) : 0;
      final double hingeR = axis == HingeAxis.vertical ? (hinge?.right ?? 0) : 0;
      final double rightSpan = (usable - hingeR).clamp(0.0, usable);
      final double leftSpan = hingeL <= 0
          ? usable
          : (hingeL - safeInsets.left).clamp(0.0, usable);
      final double rightWant = railWidthFor(rightSpan);
      final double leftWant = railWidthFor(leftSpan);
      if (rightWant > 0 && rightSpan - rightWant >= 320) {
        railWant = rightWant;
        onRight = true;
      } else if (leftWant > 0 && leftSpan - leftWant >= 320) {
        railWant = leftWant;
        onRight = false;
      } else {
        railReason =
            'rail-not-fit:usable=${usable.toInt()} '
            'span=${rightSpan.toInt()}/${leftSpan.toInt()}';
      }
    }

    // ---- 分类：合盖只有一套布局（A）----
    final PlayerLayoutState layout;
    final LayoutSource layoutSource;
    bool folded = posture == PlayerPhysicalPosture.folded;
    String note = postureNote;
    if (!folded) {
      // 姿态拿不到时：若应用不在设备最大那块屏上（外屏），或当前窗口明显小于
      // 曾经量到过的展开尺寸（`PlayerFoldMemory`），判为合盖。
      // 这是**回退推断**：只写 foldedHeuristic，posture 仍保持 unknown。
      //
      // 注意：这里不再用 posture 做门禁。外屏合盖时系统可能沿用上一次的
      // `flat` 姿态（旧 FoldingFeature 不更新），一旦把它当门禁就会永远判不出合盖。
      // 下面三条判据全部取自「当前窗口 + 是否最大屏」，与 posture 无关。
      String? why;
      if (onLargestDisplay == false) {
        why = 'on-cover-display';
      } else if (knownUnfoldedShortest != null &&
          knownUnfoldedShortest > 0 &&
          size.shortestSide <= knownUnfoldedShortest * 0.7) {
        // 外屏被强制横屏后宽度可能超过展开宽度，宽度阈值会漏判；
        // 短边（外屏 369dp vs 展开 707dp）不受方向影响，优先用它。
        why = 'shorter-side-than-unfolded:'
            '${size.shortestSide.toInt()}dp<-${knownUnfoldedShortest.toInt()}dp';
      } else if (knownUnfoldedWidth != null &&
          knownUnfoldedWidth > 0 &&
          size.shortestSide <= knownUnfoldedWidth * 0.6) {
        // 只有宽度记忆时用短边兜底：展开态短边约为宽度的 0.86，
        // 外屏短边只有约 0.45，取 0.6 作分界。
        why = 'shortest-side-vs-width:'
            '${size.shortestSide.toInt()}dp<-${knownUnfoldedWidth.toInt()}dp*0.6';
      } else if (knownUnfoldedWidth != null &&
          knownUnfoldedWidth > 0 &&
          size.width <= knownUnfoldedWidth * 0.7) {
        why = 'narrower-than-unfolded:'
            '${size.width.toInt()}dp<-${knownUnfoldedWidth.toInt()}dp';
      }
      if (why != null) {
        folded = true;
        if (note.isEmpty) {
          note = 'folded-by-window:$why';
        }
      }
    }

    if (folded) {
      // 合盖：无论窗口方向，都是 A（唯一样式）。
      layout = PlayerLayoutState.foldedCinema;
      layoutSource = posture == PlayerPhysicalPosture.folded
          ? LayoutSource.posture
          : LayoutSource.foldedHeuristic;
    } else if (posture == PlayerPhysicalPosture.flat) {
      if (!landscape) {
        layout = PlayerLayoutState.expandedPortrait;
      } else {
        layout = railWant > 0
            ? PlayerLayoutState.expandedSplit
            : PlayerLayoutState.expandedCinema;
      }
      layoutSource = LayoutSource.posture;
    } else {
      // HALF_OPEN / UNKNOWN：按真实窗口空间安全回退（不伪造姿态）。
      if (!landscape) {
        layout = PlayerLayoutState.expandedPortrait;
      } else {
        layout = railWant > 0
            ? PlayerLayoutState.expandedSplit
            : PlayerLayoutState.expandedCinema;
      }
      layoutSource = LayoutSource.windowFallback;
    }
    // UI-2C-6-R1 §5.2：D 态不再默认 50/50 侧栏，rail 恒为 0；
    // 选集/线路改为从左侧按需推入的面板，窗口信息不再携带常驻栏宽。
    const double rail = 0;

    String hingeNote = '';
    if (hinge == null) {
      hingeNote = 'no-usable-hinge';
    } else if (axis == HingeAxis.horizontal) {
      hingeNote = 'hinge-horizontal:unsupported-avoidance';
    }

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
