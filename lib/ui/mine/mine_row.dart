import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/widgets/pressable.dart';

/// 「我的」页的一行：左图标 + 标题 + 行尾值/按钮 + 箭头。
///
/// 两件事只在真机上才看得出来，所以单独成组件便于回归：
/// - **让开浮条**：浮条（竖挂那个胶囊）压在页面右侧，行尾的值与箭头会被它盖住，
///   所以右侧内边距加上 `DockGutterScope.of(context)`。
/// - **不写死高度**：系统字号调到 1.5 倍时标题会换行，固定 58 高会裁字，
///   改成 `minHeight: 58` + 上下各 10 的内边距，让它自己长高。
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

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final double gutter = DockGutterScope.of(context);
    return Pressable(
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
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ),
            if (trailing.isNotEmpty)
              Text(
                trailing,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            if (actionLabel != null) ...<Widget>[
              const SizedBox(width: 8),
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                ),
                child: Text(actionLabel!, style: const TextStyle(fontSize: 12)),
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
