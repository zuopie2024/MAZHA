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
            child: CapsuleSegmented<NavigationBarStyle>(
              values: NavigationBarStyle.values,
              labels: <String>[
                for (final style in NavigationBarStyle.values) style.label,
              ],
              selected: settings.navigationBarStyle,
              onChanged: notifier.setNavigationBarStyle,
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
            subtitle: '切换后立即生效，TMDB 资料与地区平台同步更新',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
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
                  ChoiceChip(
                    label: Text(option.$2),
                    selected: settings.localeCode == option.$1,
                    onSelected: (bool _) =>
                        notifier.setLocaleCode(option.$1),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ── 导航模式（仅内屏 / 展开态出现）──────────────────────────
          if (ref.watch(innerDisplayProvider)) ...[
            _Section(
              title: '导航模式',
              glyph: AppGlyphs.dashboard,
              subtitle: '内屏默认悬浮纵向；外屏始终使用横向导航，不受这里影响',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  CapsuleSegmented<String>(
                    values: const <String>['vertical', 'horizontal'],
                    labels: const <String>['悬浮纵向', '悬浮横向'],
                    selected: settings.navMode,
                    onChanged: notifier.setNavMode,
                  ),
                  const SizedBox(height: 8),
                  _NavSwitch(
                    label: settings.navMode == 'vertical'
                        ? '显示悬浮纵向导航栏'
                        : '显示悬浮横向导航栏',
                    caption: '关闭后内屏不显示当前模式的导航',
                    value: settings.navMode == 'vertical'
                        ? settings.floatNavVertical
                        : settings.floatNavHorizontal,
                    onChanged: settings.navMode == 'vertical'
                        ? notifier.setFloatNavVertical
                        : notifier.setFloatNavHorizontal,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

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

/// 单项开关行：标题 + 说明 + 右侧 Switch，点击整行切换。
class _NavSwitch extends StatelessWidget {
  const _NavSwitch({
    required this.label,
    required this.caption,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String caption;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    return InkWell(
      borderRadius: AppRadius.all(14),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: AppTextStyle.body.of(context, emphasized: true),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    caption,
                    style: AppTextStyle.caption1.of(context).copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
