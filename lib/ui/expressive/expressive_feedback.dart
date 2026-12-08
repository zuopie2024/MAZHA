import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_snack.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

enum ExpressiveFeedbackKind { info, success, warning, error }

/// 统一反馈条（全软件唯一的轻提示入口）。
///
/// 底层换成 Bunpod 的 `showExpressiveSnack`：root Overlay 里最多堆 3 条、
/// 同文案同图标只抖一下不重复新增、按住暂停倒计时、下滑 24px 或 300px/s
/// 甩出即关闭、入场弹簧 + arch 形 pill。MAZHA 只保留自己的语义层 ——
/// 四档 [ExpressiveFeedbackKind] 决定图标与触觉，样式仍由 Adapter 决定。
///
/// 不再提供"反馈条里的动作按钮"：Bunpod 的 pill 是单行文案架构，
/// 需要动作的反馈改用对话框或 Sheet（调用方自行承担，仓库内无此用法）。
abstract final class ExpressiveFeedback {
  static void show(
    BuildContext context, {
    required String message,
    ExpressiveFeedbackKind kind = ExpressiveFeedbackKind.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    final IconData icon = switch (kind) {
      ExpressiveFeedbackKind.info => ExpressiveSnackIcons.info,
      ExpressiveFeedbackKind.success => ExpressiveSnackIcons.success,
      ExpressiveFeedbackKind.warning => ExpressiveSnackIcons.warning,
      ExpressiveFeedbackKind.error => ExpressiveSnackIcons.error,
    };
    if (kind == ExpressiveFeedbackKind.success) {
      ExpressiveHaptics.success();
    } else if (kind == ExpressiveFeedbackKind.error) {
      ExpressiveHaptics.press();
    }
    showMazhaSnack(context, message: message, icon: icon, duration: duration);
  }

  static void warning(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.warning);

  static void success(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.success);

  static void error(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.error);

  static void info(BuildContext context, String message) => show(context, message: message);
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
              child:
                  leading ??
                  Icon(
                    icon,
                    size: compact ? ExpressiveTokens.iconXl : ExpressiveTokens.iconDisplay,
                    color: cs.onSurfaceVariant,
                  ),
            ),
            SizedBox(height: compact ? ExpressiveTokens.space3 : ExpressiveTokens.space4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
            ),
            if (description != null) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant, height: 1.35),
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
