import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 标签/胶囊的**语义角色**。
///
/// 角色决定三件事，而不是只决定颜色：
/// 1. 能不能点（[interactive]）；
/// 2. 有没有"选中"概念（[selectable]）；
/// 3. 点下去用哪种触觉语义（[haptic]）。
///
/// 这样「状态展示」在类型上就不可能被接上点击，也不需要页面自己记得别传 `onTap`。
enum ExpressiveChipRole {
  /// 筛选条件：一排可选中的过滤项（分类、分组、标签过滤）。
  filter(
    '筛选',
    interactive: true,
    selectable: true,
    haptic: ExpressiveHapticLevel.toggle,
  ),

  /// 互斥选择：同一组里永远只有一个选中（线路、季、语言）。
  choice(
    '互斥选择',
    interactive: true,
    selectable: true,
    haptic: ExpressiveHapticLevel.toggle,
  ),

  /// 多选：每个实例独立开关，互不覆盖。
  multi(
    '多选',
    interactive: true,
    selectable: true,
    haptic: ExpressiveHapticLevel.toggle,
  ),

  /// 可移除标签：带一个"×"，移除是独立动作。
  input(
    '可移除标签',
    interactive: true,
    selectable: false,
    haptic: ExpressiveHapticLevel.press,
  ),

  /// 辅助操作入口：轻量、不改变选中态（"换个源""去设置"）。
  assist(
    '辅助操作',
    interactive: true,
    selectable: false,
    haptic: ExpressiveHapticLevel.press,
  ),

  /// 状态展示：**不可交互**，没有 `onTap` 入口，也不发触觉。
  status('状态展示', interactive: false, selectable: false, haptic: null),

  /// 轻量操作：看起来是胶囊的动作（追更、清除、跳转）。
  action(
    '轻量操作',
    interactive: true,
    selectable: false,
    haptic: ExpressiveHapticLevel.press,
  );

  const ExpressiveChipRole(
    this.label, {
    required this.interactive,
    required this.selectable,
    required this.haptic,
  });

  /// 中文名（测试与文档共用，避免两处各写一套）。
  final String label;

  /// 是否允许交互（`status` 为 false）。
  final bool interactive;

  /// 是否有选中/未选中的视觉与语义。
  final bool selectable;

  /// 点击时的触觉语义；`null` 表示永不发触觉。
  final ExpressiveHapticLevel? haptic;
}

/// 状态标签的语义色档（非交互）。
enum ExpressiveStatusTone {
  /// 普通状态（分类、更新信息）。
  neutral,

  /// 强调（选中数、进行中）。
  accent,

  /// 成功（已就绪、已连接）。
  success,

  /// 警告（受限、降级）。
  warning,

  /// 危险（失败、不可用）。
  danger,

  /// 压在图片/视频上：深浅主题自动翻转。
  inverse,

  /// 只有描边与文字，最轻。
  outline,
}

/// 一组角标配色：`(background, foreground, border)`。
///
/// 抽成纯函数是为了能直接拿 `ColorScheme.light()` / `ColorScheme.dark()`
/// 断言对比度，不依赖 `ThemeData` 装配细节。
(Color, Color, Color?) expressiveStatusColors(
  ColorScheme cs,
  ExpressiveStatusTone tone,
) {
  return switch (tone) {
    ExpressiveStatusTone.neutral => (
      cs.surfaceContainerHigh,
      cs.onSurfaceVariant,
      null,
    ),
    ExpressiveStatusTone.accent => (
      cs.secondaryContainer,
      cs.onSecondaryContainer,
      null,
    ),
    ExpressiveStatusTone.success => (
      cs.tertiaryContainer,
      cs.onTertiaryContainer,
      null,
    ),
    // 警告与成功共用 tertiaryContainer 会变成同一个东西（M3 没有独立的 warning 家族），
    // 所以警告改成"中性底 + tertiary 描边"：形状可辨认，文字仍走 onSurface 保证对比度。
    ExpressiveStatusTone.warning => (
      cs.surfaceContainerHigh,
      cs.onSurface,
      cs.tertiary,
    ),
    ExpressiveStatusTone.danger => (
      cs.errorContainer,
      cs.onErrorContainer,
      null,
    ),
    ExpressiveStatusTone.inverse => (
      cs.onSurface.withValues(alpha: 0.86),
      cs.surface,
      null,
    ),
    ExpressiveStatusTone.outline => (
      Colors.transparent,
      cs.onSurfaceVariant,
      cs.outlineVariant,
    ),
  };
}

