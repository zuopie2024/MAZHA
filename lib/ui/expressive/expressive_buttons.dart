import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 按钮语义。外观由变体决定，尺寸由 [ExpressiveButtonSize] 决定。
enum ExpressiveButtonVariant {
  /// 页面主动作：实心 primary。
  filled,

  /// 次动作：secondaryContainer 底。
  tonal,

  /// 中等强调：surfaceContainerHigh 底 + 阴影。
  elevated,

  /// 低强调：描边 + primary 文字。
  outlined,

  /// 最低强调：纯文字。
  text,
}

enum ExpressiveButtonSize { small, medium, large }

/// MAZHA 统一按钮。
///
/// 与 Material 默认按钮的区别（这些就是 Expressive 的部分）：
/// * squircle 形状，不是圆角矩形；
/// * 按下收角（弹簧驱动），松手弹回；
/// * 状态层用统一的按压/悬停不透明度，不各写一套；
/// * 命中区不小于 48dp（视觉尺寸可以更小）；
/// * 尊重系统"减少动效"。
class ExpressiveButton extends StatelessWidget {
  const ExpressiveButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = ExpressiveButtonVariant.filled,
    this.size = ExpressiveButtonSize.medium,
    this.icon,
    this.trailingIcon,
    this.expand = false,
    this.loading = false,
    this.tooltip,
    this.containerColor,
    this.contentColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final ExpressiveButtonVariant variant;
  final ExpressiveButtonSize size;
  final Widget? icon;
  final Widget? trailingIcon;
  final bool expand;
  final bool loading;
  final String? tooltip;

  /// 覆盖容器色（例如详情页用海报主色作主操作底）。
  final Color? containerColor;

  /// 覆盖内容色（文字与图标）。
  final Color? contentColor;

  /// 视觉取色是否按「可用」渲染。
  ///
  /// loading 不是 disabled：按钮正在执行，容器色必须保持品牌色，
  /// 否则用户看到的是一个「灰掉却还在转」的按钮（P4-6 集成修复）。
  bool get visualEnabled => loading || onPressed != null;

  /// 是否可以真正触发动作。
  ///
  /// loading 期间按钮正在跑上一次动作，此时不能再接收新的点击
  /// （否则一次等待会叠出两次提交）。
  bool get actionEnabled => onPressed != null && !loading;

  /// 无障碍语义里的「可操作」状态。
  ///
  /// 读屏和视觉是两件事：loading 时按钮**仍然是品牌色**（[visualEnabled]），
  /// 但对读屏用户来说此刻点不动（[semanticsEnabled] == false），
  /// 并通过标签说明「进行中」。三者刻意分开，禁止重新耦合。
  bool get semanticsEnabled => actionEnabled;

  /// 几何种类：大按钮是主操作，其余是胶囊按钮。
  ///
  /// 圆角不在这里算，一律由 P3-3 的 [ExpressiveControlGeometry] 给值 ——
  /// 页面与组件都不再自己写 `height / 2` 或固定 dp。
  ExpressiveSurfaceKind get _surfaceKind => switch (size) {
    ExpressiveButtonSize.large => ExpressiveSurfaceKind.heroButton,
    ExpressiveButtonSize.small || ExpressiveButtonSize.medium =>
      ExpressiveSurfaceKind.capsuleButton,
  };

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final (Color bg, Color fg, Color? border) = _colors(cs);
    final Color bgColor =
        containerColor ?? (visualEnabled ? bg : ExpressiveColors.disabledContainer(cs));
    final Color fgColor =
        contentColor ?? (visualEnabled ? fg : ExpressiveColors.disabledContent(cs));
    final double height = switch (size) {
      ExpressiveButtonSize.small => ExpressiveTokens.controlHeightSm,
      ExpressiveButtonSize.medium => ExpressiveTokens.controlHeightMd,
      ExpressiveButtonSize.large => ExpressiveTokens.controlHeightLg,
    };
    final ExpressiveSurfaceKind kind = _surfaceKind;
    final double radius = ExpressiveControlGeometry.restCornerOf(kind, height);
    final double pressedRadius = ExpressivePressGeometry.pressedFrom(
      radius,
      level: ExpressiveControlGeometry.pressLevelOf(kind),
    );
    final double iconSize = switch (size) {
      ExpressiveButtonSize.small => ExpressiveTokens.iconSm,
      ExpressiveButtonSize.medium => ExpressiveTokens.iconSm + 2,
      ExpressiveButtonSize.large => ExpressiveTokens.iconMd,
    };
    final TextStyle style =
        (switch (size) {
                  ExpressiveButtonSize.small => Theme.of(context).textTheme.labelMedium,
                  ExpressiveButtonSize.medium => Theme.of(context).textTheme.labelLarge,
                  ExpressiveButtonSize.large => Theme.of(context).textTheme.titleSmall,
                } ??
                const TextStyle())
            .copyWith(color: fgColor, fontWeight: FontWeight.w600);

