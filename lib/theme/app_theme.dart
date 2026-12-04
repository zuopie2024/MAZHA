import 'package:animations/animations.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/navigator.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 页面转场：整站统一 FlClash 的共享 X 轴推进，桌面/安卓同一套。
///
/// **必须给 fillColor**：上游那份 `commonSharedXPageTransitions` 用的是
/// `Colors.transparent`，横向推进时「新页还没盖住的那条缝」没有任何图层负责
/// 绘制，真机上就是一帧黑边（进设置子页面时最明显）。这里按当前主题的页面
/// 底色填上，视觉上等价「抽屉滑动」，不再有黑帧。
PageTransitionsTheme _pageTransitionsThemeOf(ColorScheme colorScheme) {
  final Color page = SurfaceLevel.page.colorOf(colorScheme);
  return PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      for (final TargetPlatform platform in <TargetPlatform>[
        TargetPlatform.android,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      ])
        platform: SharedAxisPageTransitionsBuilder(
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: page,
        ),
    },
  );
}

const _actionIconTheme = ActionIconThemeData(
  backButtonIconBuilder: _backButtonIcon,
  closeButtonIconBuilder: _closeButtonIcon,
);

Widget _backButtonIcon(BuildContext context) =>
    GlyphIcon(AppGlyphs.backFor(Theme.of(context).platform));

Widget _closeButtonIcon(BuildContext context) =>
    const GlyphIcon(AppGlyphs.close);

/// 与 FlClash `watchAppTheme` 同一套拼装顺序：
/// useMaterial3 → colorScheme → 形状（超椭圆连续圆角）→ 层叠表面 → iOS 字阶。
/// 三个 with* 扩展都来自 vendored 的 `lib/ui`，改这里就等于改全站观感。
ThemeData buildAppTheme({
  required ColorScheme colorScheme,
  required Brightness brightness,
  String? fontFamily,
}) {
  return ThemeData(
    useMaterial3: true,
    pageTransitionsTheme: _pageTransitionsThemeOf(colorScheme),
    actionIconTheme: _actionIconTheme,
    colorScheme: colorScheme,
    fontFamily: fontFamily,
    extensions: [
      if (brightness == Brightness.dark) ElevatedColorScheme(colorScheme.elevated),
    ],
  ).withAppShapes.withAppSurfaces.withAppTypography;
}

/// 平台兜底字体：中文优先思源/系统黑体，避免 JetBrainsMono 之类等宽字体
/// 落到正文（FlClash 里由 `appFontFamilyFallback` 负责，这里等价实现）。
List<String> fontFamilyFallback({
  required TargetPlatform platform,
  required List<Locale> locales,
}) {
  final isZh = locales.any((locale) => locale.languageCode == 'zh');
  if (!isZh) {
    return const [];
  }
  return switch (platform) {
    TargetPlatform.android => const ['Noto Sans CJK SC', 'Source Han Sans SC'],
    TargetPlatform.iOS || TargetPlatform.macOS => const ['PingFang SC'],
    TargetPlatform.windows => const ['Microsoft YaHei'],
    TargetPlatform.linux => const ['Noto Sans CJK SC'],
    _ => const [],
  };
}

/// 当前平台（UI 里偶尔要按平台挑图标，避免到处写 `Platform.isX`）。
TargetPlatform get currentPlatform => defaultTargetPlatform;
