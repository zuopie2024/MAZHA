import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';

/// 图标按钮：播放器控制条、标题栏、工具行共用的唯一入口。
///
/// 与 [ExpressiveButton] 的关系是**语义分工**而不是外观差异：
/// 动作语义（提交/确认）走 [ExpressiveButton]，符号语义（播放、字幕、锁定、
/// 更多）走这里。两者共用同一套几何（[ExpressiveControlGeometry]）与
/// 按压物理（[MotionPressable]），页面不再自己写圆角与触觉。
///
/// 三个状态概念刻意分开，禁止重新耦合（同 P4-6-R1 的按钮契约）：
/// * 视觉：[visualEnabled] —— loading 时**仍是正常前景色**，不落 disabled 灰；
/// * 行为：[actionEnabled] —— loading 期间不再接受新的点击；
/// * 无障碍：[semanticsEnabled] —— 与行为同源，读屏据实报告，并附「进行中」。
class ExpressiveIconButton extends StatelessWidget {
  const ExpressiveIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.loading = false,
    this.iconSize = ExpressiveTokens.iconMd,
    this.visualSize,
    this.foreground,
    this.containerColor,
    this.selectedContainerColor,
    this.hapticLevel,
    this.haptic = true,
    this.tooltip,
  });

  /// 图标本体。允许任意 widget（播放器用的是自绘字形 `RefGlyphIcon`）。
  final Widget icon;

  /// 读屏与服务端日志用的动作名，例如「播放」「字幕」「锁定」。
  final String label;

  /// 为空即禁用（视觉降透明度、无触觉、无点击）。
  final VoidCallback? onPressed;

  /// 是否是「已开启」状态（锁定、循环播放等）。选中态用 toggle 触觉。
  final bool selected;

  /// 动作进行中。此时保留视觉色、禁止再次点击、图标位置换成指示器。
  final bool loading;

  final double iconSize;

  /// 视觉边长；不传则等于命中区（48）。
  ///
  /// 播放器里有些键视觉只有 40，但**命中区始终不小于
  /// [ExpressiveTokens.minTapTarget]**，视觉与可点区域分离。
  final double? visualSize;

  /// 覆盖前景色。视频画面之上需要用白色系（默认取 `onSurfaceVariant`）。
  final Color? foreground;

  /// 覆盖底色（默认透明；选中时用 [selectedContainerColor] 或 secondaryContainer）。
  final Color? containerColor;

  final Color? selectedContainerColor;

  /// 触觉语义；不传时 `selected ? toggle : press`。
  final ExpressiveHapticLevel? hapticLevel;

  final bool haptic;

  final String? tooltip;

  bool get visualEnabled => onPressed != null || loading;

  bool get actionEnabled => onPressed != null && !loading;

  bool get semanticsEnabled => actionEnabled;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double side = visualSize ?? ExpressiveTokens.minTapTarget;
    final double radius = ExpressiveControlGeometry.restCornerOf(
      ExpressiveSurfaceKind.iconButton,
      side,
    );
    final double pressedRadius = ExpressivePressGeometry.pressedFrom(
      radius,
      level: ExpressiveControlGeometry.pressLevelOf(ExpressiveSurfaceKind.iconButton),
    );
    final Color fg = foreground ?? (selected ? cs.onSecondaryContainer : cs.onSurfaceVariant);
    final Color? bg =
        containerColor ?? (selected ? (selectedContainerColor ?? cs.secondaryContainer) : null);
    final double iconAlpha = visualEnabled ? 1 : 0.38;

    final Widget visual = Stack(
      alignment: Alignment.center,
      children: <Widget>[
        // loading 时图标仍在树上占位：换成指示器时按钮不会跳尺寸。
        Opacity(
          opacity: loading ? 0 : 1,
          child: IconTheme.merge(
            data: IconThemeData(size: iconSize, color: fg.withValues(alpha: iconAlpha)),
            child: icon,
          ),
        ),
        if (loading)
          ExpressiveLoadingIndicator(size: iconSize, color: fg, semanticsLabel: null),
      ],
    );

    Widget button = ConstrainedBox(
      // 视觉可以小，命中区不能小。
      constraints: BoxConstraints(
        minWidth: math.max(side, ExpressiveTokens.minTapTarget),
        minHeight: math.max(side, ExpressiveTokens.minTapTarget),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: MotionPressable(
          onTap: actionEnabled ? onPressed : null,
          enabled: actionEnabled,
          restRadius: radius,
          pressedRadius: pressedRadius,
          color: bg,
          haptic: haptic && actionEnabled,
          hapticLevel: hapticLevel ??
              (selected ? ExpressiveHapticLevel.toggle : ExpressiveHapticLevel.press),
          semanticLabel: label,
          child: SizedBox(
            width: side,
            height: side,
            child: Center(child: visual),
          ),
        ),
      ),
    );

    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }

    // 读屏：selected 表达「已开启」，loading 时 enabled=false 且标签带「进行中」。
    return Semantics(
      container: true,
      button: true,
      enabled: semanticsEnabled,
      selected: selected,
      label: loading ? '$label，进行中' : label,
      excludeSemantics: true,
      child: button,
    );
  }
}