    final Widget labelRow = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null)
          IconTheme.merge(
            data: IconThemeData(size: iconSize, color: fgColor),
            child: icon!,
          ),
        if (icon != null) const SizedBox(width: ExpressiveTokens.space2),
        Flexible(
          child: Text(label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (trailingIcon != null) ...<Widget>[
          const SizedBox(width: ExpressiveTokens.space2),
          IconTheme.merge(
            data: IconThemeData(size: iconSize, color: fgColor),
            child: trailingIcon!,
          ),
        ],
      ],
    );

    // loading 用「隐藏的同一份内容 + 居中指示器」叠出稳定尺寸：
    // 标签仍在布局里占位，因此按钮宽度不跳（P4-6 集成修复，A 节）。
    final Widget content = loading
        ? Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Opacity(opacity: 0, child: labelRow),
              ExpressiveLoadingIndicator(
                size: iconSize,
                color: fgColor,
                semanticsLabel: null,
              ),
            ],
          )
        : labelRow;

    Widget button = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ExpressiveTokens.minTapTarget),
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: MotionPressable(
          onTap: actionEnabled ? onPressed : null,
          enabled: actionEnabled,
          restRadius: radius,
          pressedRadius: pressedRadius,
          semanticLabel: label,
          child: AnimatedContainer(
            duration: ExpressiveTokens.durationFast,
            height: height,
            padding: EdgeInsets.symmetric(
              horizontal: size == ExpressiveButtonSize.small
                  ? ExpressiveTokens.space3
                  : ExpressiveTokens.space5,
            ),
            decoration: BoxDecoration(
              color: bgColor,
              border: border == null
                  ? null
                  : Border.all(color: border, width: ExpressiveTokens.strokeThin),
            ),
            child: content,
          ),
        ),
      ),
    );

    if (expand) {
      button = SizedBox(width: double.infinity, child: button);
    }
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    // 读屏语义：painted 品牌色 ≠ 可操作，因此 enabled 用 [semanticsEnabled]
    // （= onPressed 存在且不在 loading）；同时把「进行中」并入标签，
    // 避免读屏只念一个动作名而不知道正在执行。
    return Semantics(
      button: true,
      enabled: semanticsEnabled,
      label: loading ? '$label，进行中' : null,
      child: button,
    );
  }

  (Color, Color, Color?) _colors(ColorScheme cs) => switch (variant) {
    ExpressiveButtonVariant.filled => (
      ExpressiveColors.filledContainer(cs),
      ExpressiveColors.onFilled(cs),
      null,
    ),
    ExpressiveButtonVariant.tonal => (
      ExpressiveColors.tonalContainer(cs),
      ExpressiveColors.onTonal(cs),
      null,
    ),
    ExpressiveButtonVariant.elevated => (
      ExpressiveColors.elevatedContainer(cs),
      ExpressiveColors.onElevated(cs),
      null,
    ),
    ExpressiveButtonVariant.outlined => (
      Colors.transparent,
      ExpressiveColors.outlinedText(cs),
      ExpressiveColors.outlinedBorder(cs),
    ),
    ExpressiveButtonVariant.text => (Colors.transparent, ExpressiveColors.textText(cs), null),
  };
}

/// 图标按钮：方/圆 squircle，命中区不小于 48dp。
class ExpressiveIconButton extends StatelessWidget {
  const ExpressiveIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = ExpressiveTokens.controlHeightMd,
    this.variant = ExpressiveButtonVariant.text,
    this.tooltip,
    this.selected = false,
    this.haptic = true,
    this.backgroundColor,
    this.foregroundColor,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final double size;
  final ExpressiveButtonVariant variant;
  final String? tooltip;
  final bool selected;
  final bool haptic;

  /// 覆盖背景（null 用变体色）。
  final Color? backgroundColor;

