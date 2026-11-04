import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Orientation;

/// 播放器窗口布局四态（A/B/C/D）。
///
/// 判定规则**逐条复用 UI-1 定稿**（`lib/dev/player_proto/proto_tokens.dart` 的
/// `ProtoWindow.of`），只换名字、加可解释字段，不改阈值：
/// - 竖屏：宽度 ≥ 1000 → C（展开竖屏），否则 A（折叠竖屏）；
/// - 横屏：宽高比 ≥ 2.0 → B（折叠横屏），否则 D（展开横屏）；
/// - 竖向折叠特征：宽度 > 0 且 < 窗口宽 40%、高度 > 窗口高 60%；
/// - 侧栏只在 D 出现，且必须在扣掉侧栏后仍留出 ≥ 320 宽的视频区，否则不放侧栏。
///
/// 注意：这是**窗口**分类，不是设备形态分类。分屏/自由窗口下窗口可能既窄又长，
/// 因此额外记录 [fallbackReason]，让调用方知道这次分类是否依赖了回退规则。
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

/// 折叠特征的观测结果。
///
/// [unknown] 表示「这一次没有拿到可用的折叠特征」，**不等于「确定没有折叠」**：
/// Flutter 在窗口被外部工具改尺寸、分屏、以及部分厂商实现下都会给空列表，
/// 空列表只能证明没观测到，不能证明设备是平的。
enum FoldPresence {
  /// 观测到一条竖向折叠特征（铰链 / 折痕分隔带）。
  hinge,

  /// 没有观测到任何折叠特征（含空列表），分类回退到窗口尺寸规则。
  unknown,
}

