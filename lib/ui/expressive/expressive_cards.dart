import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 通用卡片容器。
///
/// M3 Expressive 的卡片靠"容器色调 + 极淡描边"区分层级，不靠重边框和阴影堆叠；
/// 影视海报卡片优先保证海报本身的视觉表现（见 [ExpressivePosterCard]）。
class ExpressiveCard extends StatelessWidget {
  const ExpressiveCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(ExpressiveTokens.space4),
    this.radius = ExpressiveTokens.cornerLg,
    this.color,
    this.border = true,
    this.elevated = false,
    this.expand = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final bool border;
  final bool elevated;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color bg = color ??
        (elevated ? cs.surfaceContainerHighest : cs.surfaceContainerHigh);

    Widget body = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        border: border
            ? Border.all(
                color: ExpressiveColors.cardBorder(cs),
                width: ExpressiveTokens.strokeHairline,
              )
            : null,
        boxShadow: elevated
            ? <BoxShadow>[
                BoxShadow(
                  color: cs.shadow.withValues(alpha: 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: child,
    );

    if (expand) body = SizedBox(width: double.infinity, child: body);

    if (onTap == null) {
      return ExpressiveShape.clip(radius: radius, child: body);
    }
    return MotionPressable(
      onTap: onTap,
      restRadius: radius,
      pressedRadius: ExpressiveTokens.cornerMd,
      haptic: false,
      child: body,
    );
  }
}

/// 影视海报卡片：海报是主角，文字只用两行（片名 + 元信息）。
class ExpressivePosterCard extends StatelessWidget {
  const ExpressivePosterCard({
    super.key,
    required this.poster,
    required this.title,
    this.meta,
    this.badge,
    this.onTap,
    this.width = 124,
    this.aspectRatio = 2 / 3,
    this.radius = ExpressiveTokens.cornerMd,
  });

  final Widget poster;
  final String title;
  final String? meta;
  final Widget? badge;
  final VoidCallback? onTap;
  final double width;
  final double aspectRatio;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget art = AspectRatio(
      aspectRatio: aspectRatio,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ExpressiveShape.clip(radius: radius, child: poster),
          if (badge != null)
            Positioned(left: 6, bottom: 6, child: badge!),
        ],
      ),
    );

    return SizedBox(
      width: width,
      child: MotionPressable(
        onTap: onTap,
        restRadius: radius,
        pressedRadius: ExpressiveTokens.cornerSm,
        haptic: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            art,
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w600,
                height: 1.15,
              ),
            ),
            if (meta != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                meta!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 列表行：设置页、订阅源、账号、轨道等统一用它。
class ExpressiveListRow extends StatelessWidget {
  const ExpressiveListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.dense = false,
    this.selected = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool dense;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final ExpressiveDensity density = ExpressiveTokens.densityOf(context);

    final Widget row = Container(
      constraints: BoxConstraints(
        minHeight: dense ? 48 : ExpressiveTokens.rowHeightOf(density),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: ExpressiveTokens.space4,
        vertical: dense ? ExpressiveTokens.space2 : ExpressiveTokens.space3,
      ),
      decoration: BoxDecoration(
        color: selected ? cs.secondaryContainer : Colors.transparent,
      ),
      child: Row(
        children: <Widget>[
          if (leading != null) ...<Widget>[
            IconTheme.merge(
              data: IconThemeData(
                size: ExpressiveTokens.iconMd,
                color: selected ? cs.onSecondaryContainer : cs.onSurfaceVariant,
              ),
              child: leading!,
            ),
            const SizedBox(width: ExpressiveTokens.space3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: selected ? cs.onSecondaryContainer : cs.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: selected
                          ? cs.onSecondaryContainer.withValues(alpha: 0.8)
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: ExpressiveTokens.space3),
            trailing!,
          ] else if (onTap != null)
            Icon(
              Icons.chevron_right_rounded,
              size: ExpressiveTokens.iconMd,
              color: cs.onSurfaceVariant,
            ),
        ],
      ),
    );

    if (onTap == null) return row;
    return MotionPressable(
      onTap: onTap,
      restRadius: ExpressiveTokens.cornerSm,
      pressedRadius: ExpressiveTokens.cornerXs,
      haptic: false,
      child: row,
    );
  }
}
