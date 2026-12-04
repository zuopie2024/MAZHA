import 'dart:math' as math;

import 'package:m3_catvod/ui/color.dart';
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

  /// What the end of a body scrolls clear of. P2：**唯一**来源是外壳安装的
  /// [BottomInsetScope]。
  ///
  /// 那个值已经把「系统底部安全区」和「导航条占位」合过一次了 ——
  /// `NavigationDock.insetOf` = 栏高 + `max(edgeMargin, padding.bottom)`，
  /// 竖挂浮条走 `shellBottomInset` 的 cornerMargin，同样带一次安全区。
  /// 页面若再叠 `MediaQuery.paddingOf(context).bottom`，同一块手势区就被
  /// 算两遍，末尾多一条无依据的空白；所以这里只透传，不再相加。
  double get bottomInset => BottomInsetScope.of(this);

  ColorScheme get colorScheme => Theme.of(this).colorScheme;

  bool get disableAnimations => MediaQuery.disableAnimationsOf(this);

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
