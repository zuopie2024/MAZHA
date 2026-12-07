import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 「我的」页的一行：左图标 + 标题 + 行尾值/按钮 + 箭头。
///
/// 三件事只在真机上才看得出来，所以单独成组件便于回归：
/// - **让开浮条**：浮条（竖挂那个胶囊）压在页面右侧，行尾的值与箭头会被它盖住，
///   所以右侧内边距加上 `DockGutterScope.of(context)`。
/// - **不写死高度**：系统字号调到 1.5 倍时标题会换行，固定 58 高会裁字，
///   改成 `minHeight: 58` + 上下各 10 的内边距，让它自己长高。
/// - **窄屏大字号改成上下两段**：369dp 折叠外屏 + 2.0 字号时，一行里
///   标题、行尾值、重新授权按钮、箭头四样东西挤不下 —— 单行省略会把标题压成
///   「网…」（真机 2026-12-03 现场），不省略则「网盘账号」被排成一行一个字。
///   所以字号放大到 1.6 倍以上时，把「标题」放第一行、把「行尾值 + 动作」放第二行。
class MineRow extends StatelessWidget {
  const MineRow({
    super.key,
    required this.glyph,
    required this.label,
    this.trailing = '',
    this.onTap,
    this.actionLabel,
    this.onAction,
  });

  final Glyph glyph;
  final String label;
  final String trailing;
  final VoidCallback? onTap;

  /// 行尾的次要动作（如「重新授权」）：始终可见、与 onTap 互不干扰。
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 超过这个字号倍数就走「标题一行、行尾一行」的堆叠布局。
  static const double stackFromTextScale = 1.6;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final double gutter = DockGutterScope.of(context);
    final bool stacked =
        MediaQuery.textScalerOf(context).scale(1) >= stackFromTextScale;

    final TextStyle titleStyle = AppTextStyle.subheadline.of(
      context,
      emphasized: true,
    );
    final Widget trailingText = Text(
      trailing,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textAlign: stacked ? TextAlign.start : TextAlign.end,
      style: AppTextStyle.footnote
          .of(context)
          .copyWith(color: cs.onSurfaceVariant),
    );
    final Widget? action = actionLabel == null
        ? null
        // 行内次级动作：用 MotionPressable + 文本，而不是 ExpressiveButton。
        // 原因：ExpressiveButton 的胶囊内边距会在 393dp 窄屏上把标题挤成 1 个字
        //（`test/p11_mine_row_narrow_test.dart` 抓得到）；这里保持行内紧凑，
        // 但命中区仍由 MotionPressable 撑到 48dp，动效/触觉/语义与按钮同源。
        : MotionPressable(
            restRadius: ExpressiveTokens.cornerSm,
            onTap: onAction,
            semanticLabel: actionLabel,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                actionLabel!,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context, emphasized: true),
              ),
            ),
          );

    return MotionPressable(
      restRadius: ExpressiveTokens.cornerLg,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: EdgeInsets.fromLTRB(16, 10, 16 + gutter, 10),
        decoration: BoxDecoration(
          color: SurfaceLevel.card.colorOf(cs),
          borderRadius: AppRadius.lg,
        ),
        child: Row(
          children: <Widget>[
            GlyphIcon(glyph, size: 20, color: cs.onSurface),
            const SizedBox(width: 14),
            Expanded(
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                        if (trailing.isNotEmpty || action != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Row(
                            children: <Widget>[
                              if (trailing.isNotEmpty)
                                Flexible(child: trailingText),
                              if (action != null) ...<Widget>[
                                const SizedBox(width: 8),
                                action,
                              ],
                            ],
                          ),
                        ],
                      ],
                    )
                  : Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
            ),
            if (!stacked) ...<Widget>[
              // 非堆叠时行尾值**不要**被 Expanded 瓜分：Row 里 Expanded 的标题
              // 负责吃掉剩余宽度，行尾值才会被推到右侧内边距上；把行尾值本身
              // 变成 Flexible 会让它和标题平分空间、落到行中间
              // （`test/p11_mine_row_gutter_test.dart` 抓到过这个回归）。
              //
              // 但「行尾值 + 次要动作」这一簇必须有宽度上限：窄屏 360dp 上
              // `Cloud drive accounts / Not signed in / Re-authorize` 这种组合
              // 会以固有宽度占满整行，把标题压成 0 再溢出 109px
              // （`test/app_smoke_test.dart` 在 1080×2340/3.0 视口抓到）。
              // 上限之内两者各自 ellipsis，超长只截断自身，不再顶出容器。
              if (trailing.isNotEmpty || action != null)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.55,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (trailing.isNotEmpty) Flexible(child: trailingText),
                      if (action != null) ...<Widget>[
                        if (trailing.isNotEmpty) const SizedBox(width: 8),
                        Flexible(child: action),
                      ],
                    ],
                  ),
                ),
            ],
            const SizedBox(width: 6),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