/// MAZHA 统一标签 / 胶囊 / 筛选芯片。
///
/// 几何与按压来自 P3 Geometry Profile（[ExpressiveControlGeometry] +
/// [ExpressivePressGeometry]），按压弹簧来自 P3 Spring Profile（由
/// [MotionPressable] 消费），触觉来自 P3 九级语义（[ExpressiveHaptics]）。
/// 页面不再自己写 `BorderRadius.circular(999)` + `InkWell` 拼胶囊。
///
/// 四态：默认 / 选中 / 按压 / 禁用；另有 [loading] 临时态（操作中，不可再点）。
class ExpressiveChip extends StatelessWidget {
  const ExpressiveChip({
    super.key,
    required this.label,
    this.role = ExpressiveChipRole.choice,
    this.selected = false,
    this.onTap,
    this.onRemove,
    this.icon,
    this.count,
    this.tone,
    this.dense = false,
    this.enabled = true,
    this.loading = false,
    this.semanticLabel,
  }) : assert(
         role != ExpressiveChipRole.status || onTap == null,
         '状态展示型 chip 不接受 onTap：它不该是可点击控件，请改用 assist/action 角色。',
       );

  final String label;

  /// 语义角色；默认互斥选择（历史调用点绝大多数是单选）。
  final ExpressiveChipRole role;

  final bool selected;
  final VoidCallback? onTap;

  /// 仅 [ExpressiveChipRole.input] 使用：点"×"时回调。
  final VoidCallback? onRemove;

  final Widget? icon;

  /// 尾随数量（分组里的频道数、结果数）。
  final int? count;

  /// 状态色档；只对 [ExpressiveChipRole.status] 生效。
  final ExpressiveStatusTone? tone;

  /// 紧凑档（列表/横向过滤条）。
  final bool dense;

  final bool enabled;

  /// 操作进行中：显示指示器并拒绝点击。
  final bool loading;

  final String? semanticLabel;

  bool get _blocked => !enabled || loading;

  bool get _interactive => role.interactive && !_blocked;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double height = dense
        ? ExpressiveTokens.chipHeightDense
        : ExpressiveTokens.chipHeight;
    final ExpressiveSurfaceKind kind = ExpressiveSurfaceKind.chip;
    final double restRadius = ExpressiveControlGeometry.restCornerOf(
      kind,
      height,
    );
    final double pressedRadius = ExpressivePressGeometry.pressedFrom(
      restRadius,
      level: ExpressiveControlGeometry.pressLevelOf(kind),
    );

    final (Color bg, Color fg, Color? border) = _colors(cs);