  /// 覆盖图标色（null 用变体色）。
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool enabled = onPressed != null;
    // 圆角与按压形变都来自 P3-3 几何系统，不在控件里写死。
    const ExpressiveSurfaceKind kind = ExpressiveSurfaceKind.iconButton;
    final double radius = ExpressiveControlGeometry.restCornerOf(kind, size);
    final double pressedRadius = ExpressivePressGeometry.pressedFrom(
      radius,
      level: ExpressiveControlGeometry.pressLevelOf(kind),
    );
    final (Color bg, Color fg, Color? border) = switch (variant) {
      ExpressiveButtonVariant.filled => (
        ExpressiveColors.filledContainer(cs),
        ExpressiveColors.onFilled(cs),
        null,
      ),
      ExpressiveButtonVariant.tonal => (
        ExpressiveColors.tonalContainer(cs),
        ExpressiveColors.onTonal(cs),
        null,
      ),
      ExpressiveButtonVariant.elevated => (
        ExpressiveColors.elevatedContainer(cs),
        ExpressiveColors.onElevated(cs),
        null,
      ),
      ExpressiveButtonVariant.outlined => (
        Colors.transparent,
        ExpressiveColors.outlinedText(cs),
        ExpressiveColors.outlinedBorder(cs),
      ),
      ExpressiveButtonVariant.text => (
        selected ? cs.secondaryContainer : Colors.transparent,
        selected ? cs.onSecondaryContainer : cs.onSurface,
        null,
      ),
    };

    Widget button = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: ExpressiveTokens.minTapTarget,
        minHeight: ExpressiveTokens.minTapTarget,
      ),
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: MotionPressable(
          onTap: onPressed,
          enabled: enabled,
          haptic: haptic,
          // 可切换的图标按钮是 toggle 语义；其余仍是普通按压。
          hapticLevel: selected ? ExpressiveHapticLevel.toggle : ExpressiveHapticLevel.press,
          restRadius: radius,
          pressedRadius: pressedRadius,
          semanticLabel: tooltip,
          child: AnimatedContainer(
            duration: ExpressiveTokens.durationFast,
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: backgroundColor ?? (enabled ? bg : ExpressiveColors.disabledContainer(cs)),
              border: border == null
                  ? null
                  : Border.all(color: border, width: ExpressiveTokens.strokeThin),
            ),
            child: IconTheme.merge(
              data: IconThemeData(
                size: ExpressiveTokens.iconLg,
                color: foregroundColor ?? (enabled ? fg : ExpressiveColors.disabledContent(cs)),
              ),
              child: Center(child: icon),
            ),
          ),
        ),
      ),
    );

    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return Semantics(button: true, enabled: enabled, selected: selected, child: button);
  }
}

/// 相连按钮组（等同 M3 connected button group / segmented button）。
///
/// 一整条 squircle 外形，内部用一枚会移动的选中指示器，切换时用弹簧滑动，
/// 而不是每个按钮各画一个背景。
class ExpressiveConnectedGroup<T> extends StatelessWidget {
  const ExpressiveConnectedGroup({
    super.key,
    required this.values,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.icons,
    this.height = ExpressiveTokens.controlHeightMd,
  });

  final List<T> values;
  final List<String> labels;
  final List<Widget>? icons;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int index = values.indexOf(selected).clamp(0, values.length - 1);
    const double separator = ExpressiveTokens.strokeHairline;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final double segWidth = (width - separator * (values.length - 1)) / values.length;

        return Container(
          height: height,
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Stack(
            children: <Widget>[
              AnimatedPositioned(
                duration: ExpressiveTokens.durationMedium,
                curve: AppMotionCurves.morph,
                left: index * (segWidth + separator),
                top: 0,
                bottom: 0,
                width: segWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(height / 2),
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  for (int i = 0; i < values.length; i++) ...<Widget>[
                    if (i > 0) Container(width: separator, color: cs.outlineVariant),
                    Expanded(
                      child: Semantics(
                        selected: i == index,
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (values[i] != selected) {
                              ExpressiveHaptics.selection();
                              onChanged(values[i]);
                            }
                          },
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (icons != null && i < icons!.length) ...<Widget>[
                                  IconTheme.merge(
                                    data: IconThemeData(
                                      size: ExpressiveTokens.iconSm + 2,
                                      color: i == index
                                          ? cs.onSecondaryContainer
                                          : cs.onSurfaceVariant,
                                    ),
                                    child: icons![i],
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    labels[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                      color: i == index
                                          ? cs.onSecondaryContainer
                                          : cs.onSurfaceVariant,
                                      fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
