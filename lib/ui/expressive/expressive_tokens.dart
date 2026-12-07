import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

/// MAZHA M3 Expressive 设计令牌（唯一权威）。
///
/// 这里只放"数值与语义"，不放具体组件。页面与组件一律从这里取值，
/// 不允许在页面里另写圆角 / 时长 / 间距 / 描边 / 图标尺寸。
///
/// 分工：
/// * 形状、间距、描边、图标尺寸、密度、状态层 → 本文件；
/// * 颜色 → 一律走 `Theme.of(context).colorScheme` 与 [ExpressiveColors]，
///   不在这里写死十六进制；
/// * 弹簧与时长 → [ExpressiveMotion]（包装 motor 的 Material 3 弹簧令牌）。
abstract final class ExpressiveTokens {
  // ---------------------------------------------------------------- 形状
  //
  // 说明：MAZHA 的形状是 squircle（`RoundedSuperellipseBorder`），不是普通
  // 圆角矩形。因此这里给的是"半径数值"，由组件交给 [ExpressiveShape.squircle]
  // 使用。

  static const double cornerXs = 8;
  static const double cornerSm = 10;
  static const double cornerMd = 14;
  static const double cornerLg = 18;
  static const double cornerXl = 24;
  static const double cornerXxl = 28;
  static const double cornerSheet = 28;
  static const double cornerFull = 999;

  /// 按压时"收角"的目标值：M3 Expressive 的 round → squarer。
  ///
  /// 大按钮收得多一点（16），小控件收得少一点（8），避免视觉突变。
  static double pressedCornerOf(double rest) {
    if (rest >= 40) return 18;
    if (rest >= 20) return 14;
    if (rest >= 12) return 10;
    return rest * 0.6;
  }

  // ---------------------------------------------------------------- 间距

  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space8 = 32;
  static const double space10 = 40;

  /// 页面级内容留白（左右）。
  static const double pageGutter = 20;
  static const double sectionGap = 24;
  static const double rowGap = 12;

  // ---------------------------------------------------------------- 描边

  static const double strokeHairline = 1;
  static const double strokeThin = 1.25;
  static const double strokeRegular = 1.5;
  static const double strokeBold = 2;

  // ---------------------------------------------------------------- 图标

  static const double iconXs = 14;
  static const double iconSm = 16;
  static const double iconMd = 20;
  static const double iconLg = 24;
  static const double iconXl = 28;
  static const double iconXxl = 32;
  static const double iconDisplay = 40;

  // ---------------------------------------------------------------- 控件尺寸

  static const double controlHeightSm = 32;
  static const double controlHeightMd = 40;
  static const double controlHeightLg = 48;

  /// 交互命中区下限（无障碍硬约束）。
  static const double minTapTarget = 48;

  // ---------------------------------------------------------------- 状态层

  /// 状态层不透明度：按压 / 悬停 / 聚焦 / 拖动。
  static const double statePress = 0.12;
  static const double stateHover = 0.08;
  static const double stateFocus = 0.10;
  static const double stateDrag = 0.16;

  /// 禁用态使用 [ColorScheme.onSurface] 的这两个不透明度。
  static const double disabledContainer = 0.12;
  static const double disabledContent = 0.38;

  // ---------------------------------------------------------------- 密度

  /// 页面密度：电视/平板更松，手机更紧。
  ///
  /// 只影响留白与行高，不改变字号（字号见 `AppTextStyle`）。
  static ExpressiveDensity densityOf(BuildContext context) {
    final double w = MediaQuery.sizeOf(context).width;
    if (w >= 1000) return ExpressiveDensity.comfortable;
    if (w < 400) return ExpressiveDensity.compact;
    return ExpressiveDensity.regular;
  }

  static double rowHeightOf(ExpressiveDensity density) => switch (density) {
    ExpressiveDensity.compact => 52,
    ExpressiveDensity.regular => 56,
    ExpressiveDensity.comfortable => 64,
  };
}

enum ExpressiveDensity { compact, regular, comfortable }

/// 形状工具：统一产出 squircle。
abstract final class ExpressiveShape {
  static RoundedSuperellipseBorder squircle(double radius) =>
      RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));

  static RoundedSuperellipseBorder squircleOnly({
    double topLeft = 0,
    double topRight = 0,
    double bottomLeft = 0,
    double bottomRight = 0,
  }) => RoundedSuperellipseBorder(
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(topLeft),
      topRight: Radius.circular(topRight),
      bottomLeft: Radius.circular(bottomLeft),
      bottomRight: Radius.circular(bottomRight),
    ),
  );

  /// 用 squircle 裁剪子组件。
  static Widget clip({required double radius, required Widget child}) =>
      ClipPath(
        clipper: ShapeBorderClipper(shape: squircle(radius)),
        child: child,
      );

  /// 按 AppCorner 的语义取半径，避免各处重复映射。
  static double cornerOf(AppCornerToken token) => switch (token) {
    AppCornerToken.xs => ExpressiveTokens.cornerXs,
    AppCornerToken.sm => ExpressiveTokens.cornerSm,
    AppCornerToken.md => ExpressiveTokens.cornerMd,
    AppCornerToken.lg => ExpressiveTokens.cornerLg,
    AppCornerToken.xl => ExpressiveTokens.cornerXl,
    AppCornerToken.xxl => ExpressiveTokens.cornerXxl,
    AppCornerToken.full => ExpressiveTokens.cornerFull,
  };

  /// 与既有 `AppShape` 对齐（老代码仍在用 AppCorner 体系）。
  static double legacyCorner(double appCorner) => appCorner;
}

