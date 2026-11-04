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
    return PositionedDirectional(
      top: 0,
      start: 0,
      end: 0,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xCC000000), Color(0x00000000)],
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
                icon: const GlyphIcon(
                  AppGlyphs.arrowBack,
                  color: Color(0xFFFFFFFF),
                ),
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
                          .copyWith(color: const Color(0xFFFFFFFF)),
                    ),
                    Text(
                      '线路：$flag',
                      style: AppTextStyle.caption2.of(context).copyWith(
                        color: const Color(0xCCFFFFFF),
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
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFFFFFFF),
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
                  color: const Color(0xFFFFFFFF),
                ),
              ),
              if (hasVod)
                IconButton(
                  onPressed: onOpenEpisodes,
                  icon: const GlyphIcon(
                    CatGlyphs.episodes,
                    color: Color(0xFFFFFFFF),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
