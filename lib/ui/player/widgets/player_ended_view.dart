part of '../player_view.dart';

/// 播放结束视图。
///
/// UI-2A 先落地但未接线；UI-2B-1 起由 `PlayerStage` 在
/// `PlayerPhase.ended`（真实 `position >= duration - 300ms`）时挂载，
/// 只提供「重播」，**不实现自动下一集**。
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
    final tokens = PlayerTokens.of(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        decoration: ShapeDecoration(color: tokens.panelSurfaceStrong, shape: AppShape.all(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '播放结束',
              style: AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: tokens.onPanel),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: AppTextStyle.caption2.of(context).copyWith(color: tokens.onPanelMuted),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasNext)
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.text,
                    size: ExpressiveButtonSize.small,
                    label: '下一集',
                    onPressed: onNext,
                  ),
                const SizedBox(width: 8),
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  label: '重播',
                  onPressed: onReplay,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
