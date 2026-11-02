import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:material_ui/material_ui.dart';

/// 圆角玻璃按钮：返回键 / 关闭键 / 搜索框上的小按钮都用它。
///
/// 液态玻璃开（标准 / 高质量）时走真实折射；关掉时退回半透明实面色。
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.glyph,
    required this.onPressed,
    this.size = 18,
    this.diameter = 40,
    this.tooltip,
  });

  final Glyph glyph;
  final VoidCallback? onPressed;
  final double size;
  final double diameter;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final glass = LiquidGlassScope.of(context);

    final inner = SizedBox(
      width: diameter,
      height: diameter,
      child: Center(
        child: GlyphIcon(glyph, size: size, color: colorScheme.onSurface),
      ),
    );

    final button = Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: AppRadius.all(diameter),
        onTap: onPressed,
        child: inner,
      ),
    );

    final styled = glass
        ? LiquidGlass(
            style: LiquidGlassStyle.pill(colorScheme),
            child: button,
          )
        : Material(
            color: SurfaceLevel.card.colorOf(colorScheme).withValues(alpha: 0.9),
            borderRadius: AppRadius.all(diameter),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: AppRadius.all(diameter),
              onTap: onPressed,
              child: inner,
            ),
          );

    if (tooltip == null) {
      return styled;
    }
    return Tooltip(message: tooltip!, child: styled);
  }
}

/// 玻璃容器：搜索框、订阅面板这类「一块面」用它，随液态玻璃开关自适应。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding = EdgeInsets.zero,
    this.solid,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;

  /// 强制实色（例如换源抽屉不用玻璃）。
  final Color? solid;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final content = Padding(padding: padding, child: child);
    if (solid != null) {
      return Material(
        color: solid,
        borderRadius: AppRadius.all(radius),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }
    if (glass) {
      return LiquidGlass(
        style: LiquidGlassStyle.regular(colorScheme),
        borderRadius: AppRadius.all(radius),
        child: content,
      );
    }
    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.all(radius),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}
