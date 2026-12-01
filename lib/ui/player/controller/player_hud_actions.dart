/// 播放器底部操作区的唯一模型（六项，图标胶囊）。
///
/// 顺序是产品规定的固定顺序，不允许调用方重排：
/// **选集 → 刷新播放 → 音轨 → 清晰度 → HDR → 画面比例**。
///
/// 变更依据（生产改造）：
/// - 上一集 / 下一集 / 重新解析已从控制区移除（底层能力仍在 `PlaybackSequencer`
///   与失败态入口里，不在这里重复）；
/// - 选集升为第一项，点它打开唯一的「选集 · 线路」面板；
/// - 界面上只显示图标，`label` 只用于 tooltip 与无障碍语义。
///
/// 能力真相（见 `docs/MAZHA_B2_PLAYER_AUDIT_AND_HDR_DESIGN.md`）：
/// - 选集 / 刷新播放 / 画面比例：有真实调用链；
/// - 音轨 / 清晰度 / HDR：B3 之前**没有**可用的切换或探测接口，因此一律
///   `enabled: false` 并带原因，禁止做成点了只有动画的假按钮。
library;

import 'package:flutter/material.dart';

enum PlayerHudActionId {
  pickEpisode,
  refresh,
  audioTrack,
  quality,
  hdr,
  aspectRatio,
}

/// 一条 HUD 操作项。
class PlayerHudAction {
  const PlayerHudAction({
    required this.id,
    required this.label,
    required this.enabled,
    this.disabledReason,
    this.icon,
  }) : assert(enabled || disabledReason != null, '不可用的操作必须给出原因（禁用态要有原因）');

  final PlayerHudActionId id;

  /// 语义与 tooltip 文案；有真实状态的项把状态拼进文案（如「音轨 · 原声」）。
  /// 界面上不渲染文字，只用图标。
  final String label;

  final bool enabled;

  /// 不可用原因；`enabled == true` 时为 null。
  final String? disabledReason;

  /// 该动作自己的图标；为 null 时由 `PlayerHudBar.iconOf` 按 id 取默认图标。
  /// 「画面比例」用它把当前真实比例画出来（实时随 `PlayerAspectMode` 变化）。
  final IconData? icon;
}

/// B3 之前的统一原因文案。
const String kHudReasonAwaitB3 = '切换能力待 B3';
const String kHudReasonHdrAwaitB3 = 'HDR 检测能力待 B3';

/// 构造六项。必须返回**恰好 6 条**且顺序固定（选集第一）。
List<PlayerHudAction> buildPlayerHudActions({
  required bool canPickEpisode,
  required bool canRefresh,

  /// 音轨切换入口是否真的能打开（P8j）：由播放页按"有没有可读轨道的控制器"决定。
  /// 面板自己会再读一次内核，读不到就显示真实原因，不为它伪造可用状态。
  bool canSwitchAudio = false,
  String? audioLabel,
  String? qualityLabel,
  String aspectLabel = '适应',
}) {
  final String audio = (audioLabel == null || audioLabel.trim().isEmpty)
      ? '音轨'
      : '音轨 · ${audioLabel.trim()}';
  final String quality = (qualityLabel == null || qualityLabel.trim().isEmpty)
      ? '清晰度'
      : '清晰度 · ${qualityLabel.trim()}';

  return <PlayerHudAction>[
    // 选集第一项：打开唯一的「选集 · 线路」面板。
    PlayerHudAction(
      id: PlayerHudActionId.pickEpisode,
      label: '选集',
      enabled: canPickEpisode,
      disabledReason: canPickEpisode ? null : '当前没有可选剧集',
    ),
    PlayerHudAction(
      id: PlayerHudActionId.refresh,
      label: '刷新播放',
      enabled: canRefresh,
      disabledReason: canRefresh ? null : '当前没有可刷新的播放会话',
    ),
    // 音轨：能打开面板就是真入口（面板里读内核真实轨道）；打不开才给禁用原因。
    PlayerHudAction(
      id: PlayerHudActionId.audioTrack,
      label: audio,
      enabled: canSwitchAudio,
      disabledReason: canSwitchAudio ? null : kHudReasonAwaitB3,
    ),
    // 站源画质标签（EpisodeQuality）≠ 播放器视频轨道，不得包装成真实切换。
    PlayerHudAction(
      id: PlayerHudActionId.quality,
      label: quality,
      enabled: false,
      disabledReason: kHudReasonAwaitB3,
    ),
    // 不伪造 HDR：未接入检测前只说明能力待 B3，绝不显示「已启用」。
    const PlayerHudAction(
      id: PlayerHudActionId.hdr,
      label: 'HDR',
      enabled: false,
      disabledReason: kHudReasonHdrAwaitB3,
    ),
    // 「画面比例」是真实的比例切换（不是码率自适应），文案不再用「自适应」。
    PlayerHudAction(
      id: PlayerHudActionId.aspectRatio,
      label: '画面比例 · ${_aspectValueLabel(aspectLabel)}',
      enabled: true,
      // 图标跟着真实比例走：换到 16:9 就显示 16:9，切到充满就显示充满。
      icon: aspectIconForLabel(aspectLabel),
    ),
  ];
}

String _aspectValueLabel(String raw) {
  final String v = raw.trim();
  if (v.isEmpty || v == '自适应') {
    return '适应';
  }
  return v;
}

/// 当前真实比例对应的图标：切换比例后图标立即跟着变（不是固定一个「比例」图标）。
IconData aspectIconForLabel(String raw) {
  final String v = _aspectValueLabel(raw);
  return switch (v) {
    '16:9' => Icons.crop_16_9_rounded,
    '4:3' => Icons.crop_landscape_rounded,
    '充满' => Icons.zoom_out_map_rounded,
    _ => Icons.fit_screen_rounded,
  };
}
