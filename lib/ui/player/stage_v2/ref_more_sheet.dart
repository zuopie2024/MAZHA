import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';

/// 「更多设置」面板的内容（P5-3-1 起只提供内容，不再自画表面）。
///
/// 表面、抓手、圆角、关闭键、弹簧与触觉由 [PlayerPanelScaffold] /
/// `showPlayerPanel` 统一提供——这一层之前自己画了一整套（`_SheetBody` 的
/// 单边圆角 + 44×44 关闭键 + `showModalBottomSheet` 的 Material 转场），
/// 与选集面板是两套弹层几何，已在 P5-3-0 审计里记为 G1。
///
/// 面板本身**不做业务**：每一项都只是把点击原样交给调用方，
/// 真正的能力由播放器既有链路执行（不复制、不模拟）。
enum RefMoreAction {
  episodes,
  quality,
  aspect,
  speed,
  switchLine,
  refreshSession,
  reparse,
  subtitle,
  audio,
  lock,
}

class RefMoreSheet extends StatelessWidget {
  const RefMoreSheet({
    super.key,
    required this.aspectLabel,
    required this.speedLabel,
    required this.qualitySummary,
    required this.locked,
    required this.hasEpisodes,
    required this.hasLines,
    required this.tracksSummary,
    required this.subtitleSummary,
    required this.onAction,
  });

  final String aspectLabel;
  final String speedLabel;

  /// 当前清晰度摘要（真实档位或模式，由舞台按回读结果给出；未知就写未知）。
  final String qualitySummary;
  final bool locked;
  final bool hasEpisodes;
  final bool hasLines;
  final String tracksSummary;
  final String subtitleSummary;
  final ValueChanged<RefMoreAction> onAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PlayerPanelSection('播放'),
        if (hasEpisodes)
          PlayerPanelRow(
            label: '选集',
            icon: const Icon(Icons.grid_view_rounded),
            detail: '打开选集列表',
            onTap: () => onAction(RefMoreAction.episodes),
          ),
        PlayerPanelRow(
          label: '清晰度',
          icon: const Icon(Icons.high_quality_rounded),
          trailing: qualitySummary,
          onTap: () => onAction(RefMoreAction.quality),
        ),
        PlayerPanelRow(
          label: '画面比例',
          icon: const Icon(Icons.aspect_ratio_rounded),
          trailing: aspectLabel,
          onTap: () => onAction(RefMoreAction.aspect),
        ),
        PlayerPanelRow(
          label: '播放速度',
          icon: const Icon(Icons.speed_rounded),
          trailing: speedLabel,
          onTap: () => onAction(RefMoreAction.speed),
        ),
        const PlayerPanelSection('声音与字幕'),
        PlayerPanelRow(
          label: '字幕',
          icon: const Icon(Icons.subtitles_outlined),
          trailing: subtitleSummary,
          onTap: () => onAction(RefMoreAction.subtitle),
        ),
        PlayerPanelRow(
          label: '音轨',
          icon: const Icon(Icons.graphic_eq_rounded),
          trailing: tracksSummary,
          onTap: () => onAction(RefMoreAction.audio),
        ),
        const PlayerPanelSection('线路与连接'),
        if (hasLines)
          PlayerPanelRow(
            label: '切换线路',
            icon: const Icon(Icons.alt_route_rounded),
            detail: '换一条站源线路',
            onTap: () => onAction(RefMoreAction.switchLine),
          ),
        PlayerPanelRow(
          label: '刷新会话',
          icon: const Icon(Icons.refresh_rounded),
          detail: '重新建立播放会话',
          onTap: () => onAction(RefMoreAction.refreshSession),
        ),
        PlayerPanelRow(
          label: '重新解析',
          icon: const Icon(Icons.autorenew_rounded),
          detail: '重新取一次播放地址',
          onTap: () => onAction(RefMoreAction.reparse),
        ),
        const SizedBox(height: ExpressiveTokens.space2),
        PlayerPanelRow(
          label: locked ? '解锁' : '锁定屏幕',
          icon: Icon(locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded),
          detail: locked ? '现在已锁定' : '锁定后隐藏其余控制',
          selected: locked,
          hapticLevel: ExpressiveHapticLevel.toggle,
          onTap: () => onAction(RefMoreAction.lock),
        ),
      ],
    );
  }
}
