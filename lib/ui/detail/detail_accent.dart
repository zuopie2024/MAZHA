import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/poster_palette.dart';

/// P1-V1：详情页的「作品主题色」。
///
/// 参考 Apple TV 的沉浸式详情页——整页色彩跟着作品主视觉走，而不是固定品牌色。
/// 但 MAZHA 不复制它的界面：这里只做**色源**，界面仍是我们自己的 Cinema 结构。
///
/// 三条硬约束（对应验收项）：
/// 1. **缺图**：拿不到海报/背景图时回落到主题色，不返回 null 让页面变灰。
/// 2. **低饱和**：灰调海报提取出来接近无彩，直接铺会像蒙了层脏灰；
///    饱和度低于 [_kMinSaturation] 时向主题色混一半，保留倾向又不脏。
/// 3. **深色**：暗色主题下过暗的色当控件底会看不见，压到最低亮度 [_kMinDarkLuminance] 之上。
class DetailAccent {
  const DetailAccent({
    required this.color,
    required this.fromArtwork,
    required this.degraded,
  });

  /// 最终用于页面的强调色。
  final Color color;

  /// 是否真的从作品图里取到了颜色（false = 回落主题色）。
  final bool fromArtwork;

  /// 是否被降级处理过（低饱和混色 / 深色提亮）。用于诊断与自测断言。
  final String degraded;

  /// 同一作品色系里的辅助色（更亮一档、略降饱和）：用于毛玻璃高光与渐变中段。
  ///
  /// 它不是独立取色结果，而是主色的确定性派生 —— 这样「同作品一次取色」
  /// 就能得到整套配色，不需要为同一张海报反复解码取色。
  Color get secondary {
    final HSLColor hsl = HSLColor.fromColor(color);
    return hsl
        .withSaturation((hsl.saturation * 0.86).clamp(0.0, 1.0))
        .withLightness((hsl.lightness + 0.14).clamp(0.0, 1.0))
        .toColor();
  }

  /// 同一作品色系里的暗部色：用于页面底部压暗与毛玻璃收口，避免底部发白。
  Color get shadow {
    final HSLColor hsl = HSLColor.fromColor(color);
    return hsl
        .withSaturation((hsl.saturation * 0.95).clamp(0.0, 1.0))
        .withLightness((hsl.lightness * 0.58).clamp(0.05, 1.0))
        .toColor();
  }

  static const double _kMinSaturation = 0.12;
  static const double _kMinDarkLuminance = 0.20;

  /// 纯计算部分：抽出来是为了能单测，不需要真的下载图片。
  static DetailAccent fromSeed(
    Color? seed, {
    required Color fallback,
    required Brightness brightness,
  }) {
    if (seed == null) {
      return DetailAccent(
        color: fallback,
        fromArtwork: false,
        degraded: 'no-image',
      );
    }
    final HSLColor hsl = HSLColor.fromColor(seed);
    String degraded = '';
    double saturation = hsl.saturation;
    double lightness = hsl.lightness;
    if (saturation < 0.04) {
      // 近乎无彩（灰白海报）：取不到"作品色"，回落主题色比硬提饱和诚实。
      return DetailAccent(
        color: fallback,
        fromArtwork: false,
        degraded: 'achromatic',
      );
    }
    if (saturation < _kMinSaturation) {
      // 低饱和但有色相：保色相提饱和，避免整页发灰或串成主题绿。
      saturation = 0.32;
      degraded = 'saturation-boosted';
    }
    Color color = hsl
        .withSaturation(saturation.clamp(0.0, 1.0))
        .withLightness(lightness.clamp(0.0, 1.0))
        .toColor();
    if (brightness == Brightness.dark &&
        color.computeLuminance() < _kMinDarkLuminance) {
      color = HSLColor.fromColor(color)
          .withLightness(
            (HSLColor.fromColor(color).lightness + 0.18).clamp(0.0, 1.0),
          )
          .toColor();
      degraded = degraded.isEmpty ? 'dark-lifted' : '$degraded+dark-lifted';
    }
    return DetailAccent(color: color, fromArtwork: true, degraded: degraded);
  }

  /// 真机路径：先用缓存（同步、零请求），没有再去取一次。
  static Future<DetailAccent> resolve({
    required String posterUrl,
    required String backdropUrl,
    required Color fallback,
    required Brightness brightness,
  }) async {
    // 海报比背景图更饱和、更能代表作品基调；背景图作兜底。
    final String source = posterUrl.isNotEmpty ? posterUrl : backdropUrl;
    if (source.isEmpty) {
      return DetailAccent(
        color: fallback,
        fromArtwork: false,
        degraded: 'no-url',
      );
    }
    Color? seed = PosterPalette.cached(source);
    seed ??= await PosterPalette.of(source);
    return fromSeed(seed, fallback: fallback, brightness: brightness);
  }
}

/// 把作品色放进详情页子树；没有 Scope 时调用方一律回落到主题色。
class DetailAccentScope extends InheritedWidget {
  const DetailAccentScope({
    super.key,
    required this.accent,
    required super.child,
  });

  final DetailAccent accent;

  static DetailAccent? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DetailAccentScope>()?.accent;

  /// 拿不到就回落主题色——保证任何调用点都不会因为缺 Scope 而崩。
  static Color colorOf(BuildContext context) =>
      maybeOf(context)?.color ?? Theme.of(context).colorScheme.primary;

  @override
  bool updateShouldNotify(DetailAccentScope oldWidget) =>
      oldWidget.accent.color != accent.color ||
      oldWidget.accent.fromArtwork != accent.fromArtwork;
}