/// 当前播放窗口的真实信息，全部来自 Flutter 运行时可用的窗口数据。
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
  });

  /// 当前应用窗口的可用尺寸（不是屏幕分辨率，也不是由型号推断）。
  final Size size;

  final Orientation orientation;
  final PlayerLayoutState layout;
  final FoldPresence fold;

  /// 折叠特征（竖向分隔带）的窗口内 bounds；没观测到就是 null。
  final Rect? hingeBounds;

  /// 有折叠特征时，窗口被它切出来的左右两块可用宽度；没有特征时都是 0。
  final double leftPaneWidth;
  final double rightPaneWidth;

  /// 展开横屏下的侧栏宽度：<800 → 0、800–999 → 360、1000–1199 → 380、≥1200 → 400。
  final double railWidth;

  /// 侧栏放右侧还是左侧（仅在 [railWidth] > 0 时有意义）。
  final bool railOnRight;

  /// 本次分类使用的回退理由（**只记侧栏判定**）；空串表示没有触发侧栏回退。
  ///
  /// UI-2C-3 修 P3-1：这里曾会被「没有折叠特征」的说明覆盖，导致
  /// `rail-not-fit` 这类真正可执行的诊断信息丢失。现在两条原因分开存放：
  /// 侧栏问题看 [fallbackReason]，折叠特征缺失看 [hingeNote]，日志里都打印。
  final String fallbackReason;

  /// 折叠特征缺失的说明（本轮没观测到 `displayFeatures`）；空串表示有特征。
  final String hingeNote;

  /// 窗口数据来源标记：`fullscreen`（窗口 == 整个显示面）或 `inset`
  /// （分屏 / 自由窗口 / 外部工具改过窗口尺寸）。
  ///
  /// 它只说明「这块窗口是不是整块屏」，**不能区分真机折叠与工具模拟**：
  /// 两者在 Flutter 侧都只是尺寸变化。真机铰链只在 [fold] == hinge 时才算数。
  final String source;

  /// 同一个渲染视图的物理尺寸（`View.physicalSize / devicePixelRatio`），
  /// 用来判断 [size] 是不是整块显示面。
  final Size? physicalSize;

  bool get isLandscape => size.width >= size.height;
  bool get isExpanded =>
      layout == PlayerLayoutState.unfoldedPortrait ||
      layout == PlayerLayoutState.unfoldedLandscape;
  bool get usesSideRail => railWidth > 0;
  bool get hasHinge => fold == FoldPresence.hinge && hingeBounds != null;

  /// 控制层要避开铰链的沟槽宽度（UI-1：铰链宽 + 24，夹在 24–96）。
  double get hingeGutter =>
      hingeBounds == null ? 0 : (hingeBounds!.width + 24).clamp(24, 96);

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

  /// 由真实窗口数据构造。
  ///
  /// [folds] 来自 `MediaQuery.displayFeaturesOf(context)` 的 bounds；
  /// 空列表一律按 [FoldPresence.unknown] 处理，绝不推断成「未折叠」。
  static PlayerWindowInfo of({
    required Size size,
    required Orientation orientation,
    required List<Rect> folds,
    Size? physicalSize,
    String source = 'mediaquery',
  }) {
    // UI-2C-3 修 P3-2：方向判定与 UI-1 一致，用窗口自身的长边关系
    // (`width >= height`)；`MediaQuery.orientation` 在正方形窗口上可能给出
    // 与 UI-1 相反的结果，会让四态分类差一档。
    final bool landscape = size.width >= size.height;
    final double ratio = size.height <= 0 ? 0 : size.width / size.height;

    final PlayerLayoutState layout;
    if (!landscape) {
      layout = size.width >= 1000
          ? PlayerLayoutState.unfoldedPortrait
          : PlayerLayoutState.foldedPortrait;
    } else {
      layout = ratio >= 2.0
          ? PlayerLayoutState.foldedLandscape
          : PlayerLayoutState.unfoldedLandscape;
    }

    // 竖向折叠特征（铰链 / 折痕分隔带）：窄且高。
    Rect? hinge;
    for (final Rect f in folds) {
      if (f.width > 0 &&
          f.width < size.width * 0.4 &&
          f.height > size.height * 0.6) {
        hinge = f;
        break;
      }
    }

    double rail = 0;
    bool onRight = true;
    String railReason = '';

    if (layout == PlayerLayoutState.unfoldedLandscape) {
      final double want = railWidthFor(size.width);
      if (want > 0) {
        final double hingeL = hinge?.left ?? 0;
        final double hingeR = hinge?.right ?? 0;
        final double rightSpan = size.width - hingeR;
        final double leftSpan = hingeL;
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

    return PlayerWindowInfo(
      size: size,
      orientation: orientation,
      layout: layout,
      fold: hinge == null ? FoldPresence.unknown : FoldPresence.hinge,
      hingeBounds: hinge,
      railWidth: rail,
      railOnRight: onRight,
      leftPaneWidth: hinge == null ? 0 : hinge.left,
      rightPaneWidth: hinge == null ? 0 : size.width - hinge.right,
      fallbackReason: railReason,
      // P3-1：这条只描述「为什么没拿到折叠特征」，不再挤占 fallbackReason。
      hingeNote: hinge == null ? 'no-display-feature:window-driven' : '',
      source: source,
      physicalSize: physicalSize,
    );
  }

  /// 去重用的窗口指纹：同一状态不重复打日志。
  String get tag =>
      'w=${size.width.toInt()} h=${size.height.toInt()} '
      'orient=${isLandscape ? 'landscape' : 'portrait'} '
      'src=$source'
      '${physicalSize == null ? '' : ' phys=${physicalSize!.width.toInt()}x${physicalSize!.height.toInt()}'} '
      'folds=${fold.name}'
      '${hingeBounds == null ? '' : '@${hingeBounds!.left.toInt()}+${hingeBounds!.width.toInt()}'} '
      'layout=${layout.label} rail=${railWidth.toInt()}'
      '${railWidth > 0 ? (railOnRight ? 'R' : 'L') : ''}'
      '${fallbackReason.isEmpty ? '' : ' rail=$fallbackReason'}'
      '${hingeNote.isEmpty ? '' : ' hinge=$hingeNote'}';
}
