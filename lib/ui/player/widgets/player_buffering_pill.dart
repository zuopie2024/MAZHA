part of '../player_view.dart';

/// 持续缓冲提示：**只在真实 `isBuffering` 为真时**出现（`PlayerPhase.buffering`）。
///
/// 与初始化态的区别：
/// - 初始化 = 首帧还没拿到，画面区是整屏加载层；
/// - 缓冲 = 已经能播、但数据跟不上，这里的角标叠在画面上，不遮控件。
class PlayerBufferingPill extends StatelessWidget {
  const PlayerBufferingPill({super.key, this.label = '缓冲中…'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = PlayerTokens.of(context);
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
        decoration: ShapeDecoration(
          color: tokens.scrimTop,
          shape: AppShape.all(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: tokens.onMedia,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: AppTextStyle.caption2.of(context).copyWith(color: tokens.onMedia),
            ),
          ],
        ),
      ),
    );
  }
}
