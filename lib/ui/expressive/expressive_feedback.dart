import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

enum ExpressiveFeedbackKind { info, success, warning, error }

/// 统一反馈条（Snackbar 的 MAZHA 版本）。
///
/// 全软件只用这一个入口，避免每个页面各写一套提示样式。
/// 形态：浮起的 squircle 卡片 + 左侧语义图标 + 可选动作。
abstract final class ExpressiveFeedback {
  static void show(
    BuildContext context, {
    required String message,
    ExpressiveFeedbackKind kind = ExpressiveFeedbackKind.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final (Color bg, Color fg, IconData icon) = switch (kind) {
      ExpressiveFeedbackKind.info => (
        cs.surfaceContainerHighest,
        cs.onSurface,
        Icons.info_outline_rounded,
      ),
      ExpressiveFeedbackKind.success => (
        cs.tertiaryContainer,
        cs.onTertiaryContainer,
        Icons.check_circle_outline_rounded,
      ),
      ExpressiveFeedbackKind.warning => (
        cs.secondaryContainer,
        cs.onSecondaryContainer,
        Icons.warning_amber_rounded,
      ),
      ExpressiveFeedbackKind.error => (
        cs.errorContainer,
        cs.onErrorContainer,
        Icons.error_outline_rounded,
      ),
    };

    if (kind == ExpressiveFeedbackKind.success) {
      ExpressiveHaptics.confirm();
    } else if (kind == ExpressiveFeedbackKind.error) {
      ExpressiveHaptics.tap();
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: bg,
        duration: duration,
        margin: const EdgeInsets.fromLTRB(
          ExpressiveTokens.space4,
          0,
          ExpressiveTokens.space4,
          ExpressiveTokens.space4,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: ExpressiveTokens.space4,
          vertical: ExpressiveTokens.space3,
        ),
        shape: ExpressiveShape.squircle(ExpressiveTokens.cornerLg),
        content: Row(
          children: <Widget>[
            Icon(icon, size: ExpressiveTokens.iconMd, color: fg),
            const SizedBox(width: ExpressiveTokens.space2),
            Expanded(
              child: Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: fg),
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(width: ExpressiveTokens.space2),
              ExpressiveButton(
                label: actionLabel,
                size: ExpressiveButtonSize.small,
                variant: ExpressiveButtonVariant.text,
                onPressed: () {
                  messenger.hideCurrentSnackBar();
                  onAction();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  static void success(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.success);

  static void error(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.error);

  static void info(BuildContext context, String message) =>
      show(context, message: message);
}

/// 统一空状态 / 错误状态。
///
/// 之前各页面各写一套图标 + 文案 + 按钮，这里收敛成一个组件：
/// 图标、标题、说明、可选动作，间距与字号全部走令牌。
class ExpressiveEmptyState extends StatelessWidget {
  const ExpressiveEmptyState({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.description,
    this.action,
    this.compact = false,
  }) : assert(icon != null || leading != null, 'icon or leading required');

  /// Material icon. MAZHA pages pass a [GlyphIcon] through [leading] instead so
  /// the empty state keeps the product's own icon language.
  final IconData? icon;

  /// Custom glyph rendered inside the same container as [icon].
  final Widget? leading;
  final String title;
  final String? description;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? ExpressiveTokens.space4 : ExpressiveTokens.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: compact ? 56 : 72,
              height: compact ? 56 : 72,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(ExpressiveTokens.cornerXl),
              ),
              child: leading ??
                  Icon(
                    icon,
                    size: compact
                        ? ExpressiveTokens.iconXl
                        : ExpressiveTokens.iconDisplay,
                    color: cs.onSurfaceVariant,
                  ),
            ),
            SizedBox(height: compact ? ExpressiveTokens.space3 : ExpressiveTokens.space4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            if (description != null) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
            if (action != null) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space5),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
