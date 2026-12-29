import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/goo.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/material_glass.dart';
import 'package:m3_catvod/ui/material_glass_motion.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:material_ui/material_ui.dart';

/// Material Glass 组件尺寸（对应参考实现的圆形图标按钮阶梯）。
enum MaterialGlassButtonSize {
  extraSmall(32, 16),
  small(40, 18),
  medium(56, 22),
  large(80, 26);

  const MaterialGlassButtonSize(this.extent, this.iconSize);

  final double extent;
  final double iconSize;
}

/// 固定悬浮层上的圆形玻璃图标按钮。
class MaterialGlassIconButton extends StatelessWidget {
  const MaterialGlassIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.size = MaterialGlassButtonSize.medium,
    this.selected = false,
    this.enabled = true,
    this.forceFallback = false,
    this.iconColor,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onTap;
  final MaterialGlassButtonSize size;
  final bool selected;
  final bool enabled;
  final bool forceFallback;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return MaterialGlassPressSurface(
      height: size.extent,
      width: size.extent,
      semanticLabel: semanticLabel,
      onTap: onTap,
      enabled: enabled,
      selected: selected,
      forceFallback: forceFallback,
      haptic: ExpressiveHapticLevel.selection,
      child: Icon(
        icon,
        size: size.iconSize,
        color:
            iconColor ?? (selected ? scheme.primary : scheme.onSurfaceVariant),
      ),
    );
  }
}

/// 单段按钮项：用于 ButtonGroup 与 FloatingToolbar。
class MaterialGlassButtonGroupItem {
  const MaterialGlassButtonGroupItem({
    required this.id,
    required this.icon,
    required this.label,
    this.onTap,
    this.selected = false,
    this.enabled = true,
  });

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final bool enabled;
}

/// 同一片玻璃上的分段按钮组；选中段略宽并用强调色薄膜标识。
class MaterialGlassButtonGroup extends StatelessWidget {
  const MaterialGlassButtonGroup({
    super.key,
    required this.items,
    this.selectedId,
    this.onSelected,
    this.height = 56,
    this.itemWidth = 56,
    this.padding = const EdgeInsets.all(6),
    this.forceFallback = false,
  });

