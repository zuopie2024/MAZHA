import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/theme/color_scheme.dart';
import 'package:m3_catvod/theme/dynamic_accent.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 外观页顶部的实时预览。
///
/// 只展示 MAZHA 自身的界面语言（状态栏、标题、主色卡、卡片、dock），
/// 不放任何影视内容；所有颜色都从 `appearanceProvider` 当前状态推导，
/// 因此切换主题模式 / 主色 / 配色风格 / 纯黑 / 液态玻璃 / 导航方向时即时重建。
class ThemeLivePreview extends ConsumerWidget {
  const ThemeLivePreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppearanceSettings settings = ref.watch(appearanceProvider);
    final Color? accent = ref.watch(systemAccentProvider).value;
    final Color seed = settings.primaryColor == null
        ? (accent ?? colorOfInt(kDefaultPrimaryColor))
        : colorOfInt(settings.effectivePrimaryColor);

    final ColorScheme light = resolveColorScheme(
      brightness: Brightness.light,
      seed: seed,
      style: settings.colorStyle,
    );
    final ColorScheme dark = resolveColorScheme(
      brightness: Brightness.dark,
      seed: seed,
      style: settings.colorStyle,
      pureBlack: settings.pureBlack,
    );

    final bool split = settings.themeMode == ThemeMode.system;
    final ColorScheme active =
        settings.themeMode == ThemeMode.dark ? dark : light;
    final bool vertical = settings.navMode != 'horizontal';

    final Widget left = _MiniScreen(
      colorScheme: light,
      verticalNav: vertical,
      glass: settings.glassEnabled,
    );
    final Widget right = _MiniScreen(
      colorScheme: dark,
      verticalNav: vertical,
      glass: settings.glassEnabled,
    );

    final AppStrings strings = AppStrings.of(context);
    final String caption = split
        ? strings.id('appearance.previewFollowSystem')
        : '${settings.themeMode == ThemeMode.dark ? strings.id('appearance.previewDark') : strings.id('appearance.previewLight')}'
              ' · ${settings.colorStyle.label}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 196,
          child: ClipRRect(
            borderRadius: AppRadius.all(24),
            child: split
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(child: left),
                      Expanded(
                        child: ClipRect(
                          clipper: const _LeftHalfClipper(),
                          child: right,
                        ),
                      ),
                    ],
                  )
                : Theme(
                    data: ThemeData(
                      useMaterial3: true,
                      colorScheme: active,
                    ),
                    child: settings.themeMode == ThemeMode.dark ? right : left,
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          caption,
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
  Rect getClip(Size size) =>
      Rect.fromLTWH(-size.width, 0, size.width * 2, size.height);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}

class _MiniScreen extends StatelessWidget {
  const _MiniScreen({
    required this.colorScheme,
    required this.verticalNav,
    required this.glass,
  });

  final ColorScheme colorScheme;
  final bool verticalNav;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final Color onSurface = colorScheme.onSurface;
    return Theme(
      data: ThemeData(useMaterial3: true, colorScheme: colorScheme),
      child: ColoredBox(
        color: colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // 状态栏
                    Row(
                      children: <Widget>[
                        _bar(color: onSurface, width: 20, height: 5),
                        const Spacer(),
                        _dot(color: onSurface),
                        const SizedBox(width: 3),
                        _dot(color: onSurface),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // 标题
                    _bar(color: onSurface, width: 46, height: 8),
                    const SizedBox(height: 8),
                    // 主色渐变卡
                    Container(
                      height: 50,
                      decoration: ShapeDecoration(
                        shape: AppShape.all(14),
                        gradient: LinearGradient(
                          colors: <Color>[
                            colorScheme.primary,
                            colorScheme.tertiary,
                          ],
                          begin: AlignmentDirectional.topStart,
                          end: AlignmentDirectional.bottomEnd,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 24,
                              height: 24,
                              decoration: ShapeDecoration(
                                color: colorScheme.onPrimary
                                    .withValues(alpha: 0.9),
                                shape: AppShape.full,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  _bar(
                                    color: colorScheme.onPrimary,
                                    width: 56,
                                    height: 6,
                                  ),
                                  const SizedBox(height: 4),
                                  _bar(
                                    color: colorScheme.onPrimary
                                        .withValues(alpha: 0.7),
                                    width: 34,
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
                    // 三张卡片
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          for (int i = 0; i < 3; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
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
                                    width: 24,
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
                    // 底部 dock（方向跟随导航模式）
                    if (!verticalNav)
                      Row(
                        children: <Widget>[
                          for (int i = 0; i < 4; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(
                              child: _dockItem(active: i == 0, height: 26),
                            ),
                          ],
                        ],
                      )
                    else
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Column(
                          children: <Widget>[
                            for (int i = 0; i < 3; i++) ...<Widget>[
                              if (i > 0) const SizedBox(height: 6),
                              _dockItem(active: i == 0, height: 22, width: 34),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dockItem({
    required bool active,
    required double height,
    double? width,
  }) {
    final Widget inner = Container(
      height: height,
      width: width,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: active
            ? colorScheme.secondaryContainer
            : colorScheme.surfaceContainerHigh,
        shape: AppShape.full,
      ),
      child: _bar(
        color: active
            ? colorScheme.onSecondaryContainer
            : colorScheme.onSurface.withValues(alpha: 0.4),
        width: 12,
        height: 4,
      ),
    );
    if (!glass || !active) return inner;
    return LiquidGlass(
      style: LiquidGlassStyle.pill(colorScheme),
      child: SizedBox(
        height: height,
        width: width,
        child: Center(
          child: _bar(color: colorScheme.primary, width: 12, height: 4),
        ),
      ),
    );
  }

  Widget _bar({
    required Color color,
    required double width,
    required double height,
  }) {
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
