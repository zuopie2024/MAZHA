part of '../player_view.dart';

/// 播放器底部操作区（六项，图标胶囊，无文字）。
///
/// 顺序、名称、禁用原因全部来自 `player_hud_actions.dart` 的唯一模型，
/// 这里**只负责渲染**，不得另行排列或改名。
///
/// 触摸纪律：禁用项不进 [InkWell]、不给 `onTap`，只提供 tooltip 说明原因；
/// 因此「点了没反应」不会发生在可用项上，「看起来能点却没用」也不会
/// 发生在禁用项上。文字只在语义与 tooltip 里出现，画面上只有图标。
class PlayerHudBar extends StatelessWidget {
  const PlayerHudBar({
    super.key,
    required this.actions,
    required this.onAction,
    required this.tokens,
    this.dense = false,
  });

  final List<PlayerHudAction> actions;
  final ValueChanged<PlayerHudActionId> onAction;
  final PlayerTokens tokens;

  /// dense：窄高度场景（竖屏非全屏）使用，胶囊与图标各小一号。
  final bool dense;

  static IconData iconOf(PlayerHudActionId id) => switch (id) {
        PlayerHudActionId.pickEpisode => Icons.playlist_play_rounded,
        PlayerHudActionId.refresh => Icons.refresh_rounded,
        PlayerHudActionId.audioTrack => Icons.graphic_eq_rounded,
        PlayerHudActionId.quality => Icons.hd_rounded,
        PlayerHudActionId.hdr => Icons.hdr_on_rounded,
        PlayerHudActionId.aspectRatio => Icons.aspect_ratio_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final double pillHeight = dense ? 34 : 40;
    final double iconSize = dense ? 18 : 20;

    return SizedBox(
      height: pillHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemCount: actions.length,
        separatorBuilder: (_, _) => SizedBox(width: dense ? 6 : 8),
        itemBuilder: (BuildContext context, int index) {
          final PlayerHudAction action = actions[index];
          final bool enabled = action.enabled;
          final Color iconColor = enabled
              ? tokens.onMedia
              : tokens.onMediaMuted.withValues(alpha: 0.42);

          final Widget pill = Container(
            height: pillHeight,
            padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 14),
            decoration: ShapeDecoration(
              color: enabled
                  ? tokens.onMedia.withValues(alpha: 0.08)
                  : tokens.onMedia.withValues(alpha: 0.03),
              shape: StadiumBorder(
                side: BorderSide(
                  width: 1,
                  color: enabled
                      ? tokens.onMedia.withValues(alpha: 0.16)
                      : tokens.onMedia.withValues(alpha: 0.06),
                ),
              ),
            ),
            child: Icon(
                    action.icon ?? iconOf(action.id),
                    size: iconSize,
                    color: iconColor,
                  ),
          );

          return Semantics(
            button: true,
            enabled: enabled,
            label: enabled
                ? action.label
                : '${action.label}（${action.disabledReason}）',
            child: Tooltip(
              message: enabled ? action.label : (action.disabledReason ?? ''),
              child: enabled
                  ? InkWell(
                      borderRadius: AppRadius.all(pillHeight / 2),
                      onTap: () {
                        ExpressiveHaptics.press();
                        onAction(action.id);
                      },
                      child: pill,
                    )
                  : pill,
            ),
          );
        },
      ),
    );
  }
}
