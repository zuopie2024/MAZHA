import 'package:material_ui/material_ui.dart';

/// 播放器颜色 Token。
///
/// 分层策略（UI-2B-2 定稿，与 UI-1 Cinema × Expressive 方向一致）：
///
/// 1. **画面层**（叠在视频上的 scrim、文字、轨道底色）
///    永远中性：黑底白字，不随主题色变化 —— 任何片源、任何主题下都要能读。
///    只跟随明暗做**透明度**微调（浅色主题下视频更亮，scrim 略加深）。
/// 2. **交互层**（播放键、已播放轨道、当前集、选中项）
///    跟随 `ColorScheme`：动态取色、手动主色、深浅色都会在这里体现。
/// 3. **面板层**（底栏、错误/结束卡片、选集面板）
///    深色主题用中性半透明黑；浅色主题用 `ColorScheme` 的表面色 + 描边，
///    这样切到浅色时播放器控件不再是「一片黑块」，但也不会给视频画面染色。
/// 4. **视频画面本身**永不加颜色滤镜；亮度只有黑色遮罩（见
///    `player_video_surface.dart`）。
///
/// 全部从 `Theme.of(context)` 派生，不新建 `ThemeData`。
@immutable
class PlayerTokens {
  const PlayerTokens({
    required this.isLight,
    required this.canvas,
    required this.pageSurface,
    required this.scrimTop,
    required this.panelSurface,
    required this.panelSurfaceStrong,
    required this.panelBorder,
    required this.overlayScrim,
    required this.onMedia,
    required this.onMediaMuted,
    required this.onPanel,
    required this.onPanelMuted,
    required this.track,
    required this.trackBuffered,
    required this.trackActive,
    required this.accent,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
  });

  /// 当前主题是否浅色（供需要分支的少数场景使用）。
  final bool isLight;

  /// 播放页底色：视频未铺满时的画布，恒定中性黑（Cinema 底）。
  final Color canvas;

  /// 页面（信息区/侧栏所在的那一层）底色。
  ///
  /// 深色主题下与 [canvas] 同色，保持沉浸；
  /// 浅色主题下用 `ColorScheme.surface`——否则 `onPanel` 的深色文字会落在黑底上。
  final Color pageSurface;

  /// 顶部控制条渐变起点（向下淡出到透明）。
  final Color scrimTop;

  /// 面板底色（底栏非玻璃态、错误/结束卡片）。
  final Color panelSurface;

  /// 更强的面板底色（需要压在亮画面上时使用）。
  final Color panelSurfaceStrong;

  /// 面板描边（浅色主题下让浅色面板与画面有边界）。
  final Color panelBorder;

  /// 覆盖整幅画面的状态遮罩（错误/结束/取数失败）。
  final Color overlayScrim;

  /// 视频画面上的主文字与图标（中性白）。
  final Color onMedia;

  /// 视频画面上的次级文字（线路、时长）。
  final Color onMediaMuted;

  /// 面板上的主文字。
  final Color onPanel;

  /// 面板上的次级文字。
  final Color onPanelMuted;

  /// 进度条未播放轨道。
  final Color track;

  /// 进度条已缓冲轨道。
  final Color trackBuffered;

  /// 进度条已播放轨道（跟随主题强调色）。
  final Color trackActive;

  /// 强调色，来自 `ColorScheme.primary`。
  final Color accent;

  /// 强调色上的前景色，来自 `ColorScheme.onPrimary`。
  final Color onAccent;

  /// 选择态容器色，来自 `ColorScheme.secondaryContainer`。
  final Color accentContainer;

  /// 选择态容器上的前景色。
  final Color onAccentContainer;

  factory PlayerTokens.of(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isLight = scheme.brightness == Brightness.light;
    // 画面层：中性，只调透明度。
    final Color mediaScrim = isLight
        ? const Color(0xD9000000)
        : const Color(0xCC000000);
    // 面板层：深色用中性半透明黑；浅色跟随主题表面色。
    final Color panel = isLight
        ? scheme.surface.withValues(alpha: 0.94)
        : const Color(0x66000000);
    final Color panelStrong = isLight
        ? scheme.surfaceContainerHigh.withValues(alpha: 0.97)
        : const Color(0xCC000000);
    return PlayerTokens(
      isLight: isLight,
      canvas: const Color(0xFF000000),
      pageSurface: isLight ? scheme.surface : const Color(0xFF000000),
      scrimTop: mediaScrim,
      panelSurface: panel,
      panelSurfaceStrong: panelStrong,
      panelBorder: isLight
          ? scheme.outlineVariant.withValues(alpha: 0.6)
          : const Color(0x1FFFFFFF),
      overlayScrim: mediaScrim,
      onMedia: const Color(0xFFFFFFFF),
      onMediaMuted: const Color(0xCCFFFFFF),
      onPanel: isLight ? scheme.onSurface : const Color(0xFFFFFFFF),
      onPanelMuted: isLight ? scheme.onSurfaceVariant : const Color(0xCCFFFFFF),
      track: isLight ? const Color(0x33000000) : const Color(0x3DFFFFFF),
      trackBuffered: isLight ? const Color(0x66000000) : const Color(0x8AFFFFFF),
      trackActive: scheme.primary,
      accent: scheme.primary,
      onAccent: scheme.onPrimary,
      accentContainer: scheme.secondaryContainer,
      onAccentContainer: scheme.onSecondaryContainer,
    );
  }
}

/// 播放器动效 Token（UI-2C-3 引入，取值与 UI-1 定稿保持一致）。
///
/// 只做时长与曲线，**不做视觉效果本身**：控制层显隐用它、状态层淡入也用它，
/// 这样四态后续迁移时不用再各自写一套 magic number。
@immutable
class PlayerMotion {
  const PlayerMotion._();

  /// 控制层出现：略慢、带轻微弹性（expressive 的感觉来自曲线，不是放大）。
  static const Duration enter = Duration(milliseconds: 220);

  /// 控制层消失：比出现快，避免挡住画面。
  static const Duration exit = Duration(milliseconds: 160);

  /// 状态层（缓冲、错误、结束）淡入。
  static const Duration status = Duration(milliseconds: 180);

  /// 出现用的曲线。
  static const Curve curveEnter = Curves.easeOutCubic;

  /// 消失用的曲线。
  static const Curve curveExit = Curves.easeInCubic;

  /// 控制层上滑/下移距离，配合透明度一起动。
  static const double slide = 14;
}
