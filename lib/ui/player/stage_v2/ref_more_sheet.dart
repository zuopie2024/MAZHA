import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';

/// 「更多设置」面板的内容（P5-3-1 起只提供内容，不再自画表面）。
///
/// 表面、抓手、圆角、关闭键、弹簧与触觉由 [PlayerPanelScaffold] /
/// `showPlayerPanel` 统一提供。
///
/// **P5-3-4-α-UI §6 去重后的唯一职责**：只放「播放器表面没有独立入口」的功能。
/// 已有独立入口的一律从这里删掉，避免同一能力两个入口、两份状态：
/// - 画面比例 → 右上角按钮（`RefGlyph.aspect`，面板 `showPlayerAspectPanel`）；
/// - 音轨 → 右下角按钮（`RefGlyph.audio`，面板 `showPlayerAudioPanel`）；
/// - 字幕 → 底栏字幕按钮（面板 `showPlayerSubtitlePanel`）；
/// - 锁定 → 左下角锁按钮（状态与舞台 `_locked` 同一来源）；
/// - 播放/暂停、±10 秒 → 中央三键。
enum RefMoreAction {
  episodes,
  quality,
  speed,
  switchLine,
  refreshSession,
  reparse,
}

class RefMoreSheet extends StatelessWidget {
  const RefMoreSheet({
    super.key,
    required this.speedLabel,
    required this.qualitySummary,
    required this.hasEpisodes,
    required this.hasLines,
    required this.onAction,
  });

  final String speedLabel;

  /// 当前清晰度摘要（真实档位或模式，由舞台按回读结果给出；未知就写未知）。
  final String qualitySummary;
  final bool hasEpisodes;
  final bool hasLines;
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
          label: '播放速度',
          icon: const Icon(Icons.speed_rounded),
          trailing: speedLabel,
          onTap: () => onAction(RefMoreAction.speed),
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
      ],
    );
  }
}
