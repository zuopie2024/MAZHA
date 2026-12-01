import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/detail/detail_accent.dart';

/// P2K：详情页的**全域动态配色表**。
///
/// 这里的每一个颜色角色都由「当前作品海报」的真实像素取色结果 + 系统明暗派生：
/// 海报换一个，整页的底、面、按钮、相连组、缩略图占位、文字层次、描边与交互态
/// 一起换。组件不允许自带固定品牌色，也不允许直接把 [accent] 涂到所有表面上 ——
/// 每个角色按自己的语义取一个合适浓度/亮度。
///
/// 层次关系（由下往上）：
/// pageBackground / pageTop → pageMid → pageBottom（整页画布）
/// heroBackground（Hero 收口，等于 pageTop）→ glassTint（局部玻璃）
/// surface / surfaceSecondary / surfaceElevated / surfaceCard（内容表面）
/// textPrimary / textSecondary / textMuted（文字）
/// iconPrimary / iconSecondary / divider / outline / buttonOutline（线与图标）
/// accent / accentFill / accentSubtle / selectedBackground / selectedOutline（强调与选中）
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
    required this.pageBackground,
    required this.heroBackground,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSecondary,
    required this.buttonPrimary,
    required this.buttonSecondary,
    required this.buttonOutline,
    required this.chipBackground,
    required this.selectedBackground,
    required this.selectedOutline,
    required this.thumbnailPlaceholder,
    required this.thumbnailPlaceholderDeep,
    required this.thumbnailSelected,
    required this.iconPrimary,
    required this.iconSecondary,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.focus,
    required this.pressed,
    required this.disabled,
    required this.onButtonPrimary,
    required this.segmentIdle,
    required this.onSegmentIdle,
    required this.segmentSelected,
    required this.onSegmentSelected,
  });

  /// 主色：选中态、强调图标、日期高亮。
  final Color accent;

  /// 辅助色：毛玻璃高光、渐变中段。
  final Color secondary;

  /// 暗部色：页面底部压暗、抽屉收口。
  final Color shadow;

  /// 落在强调实底之上的前景色（保证对比度）。
  final Color onAccent;

  /// 选中态实底（accent 混入 surface，避免刺眼）。
  final Color accentFill;

  /// 极轻的 accent 底：未选中但有倾向的容器。
  final Color accentSubtle;

  /// 描边 / 边框。
  final Color outline;

  /// 分隔线。
  final Color divider;

  /// 图标默认色（等同 [iconPrimary]，保留旧名以兼容既有调用点）。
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

  // ── P2K 新增：完整语义角色 ────────────────────────────────────────────────

  /// 页面最底层大底色（不透明，垫在所有内容下面）。
  final Color pageBackground;

  /// Hero 区域背景（海报未加载时的底，也是收口基底）。
  final Color heroBackground;

  /// 普通信息表面（信息块、分组容器）。
  final Color surface;

  /// 浮起表面（弹层、抽屉、浮卡）。
  final Color surfaceElevated;

  /// 次级信息表面（弱化的分区背景）。
  final Color surfaceSecondary;

  /// 主按钮表面（播放 / 搜索片源）。
  final Color buttonPrimary;

  /// 次按钮表面（换源 / 追剧 / 日历）。
  final Color buttonSecondary;

  /// 按钮描边。
  final Color buttonOutline;

  /// 胶囊 / 标签背景。
  final Color chipBackground;

  /// 选中态背景（相连组选中段、季选中项）。
  final Color selectedBackground;

  /// 选中态描边（选集当前集、选中胶囊）。
  final Color selectedOutline;

  /// 无剧照缩略图占位的浅端。
  final Color thumbnailPlaceholder;

  /// 无剧照缩略图占位的深端（与 [thumbnailPlaceholder] 组成动态渐变）。
  final Color thumbnailPlaceholderDeep;

  /// 缩略图选中强调（描边 + 集名）。
  final Color thumbnailSelected;

  /// 主图标色。
  final Color iconPrimary;

  /// 次图标色（弱化图标、占位图标）。
  final Color iconSecondary;

  /// 主文字。
  final Color textPrimary;

  /// 次文字。
  final Color textSecondary;

  /// 更弱的说明文字。
  final Color textMuted;

  /// 焦点环。
  final Color focus;

  /// 按压态叠加色。
  final Color pressed;

  /// 禁用态前景 / 表面。
  final Color disabled;

  // ── P2K.2：可读性优先的交互色（都经过对比度校验，不是 accent 直涂） ──

  /// 主按钮实底之上的前景色（对 [buttonPrimary] 对比 ≥ 4.5）。
  final Color onButtonPrimary;

  /// 相连组未选中段的表面（与页面底色明度差 ≥ 0.05）。
  final Color segmentIdle;

  /// 相连组未选中段的前景。
  final Color onSegmentIdle;

  /// 相连组选中段实底（与页面底色明度差 ≥ 0.12）。
  final Color segmentSelected;

  /// 相连组选中段前景（对 [segmentSelected] 对比 ≥ 4.5）。
  final Color onSegmentSelected;

  /// 由一次取色结果派生整套表：同作品只算一次，不重复解码海报。
  factory DetailDynamicColors.from({
    required DetailAccent accent,
    required ColorScheme scheme,
    required Brightness brightness,
  }) {
    final bool dark = brightness == Brightness.dark;
    final Color base = accent.color;
    final Color surfaceBase = scheme.surface;

    Color mix(Color color, double alpha) =>
        Color.alphaBlend(color.withValues(alpha: alpha), surfaceBase);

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

    // 表面：越"浮起"越靠近 accent，越"次级"越淡 —— 保证层次可读，
    // 又都带同一张海报的色相。
    final Color surface = mix(base, dark ? 0.16 : 0.11);
    final Color surfaceSecondary = mix(base, dark ? 0.09 : 0.06);
    final Color surfaceElevated = Color.alphaBlend(
      base.withValues(alpha: dark ? 0.20 : 0.14),
      mix(accent.secondary, dark ? 0.10 : 0.07),
    );

    // 交互色：先把种子色推到「离页面够远」，再挑对比更高的前景。
    final Color primaryFill = _emphasis(base, pageTop, dark: dark);
    final Color onPrimaryFill = _onEmphasis(primaryFill);
    final Color segSelected = _emphasis(
      base,
      pageTop,
      dark: dark,
      midTone: true,
    );
    final Color onSegSelected = _onEmphasis(segSelected);
    final Color segIdle = _idleSurface(base, pageTop, dark: dark);
    final Color onSegIdle = _onEmphasis(segIdle);

    return DetailDynamicColors(
      onButtonPrimary: onPrimaryFill,
      segmentIdle: segIdle,
      onSegmentIdle: onSegIdle,
      segmentSelected: segSelected,
      onSegmentSelected: onSegSelected,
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
      // ── P2K ──
      pageBackground: mix(base, dark ? 0.30 : 0.21),
      heroBackground: pageTop,
      surface: surface,
      surfaceElevated: surfaceElevated,
      surfaceSecondary: surfaceSecondary,
      buttonPrimary: primaryFill,
      buttonSecondary: subtle,
      buttonOutline: mix(base, dark ? 0.40 : 0.32),
      chipBackground: mix(base, dark ? 0.13 : 0.09),
      selectedBackground: segSelected,
      selectedOutline: base,
      thumbnailPlaceholder: mix(accent.secondary, dark ? 0.30 : 0.24),
      thumbnailPlaceholderDeep: mix(accent.shadow, dark ? 0.34 : 0.26),
      thumbnailSelected: base,
      iconPrimary: Color.alphaBlend(
        base.withValues(alpha: 0.85),
        scheme.onSurface,
      ),
      iconSecondary: Color.alphaBlend(
        base.withValues(alpha: 0.45),
        scheme.onSurfaceVariant,
      ),
      textPrimary: scheme.onSurface,
      textSecondary: Color.alphaBlend(
        base.withValues(alpha: 0.22),
        scheme.onSurfaceVariant,
      ),
      textMuted: scheme.onSurfaceVariant.withValues(alpha: 0.78),
      focus: Color.alphaBlend(base.withValues(alpha: 0.55), scheme.primary),
      pressed: Color.alphaBlend(base.withValues(alpha: 0.24), surfaceBase),
      disabled: scheme.onSurface.withValues(alpha: 0.38),
    );
  }

  /// 相对亮度对比比（WCAG）。
  static double _contrast(Color a, Color b) {
    final double la = a.computeLuminance();
    final double lb = b.computeLuminance();
    final double hi = la > lb ? la : lb;
    final double lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// 在给定实底上取对比更高的前景（白或近黑）。
  static Color _onEmphasis(Color bg) {
    const Color light = Color(0xFFFFFFFF);
    const Color dark = Color(0xFF14131A);
    return _contrast(light, bg) >= _contrast(dark, bg) ? light : dark;
  }

  /// 把海报色推到「实心强调」：与页面底明度差 ≥ 0.12，且自身前景对比 ≥ 4.5。
  /// 海报色偏淡或偏灰时自动加深/提亮，绝不直接拿 0.2x 透明度糊过去。
  static Color _emphasis(
    Color seed,
    Color page, {
    required bool dark,
    bool midTone = false,
  }) {
    final HSLColor hsl = HSLColor.fromColor(seed);
    final double sat = hsl.saturation.clamp(0.42, 0.95);
    // midTone：选中段用「中等明度实心」，与主按钮的深实心拉开层次，
    // 但依然是明确填充，不是淡色差。
    double l = midTone
        ? (dark ? hsl.lightness.clamp(0.62, 0.76) : hsl.lightness.clamp(0.46, 0.58))
        : (dark ? hsl.lightness.clamp(0.58, 0.78) : hsl.lightness.clamp(0.26, 0.38));
    Color out = HSLColor.fromAHSL(1, hsl.hue, sat, l).toColor();
    for (int i = 0; i < 30; i++) {
      final bool far =
          (out.computeLuminance() - page.computeLuminance()).abs() >= 0.12;
      final bool readable = _contrast(_onEmphasis(out), out) >= 4.5;
      if (far && readable) break;
      l = dark ? (l + 0.015).clamp(0.30, 0.94) : (l - 0.015).clamp(0.08, 0.66);
      out = HSLColor.fromAHSL(1, hsl.hue, sat, l).toColor();
    }
    return out;
  }

  /// 未选中段表面：带海报色倾向，但必须与页面底色拉开明度差（≥ 0.05）。
  static Color _idleSurface(Color seed, Color page, {required bool dark}) {
    Color out = Color.alphaBlend(
      seed.withValues(alpha: dark ? 0.26 : 0.18),
      page,
    );
    for (int i = 0; i < 20; i++) {
      if ((out.computeLuminance() - page.computeLuminance()).abs() >= 0.05) {
        break;
      }
      out = Color.alphaBlend(
        (dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
            .withValues(alpha: 0.06),
        out,
      );
    }
    return out;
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
