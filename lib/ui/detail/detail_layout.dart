import 'package:flutter/widgets.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';
import 'package:m3_catvod/adaptive/fold_environment_scope.dart';
import 'package:m3_catvod/adaptive/layout_decision.dart';

/// 详情页的布局决策结果。
///
/// P1 决策三：**栏数只由真实可用空间推导**（`LayoutDecision` + `FoldEnvironment`），
/// 不使用机型名、`707dp`、`905.1×368.8` 之类的固定数值。
///
/// - 外屏竖屏（很窄）：单栏。
/// - 内屏 707dp 竖屏：`auto` 时**默认单栏**；空间允许时用户可主动展开辅助双栏。
/// - 内屏横屏 / 更宽窗口：`auto` 时按累加式栏宽推导，够两栏就两栏。
/// - 半展开：铰链占位由 `decideLayout` 的 gutter 与可用宽度扣减体现。
class DetailLayoutSpec {
  const DetailLayoutSpec({
    required this.decision,
    required this.twoPane,
    required this.paneCount,
    required this.paneWidth,
    required this.gutter,
    required this.shortHeight,
    required this.hingeAvoidance,
    required this.hingeRegion,
    required this.canTogglePanes,
  });

  final LayoutDecision decision;

  /// 当前实际渲染的是否为双栏。
  final bool twoPane;

  /// 空间上**允许**的最大栏数（≥1）。
  final int paneCount;

  final double paneWidth;
  final double gutter;
  final bool shortHeight;
  final bool hingeAvoidance;
  final Rect? hingeRegion;

  /// 空间允许两栏、且需要给用户显示「展开/收起辅助栏」开关。
  final bool canTogglePanes;

  String get debugLabel => decision.debugLabel;
}

/// 详情页每栏的最小可用宽度。
///
/// 正文栏要放得下演员横滑条与两列海报，320dp 是内容驱动下限（不是断点常量）：
/// 比它窄就直接单栏，不硬塞。
const double _kDetailPaneMinWidth = 320;

/// 详情页布局约束：内容型双栏，栏间距跟随密度档。
/// 自动双栏的最小可用宽度：低于它单栏更好读。
const double _kAutoTwoPaneWidth = 840;

const LayoutRequirement _detailRequirement = LayoutRequirement(
  minPaneWidth: _kDetailPaneMinWidth,
  maxPanes: 2,
  label: 'detail',
);

/// 计算详情页布局。
///
/// [expandAuxiliary] 是**用户主动展开辅助栏**的意图，不是设备判断：
/// 空间不够两栏时该意图无效（仍然单栏），空间够两栏且用户没展开时保持单栏。
/// [autoWide] 表示「窗口本身已经是横屏/宽窗」——此时默认就是两栏，
/// 因为横屏单栏会把正文压成一列超长文本。
DetailLayoutSpec resolveDetailLayout(
  BuildContext context, {
  bool expandAuxiliary = false,
}) {
  final MediaQueryData media = MediaQuery.of(context);
  final Size windowSize = media.size;
  // `of` 建立依赖：折叠状态变化时详情页跟随重排；没有 Scope 时返回 unavailable。
  final FoldEnvironment fold = FoldEnvironmentScope.of(context);

  final LayoutDecision decision = decideLayout(
    windowSize: windowSize,
    requirement: _detailRequirement,
    insets: media.padding,
    fold: fold,
    shortHeightThreshold: 480,
  );

  final int allowed = decision.paneCount < 1 ? 1 : decision.paneCount;
  // 只有真正宽裕的横向窗口才自动双栏：辅栏是增强，不是默认。
  // 阈值为 Material 的 expanded 起点（840dp）；低于它就切成两条窄栏，
  // 海报、简介、选集都会被压扁，不如单栏读起来顺。
  // 竖屏一律默认单栏，用户可主动展开辅助双栏（expandAuxiliary）。
  final bool landscape = windowSize.width > windowSize.height;
  final bool autoWide = landscape && decision.contentSize.width >= _kAutoTwoPaneWidth;
  final bool twoPane = allowed >= 2 && (expandAuxiliary || autoWide);

  // 诊断：把真实窗口尺寸与栏数决策打进 logcat（-dart-define=P1_DIAG=true 时才打）。
  if (const bool.fromEnvironment('P1_DIAG')) {
    debugPrint(
      'P1DETAIL win=${windowSize.width.toStringAsFixed(1)}x${windowSize.height.toStringAsFixed(1)} '
      'content=${decision.contentSize.width.toStringAsFixed(1)}x${decision.contentSize.height.toStringAsFixed(1)} '
      'panes=$allowed autoWide=$autoWide twoPane=$twoPane short=${decision.shortHeight} '
      'hinge=${decision.hingeAvoidance} gutter=${decision.gutter.toStringAsFixed(1)} toggle=${allowed >= 2}',
    );
  }

  return DetailLayoutSpec(
    decision: decision,
    twoPane: twoPane,
    paneCount: allowed,
    paneWidth: decision.paneWidth,
    gutter: decision.gutter,
    shortHeight: decision.shortHeight,
    hingeAvoidance: decision.hingeAvoidance,
    hingeRegion: decision.hingeRegion,
    canTogglePanes: allowed >= 2,
  );
}
