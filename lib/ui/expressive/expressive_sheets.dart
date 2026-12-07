import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 统一的弹层入口（全软件唯一）。
///
/// 走 Bunpod 的弹簧 route（见 [showMazhaSheet]）：入场
/// `expressiveSpatialDefault`、退场 `standardSpatialFast`、拖拽按自身高度归一化、
/// 过拖有阻尼、遮罩不吃过冲。MAZHA 只补外观（`cornerSheet` 圆角、容器色、抓手）
/// 与内容骨架。
///
/// `dismissible: false` 的调用点仍走旧的 Material route —— Bunpod 的 route 把
/// `barrierDismissible` 写死为 true，本次不改上游源码（见 third_party/bunpod/README.md）。
Future<T?> showExpressiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool dismissible = true,
  double maxHeightFactor = 0.92,
  Color? backgroundColor,
}) {
  if (dismissible) {
    return showMazhaSheet<T>(
      context: context,
      builder: (BuildContext frameContext) => MazhaSheetSurface(
        maxHeightFactor: maxHeightFactor,
        child: _maybeTint(backgroundColor, builder(frameContext)),
      ),
    );
  }

  final ColorScheme cs = Theme.of(context).colorScheme;
  final Size size = MediaQuery.sizeOf(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: false,
    enableDrag: false,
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

Widget _maybeTint(Color? background, Widget child) {
  if (background == null) {
    return child;
  }
  return ColoredBox(color: background, child: child);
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
          padding: const EdgeInsets.only(
            top: ExpressiveTokens.space3,
            bottom: ExpressiveTokens.space2,
          ),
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
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface),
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
