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
                  Haptics.tap();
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
              // 比例（M3 菜单）
              MenuAnchor(
                builder: (context, controller, child) => IconButton(
                  onPressed: () {
                    Haptics.tap();
                    controller.isOpen ? controller.close() : controller.open();
                  },
                  icon: Center(
                    child: Text(
                      aspectLabels[aspectIndex],
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.onMedia,
                      ),
                    ),
                  ),
                ),
                menuChildren: <Widget>[
                  for (var i = 0; i < aspectLabels.length; i++)
                    MenuItemButton(
                      leadingIcon: Icon(
                        i == aspectIndex
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 18,
                      ),
                      onPressed: () => onAspectSelected(i),
                      child: Text(aspectLabels[i]),
                    ),
                ],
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
