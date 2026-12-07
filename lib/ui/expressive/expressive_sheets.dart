import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 统一的弹层入口。
///
/// 与项目里散落的 `showModalBottomSheet` 相比，这里固定了：
/// 圆角（顶部 squircle 28）、遮罩、拖动关闭、安全区、背景色、入场时长。
/// 页面只需要给内容，不再各写一套 shape/barrier。
Future<T?> showExpressiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool dismissible = true,
  double maxHeightFactor = 0.92,
  Color? backgroundColor,
}) {
  final ColorScheme cs = Theme.of(context).colorScheme;
  final Size size = MediaQuery.sizeOf(context);

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: dismissible,
    enableDrag: dismissible,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: backgroundColor ?? cs.surfaceContainerLow,
    barrierColor: cs.scrim.withValues(alpha: 0.42),
    sheetAnimationStyle: const AnimationStyle(
      duration: ExpressiveTokens.durationTransition,
      reverseDuration: Duration(milliseconds: 220),
    ),
    constraints: BoxConstraints(maxHeight: size.height * maxHeightFactor),
    shape: ExpressiveShape.squircleOnly(
      topLeft: ExpressiveTokens.cornerSheet,
      topRight: ExpressiveTokens.cornerSheet,
    ),
    builder: (BuildContext context) => _ExpressiveSheetFrame(child: builder(context)),
  );
}

class _ExpressiveSheetFrame extends StatelessWidget {
  const _ExpressiveSheetFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: ExpressiveTokens.space3, bottom: ExpressiveTokens.space2),
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Flexible(child: child),
      ],
    );
  }
}

/// 弹层内容骨架：标题行 + 内容 + 底部动作。
class ExpressiveSheetScaffold extends StatelessWidget {
  const ExpressiveSheetScaffold({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions = const <Widget>[],
    this.scrollable = true,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget body = scrollable
        ? SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              ExpressiveTokens.pageGutterOf(context),
              0,
              ExpressiveTokens.pageGutterOf(context),
              ExpressiveTokens.space4,
            ),
            child: child,
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(
              ExpressiveTokens.pageGutterOf(context),
              0,
              ExpressiveTokens.pageGutterOf(context),
              ExpressiveTokens.space4,
            ),
            child: child,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.fromLTRB(
            ExpressiveTokens.pageGutterOf(context),
            0,
            ExpressiveTokens.pageGutterOf(context),
            ExpressiveTokens.space3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        Flexible(child: body),
        if (actions.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              ExpressiveTokens.pageGutterOf(context),
              0,
              ExpressiveTokens.pageGutterOf(context),
              ExpressiveTokens.space4,
            ),
            child: Row(
              children: <Widget>[
                for (int i = 0; i < actions.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: ExpressiveTokens.space3),
                  Expanded(child: actions[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
