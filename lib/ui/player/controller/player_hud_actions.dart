/// 播放器底部八项操作区的唯一模型（B2-2 第一步：先定契约，再接 UI）。
///
/// 顺序是任务书规定的固定顺序，不允许调用方重排：
/// 刷新播放 → 上一集 → 下一集 → 重新解析 → 音轨 → 清晰度 → HDR → 画面比例。
///
/// 能力真相（见 `docs/MAZHA_B2_PLAYER_AUDIT_AND_HDR_DESIGN.md`）：
/// - 刷新播放 / 上一集 / 下一集 / 重新解析 / 画面比例：有真实调用链；
/// - 音轨 / 清晰度 / HDR：B3 之前**没有**可用的切换或探测接口，因此一律
///   `enabled: false` 并带原因，禁止做成点了只有动画的假按钮。
library;

enum PlayerHudActionId {
  refresh,
  prevEpisode,
  nextEpisode,
  reparse,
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
  }) : assert(
          enabled || disabledReason != null,
          '不可用的操作必须给出原因（B2-2 硬约束：禁用态要有原因）',
        );

  final PlayerHudActionId id;

  /// 用户可见文案；有真实状态的项把状态拼进文案（如「音轨 · 原声」）。
  final String label;

  final bool enabled;

  /// 不可用原因；`enabled == true` 时为 null。
  final String? disabledReason;
}

/// B3 之前的统一原因文案。
const String kHudReasonAwaitB3 = '切换能力待 B3';
const String kHudReasonHdrAwaitB3 = 'HDR 检测能力待 B3';

/// 构造八项。必须返回**恰好 8 条**且顺序固定。
List<PlayerHudAction> buildPlayerHudActions({
  required bool hasPrev,
  required bool hasNext,
  required bool canRefresh,
  required bool canReparse,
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
    PlayerHudAction(
      id: PlayerHudActionId.refresh,
      label: '刷新播放',
      enabled: canRefresh,
      disabledReason: canRefresh ? null : '当前没有可刷新的播放会话',
    ),
    PlayerHudAction(
      id: PlayerHudActionId.prevEpisode,
      label: '上一集',
      enabled: hasPrev,
      disabledReason: hasPrev ? null : '已经是第一集',
    ),
    PlayerHudAction(
      id: PlayerHudActionId.nextEpisode,
      label: '下一集',
      enabled: hasNext,
      disabledReason: hasNext ? null : '已经是最后一集',
    ),
    PlayerHudAction(
      id: PlayerHudActionId.reparse,
      label: '重新解析',
      enabled: canReparse,
      disabledReason: canReparse ? null : '当前地址不支持重新解析',
    ),
    // B3 之前：只展示真实音轨名，切换入口禁用。
    PlayerHudAction(
      id: PlayerHudActionId.audioTrack,
      label: audio,
      enabled: false,
      disabledReason: kHudReasonAwaitB3,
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
    // 「自适应」= 画面比例（aspectLabel），不是码率自适应，文案必须写「画面比例」。
    // 同时把旧的模糊值「自适应」归一成「适应」，避免第八项里又冒出「自适应」。
    PlayerHudAction(
      id: PlayerHudActionId.aspectRatio,
      label: '画面比例 · ${_aspectValueLabel(aspectLabel)}',
      enabled: true,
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
