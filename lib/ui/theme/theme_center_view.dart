import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/widgets/connected_button_group.dart';
import 'package:m3_catvod/ui/widgets/segmented_capsule.dart';
import 'package:m3_catvod/ui/theme/color_editor_dialog.dart';
import 'package:m3_catvod/ui/theme/theme_preview.dart';
import 'package:m3_catvod/ui/settings/diag_section.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:material_ui/material_ui.dart';

/// 工具 · 主题 —— FlClash `views/theme.dart` 的一比一移植：
///
/// 实时预览 → 主题模式 → 纯黑 → 主题色（色板 + 配色风格）→ 导航栏样式 →
/// 切换动画 → 液态玻璃 → 字体 → 文字大小。
/// 每一项都直接驱动 `appearanceProvider`，改完立刻全站生效并落盘。
class ThemeCenterView extends ConsumerWidget {
  const ThemeCenterView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    final colorScheme = context.colorScheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: Row(
                children: [
                  GlassIconButton(
                    glyph: AppGlyphs.arrowBack,
                    tooltip: AppStrings.of(context).id('common.back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      AppStrings.of(context).id('appearance.toolAppearance'),
                      style: AppTextStyle.pageTitle.of(context, emphasized: true),
                    ),
                  ),
                  GlassIconButton(
                    glyph: AppGlyphs.reset,
                    tooltip: AppStrings.of(context).id('appearance.reset'),
                    onPressed: notifier.reset,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  const ThemeLivePreview(),
                  const SizedBox(height: 16),
                  // ── 主题模式 ───────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.appearanceMode'),
                    glyph: AppGlyphs.sun,
                    child: ConnectedButtonGroup(
                      height: 44,
                      showLabels: true,
                      actions: <ConnectedAction>[
                        ConnectedAction(
                          icon: Icons.light_mode_rounded,
                          label: AppStrings.of(context).id('appearance.modeLight'),
                          selected: settings.themeMode == ThemeMode.light,
                          onTap: () =>
                              ref.read(appearanceProvider.notifier).setThemeMode(ThemeMode.light),
                        ),
                        ConnectedAction(
                          icon: Icons.dark_mode_rounded,
                          label: AppStrings.of(context).id('appearance.modeDark'),
                          selected: settings.themeMode == ThemeMode.dark,
                          onTap: () =>
                              ref.read(appearanceProvider.notifier).setThemeMode(ThemeMode.dark),
                        ),
                        ConnectedAction(
                          icon: Icons.brightness_auto_rounded,
                          label: AppStrings.of(context).id('appearance.modeAuto'),
                          selected: settings.themeMode == ThemeMode.system,
                          onTap: () =>
                              ref.read(appearanceProvider.notifier).setThemeMode(ThemeMode.system),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 纯黑模式 ───────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.pureBlack'),
                    glyph: AppGlyphs.pureBlack,
                    subtitle: AppStrings.of(context).id('appearance.darkSurface'),
                    child: CapsuleSegmented<bool>(
                      values: const <bool>[false, true],
                      labels: <String>[
                        AppStrings.of(context).id('appearance.standard'),
                        AppStrings.of(context).id('appearance.darkSurface'),
                      ],
                      selected: settings.pureBlack,
                      onChanged: notifier.setPureBlack,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 主题色 ─────────────────────────────────────────────────
                  _ColorSection(settings: settings),

                  // ── 导航栏样式 ─────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.navStyle'),
                    glyph: AppGlyphs.dashboard,
                    subtitle: AppStrings.of(context).id('appearance.navFloatHint'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        CapsuleSegmented<NavigationBarStyle>(
                          values: NavigationBarStyle.values,
                          labels: <String>[
                            for (final style in NavigationBarStyle.values) style.label,
                          ],
                          selected: settings.navigationBarStyle,
                          onChanged: notifier.setNavigationBarStyle,
                        ),
                        // 方向只在内屏（展开态）出现；外屏固定横向，不提供这项。
                        if (ref.watch(innerDisplayProvider)) ...[
                          const SizedBox(height: 10),
                          CapsuleSegmented<String>(
                            values: <String>['vertical', 'horizontal'],
                            labels: <String>[
                              AppStrings.of(context).id('appearance.navVertical'),
                              AppStrings.of(context).id('appearance.navHorizontal'),
                            ],
                            selected: settings.navMode,
                            onChanged: notifier.setNavMode,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 切换动画 ───────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.switchMotion'),
                    glyph: AppGlyphs.motion,
                    subtitle: AppStrings.of(context).id('appearance.pageSwitch'),
                    child: CapsuleSegmented<TabAnimation>(
                      values: TabAnimation.values,
                      labels: <String>[
                        for (final animation in TabAnimation.values) animation.label,
                      ],
                      selected: settings.tabAnimation,
                      onChanged: notifier.setTabAnimation,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 液态玻璃 ───────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.liquidGlass'),
                    glyph: AppGlyphs.liquidGlass,
                    subtitle: AppStrings.of(context).id('appearance.glassQuality'),
                    child: CapsuleSegmented<LiquidGlassMode>(
                      values: LiquidGlassMode.values,
                      labels: <String>[for (final mode in LiquidGlassMode.values) mode.label],
                      selected: settings.liquidGlassMode,
                      onChanged: notifier.setLiquidGlassMode,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 内屏的方向选择并入了上面的「导航栏样式」，这里不再单独设一块。
                  // ── 导航栏自定义 ───────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.navCustom'),
                    glyph: AppGlyphs.dashboard,
                    subtitle: AppStrings.of(context).id('appearance.navCustomHint'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _NavOrderEditor(
                          order: settings.navOrder,
                          hidden: settings.navHidden,
                          onReorder: notifier.setNavOrder,
                          onToggle: (String id, bool next) {
                            final hidden = <String>{...settings.navHidden};
                            if (next) {
                              hidden.remove(id);
                            } else {
                              if (hidden.length + 1 >= kNavItemIds.length) {
                                return;
                              }
                              hidden.add(id);
                            }
                            notifier.setNavHidden(hidden.toList());
                          },
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ExpressiveButton(
                            variant: ExpressiveButtonVariant.text,
                            size: ExpressiveButtonSize.small,
                            label: AppStrings.of(context).id('appearance.reset'),
                            onPressed: () {
                              notifier.setNavOrder(kNavItemIds);
                              notifier.setNavHidden(<String>[]);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 字体 ───────────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.font'),
                    glyph: AppGlyphs.font,
                    subtitle: fontFamilyLabel(settings.fontFamily),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final family in kFontFamilies)
                          ExpressiveChip(
                            label: fontFamilyLabel(family),
                            role: ExpressiveChipRole.choice,
                            selected: settings.fontFamily == family,
                            onTap: () => notifier.setFontFamily(family),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── 文字大小 ───────────────────────────────────────────────
                  _Section(
                    title: AppStrings.of(context).id('appearance.textScale'),
                    glyph: AppGlyphs.textSize,
                    subtitle: '${(settings.textScale * 100).round()}%（0.8x – 1.5x）',
                    child: Row(
                      children: [
                        Text('A', style: AppTextStyle.caption1.of(context)),
                        Expanded(
                          child: Slider(
                            value: settings.textScale,
                            min: 0.8,
                            max: 1.5,
                            divisions: 14,
                            label: '${(settings.textScale * 100).round()}%',
                            onChanged: notifier.setTextScale,
                          ),
                        ),
                        Text('A', style: AppTextStyle.title3.of(context)),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // ── 播放诊断（SOURCE-P2-08B2-2）─────────────────────────────
                  const DiagSection(),
                  const SizedBox(height: 16),

                  // ── TMDB 影视资料（SOURCE-P3-2）─────────────────────────────
                  const SizedBox(height: 20),
                  Text(
                    AppStrings.of(context).idf('appearance.currentStyle', <String, String>{
                          'style': settings.colorStyle.label,
                        }) +
                        AppStrings.of(context).idf('appearance.primaryColor', <String, String>{
                          'hex': hexOfColor(colorScheme.primary),
                        }),
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 主题色：色板 + 配色风格（vivid / tinted / soft / monochrome）。
class _ColorSection extends ConsumerWidget {
  const _ColorSection({required this.settings});

  final AppearanceSettings settings;

  Future<void> _edit(BuildContext context, WidgetRef ref, {int? oldColor}) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) =>
          ColorEditorDialog(initialHex: oldColor == null ? null : hexOfColor(colorOfInt(oldColor))),
    );
    final parsed = result == null ? null : parseHexColor(result);
    if (parsed == null) {
      return;
    }
    final notifier = ref.read(appearanceProvider.notifier);
    if (oldColor == null) {
      notifier.addPrimaryColor(parsed);
      notifier.setPrimaryColor(parsed);
    } else {
      notifier.replacePrimaryColor(oldColor, parsed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final notifier = ref.read(appearanceProvider.notifier);
    return _Section(
      title: AppStrings.of(context).id('appearance.themeColor'),
      glyph: AppGlyphs.palette,
      subtitle: settings.primaryColor == null
          ? AppStrings.of(context).id('appearance.systemMaterialYou')
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              // 第一个是“跟随系统”
              _Swatch(
                color: null,
                selected: settings.primaryColor == null,
                onTap: () => notifier.setPrimaryColor(null),
                onEdit: null,
                onDelete: null,
              ),
              for (final color in settings.primaryColors)
                _Swatch(
                  color: color,
                  selected: settings.primaryColor == color,
                  onTap: () => notifier.setPrimaryColor(color),
                  onEdit: () => _edit(context, ref, oldColor: color),
                  onDelete: () => notifier.removePrimaryColor(color),
                ),
              _AddSwatch(onTap: () => _edit(context, ref)),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            AppStrings.of(context).id('appearance.colorStyleTitle'),
            style: AppTextStyle.caption1.of(context).copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final style in ColorStyle.values)
                ExpressiveChip(
                  label: style.label,
                  role: ExpressiveChipRole.choice,
                  selected: settings.colorStyle == style,
                  onTap: () => notifier.setColorStyle(style),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final int? color;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = AppStrings.of(context);
    final colorScheme = context.colorScheme;
    final swatch = color == null ? colorScheme.primary : colorOfInt(color!);
    return GestureDetector(
      onTap: onTap,
      onLongPress: onEdit,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: ShapeDecoration(color: swatch, shape: AppShape.all(14)),
            child: selected
                ? const Icon(Icons.check, size: 20, color: Colors.white)
                : (color == null
                      ? const Icon(Icons.auto_awesome, size: 18, color: Colors.white)
                      : null),
          ),
          const SizedBox(height: 4),
          if (color != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SwatchAction(glyph: AppGlyphs.edit, onTap: onEdit),
                _SwatchAction(glyph: AppGlyphs.delete, onTap: onDelete),
              ],
            )
          else
            Text(
              AppStrings.of(context).id('appearance.followSystem'),
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _SwatchAction extends StatelessWidget {
  const _SwatchAction({required this.glyph, required this.onTap});

  final Glyph glyph;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: GlyphIcon(glyph, size: 14, color: context.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

class _AddSwatch extends StatelessWidget {
  const _AddSwatch({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = AppStrings.of(context);
    final colorScheme = context.colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: ShapeDecoration(
              color: SurfaceLevel.card.colorOf(colorScheme),
              shape: AppShape.all(14),
            ),
            child: GlyphIcon(AppGlyphs.add, size: 18, color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.of(context).id('appearance.add'),
            style: AppTextStyle.caption2.of(context).copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 统一的设置区块容器（标题 + 图标 + 说明 + 内容）。
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.glyph, required this.child, this.subtitle});

  final String title;
  final Glyph glyph;
  final Widget child;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.all(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GlyphIcon(glyph, size: 18, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Text(title, style: AppTextStyle.headline.of(context, emphasized: true)),
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _NavOrderEditor extends StatefulWidget {
  const _NavOrderEditor({
    required this.order,
    required this.hidden,
    required this.onReorder,
    required this.onToggle,
  });

  final List<String> order;
  final List<String> hidden;
  final ValueChanged<List<String>> onReorder;
  final void Function(String id, bool visible) onToggle;

  @override
  State<_NavOrderEditor> createState() => _NavOrderEditorState();
}

class _NavOrderEditorState extends State<_NavOrderEditor> {
  static const double _rowHeight = 58;

  int? _from;
  int? _to;

  void _start(int index) => setState(() {
    _from = index;
    _to = index;
  });

  void _move(double dy) {
    final int? from = _from;
    if (from == null) {
      return;
    }
    final int shifted = (from + (dy / _rowHeight).round()).clamp(0, widget.order.length - 1);
    if (shifted != _to) {
      setState(() => _to = shifted);
    }
  }

  void _drop() {
    final int? from = _from;
    final int? to = _to;
    setState(() {
      _from = null;
      _to = null;
    });
    if (from == null || to == null || from == to) {
      return;
    }
    final order = <String>[...widget.order];
    order.insert(to, order.removeAt(from));
    widget.onReorder(order);
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = AppStrings.of(context);
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < widget.order.length; i++)
          Builder(
            builder: (BuildContext context) {
              final String id = widget.order[i];
              final bool visible = !widget.hidden.contains(id);
              final bool dragging = _from == i;
              final bool target = _from != null && _to == i && _from != i;
              return Container(
                height: _rowHeight,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: target ? colorScheme.primary.withValues(alpha: 0.14) : Colors.transparent,
                ),
                child: Opacity(
                  opacity: dragging ? 0.55 : 1,
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (PointerDownEvent event) {
                      _start(i);
                    },
                    onPointerMove: (PointerMoveEvent event) {
                      _moved[i] = (_moved[i] ?? 0) + event.delta.dy;
                      _move(_moved[i] ?? 0);
                    },
                    onPointerUp: (_) {
                      _moved[i] = 0;
                      _drop();
                    },
                    onPointerCancel: (_) {
                      _moved[i] = 0;
                      setState(() {
                        _from = null;
                        _to = null;
                      });
                    },
                    child: Row(
                      children: <Widget>[
                        Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (_) => _start(i),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            child: Icon(Icons.drag_handle, size: 22),
                          ),
                        ),
                        Expanded(child: Text(navItemLabels(context)[id] ?? id)),
                        Switch(value: visible, onChanged: (bool next) => widget.onToggle(id, next)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  final Map<int, double> _moved = <int, double>{};
}

Map<String, String> navItemLabels(BuildContext context) {
  final AppStrings strings = AppStrings.of(context);
  return <String, String>{
    'sources': strings.id('nav.sources'),
    'discover': strings.id('nav.discover'),
    'history': strings.id('nav.history'),
    'search': strings.id('nav.search'),
    'mine': strings.id('nav.mine'),
  };
}