  final List<MaterialGlassButtonGroupItem> items;
  final String? selectedId;
  final ValueChanged<String>? onSelected;
  final double height;
  final double itemWidth;
  final EdgeInsets padding;
  final bool forceFallback;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double innerHeight = height - padding.vertical;
    final double corner = MaterialGlassMotion.pressCorner(innerHeight);
    return SizedBox(
      height: height,
      child: MaterialGlass(
        borderRadius: BorderRadius.circular(height / 2),
        padding: padding,
        forceFallback: forceFallback,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final MaterialGlassButtonGroupItem item in items)
              _GroupItem(
                item: item,
                selected: selectedId == null
                    ? item.selected
                    : selectedId == item.id,
                innerHeight: innerHeight,
                width: itemWidth,
                corner: corner,
                scheme: scheme,
                onTap: () {
                  if (!item.enabled) return;
                  item.onTap?.call();
                  onSelected?.call(item.id);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _GroupItem extends StatelessWidget {
  const _GroupItem({
    required this.item,
    required this.selected,
    required this.innerHeight,
    required this.width,
    required this.corner,
    required this.scheme,
    required this.onTap,
  });

  final MaterialGlassButtonGroupItem item;
  final bool selected;
  final double innerHeight;
  final double width;
  final double corner;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    return MaterialGlassPress(
      key: ValueKey<String>('mg-group-${item.id}'),
      semanticLabel: item.label,
      enabled: item.enabled,
      selected: selected,
      haptic: ExpressiveHapticLevel.selection,
      onTap: item.enabled ? onTap : null,
      builder: (BuildContext context, double press, bool focused) {
        return Transform.scale(
          scale: MaterialGlassMotion.pressScale(press),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: selected ? 1 : 0),
            duration: reduce ? Duration.zero : AppMotion.dialog,
            curve: Curves.easeOut,
            builder: (BuildContext context, double selectedT, Widget? _) {
              return SizedBox(
                width: width + 12 * selectedT,
                height: innerHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14 * selectedT),
                    borderRadius: BorderRadius.circular(corner),
                    border: focused
                        ? Border.all(color: scheme.primary, width: 2)
                        : null,
                  ),
                  child: Center(
                    child: Icon(
                      item.icon,
                      size: 22,
                      color: Color.lerp(
                        scheme.onSurfaceVariant,
                        scheme.primary,
                        selectedT,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// FloatingToolbar 的单段。
class MaterialGlassToolbarItem {
  const MaterialGlassToolbarItem({
    required this.id,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.enabled = true,
  });

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool enabled;
}

/// 单条玻璃承载的横向悬浮工具栏（最多四段，固定悬浮在内容之上）。
class MaterialGlassFloatingToolbar extends StatelessWidget {
  const MaterialGlassFloatingToolbar({
    super.key,
    required this.items,
    this.height = 64,
    this.padding = const EdgeInsets.all(8),
    this.forceFallback = false,
  });

  final List<MaterialGlassToolbarItem> items;
  final double height;
  final EdgeInsets padding;
  final bool forceFallback;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final double inner = height - padding.vertical;
    final double corner = MaterialGlassMotion.pressCorner(inner);
    return SizedBox(
      height: height,
      child: MaterialGlass(
        borderRadius: BorderRadius.circular(height / 2),
        padding: padding,
        forceFallback: forceFallback,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final MaterialGlassToolbarItem item in items)
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: item.selected ? 1 : 0),
                duration: reduce ? Duration.zero : AppMotion.dialog,
                curve: Curves.easeOut,
                builder: (BuildContext context, double selectedT, Widget? _) {
                  return MaterialGlassPress(
                    key: ValueKey<String>('mg-toolbar-${item.id}'),
                    semanticLabel: item.label,
                    enabled: item.enabled,
                    selected: item.selected,
                    haptic: ExpressiveHapticLevel.selection,
                    onTap: item.enabled ? item.onTap : null,
                    builder:
                        (BuildContext context, double press, bool focused) {
                          return Transform.scale(
                            scale: MaterialGlassMotion.pressScale(press),
                            child: SizedBox(
                              width: inner + 14 * selectedT,
                              height: inner,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(
                                    alpha: 0.14 * selectedT,
                                  ),
                                  borderRadius: BorderRadius.circular(corner),
                                  border: focused
                                      ? Border.all(
                                          color: scheme.primary,
                                          width: 2,
                                        )
                                      : null,
                                ),
                                child: Center(
                                  child: Icon(
                                    item.icon,
                                    size: 22,
                                    color: Color.lerp(
                                      scheme.onSurfaceVariant,
                                      scheme.primary,
                                      selectedT,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// 同一片玻璃上的主操作 + 菜单入口。两段各自保留 48dp 热区。
class MaterialGlassSplitButton extends StatelessWidget {
  const MaterialGlassSplitButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.onMenuPressed,
    this.semanticLabel,
    this.menuSemanticLabel = '更多选项',
    this.height = 56,
    this.maxLabelWidth = 200,
    this.enabled = true,
    this.forceFallback = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final VoidCallback? onMenuPressed;
  final String? semanticLabel;
  final String menuSemanticLabel;
  final double height;
  final double maxLabelWidth;
  final bool enabled;
  final bool forceFallback;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double inner = height < 48 ? 48 : height;
    return SizedBox(
      height: inner,
      child: MaterialGlass(
        borderRadius: BorderRadius.circular(height / 2),
        padding: EdgeInsets.zero,
        forceFallback: forceFallback,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MaterialGlassPress(
              key: const ValueKey<String>('mg-split-main'),
              semanticLabel: semanticLabel ?? label,
              enabled: enabled,
              haptic: ExpressiveHapticLevel.selection,
              onTap: enabled ? onPressed : null,
              builder: (BuildContext context, double press, bool focused) {
                return Transform.scale(
                  scale: MaterialGlassMotion.pressScale(press),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(height / 2),
                        ),
                        border: focused
                            ? Border.all(color: scheme.primary, width: 2)
                            : null,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (icon != null) ...<Widget>[
                              Icon(icon, size: 20, color: scheme.onSurface),
                              const SizedBox(width: 8),
                            ],
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: maxLabelWidth,
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(
                                      fontSize: 14,
                                      color: scheme.onSurface,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            Container(
              width: 1,
              height: height * 0.42,
              color: scheme.onSurface.withValues(alpha: 0.14),
            ),
            MaterialGlassPress(
              key: const ValueKey<String>('mg-split-menu'),
              semanticLabel: menuSemanticLabel,
              enabled: enabled && onMenuPressed != null,
              haptic: ExpressiveHapticLevel.selection,
              onTap: enabled ? onMenuPressed : null,
              builder: (BuildContext context, double press, bool focused) {
                return Transform.scale(
                  scale: MaterialGlassMotion.pressScale(press),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.horizontal(
                          right: Radius.circular(height / 2),
                        ),
                        border: focused
                            ? Border.all(color: scheme.primary, width: 2)
                            : null,
                      ),
                      child: Center(
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 22,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// FAB 展开菜单的一项。
class MaterialGlassFabMenuItem {
  const MaterialGlassFabMenuItem({
    required this.id,
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
  });

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
}

/// 从 FAB 向上长出的玻璃菜单：内容先出行程、圆珠 travel、再展开为标签 pill。
///
/// 最多 6 项。展开与收起使用不同的弹簧（展开有轻微 overshoot，收起不反弹），
/// 中途再次点按会带着当前速度反向。未展开时项不可点、不可被语义树读到。
class MaterialGlassFabMenu extends StatefulWidget {
  const MaterialGlassFabMenu({
    super.key,
    required this.items,
    required this.onExpandedChanged,
    this.expanded = false,
    this.icon = Icons.add_rounded,
    this.activeIcon = Icons.close_rounded,
    this.semanticLabel = '更多操作',
    this.size = 56,
    this.itemHeight = 56,
    this.itemGap = 8,
    this.closeGap = 8,
    this.width = 200,
    this.onSelected,
    this.forceFallback = false,
  }) : assert(items.length <= 6, 'MaterialGlassFabMenu supports up to 6 items');

  final List<MaterialGlassFabMenuItem> items;
  final ValueChanged<bool> onExpandedChanged;
  final bool expanded;
  final IconData icon;
  final IconData activeIcon;
  final String semanticLabel;
  final double size;
  final double itemHeight;
  final double itemGap;
  final double closeGap;
  final double width;
  final ValueChanged<String>? onSelected;
  final bool forceFallback;

  @override
  State<MaterialGlassFabMenu> createState() => _MaterialGlassFabMenuState();
}

class _MaterialGlassFabMenuState extends State<MaterialGlassFabMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expansion;
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.expanded;
    _expansion = AnimationController.unbounded(
      vsync: this,
      value: _expanded ? 1 : 0,
    );
    _expansion.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(covariant MaterialGlassFabMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded != oldWidget.expanded && widget.expanded != _expanded) {
      _setExpanded(widget.expanded, notify: false);
    }
  }

  @override
  void dispose() {
    _expansion.dispose();
    super.dispose();
  }

  void _setExpanded(bool open, {bool notify = true}) {
    if (_expanded == open && (_expansion.value == (open ? 1 : 0))) return;
    _expanded = open;
    if (notify) widget.onExpandedChanged(open);
    if (ExpressiveSpringProfile.reduceMotionOf(context)) {
      _expansion.stop();
      _expansion.value = open ? 1 : 0;
      return;
    }
    final SpringDescription spring = SpringDescription.withDampingRatio(
      mass: 1,
      stiffness: open ? 180 : 700,
      ratio: open ? 0.55 : 1,
    );
    _expansion.animateWith(
      SpringSimulation(
        spring,
        _expansion.value,
        open ? 1 : 0,
        _expansion.velocity,
      ),
    );
  }

  void _toggle() {
    if (widget.items.isEmpty) return;
    unawaited(ExpressiveHaptics.play(ExpressiveHapticLevel.expand));
    _setExpanded(!_expanded);
  }

  void _select(MaterialGlassFabMenuItem item) {
    if (!item.enabled) return;
    _setExpanded(false);
    item.onTap();
    widget.onSelected?.call(item.id);
  }

  double _labelWidth(BuildContext context, String label) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 14),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double n = widget.items.length.toDouble();
    final double totalHeight = n == 0
        ? widget.size
        : widget.size +
              widget.closeGap +
              (n - 1) * (widget.itemHeight + widget.itemGap) +
              widget.itemHeight;
    final double rawProgress = _expansion.value;
    final double progress = rawProgress.clamp(0.0, 1.0).toDouble();
    final double stagger = n > 1 ? 0.06 * (n - 1) : 0.0;
    return SizedBox(
      width: widget.width,
      height: totalHeight,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomRight,
        children: <Widget>[
          for (int i = 0; i < widget.items.length; i++)
            _buildItem(context, scheme, widget.items[i], i, progress, stagger),
          Positioned(
            right: 0,
            bottom: 0,
            width: widget.size,
            height: widget.size,
            child: MaterialGlassPressSurface(
              key: const ValueKey<String>('mg-fab'),
              width: widget.size,
              height: widget.size,
              semanticLabel: _expanded
                  ? '收起${widget.semanticLabel}'
                  : '展开${widget.semanticLabel}',
              onTap: _toggle,
              haptic: ExpressiveHapticLevel.expand,
              forceFallback: widget.forceFallback,
              child: AnimatedSwitcher(
                duration: ExpressiveSpringProfile.reduceMotionOf(context)
                    ? Duration.zero
                    : AppMotion.fast,
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.85,
                        end: 1,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: Icon(
                  _expanded ? widget.activeIcon : widget.icon,
                  key: ValueKey<bool>(_expanded),
                  size: 24,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItem(
    BuildContext context,
    ColorScheme scheme,
    MaterialGlassFabMenuItem item,
    int index,
    double progress,
    double stagger,
  ) {
    final double delay = stagger == 0 ? 0 : (0.06 * index) / (1 - stagger);
    final double local = stagger == 0
        ? progress
        : ((progress - delay) / (1 - delay)).clamp(0.0, 1.0).toDouble();
    final double startBottom = (widget.size - widget.itemHeight) / 2;
    final double restBottom =
        widget.size +
        widget.closeGap +
        index * (widget.itemHeight + widget.itemGap);
    final double bottom = lerpDouble(startBottom, restBottom, local)!;
    final double widen = ((local - 0.35) / 0.65).clamp(0.0, 1.0).toDouble();
    final double fullWidth =
        (widget.itemHeight + 12 + _labelWidth(context, item.label) + 16)
            .clamp(widget.itemHeight, widget.width)
            .toDouble();
    final double itemWidth = lerpDouble(widget.itemHeight, fullWidth, widen)!;
    final double alpha = (local / 0.2).clamp(0.0, 1.0).toDouble();
    final double labelAlpha = ((local - 0.45) / 0.25)
        .clamp(0.0, 1.0)
        .toDouble();
    final bool interactive = _expanded && local > 0.05 && item.enabled;

    return Positioned(
      right: 0,
      bottom: bottom,
      width: itemWidth,
      height: widget.itemHeight,
      child: ExcludeSemantics(
        excluding: !interactive,
        child: IgnorePointer(
          ignoring: !(_expanded && local > 0.05),
          child: Opacity(
            opacity: alpha,
            child: MaterialGlassPress(
              key: ValueKey<String>('mg-fab-item-${item.id}'),
              semanticLabel: item.label,
              enabled: item.enabled,
              haptic: ExpressiveHapticLevel.selection,
              onTap: item.enabled ? () => _select(item) : null,
              builder: (BuildContext context, double press, bool focused) {
                final BorderRadius shape = BorderRadius.circular(
                  widget.itemHeight / 2,
                );
                return Transform.scale(
                  scale: MaterialGlassMotion.pressScale(press),
                  child: MaterialGlass(
                    borderRadius: shape,
                    pressed: press > 0.01,
                    forceFallback: widget.forceFallback,
                    child: SizedBox(
                      height: widget.itemHeight,
                      child: LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              final double iconBox = widget.itemHeight;
                              final double labelWidth =
                                  (constraints.maxWidth - iconBox - 12)
                                      .clamp(0.0, double.infinity)
                                      .toDouble();
                              return Stack(
                                children: <Widget>[
                                  Positioned(
                                    left: 0,
                                    top: 0,
                                    bottom: 0,
                                    width: iconBox,
                                    child: Center(
                                      child: Icon(
                                        item.icon,
                                        size: 22,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  if (labelWidth > 0)
                                    Positioned(
                                      left: iconBox,
                                      top: 0,
                                      bottom: 0,
                                      width: labelWidth,
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: ClipRect(
                                          child: Opacity(
                                            opacity: labelAlpha,
                                            child: Text(
                                              item.label,
                                              maxLines: 1,
                                              softWrap: false,
                                              overflow: TextOverflow.clip,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelLarge
                                                  ?.copyWith(fontSize: 14),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 径向菜单的一格。
class MaterialGlassRadialMenuItem {
  const MaterialGlassRadialMenuItem({
    required this.id,
    required this.icon,
    required this.label,
    this.enabled = true,
  });

  final String id;
  final IconData icon;
  final String label;
  final bool enabled;
}

/// 在 [anchor] 位置弹出一个 Material Glass 径向菜单，返回松手时选中的 id
/// （点空白、取消或未选中时返回 null）。
///
/// 菜单本身负责打开后的 pointer 拖选与松手选择；调用方可以用长按/抬起手势
/// 触发它。最多 6 项，采用左起 40ms stagger 依次从中心 lens 放射。
Future<String?> showMaterialGlassRadialMenu({
  required BuildContext context,
  required Offset anchor,
  required List<MaterialGlassRadialMenuItem> items,
  double radius = 96,
  double itemExtent = 56,
  IconData anchorIcon = Icons.add_rounded,
}) {
  assert(items.isNotEmpty && items.length <= 6);
  final OverlayState overlay = Overlay.of(context);
  final Completer<String?> completer = Completer<String?>();
  // Keep every item inside the viewport, including on the Fold outer screen,
  // split-screen and keyboard-open layouts. Small viewports fall back to the
  // centre instead of producing an invalid clamp range.
  final Size viewport = MediaQuery.sizeOf(context);
  final double margin = math.min(
    radius + itemExtent / 2 + 12,
    math.min(viewport.width, viewport.height) / 2,
  );
  double clampAxis(double value, double extent) {
    if (extent <= margin * 2) return extent / 2;
    return value.clamp(margin, extent - margin).toDouble();
  }

  final Offset safeAnchor = Offset(
    clampAxis(anchor.dx, viewport.width),
    clampAxis(anchor.dy, viewport.height),
  );
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (BuildContext context) {
      return _MaterialGlassRadialOverlay(
        anchor: safeAnchor,
        items: items,
        radius: radius,
        itemExtent: itemExtent,
        anchorIcon: anchorIcon,
        onClosed: (String? selected) {
          if (!completer.isCompleted) completer.complete(selected);
          if (entry.mounted) entry.remove();
        },
      );
    },
  );
  overlay.insert(entry);
  return completer.future;
}

class _MaterialGlassRadialOverlay extends StatefulWidget {
  const _MaterialGlassRadialOverlay({
    required this.anchor,
    required this.items,
    required this.radius,
    required this.itemExtent,
    required this.anchorIcon,
    required this.onClosed,
  });

  final Offset anchor;
  final List<MaterialGlassRadialMenuItem> items;
  final double radius;
  final double itemExtent;
  final IconData anchorIcon;
  final ValueChanged<String?> onClosed;

  @override
  State<_MaterialGlassRadialOverlay> createState() =>
      _MaterialGlassRadialOverlayState();
}

class _MaterialGlassRadialOverlayState
    extends State<_MaterialGlassRadialOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _open;
  int _selected = -1;
  bool _started = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _open = AnimationController(vsync: this, duration: AppMotion.medium);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ExpressiveSpringProfile.reduceMotionOf(context)) {
      _open.value = 1;
    } else {
      _open.forward();
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  void _close(String? selected) {
    if (_closed) return;
    _closed = true;
    widget.onClosed(selected);
  }

  int _indexAt(Offset position) {
    final Offset d = position - widget.anchor;
    if (d.distance < widget.itemExtent * 0.4) return -1;
    if (d.distance > widget.radius + widget.itemExtent) return -1;
    double angle = math.atan2(d.dy, d.dx);
    if (angle < 0) angle += math.pi * 2;
    double normalized = (angle - math.pi) % (math.pi * 2);
    normalized = normalized.clamp(0.0, math.pi * 2 - 0.0001).toDouble();
    final int count = widget.items.length;
    final int index = (normalized / (math.pi * 2) * count).round() % count;
    return widget.items[index].enabled ? index : -1;
  }

  void _updateSelection(Offset position) {
    final int index = _indexAt(position);
    if (index == _selected) return;
    setState(() => _selected = index);
    if (index >= 0) {
      unawaited(ExpressiveHaptics.play(ExpressiveHapticLevel.selection));
    }
  }

  void _finish(Offset position) {
    final int index = _indexAt(position);
    _close(index >= 0 ? widget.items[index].id : null);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox.expand(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (PointerDownEvent e) => _updateSelection(e.position),
        onPointerMove: (PointerMoveEvent e) => _updateSelection(e.position),
        onPointerUp: (PointerUpEvent e) => _finish(e.position),
        onPointerCancel: (_) => _close(null),
        child: ColoredBox(
          color: scheme.scrim.withValues(alpha: 0.28),
          child: AnimatedBuilder(
            animation: _open,
            builder: (BuildContext context, Widget? _) {
              final double progress = _open.value.clamp(0.0, 1.0).toDouble();
              final int count = widget.items.length;
              final double stagger = count > 1 ? 0.06 * (count - 1) : 0;
              return Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Positioned(
                    left: widget.anchor.dx - widget.itemExtent / 2,
                    top: widget.anchor.dy - widget.itemExtent / 2,
                    width: widget.itemExtent,
                    height: widget.itemExtent,
                    child: IgnorePointer(
                      child: Transform.scale(
                        scale: 0.85 + 0.15 * progress,
                        child: MaterialGlass(
                          borderRadius: BorderRadius.circular(
                            widget.itemExtent / 2,
                          ),
                          pressed: true,
                          child: Icon(
                            widget.anchorIcon,
                            color: scheme.primary,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                  for (int i = 0; i < count; i++)
                    _buildItem(
                      context,
                      scheme,
                      widget.items[i],
                      i,
                      progress,
                      stagger,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildItem(
    BuildContext context,
    ColorScheme scheme,
    MaterialGlassRadialMenuItem item,
    int index,
    double progress,
    double stagger,
  ) {
    final int count = widget.items.length;
    final double delay = stagger == 0 ? 0 : (0.06 * index) / (1 - stagger);
    final double local = stagger == 0
        ? progress
        : ((progress - delay) / (1 - delay)).clamp(0.0, 1.0).toDouble();
    final double angle = math.pi + math.pi * 2 * index / count;
    final Offset center =
        widget.anchor +
        Offset(math.cos(angle), math.sin(angle)) * (widget.radius * local);
    final bool selected = _selected == index;
    return Positioned(
      left: center.dx - widget.itemExtent / 2,
      top: center.dy - widget.itemExtent / 2,
      width: widget.itemExtent,
      height: widget.itemExtent,
      child: ExcludeSemantics(
        excluding: local < 0.05,
        child: IgnorePointer(
          child: Opacity(
            opacity: (local / 0.2).clamp(0.0, 1.0).toDouble(),
            child: Semantics(
              button: true,
              selected: selected,
              enabled: item.enabled,
              label: item.label,
              child: Transform.scale(
                scale: selected ? 1.12 : 1,
                child: MaterialGlass(
                  borderRadius: BorderRadius.circular(widget.itemExtent / 2),
                  pressed: selected,
                  child: Icon(
                    item.icon,
                    size: 22,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 玻璃媒体控制条：播放/暂停居中，两侧为后退/前进 10 秒。
///
/// 这是 P15 对 `GlassMediaControls` 的生产组件移植。它沿用参考实现的
/// 96dp 高、64dp 侧键、128dp 主键和 8dp 间距；暂停时侧键收在播放键后，
/// 播放时向两侧展开。三个按钮在同一 [GooSurface] 中，展开途中按
/// `60dp × 4t(1−t)` 合并成一张平滑并集玻璃，停稳后恢复各自轮廓。
/// 正式播放器的 `PlayerPlaybackGroup` 在液态玻璃开启时使用本组件；
/// 玻璃关闭时仍保留 M3 实色三段控制组。
class MaterialGlassMediaControls extends StatelessWidget {
  const MaterialGlassMediaControls({
    super.key,
    required this.playing,
    required this.onPlayingChanged,
    required this.onReplay,
    required this.onForward,
    this.buffering = false,
    this.forceFallback = false,
  });

  static const double height = 96;
  static const double sideWidth = 64;
  static const double playWidth = 128;
  static const double spacing = 8;
  static const double sideIconSize = 32;
  static const double playIconSize = 40;
  static const double playingCorner = 24;

  final bool playing;
  final ValueChanged<bool> onPlayingChanged;
  final VoidCallback onReplay;
  final VoidCallback onForward;
  final bool buffering;
  final bool forceFallback;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final bool glass = LiquidGlassScope.of(context) && !forceFallback;
    final LiquidGlassStyle? style = glass
        ? LiquidGlassStyle.tinted(scheme, scheme.surfaceContainerHigh)
        : null;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: playing ? 1 : 0, end: playing ? 1 : 0),
      duration: reduce
          ? Duration.zero
          : (playing ? AppMotion.dialog : AppMotion.fast),
      curve: playing ? AppMotion.spring : AppMotion.exit,
      builder: (BuildContext context, double raw, Widget? _) {
        final double expanded = raw.clamp(0.0, 1.0).toDouble();
        final double collapse = 1 - expanded;
        final double shrink = ((collapse - 0.35) / 0.65)
            .clamp(0.0, 1.0)
            .toDouble();
        final double sideScale = 1 - shrink;
        // Containers stay full-size while traveling. Only the icons fade
        // before the side buttons shrink away behind the play button.
        final double sideIconAlpha = (1 - collapse / 0.2)
            .clamp(0.0, 1.0)
            .toDouble();
        final double travel = MaterialGlassMotion.travelBell(expanded);
        final double totalWidth =
            playWidth + (sideWidth + spacing) * 2 * expanded;
        final double playX = expanded * (sideWidth + spacing);
        final double forwardX =
            playX + playWidth - sideWidth + expanded * (sideWidth + spacing);
        final BorderRadius sideRadius = BorderRadius.circular(height / 2);
        final BorderRadius playRadius = BorderRadius.circular(
          playing ? playingCorner : height / 2,
        );

        Widget side({
          required double left,
          required IconData icon,
          required String label,
          required VoidCallback onTap,
        }) {
          final Widget pane = Transform.scale(
            scale: sideScale,
            child: GooPane(
              child: _GooMediaButton(
                width: sideWidth,
                height: height,
                borderRadius: sideRadius,
                label: label,
                enabled: playing,
                iconAlpha: sideIconAlpha,
                onTap: onTap,
                child: Icon(
                  icon,
                  size: sideIconSize,
                  color: scheme.onSurface.withValues(alpha: sideIconAlpha),
                ),
              ),
            ),
          );
          return Positioned(
            left: left,
            top: 0,
            width: sideWidth,
            height: height,
            child: ExcludeSemantics(
              excluding: !playing,
              child: IgnorePointer(ignoring: !playing, child: pane),
            ),
          );
        }

        return SizedBox(
          width: totalWidth,
          height: height,
          child: GooSurface(
            glass: style,
            color: SurfaceLevel.block.colorOf(scheme),
            blend: MaterialGlassMotion.travelMergeRadius * travel,
            child: SizedBox(
              width: totalWidth,
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: <Widget>[
                  side(
                    left: 0,
                    icon: Icons.replay_10_rounded,
                    label: '后退 10 秒',
                    onTap: onReplay,
                  ),
                  side(
                    left: forwardX,
                    icon: Icons.forward_10_rounded,
                    label: '前进 10 秒',
                    onTap: onForward,
                  ),
                  Positioned(
                    left: playX,
                    top: 0,
                    width: playWidth,
                    height: height,
                    child: GooPane(
                      child: _GooMediaButton(
                        width: playWidth,
                        height: height,
                        borderRadius: playRadius,
                        label: buffering ? '缓冲中' : (playing ? '暂停' : '播放'),
                        selected: playing,
                        onTap: () => onPlayingChanged(!playing),
                        child: buffering
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: ExpressiveLoadingIndicator(
                                  size: 22,
                                  color: scheme.onSurface,
                                ),
                              )
                            : Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: playIconSize,
                                color: scheme.onSurface,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 一页共用的玻璃媒体按钮：不自行绘制玻璃，只负责按压、命中与语义。
class _GooMediaButton extends StatelessWidget {
  const _GooMediaButton({
    required this.width,
    required this.height,
    required this.borderRadius,
    required this.label,
    required this.onTap,
    required this.child,
    this.enabled = true,
    this.selected = false,
    this.iconAlpha = 1,
  });

  final double width;
  final double height;
  final BorderRadius borderRadius;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool enabled;
  final bool selected;
  final double iconAlpha;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final BorderRadius pressedRadius = BorderRadius.circular(
      MaterialGlassMotion.pressCorner(height),
    );
    return MaterialGlassPress(
      enabled: enabled,
      onTap: onTap,
      semanticLabel: label,
      haptic: ExpressiveHapticLevel.selection,
      selected: selected,
      builder: (BuildContext context, double press, bool focused) {
        final double t = press.clamp(0.0, 1.0).toDouble();
        final BorderRadius shape = BorderRadius.lerp(
          borderRadius,
          pressedRadius,
          t,
        )!;
        return Transform.scale(
          scale: MaterialGlassMotion.pressScale(press),
          child: SizedBox(
            width: width,
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected
                    ? scheme.primary.withValues(alpha: 0.16 * iconAlpha)
                    : const Color(0x00000000),
                borderRadius: shape,
              ),
              child: Center(child: child),
            ),
          ),
        );
      },
    );
  }
}
