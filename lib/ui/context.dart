import 'dart:math' as math;

import 'package:m3_catvod/ui/color.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/metrics.dart';
import 'package:m3_catvod/ui/scaffold.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/view_scope.dart';
import 'package:material_ui/material_ui.dart';

extension BuildContextExtension on BuildContext {
  CommonScaffoldState? get commonScaffoldState {
    return findAncestorStateOfType<CommonScaffoldState>();
  }

  bool get isMobileView => ViewScope.isMobileOf(this, listen: false);

  void safeNestedPop<T extends Object?>([T? result]) {
    final nestedPop = SheetProvider.of(this)?.nestedNavigatorPop;
    if (nestedPop != null) {
      return nestedPop(result);
    } else {
      return Navigator.of(this).pop(result);
    }
  }

  bool get isInCompactSheet => SheetProvider.of(this)?.type.isCompact ?? false;

  /// Where a page's app bar ends, for a body built outside the scaffold's.
  double get appBarInset =>
      FloatingBarScope.of(this) ??
      (isInCompactSheet
          ? sheetAppBarHeight
          : MediaQuery.paddingOf(this).top + pageToolbarHeight);

  /// A compact sheet's header already trails its own gap.
  double get contentTopPadding =>
      TopInsetScope.of(this) ??
      (isInCompactSheet ? sheetAppBarHeight : appBarInset + 12);

  /// For a page that opens on a section: the section's own gap above it then
  /// lands it where [contentTopPadding] puts any other page's content.
  double get sectionsTopPadding =>
      math.max(0, contentTopPadding - listHeaderPaddingOf(this).top);

  /// 列表末尾要避开多少 —— P2 方向纠正后**只**是系统手势区。
  ///
  /// 来源仍是外壳安装的 [BottomInsetScope]，但那个值现在等于
  /// `MediaQuery.padding.bottom`：导航条高度、浮条高度、角落间距都不再参与。
  /// Dock 浮在页面之上，页面按自身内容自然结束；页面不需要、也不允许再造
  /// 「为了避开导航栏」的额外底部空白（历史包袱：`min(inset, 480)`、
  /// 写死的 120dp、屏幕高度百分比）。这里只透传，不做任何相加。
  double get bottomInset => BottomInsetScope.of(this);

  ColorScheme get colorScheme => Theme.of(this).colorScheme;

  /// 全仓唯一的「减少动态效果」判定：实现位于
  /// [ExpressiveSpringProfile.reduceMotionOf]，这里只是 BuildContext 便捷入口。
  bool get disableAnimations => ExpressiveSpringProfile.reduceMotionOf(this);

  Duration motionDuration(Duration duration) =>
      disableAnimations ? Duration.zero : duration;

  TextStyle get listTitleStyle =>
      AppTextStyle.body.of(this).copyWith(color: colorScheme.onSurface);

  TextStyle get listSubtitleStyle => AppTextStyle.subheadline
      .of(this)
      .copyWith(color: colorScheme.onSurfaceVariant);

  TextStyle get listCaptionStyle => AppTextStyle.footnote
      .of(this)
      .copyWith(color: colorScheme.onSurfaceVariant);

  TextStyle get cardHeaderStyle => AppTextStyle.headline
      .of(this)
      .copyWith(color: colorScheme.onSurfaceVariant.opacity80);
}
