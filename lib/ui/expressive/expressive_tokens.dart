import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

/// MAZHA M3 Expressive 令牌（**对 `MAZHA_DESIGN_TOKENS.md` 的补充，不是第二套**）。
///
/// 规则：
/// * 形状沿用 `lib/ui/shape.dart` 的 `AppCorner` 刻度（4/8/16/20/24/28/1000），
///   本文件只登记"按压时的收角目标"这一层新值；
/// * 时长沿用 `AppMotion`（instant120/fast200/medium280/transition300/dialog220），
///   组件里不再写 `Duration(milliseconds: N)`；
/// * 弹簧来自 `motor` 的 Material 3 弹簧令牌（Expressive / Standard 两族）；
/// * 颜色一律取 `ColorScheme` 角色，不在本文件写死色值。
///
/// 组件只从这里取值，页面不得自造圆角 / 间距 / 时长。
abstract final class ExpressiveTokens {
  // ---------------------------------------------------------------- 形状
  //
  // 与 AppCorner 同刻度：xs4 / sm8 / md16 / lg20 / xl24 / xxl28。

  static const double cornerXs = AppCorner.xs; // 4
  static const double cornerSm = AppCorner.sm; // 8
  static const double cornerMd = AppCorner.md; // 16
  static const double cornerLg = AppCorner.lg; // 20
  static const double cornerXl = AppCorner.xl; // 24
  static const double cornerXxl = AppCorner.xxl; // 28
  static const double cornerSheet = AppCorner.xxl; // 28

  /// 弹出层的最大宽度：窗口很宽时也不让内容拉成一整行（窄窗口无影响）。
  static const double sheetMaxWidth = 520;
  static const double cornerFull = AppCorner.full; // 1000

  /// 按压收角（M3 Expressive：round → squarer）。
  ///
  /// 取值规则：静止半径的 0.6，夹在 [cornerSm, cornerMd] 之间；
  /// 大按钮收到 16、中等控件收到 12、小控件收到 8 —— 只收一档，不夸张。
  static double pressedCornerOf(double rest) {
    final double raw = rest * 0.6;
    if (raw >= cornerMd) return cornerMd;
    if (raw <= cornerSm) return cornerSm;
    return raw;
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

  /// 页面左右留白：紧凑窗口 16、展开窗口（≥600dp）24（见 TOKENS §4）。
  static double pageGutterOf(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 600 ? 24 : 16;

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

  /// 胶囊 / 标签高度（TOKENS §5：chip 40–44；`dense` 32 仅用于列表内过滤条）。
  static const double chipHeight = 40;
  static const double chipHeightDense = 32;

  /// 交互命中区下限（无障碍硬约束，TOKENS §5）。
  static const double minTapTarget = 48;

  // ---------------------------------------------------------------- 状态层

  static const double statePress = 0.12;
  static const double stateHover = 0.08;
  static const double stateFocus = 0.10;
  static const double stateDrag = 0.16;

  static const double disabledContainer = 0.12;
  static const double disabledContent = 0.38;

  // ---------------------------------------------------------------- 密度

  /// 只影响留白与行高，不改字号；阈值与自适应规则一致（600 / 1000）。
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

  /// 时长 token（转发 `AppMotion`，避免组件里出现裸 Duration）。
  static const Duration durationInstant = AppMotion.instant;
  static const Duration durationFast = AppMotion.fast;
  static const Duration durationMedium = AppMotion.medium;
  static const Duration durationTransition = AppMotion.transition;
  static const Duration durationDialog = AppMotion.dialog;

  /// 模态弹层的遮罩不透明度（抽屉 / Sheet）。
  static const double scrim = 0.42;

  /// 浮层卡片（非模态、锚定在角落）的遮罩：比模态更轻，避免抢画面。
  static const double scrimCard = 0.28;
}

enum ExpressiveDensity { compact, regular, comfortable }

/// 形状工具：统一产出 squircle（`RoundedSuperellipseBorder`）。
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

  static Widget clip({required double radius, required Widget child}) => ClipPath(
    clipper: ShapeBorderClipper(shape: squircle(radius)),
    child: child,
  );
}

/// 动效令牌：motor 的 Material 3 弹簧。
///
/// 分工（对应 MOtion 文档 §2 与本轮任务书 §8.8）：
/// * [spatialFast]/[spatialDefault]/[spatialSlow]：位置、尺寸、形状变化；
/// * [effectsFast]/[effectsDefault]：颜色、透明度等轻量变化；
/// * 所有弹簧在"减少动效"下必须跳过（见 [reduceMotionOf]）。
abstract final class ExpressiveMotion {
  // P3-2 起这些名字只是兼容别名：真正的物理参数在
  // `ExpressiveSpringProfile` 里按四级语义登记，这里不再出现任何 motor 构造函数。
  static const SpringMotion spatialFast = ExpressiveSpringProfile.light;
  static const SpringMotion spatialDefault = ExpressiveSpringProfile.emphasis;
  static const SpringMotion spatialSlow = ExpressiveSpringProfile.immersive;
  static const SpringMotion effectsFast = ExpressiveSpringProfile.effectsFast;
  static const SpringMotion effectsDefault = ExpressiveSpringProfile.effects;

  static const Duration pageTransition = AppMotion.transition;

  static bool reduceMotionOf(BuildContext context) =>
      ExpressiveSpringProfile.reduceMotionOf(context);
}

/// 颜色语义：组件只从这里取色。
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

  static Color selectedContainer(ColorScheme cs) => cs.secondaryContainer;
  static Color onSelected(ColorScheme cs) => cs.onSecondaryContainer;

  static Color unselectedContainer(ColorScheme cs) => Colors.transparent;
  static Color onUnselected(ColorScheme cs) => cs.onSurfaceVariant;

  static Color stateLayer(ColorScheme cs) => cs.onSurface;

  static Color cardContainer(ColorScheme cs) => cs.surfaceContainerHigh;
  static Color cardBorder(ColorScheme cs) => cs.outlineVariant.withValues(alpha: 0.5);
  static Color divider(ColorScheme cs) => cs.outlineVariant.withValues(alpha: 0.6);

  static Color success(ColorScheme cs) => cs.tertiary;
  static Color onSuccess(ColorScheme cs) => cs.onTertiary;
  static Color warning(ColorScheme cs) => cs.tertiaryContainer;
  static Color onWarning(ColorScheme cs) => cs.onTertiaryContainer;
  static Color error(ColorScheme cs) => cs.error;
  static Color onError(ColorScheme cs) => cs.onError;
}