enum AppCornerToken { xs, sm, md, lg, xl, xxl, full }

/// 动效令牌：包装 motor 的 Material 3 弹簧 + MAZHA 既有 `AppMotion` 时长。
///
/// 分两类（对应任务书 §8.8）：
/// * **Spatial**：位置/尺寸/形状变化（页面展开、卡片展开、Sheet、按钮形变）；
/// * **Effects**：颜色/透明度/轻量状态（选中、图标切换、进度）。
abstract final class ExpressiveMotion {
  /// 有空间关系的交互：快。
  static const SpringMotion spatialFast = MaterialSpringMotion.expressiveSpatialFast();

  /// 有空间关系的交互：默认（卡片展开、Sheet 停靠）。
  static const SpringMotion spatialDefault =
      MaterialSpringMotion.expressiveSpatialDefault();

  /// 有空间关系的交互：慢（大范围布局变化）。
  static const SpringMotion spatialSlow =
      MaterialSpringMotion.expressiveSpatialSlow();

  /// 轻量效果：快（按压形变、图标切换）。
  static const SpringMotion effectsFast = MaterialSpringMotion.expressiveEffectsFast();

  /// 轻量效果：默认（颜色过渡）。
  static const SpringMotion effectsDefault =
      MaterialSpringMotion.expressiveEffectsDefault();

  /// 页面转场时间（与既有路由一致，不制造额外等待）。
  static const Duration pageTransition = Duration(milliseconds: 300);

  /// 系统"减少动效"时一律走这个判断，任何弹簧都必须尊重它。
  static bool reduceMotionOf(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// 颜色语义：组件只从这里取色，禁止页面自造色值。
///
/// 所有色值都来自 [ColorScheme] 与 [SurfaceLevel]，与主题/动态取色保持一致。
abstract final class ExpressiveColors {
  static Color filledContainer(ColorScheme cs) => cs.primary;
  static Color onFilled(ColorScheme cs) => cs.onPrimary;

  static Color tonalContainer(ColorScheme cs) => cs.secondaryContainer;
  static Color onTonal(ColorScheme cs) => cs.onSecondaryContainer;

  static Color elevatedContainer(ColorScheme cs) => cs.surfaceContainerHigh;
  static Color onElevated(ColorScheme cs) => cs.onSurface;

  static Color outlinedText(ColorScheme cs) => cs.primary;
  static Color outlinedBorder(ColorScheme cs) => cs.outlineVariant;

  static Color textText(ColorScheme cs) => cs.primary;

  static Color disabledContainer(ColorScheme cs) =>
      cs.onSurface.withValues(alpha: ExpressiveTokens.disabledContainer);
  static Color disabledContent(ColorScheme cs) =>
      cs.onSurface.withValues(alpha: ExpressiveTokens.disabledContent);

  /// 选中态的背景（标签、分段、列表选中）。
  static Color selectedContainer(ColorScheme cs) => cs.secondaryContainer;
  static Color onSelected(ColorScheme cs) => cs.onSecondaryContainer;

  /// 未选中态的容器与文字。
  static Color unselectedContainer(ColorScheme cs) => Colors.transparent;
  static Color onUnselected(ColorScheme cs) => cs.onSurfaceVariant;

  /// 状态层颜色（按压/悬停/聚焦叠加）。
  static Color stateLayer(ColorScheme cs) => cs.onSurface;

  /// 卡片与描边：M3 Expressive 里卡片靠 elevation + 极淡描边，不靠重边框。
  static Color cardContainer(ColorScheme cs) => cs.surfaceContainerHigh;
  static Color cardBorder(ColorScheme cs) =>
      cs.outlineVariant.withValues(alpha: 0.5);
  static Color divider(ColorScheme cs) =>
      cs.outlineVariant.withValues(alpha: 0.6);

  static Color success(ColorScheme cs) => cs.tertiary;
  static Color onSuccess(ColorScheme cs) => cs.onTertiary;
  static Color warning(ColorScheme cs) => cs.tertiaryContainer;
  static Color onWarning(ColorScheme cs) => cs.onTertiaryContainer;
  static Color error(ColorScheme cs) => cs.error;
  static Color onError(ColorScheme cs) => cs.onError;
}
