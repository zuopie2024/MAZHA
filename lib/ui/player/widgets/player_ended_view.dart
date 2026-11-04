part of '../player_view.dart';

/// 播放结束视图。
///
/// 说明：生产播放器当前**没有**结束态 UI（UI-2A 审计 §1.6 已记录）。
/// 本组件按 UI-1 设计先落地，但**不接线**，避免在结构重构阶段改变播放行为。
/// UI-2B 获得授权后，由 `PlayerStage` 在 `PlayerPhase.ended` 时挂载。
class PlayerEndedView extends StatelessWidget {
  const PlayerEndedView({
    super.key,
    required this.title,
    this.hasNext = false,
    this.onNext,
    this.onReplay,
  });

  final String title;
  final bool hasNext;
  final VoidCallback? onNext;
  final VoidCallback? onReplay;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        decoration: ShapeDecoration(
          color: const Color(0xCC000000),
          shape: AppShape.all(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '播放结束',
              style: AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: const Color(0xFFFFFFFF)),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: const Color(0xCCFFFFFF)),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasNext)
                  TextButton(onPressed: onNext, child: const Text('下一集')),
                const SizedBox(width: 8),
                TextButton(onPressed: onReplay, child: const Text('重播')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
