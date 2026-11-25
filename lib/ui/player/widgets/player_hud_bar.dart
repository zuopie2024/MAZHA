part of '../player_view.dart';

/// 底部八项操作区（B2-2）。
///
/// 顺序、名称、禁用原因全部来自 `player_hud_actions.dart` 的唯一模型，
/// 这里**只负责渲染**，不得另行排列或改名。
///
/// 触摸纪律：禁用项不进[Material]水波纹、不给 `onTap`，只提供 tooltip 说明
/// 原因；因此「点了没反应」不会发生在可用项上，「看起来能点却没用」也不会
/// 发生在禁用项上。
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

  /// dense：占位与原「倍速」控件同一区域时使用（高度更小、不显示原因副行，
  /// 原因改由 tooltip 与语义标签承担）。
  final bool dense;

  static IconData iconOf(PlayerHudActionId id) => switch (id) {
        PlayerHudActionId.refresh => Icons.refresh_rounded,
        PlayerHudActionId.prevEpisode => Icons.skip_previous_rounded,
        PlayerHudActionId.nextEpisode => Icons.skip_next_rounded,
        PlayerHudActionId.reparse => Icons.auto_fix_high_rounded,
        PlayerHudActionId.audioTrack => Icons.graphic_eq_rounded,
        PlayerHudActionId.quality => Icons.hd_rounded,
        PlayerHudActionId.hdr => Icons.hdr_on_rounded,
        PlayerHudActionId.aspectRatio => Icons.aspect_ratio_rounded,
      };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: dense ? 44 : 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: actions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 4),
        itemBuilder: (BuildContext context, int index) {
          final PlayerHudAction action = actions[index];
          final bool enabled = action.enabled;
          final Color color =
              enabled ? tokens.onMedia : tokens.onMediaMuted.withValues(alpha: 0.5);
          final Widget body = Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 2 : 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(iconOf(action.id), size: dense ? 18 : 22, color: color),
                SizedBox(height: dense ? 2 : 4),
                Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTextStyle.caption2.of(context).copyWith(
                        color: color,
                        fontSize: dense ? 10 : 11,
                      ),
                ),
                if (!dense && !enabled && action.disabledReason != null)
                  Text(
                    action.disabledReason!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption2.of(context).copyWith(
                          color: tokens.onMediaMuted.withValues(alpha: 0.42),
                          fontSize: 9,
                        ),
                  ),
              ],
            ),
          );
          return Semantics(
            button: true,
            enabled: enabled,
            label: enabled ? action.label : '${action.label}（${action.disabledReason}）',
            child: Tooltip(
              message: enabled ? '' : (action.disabledReason ?? ''),
              child: enabled
                  ? InkWell(
                      borderRadius: AppRadius.all(12),
                      onTap: () {
                        Haptics.tap();
                        onAction(action.id);
                      },
                      child: body,
                    )
                  : body,
            ),
          );
        },
      ),
    );
  }
}