    final Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (loading)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ExpressiveLoadingIndicator(size: 14, color: fg),
          )
        else if (icon != null) ...<Widget>[
          IconTheme.merge(
            data: IconThemeData(size: ExpressiveTokens.iconXs, color: fg),
            child: icon!,
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: fg,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
        if (count != null) ...<Widget>[
          const SizedBox(width: 6),
          Text(
            '$count',
            maxLines: 1,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg.withValues(alpha: 0.82),
              fontWeight: FontWeight.w600,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (role == ExpressiveChipRole.input && onRemove != null) ...<Widget>[
          const SizedBox(width: 2),
          Semantics(
            button: true,
            label: '移除',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _blocked
                  ? null
                  : () {
                      ExpressiveHaptics.play(ExpressiveHapticLevel.press);
                      onRemove!();
                    },
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: fg.withValues(alpha: 0.86),
                ),
              ),
            ),
          ),
        ],
      ],
    );

    final Widget body = AnimatedContainer(
      duration: ExpressiveTokens.durationFast,
      height: height,
      padding: EdgeInsets.symmetric(
        horizontal: dense ? ExpressiveTokens.space2 : ExpressiveTokens.space3,
      ),
      decoration: BoxDecoration(
        color: bg,
        border: border == null
            ? null
            : Border.all(color: border, width: ExpressiveTokens.strokeHairline),
      ),
      child: content,
    );

    // 状态展示：没有手势层、没有触觉、没有按压形变——它不是控件。
    if (!role.interactive) {
      return Semantics(
        label: semanticLabel,
        readOnly: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: ExpressiveTokens.minTapTarget,
          ),
          child: Align(
            alignment: Alignment.center,
            widthFactor: 1,
            heightFactor: 1,
            child: body,
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      selected: role.selectable ? selected : null,
      label: semanticLabel,
      child: MotionPressable(
        onTap: _interactive ? onTap : null,
        enabled: _interactive,
        restRadius: restRadius,
        pressedRadius: pressedRadius,
        haptic: role.haptic != null,
        hapticLevel: role.haptic ?? ExpressiveHapticLevel.press,
        semanticLabel: semanticLabel ?? label,
        tier: ExpressiveMotionTier.light,
        child: body,
      ),
    );
  }

  (Color, Color, Color?) _colors(ColorScheme cs) {
    if (role == ExpressiveChipRole.status) {
      return expressiveStatusColors(cs, tone ?? ExpressiveStatusTone.neutral);
    }
    if (_blocked) {
      return (
        ExpressiveColors.disabledContainer(cs),
        ExpressiveColors.disabledContent(cs),
        null,
      );
    }
    if (!role.selectable) {
      // assist / action / input：不表达"选中"，但要能表达"正在生效"（如追更中）。
      if (selected) {
        return (cs.primary.withValues(alpha: 0.16), cs.primary, null);
      }
      return (cs.surfaceContainerHigh, cs.onSurfaceVariant, null);
    }
    if (selected) {
      return (cs.secondaryContainer, cs.onSecondaryContainer, null);
    }
    // 未选中用软底而不是 1px 描边：squircle 收角会把 hairline 的左右竖边压到
    // 亚像素，真机上只剩四个角的弧线（2403 实测像坏控件）。
    return (cs.surfaceContainerHigh, cs.onSurfaceVariant, null);
  }
}

/// 一组 chip 的**唯一选中状态所有者**。
///
/// 单选（[ExpressiveChipGroupMode.single]）保证集合里最多一个值，
/// 多选（[ExpressiveChipGroupMode.multiple]）保证每个值独立开关、互不覆盖；
/// 组件自己不存状态，永远把新集合交给 [onChanged]，页面不再各写一套 `Set` 逻辑。
class ExpressiveChipGroup<T> extends StatelessWidget {
  const ExpressiveChipGroup({
    super.key,
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onChanged,
    this.mode = ExpressiveChipGroupMode.single,
    this.role,
    this.iconOf,
    this.countOf,
    this.dense = true,
    this.enabled = true,
    this.scrollable = true,
    this.spacing = 8,
    this.padding = EdgeInsets.zero,
    this.semanticLabelOf,
  });

  final List<T> values;
  final String Function(T) labelOf;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;
  final ExpressiveChipGroupMode mode;

  /// 缺省：单选 → [ExpressiveChipRole.choice]，多选 → [ExpressiveChipRole.multi]。
  final ExpressiveChipRole? role;
  final Widget? Function(T)? iconOf;
  final int? Function(T)? countOf;
  final bool dense;
  final bool enabled;

