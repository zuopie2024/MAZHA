import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/detail/detail_accent.dart';

/// P2I：详情页的**全局动态配色表**。
///
/// 背景、Hero 交接、毛玻璃、主操作组、站源/季/集数相连组、选集选中态、
/// 播出日历与集数抽屉、评分行、图标与分隔线，全部从这一份表里取色；
/// 表本身只由「当前作品海报」的取色结果 + 主题明暗派生，组件不再自带固定品牌色。
///
/// 动态 ≠ 全页同色：主色（accent）负责交互与选中，辅助色（secondary）负责高光与
/// 渐变中段，暗部色（shadow）负责压暗收口，描边/分隔线取主色低透明度，
/// 保证有层次但都来自同一张海报。
@immutable
class DetailDynamicColors {
  const DetailDynamicColors({
    required this.accent,
    required this.secondary,
    required this.shadow,
    required this.onAccent,
    required this.accentFill,
    required this.accentSubtle,
    required this.outline,
    required this.divider,
    required this.icon,
    required this.selectedText,
    required this.pageTop,
    required this.pageMid,
    required this.pageBottom,
    required this.heroFade,
    required this.glassTint,
    required this.surfaceCard,
  });

  /// 主色：选中态、强调图标、日期高亮。
  final Color accent;

  /// 辅助色：毛玻璃高光、渐变中段。
  final Color secondary;

  /// 暗部色：页面底部压暗、抽屉收口。
  final Color shadow;

  /// 落在 accentFill 之上的前景色（保证对比度）。
  final Color onAccent;

  /// 选中态实底（accent 混入 surface，避免刺眼）。
  final Color accentFill;

  /// 极轻的 accent 底：未选中但有倾向的容器。
  final Color accentSubtle;

  /// 描边 / 边框。
  final Color outline;

  /// 分隔线。
  final Color divider;

  /// 图标默认色（向 accent 偏一点，但不牺牲可读性）。
  final Color icon;

  /// 选中项文字色。
  final Color selectedText;

  /// 整页底色渐变的三段：Hero 收口 → 中段 → 底部。三者连续，不产生色块边界。
  final Color pageTop;
  final Color pageMid;
  final Color pageBottom;

  /// Hero 底边收口色：与 [pageTop] 同值，毛玻璃底部与页面底色完全接上。
  final Color heroFade;

  /// 玻璃表面染色：页面底色再叠一层 accent，模糊带才有作品色渗入。
  final Color glassTint;

  /// 卡片 / 表面容器（演员占位、公司壳、信息块）的动态底。
  final Color surfaceCard;

  /// 由一次取色结果派生整套表：同作品只算一次，不重复解码海报。
  factory DetailDynamicColors.from({
    required DetailAccent accent,
    required ColorScheme scheme,
    required Brightness brightness,
  }) {
    final bool dark = brightness == Brightness.dark;
    final Color base = accent.color;
    final Color surface = scheme.surface;

    Color mix(Color color, double alpha) =>
        Color.alphaBlend(color.withValues(alpha: alpha), surface);

    final Color fill = mix(base, dark ? 0.30 : 0.22);
    final Color subtle = mix(base, dark ? 0.14 : 0.10);

    // 前景色：在实底上取「白」还是「近黑」，按实底亮度决定，避免选中项看不清。
    final Color onAccent = fill.computeLuminance() > 0.55
        ? const Color(0xFF1A1A1E)
        : Colors.white;

    // 页面三段：浓度逐级降低，保证从上到下的过渡是"同一块画布在变淡"，
    // 而不是三块不同颜色的拼接。
    final Color pageTop = mix(base, dark ? 0.34 : 0.24);
    final Color pageMid = mix(accent.secondary, dark ? 0.18 : 0.13);
    final Color pageBottom = mix(accent.shadow, dark ? 0.10 : 0.06);

    return DetailDynamicColors(
      pageTop: pageTop,
      pageMid: pageMid,
      pageBottom: pageBottom,
      heroFade: pageTop,
      glassTint: Color.alphaBlend(base.withValues(alpha: 0.10), pageTop),
      surfaceCard: mix(base, dark ? 0.12 : 0.08),
      accent: base,
      secondary: accent.secondary,
      shadow: accent.shadow,
      onAccent: onAccent,
      accentFill: fill,
      accentSubtle: subtle,
      outline: mix(base, dark ? 0.34 : 0.28),
      divider: mix(base, dark ? 0.18 : 0.14),
      icon: Color.alphaBlend(
        base.withValues(alpha: 0.85),
        scheme.onSurfaceVariant,
      ),
      selectedText: onAccent,
    );
  }

  /// 兜底表：没有 Scope 时按主题色派生，保证任何调用点都不会崩。
  factory DetailDynamicColors.fallback(ColorScheme scheme) {
    final DetailAccent accent = DetailAccent.fromSeed(
      scheme.primary,
      fallback: scheme.primary,
      brightness: scheme.brightness,
    );
    return DetailDynamicColors.from(
      accent: accent,
      scheme: scheme,
      brightness: scheme.brightness,
    );
  }
}

/// 把动态配色表放进详情页子树。
class DetailDynamicScope extends InheritedWidget {
  const DetailDynamicScope({
    super.key,
    required this.colors,
    required super.child,
  });

  final DetailDynamicColors colors;

  static DetailDynamicColors? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DetailDynamicScope>()?.colors;

  static DetailDynamicColors of(BuildContext context) =>
      maybeOf(context) ??
      DetailDynamicColors.fallback(Theme.of(context).colorScheme);

  @override
  bool updateShouldNotify(DetailDynamicScope oldWidget) =>
      oldWidget.colors.accent != colors.accent;
}
