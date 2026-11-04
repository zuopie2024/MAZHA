import 'package:material_ui/material_ui.dart';

/// 播放器的颜色 Token 映射（UI-2B-1 只建立映射，不替换现有视觉）。
///
/// 设计约束（与 UI-1 Cinema × Expressive 定稿一致）：
/// - 视频画面本身**不做**任何颜色滤镜，亮度只由遮罩承担；
/// - 画面上叠加的控件必须落在**中性深色**的 scrim 上，保证任何片源可读；
/// - 品牌色（`ColorScheme.primary` / `onPrimary`）只用于可交互控件的高亮，
///   不去决定遮罩与文字颜色，避免主题一变就把画面糊掉；
/// - 不自建第二套 `ThemeData`，一切仍从 `Theme.of(context)` 派生。
///
/// 本阶段只让**新增的状态画面**（缓冲/失败/结束）走 Token；
/// 现有 26 处硬编码颜色保持原样，等 UI-2B-2 统一替换。
@immutable
class PlayerTokens {
  const PlayerTokens({
    required this.canvas,
    required this.scrimTop,
    required this.panelSurface,
    required this.overlayScrim,
    required this.onMedia,
    required this.onMediaMuted,
    required this.track,
    required this.trackBuffered,
    required this.accent,
  });

  /// 播放页底色（视频未铺满时的画布，恒定中性黑）。
  final Color canvas;

  /// 顶部控制条渐变起点（向下淡出到透明）。
  final Color scrimTop;

  /// 底部控制条底色（非玻璃模式）。
  final Color panelSurface;

  /// 覆盖整幅画面的状态遮罩（错误/结束）。
  final Color overlayScrim;

  /// 视频上的主文字与图标。
  final Color onMedia;

  /// 视频上的次级文字（线路、时长）。
  final Color onMediaMuted;

  /// 进度条未播放轨道。
  final Color track;

  /// 进度条已缓冲轨道。
  final Color trackBuffered;

  /// 强调色（播放键、当前集高亮等），来自 `ColorScheme.primary`。
  final Color accent;

  /// 从当前主题派生。视频叠加层的文字/轨道保持中性白，
  /// 只有强调色跟随主题（动态取色会体现在这里）。
  factory PlayerTokens.of(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return PlayerTokens(
      canvas: const Color(0xFF000000),
      scrimTop: const Color(0xCC000000),
      panelSurface: const Color(0x66000000),
      overlayScrim: const Color(0xCC000000),
      onMedia: const Color(0xFFFFFFFF),
      onMediaMuted: const Color(0xCCFFFFFF),
      track: const Color(0x3DFFFFFF),
      trackBuffered: const Color(0x8AFFFFFF),
      accent: scheme.primary,
    );
  }
}