  /// 横向滚动条（选中项多于一屏时用）；`false` 时用 [Wrap] 换行。
  final bool scrollable;
  final double spacing;
  final EdgeInsetsGeometry padding;
  final String? Function(T)? semanticLabelOf;

  ExpressiveChipRole get _role =>
      role ??
      (mode == ExpressiveChipGroupMode.single
          ? ExpressiveChipRole.choice
          : ExpressiveChipRole.multi);

  void _select(T value) {
    if (!enabled) return;
    if (mode == ExpressiveChipGroupMode.single) {
      // 点已选中的项保持不变（互斥组不出现"一个都没选"的空态）。
      if (selected.length == 1 && selected.contains(value)) return;
      onChanged(<T>{value});
      return;
    }
    final Set<T> next = <T>{...selected};
    if (!next.remove(value)) next.add(value);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> chips = <Widget>[
      for (final T value in values)
        ExpressiveChip(
          label: labelOf(value),
          role: _role,
          selected: selected.contains(value),
          onTap: enabled ? () => _select(value) : null,
          icon: iconOf?.call(value),
          count: countOf?.call(value),
          dense: dense,
          enabled: enabled,
          semanticLabel: semanticLabelOf?.call(value),
        ),
    ];

    final Widget content = scrollable
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: padding,
            child: Row(
              children: <Widget>[
                for (int i = 0; i < chips.length; i++) ...<Widget>[
                  if (i != 0) SizedBox(width: spacing),
                  chips[i],
                ],
              ],
            ),
          )
        : Padding(
            padding: padding,
            child: Wrap(spacing: spacing, runSpacing: spacing, children: chips),
          );

    return Semantics(container: true, explicitChildNodes: true, child: content);
  }
}

/// 单选 / 多选。
enum ExpressiveChipGroupMode { single, multiple }

/// 只读的状态胶囊：**结构上不可点击**（没有 `onTap` 参数）。
///
/// 与 [ExpressiveChip] 的 `role: status` 同一套配色与几何，单独开一个类是为了
/// 让"这里只是状态"在调用点一眼可见，也防止有人顺手加个 `onTap`。
class ExpressiveStatusPill extends StatelessWidget {
  const ExpressiveStatusPill({
    super.key,
    required this.label,
    this.tone = ExpressiveStatusTone.neutral,
    this.icon,
    this.count,
    this.dense = true,
    this.semanticLabel,
  });

  final String label;
  final ExpressiveStatusTone tone;
  final Widget? icon;
  final int? count;
  final bool dense;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final (Color bg, Color fg, Color? border) = expressiveStatusColors(
      cs,
      tone,
    );
    final double height = dense
        ? ExpressiveTokens.chipHeightDense
        : ExpressiveTokens.chipHeight;
    final double radius = ExpressiveControlGeometry.restCornerOf(
      ExpressiveSurfaceKind.chip,
      height,
    );

    return Semantics(
      label: semanticLabel,
      readOnly: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: ExpressiveTokens.minTapTarget,
        ),
        child: Align(
          alignment: Alignment.center,
          widthFactor: 1,
          heightFactor: 1,
          child: ExpressiveShape.clip(
            radius: radius,
            child: Container(
              height: height,
              padding: EdgeInsets.symmetric(
                horizontal: dense
                    ? ExpressiveTokens.space2
                    : ExpressiveTokens.space3,
              ),
              decoration: BoxDecoration(
                color: bg,
                border: border == null
                    ? null
                    : Border.all(
                        color: border,
                        width: ExpressiveTokens.strokeHairline,
                      ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    IconTheme.merge(
                      data: IconThemeData(
                        size: ExpressiveTokens.iconXs,
                        color: fg,
                      ),
                      child: icon!,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: fg),
                    ),
                  ),
                  if (count != null) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: fg.withValues(alpha: 0.82),
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
