import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/widgets/segmented_capsule.dart';
import 'package:m3_catvod/ui/theme/color_editor_dialog.dart';
import 'package:m3_catvod/ui/theme/theme_preview.dart';
import 'package:m3_catvod/ui/settings/diag_section.dart';
import 'package:m3_catvod/ui/settings/tmdb_section.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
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
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '工具 · 外观',
                      style: AppTextStyle.pageTitle.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ),
                  GlassIconButton(
                    glyph: AppGlyphs.reset,
                    tooltip: '恢复默认',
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
            title: '外观模式',
            glyph: AppGlyphs.sun,
            child: CapsuleSegmented<ThemeMode>(
              values: const <ThemeMode>[
                ThemeMode.system,
                ThemeMode.light,
                ThemeMode.dark,
              ],
              labels: const <String>['自动', '浅色', '深色'],
              selected: settings.themeMode,
              onChanged: (ThemeMode value) =>
                  ref.read(appearanceProvider.notifier).setThemeMode(value),
            ),
          ),
          const SizedBox(height: 16),

          // ── 纯黑模式 ───────────────────────────────────────────────
          _Section(
            title: '纯黑模式',
            glyph: AppGlyphs.pureBlack,
            subtitle: '深色模式下把表面压到 #000（OLED 省电）',
            child: CapsuleSegmented<bool>(
              values: const <bool>[false, true],
              labels: const <String>['标准', '纯黑'],
              selected: settings.pureBlack,
              onChanged: notifier.setPureBlack,
            ),
          ),
          const SizedBox(height: 16),

          // ── 主题色 ─────────────────────────────────────────────────
          _ColorSection(settings: settings),

          // ── 导航栏样式 ─────────────────────────────────────────────
          _Section(
            title: '导航栏样式',
            glyph: AppGlyphs.dashboard,
            subtitle: '悬浮 = 自定义 dock（玻璃/透镜）；停靠 = Material NavigationBar',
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
                    values: const <String>['vertical', 'horizontal'],
                    labels: const <String>['悬浮纵向', '悬浮横向'],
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
            title: '切换动画',
            glyph: AppGlyphs.motion,
            subtitle: '底部栏切页时的动效',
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
            title: '液态玻璃',
            glyph: AppGlyphs.liquidGlass,
            subtitle: '底部栏 / 侧边栏 / 按钮的实时折射质量',
            child: CapsuleSegmented<LiquidGlassMode>(
              values: LiquidGlassMode.values,
              labels: <String>[
                for (final mode in LiquidGlassMode.values) mode.label,
              ],
              selected: settings.liquidGlassMode,
              onChanged: notifier.setLiquidGlassMode,
            ),
          ),
          const SizedBox(height: 16),

          // ── 语言 ───────────────────────────────────────────────────
          _Section(
            title: '语言',
            glyph: AppGlyphs.language,
            subtitle: '选择后立即生效',
            child: GridView.count(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 4.6,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: <Widget>[
                for (final option in <(String, String)>[
                  ('system', '跟随系统'),
                  ('zh', '中文'),
                  ('en', 'English'),
                  ('es', 'Español'),
                  ('fr', 'Français'),
                  ('ja', '日本語'),
                  ('ko', '한국어'),
                  ('ru', 'Русский'),
                ])
                  _LangPill(
                    label: option.$2,
                    selected: settings.localeCode == option.$1,
                    onTap: () => notifier.setLocaleCode(option.$1),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 内屏的方向选择并入了上面的「导航栏样式」，这里不再单独设一块。
          // ── 导航栏自定义 ───────────────────────────────────────────
          _Section(
            title: '导航栏自定义',
            glyph: AppGlyphs.dashboard,
            subtitle: '拖动排序、开关控制显示；横向与纵向共用同一套配置',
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
                  child: TextButton(
                    onPressed: () {
                      notifier.setNavOrder(kNavItemIds);
                      notifier.setNavHidden(const <String>[]);
                    },
                    child: const Text('恢复默认'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),


          // ── 字体 ───────────────────────────────────────────────────
          _Section(
            title: '字体',
            glyph: AppGlyphs.font,
            subtitle: fontFamilyLabel(settings.fontFamily),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final family in kFontFamilies)
                  ChoiceChip(
                    label: Text(fontFamilyLabel(family)),
                    selected: settings.fontFamily == family,
                    onSelected: (_) => notifier.setFontFamily(family),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ── 文字大小 ───────────────────────────────────────────────
          _Section(
            title: '文字大小',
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
          const TmdbSection(),
          const SizedBox(height: 20),
          Text(
            '当前配色：${settings.colorStyle.label} · '
            '主色 ${hexOfColor(colorScheme.primary)}',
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

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    int? oldColor,
  }) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => ColorEditorDialog(
        initialHex: oldColor == null ? null : hexOfColor(colorOfInt(oldColor)),
      ),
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
      title: '主题色',
      glyph: AppGlyphs.palette,
      subtitle: settings.primaryColor == null ? '当前跟随系统（Material You）' : null,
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
            '配色风格',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final style in ColorStyle.values)
                ChoiceChip(
                  label: Text(style.label),
                  selected: settings.colorStyle == style,
                  onSelected: (_) => notifier.setColorStyle(style),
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
            decoration: ShapeDecoration(
              color: swatch,
              shape: AppShape.all(14),
            ),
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
                _SwatchAction(
                  glyph: AppGlyphs.edit,
                  onTap: onEdit,
                ),
                _SwatchAction(
                  glyph: AppGlyphs.delete,
                  onTap: onDelete,
                ),
              ],
            )
          else
            Text(
              '跟随系统',
              style: AppTextStyle.caption2.of(context).copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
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
        child: GlyphIcon(
          glyph,
          size: 14,
          color: context.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _AddSwatch extends StatelessWidget {
  const _AddSwatch({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
            child: GlyphIcon(
              AppGlyphs.add,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '添加',
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 统一的设置区块容器（标题 + 图标 + 说明 + 内容）。
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.glyph,
    required this.child,
    this.subtitle,
  });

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
                GlyphIcon(
                  glyph,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: AppTextStyle.headline.of(context, emphasized: true),
                ),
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

/// 语言单选胶囊：两列网格里的一格，选中时左侧带对勾。
class _LangPill extends StatelessWidget {
  const _LangPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    return Material(
      color: selected
          ? cs.primary.withValues(alpha: 0.14)
          : cs.surfaceContainerHighest.withValues(alpha: 0.55),
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? cs.primary.withValues(alpha: 0.55) : cs.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (selected) ...[
              Icon(Icons.check_rounded, size: 15, color: cs.primary),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.body.of(context, emphasized: selected),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 导航项显示名（与 `kNavItemIds` 一一对应，中文原文作为 AppStrings 的 key）。
const Map<String, String> kNavItemLabels = <String, String>{
  'sources': '点播源',
  'discover': '发现',
  'history': '记录',
  'search': '搜索',
  'mine': '我的',
};

/// 导航项排序编辑器。
///
/// 不用 ReorderableListView / Draggable：这台设备上 Flutter 的手势识别器
/// 在设置页的嵌套滚动里拿不到长按与拖动（实测 onDragStarted 从不触发，
/// 拖动只会滚动列表）。导航栏自己的长按最后也是用原始指针计时器解决的，
/// 这里同样只监听原始指针：按下把手记下起点，按位移换算出目标行，抬手落位。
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
    final int shifted =
        (from + (dy / _rowHeight).round()).clamp(0, widget.order.length - 1);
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
                  color: target
                      ? colorScheme.primary.withValues(alpha: 0.14)
                      : Colors.transparent,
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
                          padding:
                              EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          child: Icon(Icons.drag_handle, size: 22),
                        ),
                      ),
                      Expanded(child: Text(kNavItemLabels[id] ?? id)),
                      Switch(
                        value: visible,
                        onChanged: (bool next) => widget.onToggle(id, next),
                      ),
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
