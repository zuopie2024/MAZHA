import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/theme/color_scheme.dart';
import 'package:m3_catvod/theme/dynamic_accent.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 主题页顶部的「实时预览」：FlClash `ThemeLivePreview` 的那种小屏缩略图。
///
/// - 主题模式为「自动」时左右分割：左浅色 / 右深色；
/// - 选浅色或深色时只画对应一侧；
/// - 小屏里画状态栏、标题、主色渐变卡、三张海报、底部 dock；
/// - 液态玻璃开启时，小屏底部 dock 用真实的玻璃效果。
class ThemeLivePreview extends ConsumerWidget {
  const ThemeLivePreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appearanceProvider);
    final accent = ref.watch(systemAccentProvider).value;
    final seed = settings.primaryColor == null
        ? (accent ?? colorOfInt(kDefaultPrimaryColor))
        : colorOfInt(settings.effectivePrimaryColor);
    final light = resolveColorScheme(
      brightness: Brightness.light,
      seed: seed,
      style: settings.colorStyle,
    );
    final dark = resolveColorScheme(
      brightness: Brightness.dark,
      seed: seed,
      style: settings.colorStyle,
      pureBlack: settings.pureBlack,
    );
    final left = _MiniScreen(
      colorScheme: settings.themeMode == ThemeMode.dark ? dark : light,
    );
    final right = _MiniScreen(colorScheme: dark);
    final split = settings.themeMode == ThemeMode.system;

    return Column(
      children: [
        SizedBox(
          height: 210,
          child: ClipRRect(
            borderRadius: AppRadius.all(24),
            child: split
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: left),
                      Expanded(
                        child: ClipRect(
                          clipper: const _LeftHalfClipper(),
                          child: right,
                        ),
                      ),
                    ],
                  )
                : left,
          ),
        ),
        const SizedBox(height: 10),
        _RealChrome(
          colorScheme: settings.themeMode == ThemeMode.dark ? dark : light,
        ),
        const SizedBox(height: 8),
        Text(
          settings.themeMode == ThemeMode.system
              ? '跟随系统 · 左浅色 / 右深色'
              : '${settings.themeMode == ThemeMode.dark ? '深色' : '浅色'} · '
                    '${settings.colorStyle.label}',
          style: AppTextStyle.caption1.of(context).copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 只保留右半边的裁剪（把深色小屏叠在右半区）。
class _LeftHalfClipper extends CustomClipper<Rect> {
  const _LeftHalfClipper();

  @override
  Rect getClip(Size size) => Rect.fromLTWH(-size.width, 0, size.width * 2, size.height);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}

class _MiniScreen extends StatelessWidget {
  const _MiniScreen({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final glass = LiquidGlassScope.of(context);
    final onSurface = colorScheme.onSurface;
    return ColoredBox(
      color: colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 状态栏
            Row(
              children: [
                _bar(color: onSurface, width: 22, height: 5),
                const Spacer(),
                _dot(color: onSurface),
                const SizedBox(width: 3),
                _dot(color: onSurface),
                const SizedBox(width: 3),
                _bar(color: onSurface, width: 14, height: 5),
              ],
            ),
            const SizedBox(height: 8),
            // 标题
            Row(
              children: [
                _bar(color: onSurface, width: 48, height: 8),
                const Spacer(),
                _dot(color: onSurface),
              ],
            ),
            const SizedBox(height: 8),
            // 主色渐变卡
            Container(
              height: 54,
              decoration: ShapeDecoration(
                shape: AppShape.all(14),
                gradient: LinearGradient(
                  colors: [colorScheme.primary, colorScheme.tertiary],
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: ShapeDecoration(
                        color: colorScheme.onPrimary.withValues(alpha: 0.9),
                        shape: AppShape.full,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _bar(
                            color: colorScheme.onPrimary,
                            width: 60,
                            height: 6,
                          ),
                          const SizedBox(height: 4),
                          _bar(
                            color: colorScheme.onPrimary.withValues(alpha: 0.7),
                            width: 38,
                            height: 4,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 三张海报
            Expanded(
              child: Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Container(
                              decoration: ShapeDecoration(
                                color: i == 0
                                    ? colorScheme.primaryContainer
                                    : colorScheme.surfaceContainerHigh,
                                shape: AppShape.all(10),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          _bar(
                            color: onSurface.withValues(alpha: 0.5),
                            width: 26,
                            height: 4,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 底部 dock
            SizedBox(
              height: 30,
              child: Row(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: glass && i == 0
                          ? LiquidGlass(
                              style: LiquidGlassStyle.pill(colorScheme),
                              child: Container(
                                height: 30,
                                alignment: Alignment.center,
                                child: _bar(
                                  color: colorScheme.primary,
                                  width: 14,
                                  height: 4,
                                ),
                              ),
                            )
                          : Container(
                              height: 30,
                              alignment: Alignment.center,
                              decoration: ShapeDecoration(
                                color: i == 0
                                    ? colorScheme.secondaryContainer
                                    : colorScheme.surfaceContainerHigh,
                                shape: AppShape.full,
                              ),
                              child: _bar(
                                color: i == 0
                                    ? colorScheme.onSecondaryContainer
                                    : onSurface.withValues(alpha: 0.4),
                                width: 14,
                                height: 4,
                              ),
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar({required Color color, required double width, required double height}) {
    return Container(
      width: width,
      height: height,
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.75),
        shape: AppShape.all(height / 2),
      ),
    );
  }

  Widget _dot({required Color color}) {
    return Container(
      width: 6,
      height: 6,
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.5),
        shape: AppShape.full,
      ),
    );
  }
}

/// 真实组件预览条：卡片表面、文字层级、胶囊按钮、分段选择器、导航胶囊
/// 全部使用真实控件 + 传入的 ColorScheme 渲染，改色时随 `ThemeLivePreview` 一起重建。
class _RealChrome extends StatelessWidget {
  const _RealChrome({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(colorScheme: colorScheme, useMaterial3: true),
      child: Builder(
        builder: (BuildContext context) {
          final ColorScheme scheme = Theme.of(context).colorScheme;
          return Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      '真实组件预览',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '胶囊',
                        style: TextStyle(fontSize: 10, color: scheme.onSecondaryContainer),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '次要文字 · onSurfaceVariant',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    FilledButton(
                      onPressed: () {},
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      child: const Text('主按钮', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () {},
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: const Text('次按钮', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: <Widget>[
                      for (int i = 0; i < 3; i++)
                        Expanded(
                          child: Container(
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: i == 0 ? scheme.primary : const Color(0x00000000),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Text(
                              <String>['全部', '电影', '剧集'][i],
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                                color: i == 0 ? scheme.onPrimary : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
