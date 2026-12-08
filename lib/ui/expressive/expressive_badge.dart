import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';

/// 语义档位：决定角标用哪一组 foreground / container。
///
/// 这里**不**接受任何"海报主色"入参 —— 一条片子的海报可能是纯白、纯黑或
/// 荧光粉，把主色当角标底色必然有一半场景读不出来（F1 的老问题）。
enum ExpressiveBadgeTone {
  /// 页面内的普通信息标（分类、状态、更新集数）。
  neutral,

  /// 压在图片/视频上的标：`onSurface` 做底、`surface` 做字，
  /// 深浅主题自动翻转，任何海报上都读得出来。
  inverse,

  /// 强调标（选中、计数、进行中）。
  accent,
}

/// MAZHA 的信息角标：一个可以贴在海报上、也可以放进列表行的小胶囊。
///
/// 尺寸、圆角、内边距、字阶全部走 Token（`cornerXs` / `caption2`），
/// 页面不再自己拼 `BoxDecoration + BorderRadius.circular(8)`。
/// 一组角标配色：`(background, foreground)`。
///
/// 抽成纯函数是为了能直接拿 `ColorScheme.dark()` / `ColorScheme.light()`
/// 断言对比度 —— 不依赖 `ThemeData` 的装配细节（vendor 这版会盖掉
/// 传进去的 colorScheme，widget 里测不出真实翻转）。
(Color, Color) expressiveBadgeColors(ColorScheme cs, ExpressiveBadgeTone tone) {
  return switch (tone) {
    ExpressiveBadgeTone.neutral => (
      cs.surfaceContainerHighest,
      cs.onSurfaceVariant,
    ),
    ExpressiveBadgeTone.inverse => (
      cs.onSurface.withValues(alpha: 0.86),
      cs.surface,
    ),
    ExpressiveBadgeTone.accent => (cs.primary, cs.onPrimary),
  };
}

class ExpressiveBadge extends StatelessWidget {
  const ExpressiveBadge({
    super.key,
    required this.label,
    this.tone = ExpressiveBadgeTone.neutral,
    this.icon,
    this.dense = true,
    this.maxWidth = 104,
  });

  final String label;
  final ExpressiveBadgeTone tone;
  final IconData? icon;

  /// 紧凑档（列表/海报角标）；关掉后用于区块标题旁的状态标。
  final bool dense;

  /// 大字号+长文案时给个上限并省略，避免把海报挤爆。
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final (Color background, Color foreground) = expressiveBadgeColors(
      cs,
      tone,
    );
    final TextStyle style = AppTextStyle.caption2
        .of(context, emphasized: true)
        .copyWith(color: foreground);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: background,
          shape: ExpressiveShapes.pillBorder(
            dense ? ExpressiveTokens.cornerXs : 14,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 6 : 9,
            vertical: dense ? 2 : 4,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: dense ? 11 : 14, color: foreground),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 数字角标：`0` / 一位 / 两位以上都一样高，宽度只按位增长。
///
/// 布局稳定靠两点：固定 18×16 的最小盒 + 等宽数字（`FontFeature.tabularFigures`）。
/// 数字变化时行不会跳动，也不会把站源名往左挤（F2 的老问题）。
class ExpressiveCountBadge extends StatelessWidget {
  const ExpressiveCountBadge({
    super.key,
    required this.count,
    this.tone = ExpressiveBadgeTone.neutral,
    this.max = 999,
    this.semanticsLabel,
  });

  final int count;
  final ExpressiveBadgeTone tone;

  /// 超过它显示 `999+`，避免三位数以上把行撑开。
  final int max;
  final String? semanticsLabel;

  String get text => count > max ? '$max+' : '$count';

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final (Color background, Color foreground) = expressiveBadgeColors(
      cs,
      tone,
    );

    return Semantics(
      label: semanticsLabel ?? '$count',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 18, minHeight: 16),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: background,
            shape: ExpressiveShapes.pillBorder(ExpressiveTokens.cornerXs),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                text,
                maxLines: 1,
                strutStyle: const StrutStyle(height: 1.05),
                style: AppTextStyle.caption2
                    .of(context, emphasized: true)
                    .copyWith(
                      color: foreground,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
