import 'dart:ui' show Rect, Size;

import 'package:flutter/widgets.dart' show EdgeInsets;

import 'fold_environment.dart';

/// 密度档：只描述「当前窗口的横向余量」，不描述设备。
enum DensityTier {
  /// 单栏、靠近 Compact 断点（`contentWidth < 600`）。
  compact,

  /// 标准双栏区间（`600 ≤ contentWidth < 900`）。
  standard,

  /// 舒适多栏区间（`900 ≤ contentWidth < 1240`）。
  comfortable,

  /// 大屏/桌面（`contentWidth ≥ 1240`）。
  spacious,
}

/// 页面自己声明的内容需求。**页面只能声明「需要多宽/最多几栏」，不能声明「我是手机/平板」。**
class LayoutRequirement {
  const LayoutRequirement({
    this.minPaneWidth = 320,
    this.maxPanes = 3,
    this.gutterDp = 24,
    this.supportsShortHeight = true,
    this.label = 'default',
  });

  /// 单栏最小可用宽度（dp）。低于它就不允许再拆栏。
  final double minPaneWidth;

  /// 该页面最多允许几栏（列表-详情页通常 2，三栏收件箱式 3，沉浸页 1）。
  final int maxPanes;

  /// 栏间距（dp）。有竖向铰链时会被铰链厚度覆盖。
  final double gutterDp;

  /// 页面能否在短窗口（`hShort`）下工作；不能则调用方应改为单栏/隐藏次要信息。
  final bool supportsShortHeight;

  /// 诊断标签。
  final String label;

  /// 单栏列表页（发现、设置首页）。
  static const LayoutRequirement single = LayoutRequirement(
    minPaneWidth: 320,
    maxPanes: 1,
    label: 'single',
  );

  /// 列表 + 详情（订阅、源管理、网盘）。
  static const LayoutRequirement listDetail = LayoutRequirement(
    minPaneWidth: 300,
    maxPanes: 2,
    label: 'listDetail',
  );

  /// 三栏（列表 + 内容 + 辅助）。
  static const LayoutRequirement threePane = LayoutRequirement(
    minPaneWidth: 280,
    maxPanes: 3,
    label: 'threePane',
  );

  /// 沉浸页（播放器、全屏图片）：不拆栏、不占 gutter、允许短高度。
  static const LayoutRequirement immersive = LayoutRequirement(
    minPaneWidth: 0,
    maxPanes: 1,
    gutterDp: 0,
    label: 'immersive',
  );

  LayoutRequirement copyWith({
    double? minPaneWidth,
    int? maxPanes,
    double? gutterDp,
    bool? supportsShortHeight,
    String? label,
  }) {
    return LayoutRequirement(
      minPaneWidth: minPaneWidth ?? this.minPaneWidth,
      maxPanes: maxPanes ?? this.maxPanes,
      gutterDp: gutterDp ?? this.gutterDp,
      supportsShortHeight: supportsShortHeight ?? this.supportsShortHeight,
      label: label ?? this.label,
    );
  }

  @override
  String toString() =>
      'LayoutRequirement($label, minPane=$minPaneWidth, maxPanes=$maxPanes, gutter=$gutterDp)';
}

/// 一次布局决策的完整结果 + 诊断。**只由窗口约束和折叠信息推出，不含任何设备标识。**
class LayoutDecision {
  const LayoutDecision({
    required this.paneCount,
    required this.densityTier,
    required this.gutter,
    required this.hingeAvoidance,
    required this.shortHeight,
    required this.windowSize,
    required this.insets,
    required this.contentSize,
    required this.paneWidth,
    required this.requirement,
    required this.fold,
    required this.reasons,
    this.hingeRegion,
    this.hingeAxis,
  });

  /// 实际可用的栏数（≥1）。
  final int paneCount;

  final DensityTier densityTier;

  /// 栏间距（dp）。有竖向可分离铰链时等于铰链厚度。
  final double gutter;

  /// 是否正在避让铰链（栏间距/内边距来自铰链，而不是默认 gutter）。
  final bool hingeAvoidance;

  /// 短高度（`contentHeight < shortHeightThreshold`）。
  final bool shortHeight;

  final Size windowSize;
  final EdgeInsets insets;

  /// 去掉 Insets 后的可用内容区。
  final Size contentSize;

