part of '../player_view.dart';

/// B 态（折叠横屏）顶栏：Cinema 风格的片名区 + 真实入口。
///
/// 与 A/C/D 的 [PlayerTopControls] 相比，这里只换视觉与信息层级，
/// **入口仍然是同一批真实能力**：返回、比例、选集（内含线路）、锁定。
/// 设置面板在生产环境尚未存在（UI-2C-0 审计结论），所以这里不放「设置」，
/// 不做装饰性按钮。
class PlayerTopBar extends StatelessWidget {
  const PlayerTopBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.aspectLabel,
    required this.locked,
    required this.episodeCount,
    required this.onBack,
    required this.onCycleAspect,
    required this.onOpenMore,
    required this.onToggleLock,
    this.lineLabel = '',
    this.hingeGutter = 0,
  });

  /// 影视名（真实 `vodName`）。
  final String title;

  /// 次行：`集名 · 线路` + 真实观看状态。
  final String subtitle;

  /// 当前比例档位文案（真实 `PlayerAspectMode`）。
  final String aspectLabel;

  final bool locked;

  /// 真实集数（`vod.episodeGroups` 里当前线路的集数）；0 表示不显示选集入口。
  final int episodeCount;

  final VoidCallback onBack;
  final VoidCallback onCycleAspect;

  /// 右上角唯一的「更多」入口（UI-2C-6-R1 §4）。
  final VoidCallback onOpenMore;

  final VoidCallback onToggleLock;

  /// 当前线路名（真实 `EpisodeGroup.flag`）；空串则不显示线路入口。
  final String lineLabel;

  /// 铰链沟槽：有真实折叠特征时让控制层避开折痕。
  final double hingeGutter;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);

    // 锁定态：只留解锁入口，其余控件全部收起（避免误触）。
    if (locked) {
      return Align(
        alignment: Alignment.topRight,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.only(top: 8, right: 12 + hingeGutter / 2),
            child: _CinemaIconButton(
              icon: Icons.lock_rounded,
              tokens: tokens,
              tooltip: '解锁',
              onPressed: onToggleLock,
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.scrimTop,
            tokens.scrimTop.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            PlayerMetrics.gutter + hingeGutter / 2,
            10,
            PlayerMetrics.gutter + hingeGutter / 2,
            26,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _CinemaIconButton(
                icon: Icons.arrow_back_rounded,
                tokens: tokens,
                tooltip: '返回',
                onPressed: onBack,
              ),
              const SizedBox(width: PlayerMetrics.gapM),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.title3
                            .of(context, emphasized: true)
                            .copyWith(color: tokens.onMedia),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: tokens.onMediaMuted),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // 选集 / 线路 / 比例只在底部控制条出现，顶栏不重复（UI-2C-6 统一裁定）。
              _CinemaIconButton(
                icon: Icons.more_vert_rounded,
                tokens: tokens,
                tooltip: '更多',
                onPressed: onOpenMore,
              ),
              const SizedBox(width: 8),
              // 锁定固定在右上角，与「更多」并列；锁定后只剩解锁入口。
              _CinemaIconButton(
                icon: Icons.lock_open_rounded,
                tokens: tokens,
                tooltip: '锁定控制层',
                onPressed: onToggleLock,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶栏上的文字胶囊（比例 / 选集）。
class _CinemaChip extends StatelessWidget {
  const _CinemaChip({
    required this.label,
    required this.tokens,
    required this.onPressed,
    this.onPanel = false,
  });

  final String label;
  final PlayerTokens tokens;
  final VoidCallback onPressed;

  /// true 时按「信息面板」配色：胶囊底色与文字都取自 `onPanel`，
  /// 浅色主题下才不会出现白底白字（UI-2C-6 深浅主题统一裁定）。
  final bool onPanel;

  @override
  Widget build(BuildContext context) {
    final Color foreground = onPanel ? tokens.onPanel : tokens.onMedia;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          ExpressiveHaptics.press();
          onPressed();
        },
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: foreground.withValues(alpha: 0.12),
            shape: const StadiumBorder(),
          ),
          child: Text(
            label,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: foreground),
          ),
        ),
      ),
    );
  }
}

/// 顶栏图标按钮（带按压反馈，圆形 hover 底）。
class _CinemaIconButton extends StatefulWidget {
  const _CinemaIconButton({
    required this.icon,
    required this.tokens,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final PlayerTokens tokens;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  State<_CinemaIconButton> createState() => _CinemaIconButtonState();
}

class _CinemaIconButtonState extends State<_CinemaIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final Widget child = AnimatedScale(
      scale: _down ? 0.9 : 1,
      duration: PlayerMotion.playMorph,
      curve: PlayerMotion.curveEmphasis,
      child: Container(
        width: PlayerMetrics.touchMin,
        height: PlayerMetrics.touchMin,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.tokens.onMedia.withValues(alpha: _down ? 0.18 : 0.04),
          shape: BoxShape.circle,
        ),
        child: Icon(widget.icon, size: 22, color: widget.tokens.onMedia),
      ),
    );

    return Semantics(
      button: true,
      label: widget.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) {
          setState(() => _down = false);
          ExpressiveHaptics.press();
          widget.onPressed();
        },
        child: child,
      ),
    );
  }
}
