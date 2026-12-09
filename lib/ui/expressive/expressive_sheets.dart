import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 统一的弹层入口（全软件唯一）。
///
/// P4-2 起所有弹层（含 `dismissible: false`）都走 [showMazhaSheet] 这一条
/// 弹簧路由：弹簧只来自 `ExpressiveSpringProfile.immersive`、触觉只在展开与
/// 松手吸附时各触发一次、Reduced Motion 走临界阻尼直落。不再保留
/// Material `showModalBottomSheet` 的第二套实现，也不再有两条抓手。
///
/// `isScrollControlled` 仅为兼容既有调用点保留：本实现始终按内容高度布局并用
/// `maxHeightFactor` 限高，语义与 `true` 一致。
Future<T?> showExpressiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool dismissible = true,
  double maxHeightFactor = 0.92,
  Color? backgroundColor,
}) {
  return showMazhaSheet<T>(
    context: context,
    dismissible: dismissible,
    maxHeightFactor: maxHeightFactor,
    // 这里自己构造 Surface（要透传动态底色），避免再包一层。
    wrapSurface: false,
    builder: (BuildContext frameContext) => MazhaSheetSurface(
      maxHeightFactor: maxHeightFactor,
      backgroundColor: backgroundColor,
      child: builder(frameContext),
    ),
  );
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
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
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