  /// 每栏可用宽度（已扣掉 gutter）。
  final double paneWidth;

  final LayoutRequirement requirement;
  final FoldEnvironment fold;

  /// 铰链矩形（dp，窗口坐标系）；避让开启时非空。
  final Rect? hingeRegion;
  final HingeAxis? hingeAxis;

  /// 诊断：为什么得到这个结论（进调试面板与日志，不参与布局）。
  final List<String> reasons;

  String get debugLabel {
    final String tier = densityTier.name;
    final String hinge =
        hingeAvoidance ? ' hinge=${hingeAxis?.name ?? '?'}' : '';
    final String short = shortHeight ? ' short' : '';
    return 'panes=$paneCount $tier W${contentSize.width.toStringAsFixed(1)}'
        'x${contentSize.height.toStringAsFixed(1)} gutter=${gutter.toStringAsFixed(1)}$hinge$short';
  }

  @override
  String toString() => 'LayoutDecision($debugLabel)';
}

/// 生产布局决策入口。
///
/// 规则（对应 `docs/design-system/MAZHA_ADAPTIVE_LAYOUT.md`）：
/// 1. 只用窗口逻辑尺寸、Insets、可用内容区、displayFeatures 与页面需求；
/// 2. 不用设备型号 / displayId / 刷新率 / 精确 dp 指纹；
/// 3. 栏数由「每栏最小可用宽度 + 栏间距」累加决定，不套全局断点；
/// 4. 折叠信息缺失时退化为纯窗口决策（[FoldEnvironment.unavailable]）。
LayoutDecision decideLayout({
  required Size windowSize,
  required LayoutRequirement requirement,
  EdgeInsets insets = EdgeInsets.zero,
  FoldEnvironment fold = FoldEnvironment.unavailable,
  double shortHeightThreshold = 480,
}) {
  final List<String> reasons = <String>[];
  final double windowWidth = _nonNegative(windowSize.width);
  final double windowHeight = _nonNegative(windowSize.height);
  final EdgeInsets safeInsets = _clampInsets(insets, windowWidth, windowHeight);
  final double contentWidth =
      _nonNegative(windowWidth - safeInsets.horizontal);
  final double contentHeight =
      _nonNegative(windowHeight - safeInsets.vertical);

  reasons.add('window=${windowWidth.toStringAsFixed(1)}x'
      '${windowHeight.toStringAsFixed(1)}');
  if (safeInsets != EdgeInsets.zero) {
    reasons.add('insets=l${safeInsets.left.toStringAsFixed(1)} '
        't${safeInsets.top.toStringAsFixed(1)} '
        'r${safeInsets.right.toStringAsFixed(1)} '
        'b${safeInsets.bottom.toStringAsFixed(1)}');
  }
  reasons.add('requirement=${requirement.label} '
      'minPane=${requirement.minPaneWidth.toStringAsFixed(1)} '
      'maxPanes=${requirement.maxPanes}');

  // ---- 铰链：只认系统给的矩形与轴向 ----
  bool hingeAvoidance = false;
  Rect? hingeRegion;
  HingeAxis? hingeAxis;
  double gutter = requirement.gutterDp;

  final Rect? rawHinge = fold.hinge;
  if (fold.available && rawHinge != null && !rawHinge.isEmpty) {
    final Rect hinge = Rect.fromLTRB(
      rawHinge.left.clamp(0.0, windowWidth),
      rawHinge.top.clamp(0.0, windowHeight),
      rawHinge.right.clamp(0.0, windowWidth),
      rawHinge.bottom.clamp(0.0, windowHeight),
    );
    if (!hinge.isEmpty) {
      final HingeAxis axis = fold.hingeAxis ??
          (hinge.height >= hinge.width ? HingeAxis.vertical : HingeAxis.horizontal);
      final double thickness =
          axis == HingeAxis.vertical ? hinge.width : hinge.height;
      final bool separating = fold.separating ||
          fold.posture == FoldPosture.halfOpened;
      reasons.add('hinge=${axis.name} thickness=${thickness.toStringAsFixed(1)} '
          'posture=${fold.posture.name} separating=$separating '
          'occluded=${fold.occluded}');
      if (separating && requirement.maxPanes > 1) {
        hingeAvoidance = true;
        hingeRegion = hinge;
        hingeAxis = axis;
        if (axis == HingeAxis.vertical) {
          gutter = thickness;
          reasons.add('hinge-avoid: pane split moved to hinge, gutter=$gutter');
        } else {
          reasons.add('hinge-avoid: horizontal (tabletop), bottom area reserved '
              '${hinge.bottom.toStringAsFixed(1)}dp');
        }
      }
    }
  } else if (fold.available) {
    reasons.add('fold=available posture=${fold.posture.name} no separating hinge');
  } else {
    reasons.add('fold=unavailable → window-only decision');
  }

  // ---- 栏数：累加式，不套断点 ----
  final int maxPanes = requirement.maxPanes < 1 ? 1 : requirement.maxPanes;
  final double minPane = _nonNegative(requirement.minPaneWidth);
  int panes = 1;
  if (maxPanes > 1 && minPane > 0) {
    // 有竖向铰链时，第一栏不能跨过铰链左边界。
    double availableForPanes = contentWidth;
    if (hingeAvoidance && hingeAxis == HingeAxis.vertical && hingeRegion != null) {
      final double leftOfHinge =
          (hingeRegion.left - safeInsets.left).clamp(0.0, contentWidth);
      availableForPanes = leftOfHinge > 0 ? leftOfHinge * 2 + gutter : contentWidth;
    }
    while (panes < maxPanes) {
      final int candidate = panes + 1;
      final double needed = candidate * minPane + (candidate - 1) * gutter;
      if (availableForPanes + 1e-6 < needed) break;
      panes = candidate;
    }
  }
  reasons.add('panes=$panes (needed for ${panes > 1 ? panes : 2} = '
      '${((panes > 1 ? panes : 2) * minPane + ((panes > 1 ? panes : 2) - 1) * gutter).toStringAsFixed(1)}dp)');

  final double usableForPanes = _nonNegative(contentWidth - (panes - 1) * gutter);
  final double paneWidth = panes <= 0 ? contentWidth : usableForPanes / panes;

  // ---- 高度档 ----
  final bool shortHeight = contentHeight < shortHeightThreshold;
  reasons.add('shortHeight=$shortHeight '
      '(contentH=${contentHeight.toStringAsFixed(1)} < '
      '${shortHeightThreshold.toStringAsFixed(0)})');
  if (shortHeight && !requirement.supportsShortHeight) {
    reasons.add('requirement does not support short height → caller must degrade');
  }

  // ---- 密度档（描述内容宽度，不是设备） ----
  final DensityTier tier = shortHeight
      ? DensityTier.compact
      : contentWidth < 600
          ? DensityTier.compact
          : contentWidth < 900
              ? DensityTier.standard
              : contentWidth < 1240
                  ? DensityTier.comfortable
                  : DensityTier.spacious;
  reasons.add('densityTier=${tier.name} (contentW=${contentWidth.toStringAsFixed(1)})');

  return LayoutDecision(
    paneCount: panes,
    densityTier: tier,
    gutter: gutter,
    hingeAvoidance: hingeAvoidance,
    shortHeight: shortHeight,
    windowSize: Size(windowWidth, windowHeight),
    insets: safeInsets,
    contentSize: Size(contentWidth, contentHeight),
    paneWidth: paneWidth,
    requirement: requirement,
    fold: fold,
    reasons: reasons,
    hingeRegion: hingeRegion,
    hingeAxis: hingeAxis,
  );
}

double _nonNegative(double value) => value.isFinite && value > 0 ? value : 0;

EdgeInsets _clampInsets(EdgeInsets insets, double width, double height) {
  final double left = _nonNegative(insets.left);
  final double top = _nonNegative(insets.top);
  final double right = _nonNegative(insets.right);
  final double bottom = _nonNegative(insets.bottom);
  final double horizontal = left + right;
  final double vertical = top + bottom;
  if (horizontal <= width && vertical <= height) return insets;
  // 极端场景（Insets 大于窗口）：按比例压回，保证内容区非负。
  final double hScale = horizontal > width && horizontal > 0 ? width / horizontal : 1;
  final double vScale = vertical > height && vertical > 0 ? height / vertical : 1;
  return EdgeInsets.fromLTRB(left * hScale, top * vScale, right * hScale, bottom * vScale);
}
