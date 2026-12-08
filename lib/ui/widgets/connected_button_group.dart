import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/typography.dart';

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
    this.primary = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? label;
  final bool selected;
  final bool enabled;
  final int flex;
  final String? tooltip;
  final bool danger;

  /// 主操作段：整组里最该被第一眼看到的那一个（播放 / 搜索片源）。
  /// 用实心强调底 + 高对比前景，不参与「选中 / 未选中」语义。
  final bool primary;
}

class ConnectedButtonGroup extends StatelessWidget {
  const ConnectedButtonGroup({
    super.key,
    required this.actions,
    this.height = 48,
    this.showLabels = false,
    this.compact = false,
    this.shrinkToFit = false,
    this.accent,
    this.selectedFill,
    this.unselectedFill,
    this.unselectedFg,
    this.outline,
    this.primaryFill,
    this.onPrimaryFill,
    this.idleFill,
    this.idleFg,
    this.selectedEmphasis,
    this.onSelectedEmphasis,
  });

  final List<ConnectedAction> actions;
  final double height;
  final bool showLabels;

  /// 紧凑形态：整体按内容宽度排布（`MainAxisSize.min`），不占满父级宽度。
  /// 用于详情页右侧的「站源 → 季 → 查看集数」，明显小于主操作组。
  final bool compact;

  /// P11：`compact` 组被放进窄行（比如详情页「选集」标题行）时必须能一起压缩。
  /// 为 true 时每段拿 `FlexFit.loose` 约束，段内文字才能真的 ellipsis，而不是
  /// 让整行 RenderFlex overflow。默认 false，其它紧凑组行为不变。
  final bool shrinkToFit;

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

  // P2K.2：可读性优先的三档交互色（主操作段 / 未选中段 / 选中段）。
  final Color? primaryFill;
  final Color? onPrimaryFill;
  final Color? idleFill;
  final Color? idleFg;
  final Color? selectedEmphasis;
  final Color? onSelectedEmphasis;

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
      primaryFill: primaryFill,
      onPrimaryFill: onPrimaryFill,
      idleFill: idleFill,
      idleFg: idleFg,
      selectedEmphasis: selectedEmphasis,
      onSelectedEmphasis: onSelectedEmphasis,
    );
    // P11：窄屏时整组必须能被压缩。`compact` 只保证「按内容宽度排」，
    // 段内文字再长也会把 Row 撑爆（320dp 下 RenderFlex overflow 75px）。
    // `shrinkToFit` 让每段拿 loose 约束，段内 Flexible 文本才会真正 ellipsis。
    final bool shrink = compact && shrinkToFit;
    return Semantics(
      container: true,
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: <Widget>[
          for (int i = 0; i < actions.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 2),
            if (compact)
              shrink
                  ? Flexible(fit: FlexFit.loose, child: segmentAt(i))
                  : segmentAt(i)
            else
              Expanded(flex: actions[i].flex, child: segmentAt(i)),
          ],
        ],
      ),
    );
  }
}

Color _onFill(Color bg) {
  const Color light = Color(0xFFFFFFFF);
  const Color dark = Color(0xFF14131A);
  double ratio(Color fg) {
    final double a = fg.computeLuminance();
    final double b = bg.computeLuminance();
    final double hi = a > b ? a : b;
    final double lo = a > b ? b : a;
    return (hi + 0.05) / (lo + 0.05);
  }

  return ratio(light) >= ratio(dark) ? light : dark;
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
    this.primaryFill,
    this.onPrimaryFill,
    this.idleFill,
    this.idleFg,
    this.selectedEmphasis,
    this.onSelectedEmphasis,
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
  final Color? primaryFill;
  final Color? onPrimaryFill;
  final Color? idleFill;
  final Color? idleFg;
  final Color? selectedEmphasis;
  final Color? onSelectedEmphasis;

  @override
  Widget build(BuildContext context) {
    final bool on = action.selected && action.enabled;
    final bool strong = action.primary && action.enabled;
    // 三档：主操作段（实心强调）> 选中段（实心强调）> 未选中段（独立表面）。
    final Color fg = !action.enabled
        ? scheme.onSurface.withValues(alpha: 0.32)
        : action.danger
        ? scheme.error
        : strong
        ? (onPrimaryFill ?? _onFill(primaryFill ?? accent ?? scheme.primary))
        : on
        ? (onSelectedEmphasis ??
              _onFill(selectedEmphasis ?? accent ?? scheme.primary))
        : (idleFg ?? unselectedFg ?? scheme.onSurface);
    final Color bg = !action.enabled
        ? scheme.onSurface.withValues(alpha: 0.10)
        : strong
        ? (primaryFill ?? accent ?? scheme.primary)
        : on
        ? (selectedEmphasis ?? selectedFill ?? accent ?? scheme.primary)
        : (idleFill ?? unselectedFill ?? scheme.surfaceContainerHigh);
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
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(
                        color: fg,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w600,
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
        // P2K.2：去掉每段 1dp 描边 —— 描边叠在实底上在真机显脏。
        decoration: BoxDecoration(color: bg, borderRadius: radius),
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
