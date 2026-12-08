import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 全局系统栏（状态栏 / 导航条）策略 —— E2 唯一出口。
///
/// 为什么要有这一层：
/// 以前 `app_frame.dart` 写死 `statusBarIconBrightness: Brightness.dark`，
/// 于是**深色主题下状态栏也是深色图标**，压在近黑的页面上几乎看不见；
/// 而 `discover_view.dart` 又按海报亮度单独写了一份，两个来源互相覆盖，
/// 切页、开关弹层、切深浅主题时就会闪一下。
///
/// 规则（任务书 E2）：
/// - 深色背景 → 浅色图标与文字；
/// - 浅色背景 → 深色图标与文字；
/// - 两根系统栏都透明，内容画到边到角（edge-to-edge）；
/// - 只按**实际背景**与主题语义决定，不按页面各写一套。
class MazhaSystemOverlay {
  const MazhaSystemOverlay._();

  /// 深色背景的判定阈值：相对亮度低于它就算"暗底"，需要浅色图标。
  static const double darkSurfaceThreshold = 0.42;

  /// 由背景色决定用深图标还是浅图标。
  static SystemUiOverlayStyle forSurface(Color surface, {double? threshold}) {
    final double luminance = surface.computeLuminance();
    final bool dark = luminance < (threshold ?? darkSurfaceThreshold);
    return dark ? darkSurface : lightSurface;
  }

  /// 由主题亮度决定（页面没有特殊背景时用它）。
  static SystemUiOverlayStyle forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? darkSurface : lightSurface;

  static SystemUiOverlayStyle forContext(BuildContext context) =>
      forBrightness(Theme.of(context).brightness);

  /// 暗底：浅色图标。播放器、全屏视频、深色海报头图都走这个。
  static const SystemUiOverlayStyle darkSurface = SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.light,
    // iOS 语义相反：这里是"背景的亮度"，暗背景写 dark。
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarDividerColor: Color(0x00000000),
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );

  /// 亮底：深色图标。
  static const SystemUiOverlayStyle lightSurface = SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarDividerColor: Color(0x00000000),
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

/// 便捷包一层：等价于 `AnnotatedRegion<SystemUiOverlayStyle>`，
/// 让调用点只关心"这页的底色是深还是浅"。
class MazhaSystemOverlayRegion extends StatelessWidget {
  const MazhaSystemOverlayRegion({
    super.key,
    required this.child,
    this.style,
    this.forceDark = false,
    this.surface,
  });

  final Widget child;

  /// 直接给样式（优先级最高）。
  final SystemUiOverlayStyle? style;

  /// 强制按"暗底"处理：播放器这类深色全屏页面用。
  final bool forceDark;

  /// 按某个具体底色算（海报头图、渐变底）。
  final Color? surface;

  @override
  Widget build(BuildContext context) {
    final SystemUiOverlayStyle value =
        style ??
        (forceDark
            ? MazhaSystemOverlay.darkSurface
            : surface != null
            ? MazhaSystemOverlay.forSurface(surface!)
            : MazhaSystemOverlay.forContext(context));
    return AnnotatedRegion<SystemUiOverlayStyle>(value: value, child: child);
  }
}
