import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/motion.dart';

/// 一组紧密相连的操作按钮（M3 Expressive Connected Button Group）。
///
/// 形态约定：
/// - 最外侧两段是半圆端头，中间段是小圆角矩形；
/// - 段与段之间只留 2dp 的接缝（缝隙由底色透出当作分隔线）；
/// - 每段宽度按 [ConnectedAction.flex] 分配，主操作可以更宽；
/// - 选中态只染图标与淡底，不用高饱和色把整块涂满。
class ConnectedAction {
  const ConnectedAction({
    required this.icon,
    required this.onTap,
    this.label,
    this.selected = false,
    this.enabled = true,
    this.flex = 1,
    this.tooltip,
    this.danger = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? label;
  final bool selected;
  final bool enabled;
  final int flex;
  final String? tooltip;
  final bool danger;
}

class ConnectedButtonGroup extends StatelessWidget {
  const ConnectedButtonGroup({
    super.key,
    required this.actions,
    this.height = 48,
    this.showLabels = false,
    this.compact = false,
    this.accent,
    this.selectedFill,
    this.unselectedFill,
    this.unselectedFg,
    this.outline,
  });

  final List<ConnectedAction> actions;
  final double height;
  final bool showLabels;

  /// 紧凑形态：整体按内容宽度排布（`MainAxisSize.min`），不占满父级宽度。
  /// 用于详情页右侧的「站源 → 季 → 查看集数」，明显小于主操作组。
  final bool compact;

  /// P2I：详情页海报动态主色。给了就用作品色做选中态与图标，
  /// 不给则回落到主题色（其它页面行为不变）。
  final Color? accent;

  /// 选中态实底（带透明度已混好）。
  final Color? selectedFill;

  /// 未选中段底色。
  final Color? unselectedFill;

  /// 未选中段的前景色（图标与文字）。
  final Color? unselectedFg;

  /// 段描边色。
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    if (actions.isEmpty) {
      return const SizedBox.shrink();
    }
    // P2K.1：把本组收到的语义色透传给每一段。P2K 版本把这四个参数收下却
    // 没有继续往下传，导致 `_Segment` 永远回落到 `scheme.primary` /
    // `surfaceContainerHigh` —— 详情页按钮与相连组因此一直是主题紫灰色。
    _Segment segmentAt(int i) => _Segment(
      action: actions[i],
      height: height,
      first: i == 0,
      last: i == actions.length - 1,
      showLabel: showLabels,
      scheme: scheme,
      accent: accent,
      selectedFill: selectedFill,
      unselectedFill: unselectedFill,
      unselectedFg: unselectedFg,
      outline: outline,
    );
    return Semantics(
      container: true,
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: <Widget>[
          for (int i = 0; i < actions.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 2),
            if (compact)
              segmentAt(i)
            else
              Expanded(flex: actions[i].flex, child: segmentAt(i)),
          ],
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.action,
    required this.height,
    required this.first,
    required this.last,
    required this.showLabel,
    required this.scheme,
    this.accent,
    this.selectedFill,
    this.unselectedFill,
    this.unselectedFg,
    this.outline,
  });

  final ConnectedAction action;
  final double height;
  final bool first;
  final bool last;
  final bool showLabel;
  final ColorScheme scheme;
  final Color? accent;
  final Color? selectedFill;
  final Color? unselectedFill;
  final Color? unselectedFg;
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final bool on = action.selected && action.enabled;
    final Color fg = !action.enabled
        ? scheme.onSurface.withValues(alpha: 0.32)
        : action.danger
        ? scheme.error
        : on
        ? (accent ?? scheme.primary)
        : (unselectedFg ?? scheme.onSurface.withValues(alpha: 0.82));
    final Color bg = on
        ? (selectedFill ?? scheme.primary.withValues(alpha: 0.16))
        : (unselectedFill ?? scheme.surfaceContainerHigh.withValues(alpha: 0.62));
    final Radius outer = Radius.circular(height / 2);
    const Radius inner = Radius.circular(12);
    final BorderRadius radius = BorderRadius.only(
      topLeft: first ? outer : inner,
      bottomLeft: first ? outer : inner,
      topRight: last ? outer : inner,
      bottomRight: last ? outer : inner,
    );
    final Widget content = showLabel && action.label != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(action.icon, size: 20, color: fg),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  action.label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          )
        : Icon(action.icon, size: 21, color: fg);
    final Widget ink = InkWell(
      onTap: action.enabled ? action.onTap : null,
      customBorder: RoundedRectangleBorder(borderRadius: radius),
      child: AnimatedContainer(
        duration: AppMotion.instant,
        curve: Curves.easeOutCubic,
        height: height,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: outline == null
              ? null
              : Border.all(color: outline!, width: 1),
        ),
        child: content,
      ),
    );
    return Semantics(
      button: true,
      selected: on,
      enabled: action.enabled,
      label: action.tooltip ?? action.label,
      child: action.tooltip == null
          ? ink
          : Tooltip(message: action.tooltip!, child: ink),
    );
  }
}
