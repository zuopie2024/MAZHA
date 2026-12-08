part of '../player_view.dart';

/// 顶部控制条：返回 / 片名 / 线路 / 比例菜单 / 锁定 / 选集。
///
/// 位置、尺寸、颜色、菜单结构全部沿用重构前的实现。
class PlayerTopControls extends StatelessWidget {
  const PlayerTopControls({
    super.key,
    required this.title,
    required this.flag,
    required this.aspectLabels,
    required this.aspectIndex,
    required this.locked,
    required this.hasVod,
    required this.onBack,
    required this.onAspectSelected,
    required this.onToggleLock,
    this.onOpenMore,
    required this.onOpenEpisodes,
  });

  final String title;
  final String flag;
  final List<String> aspectLabels;
  final int aspectIndex;
  final bool locked;
  final bool hasVod;
  final VoidCallback onBack;
  final ValueChanged<int> onAspectSelected;
  final VoidCallback onToggleLock;

  /// 右上角「更多」：与锁定并列，接同一套更多面板。
  final VoidCallback? onOpenMore;
  final VoidCallback onOpenEpisodes;

  @override
  Widget build(BuildContext context) {
    final tokens = PlayerTokens.of(context);
    return PositionedDirectional(
      top: 0,
      start: 0,
      end: 0,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tokens.scrimTop, tokens.scrimTop.withValues(alpha: 0)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              IconButton(
                onPressed: () {
                  ExpressiveHaptics.press();
                  onBack();
                },
                icon: GlyphIcon(AppGlyphs.arrowBack, color: tokens.onMedia),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.callout
                          .of(context, emphasized: true)
                          .copyWith(color: tokens.onMedia),
                    ),
                    Text(
                      '线路：$flag',
                      style: AppTextStyle.caption2.of(context).copyWith(
                        color: tokens.onMediaMuted,
                      ),
                    ),
                  ],
                ),
              ),
              // 锁定
              IconButton(
                onPressed: onToggleLock,
                icon: Icon(
                  locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  color: tokens.onMedia,
                ),
              ),
              if (hasVod)
                IconButton(
                  onPressed: onOpenEpisodes,
                  icon: GlyphIcon(CatGlyphs.episodes, color: tokens.onMedia),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
