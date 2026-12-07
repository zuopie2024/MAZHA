import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 标签的三种角色。
enum ExpressiveChipKind {
  /// 可选中（筛选/视图切换）：选中时 tonal 底 + 实心文字。
  selectable,

  /// 只读状态：低对比底 + 语义色。
  status,

  /// 计数/元信息：透明底 + 描边。
  meta,
}

/// MAZHA 统一标签 / 胶囊 / 筛选芯片。
///
/// * squircle 形状（不是纯胶囊），高度 32，命中区仍撑到 48；
/// * 选中/未选中/按压/禁用四态由统一令牌驱动；
/// * 选中态用弹簧轻微"膨"一下（shape morph），不做颜色闪烁。
class ExpressiveChip extends StatelessWidget {
  const ExpressiveChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.kind = ExpressiveChipKind.selectable,
    this.tone,
    this.dense = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? icon;
  final ExpressiveChipKind kind;

  /// status 类型的语义色（默认 secondary）。
  final Color? tone;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool enabled = onTap != null;
    final double height = dense ? ExpressiveTokens.chipHeightDense : ExpressiveTokens.chipHeight;
    final double radius = height / 2;

    final (Color bg, Color fg, Color? border) = switch (kind) {
      ExpressiveChipKind.selectable =>
        selected
            ? (cs.secondaryContainer, cs.onSecondaryContainer, null)
            : (
                // 未选中态用软底而不是 1px 描边：squircle 收角会把 hairline 的
                // 左右竖边压到亚像素，真机上只剩四个角的弧线（2403 实测像坏控件）。
                cs.surfaceContainerHigh,
                enabled ? cs.onSurfaceVariant : ExpressiveColors.disabledContent(cs),
                null,
              ),
      ExpressiveChipKind.status => (
        (tone ?? cs.secondary).withValues(alpha: 0.14),
        tone ?? cs.secondary,
        null,
      ),
      ExpressiveChipKind.meta => (cs.surfaceContainerHigh, cs.onSurfaceVariant, null),
    };

    final Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          IconTheme.merge(
            data: IconThemeData(size: ExpressiveTokens.iconXs, color: fg),
            child: icon!,
          ),
          const SizedBox(width: 5),
        ],
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: fg, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
        ),
      ],
    );

    return Semantics(
      button: onTap != null,
      selected: kind == ExpressiveChipKind.selectable ? selected : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: ExpressiveTokens.minTapTarget),
        child: Align(
          alignment: Alignment.center,
          widthFactor: 1,
          heightFactor: 1,
          child: MotionPressable(
            onTap: onTap,
            enabled: enabled,
            restRadius: radius,
            pressedRadius: ExpressiveTokens.cornerXs,
            haptic: kind == ExpressiveChipKind.selectable,
            child: AnimatedContainer(
              duration: ExpressiveTokens.durationFast,
              height: height,
              padding: EdgeInsets.symmetric(
                horizontal: dense ? ExpressiveTokens.space2 : ExpressiveTokens.space3,
              ),
              decoration: BoxDecoration(
                color: bg,
                border: border == null
                    ? null
                    : Border.all(color: border, width: ExpressiveTokens.strokeHairline),
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}
