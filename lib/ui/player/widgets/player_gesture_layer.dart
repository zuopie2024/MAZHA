part of '../player_view.dart';

/// 手势层：只负责把原始手势翻译成回调，不含任何播放逻辑。
///
/// 手势口径与重构前一致：
/// 单击 / 双击 / 长按（临时 2×）/ 左右拖（进度预览）/ 上下拖（左亮度、右音量）。
class PlayerGestureLayer extends StatelessWidget {
  const PlayerGestureLayer({
    super.key,
    required this.child,
    required this.onTap,
    required this.onDoubleTap,
    required this.onLongPressStart,
    required this.onLongPressEnd,
    required this.onHorizontalDragUpdate,
    required this.onHorizontalDragEnd,
    required this.onVerticalDragUpdate,
    required this.onVerticalDragEnd,
  });

  final Widget child;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onLongPressStart;
  final VoidCallback onLongPressEnd;
  final void Function(DragUpdateDetails details) onHorizontalDragUpdate;
  final VoidCallback onHorizontalDragEnd;
  final void Function(DragUpdateDetails details) onVerticalDragUpdate;
  final VoidCallback onVerticalDragEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPressStart: (_) => onLongPressStart(),
      onLongPressEnd: (_) => onLongPressEnd(),
      onLongPressCancel: onLongPressEnd,
      onDoubleTap: onDoubleTap,
      onHorizontalDragUpdate: onHorizontalDragUpdate,
      onHorizontalDragEnd: (_) => onHorizontalDragEnd(),
      onVerticalDragUpdate: onVerticalDragUpdate,
      onVerticalDragEnd: (_) => onVerticalDragEnd(),
      child: child,
    );
  }
}
