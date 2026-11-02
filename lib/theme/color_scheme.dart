import 'package:flutter/widgets.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:material_ui/material_ui.dart';

/// 取色策略，与 FlClash `genColorSchemeProvider` 等价：
/// 种子色（系统 Material You 强调色 > 用户主色 > FlClash 默认蓝）
/// + 配色风格（`ColorStyle` → `DynamicSchemeVariant`）+ 纯黑开关。
ColorScheme resolveColorScheme({
  required Brightness brightness,
  required Color seed,
  ColorStyle style = ColorStyle.vivid,
  bool pureBlack = false,
}) {
  final base = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: style.variant,
  );
  if (!pureBlack || brightness != Brightness.dark) {
    return base;
  }
  // 纯黑 OLED：把表面压到 #000，容器色阶保留（层叠卡片仍然分得开）。
  return base.copyWith(
    surface: const Color(0xFF000000),
    surfaceContainerLowest: const Color(0xFF000000),
    surfaceContainerLow: const Color(0xFF0A0A0A),
    surfaceContainer: const Color(0xFF101010),
  );
}
