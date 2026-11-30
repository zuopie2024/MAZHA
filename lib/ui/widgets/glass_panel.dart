import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// 真正的背景模糊玻璃层（不是低透明度纯色）。
///
/// 只给需要覆盖在图片上的一小块区域使用：整页大面积模糊会掉帧。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.blur = 16,
    this.tint,
    this.borderRadius,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double blur;
  final Color? tint;
  final BorderRadius? borderRadius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final BorderRadius radius = borderRadius ?? BorderRadius.circular(20);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint ?? scheme.surface.withValues(alpha: 0.42),
            borderRadius: radius,
            border: Border.all(color: scheme.onSurface.withValues(alpha: 0.06)),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// 海报底部到页面背景的多层融合渐变。
///
/// 与早期「压一条黑色渐变带」不同：这里用作品色 + 表面色分层叠加，
/// 上层几乎透明以保留海报纹理，下层逐步过渡到页面底色。
class PosterFade extends StatelessWidget {
  const PosterFade({
    super.key,
    required this.color,
    this.height = 168,
    this.begin = 0.0,
  });

  final Color color;
  final double height;
  final double begin;

  @override
  Widget build(BuildContext context) {
    final Color base = Theme.of(context).colorScheme.surface;
    return IgnorePointer(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                color.withValues(alpha: 0.0),
                Color.alphaBlend(
                  color.withValues(alpha: 0.18),
                  base,
                ).withValues(alpha: 0.55),
                Color.alphaBlend(
                  color.withValues(alpha: 0.10),
                  base,
                ).withValues(alpha: 0.92),
                base,
              ],
              stops: <double>[begin, 0.38, 0.72, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}
