import 'package:material_ui/material_ui.dart';

/// 详情页统一的进入 / 返回转场（移植自 MisaTV `_SoftFadePageTransitionsBuilder`）。
///
/// 上游原注释：「只做透明度过渡，避免整页位移带来的逐帧重绘。」
/// MAZHA 原来的详情页是裸 `MaterialPageRoute`，走全站 SharedAxis 横向推移：
/// 在大屏折叠设备上每次进出都要整页重绘一次横向位移，反复进出会明显掉帧。
/// 这里改成「透明度 + 极小缩放（0.985→1）」，既保留层次，又不再移动像素。
///
/// 返回时用更短的时长（200ms），符合「返回要快、进入可以稍慢」的手感。
class SoftFadeRoute<T> extends PageRouteBuilder<T> {
  SoftFadeRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (BuildContext context, _, _) => builder(context),
        transitionsBuilder:
            (
              BuildContext context,
              Animation<double> animation,
              Animation<double> secondaryAnimation,
              Widget child,
            ) {
              final Animation<double> curved = CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              );
              return FadeTransition(
                opacity: curved,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
                  child: child,
                ),
              );
            },
      );
}
