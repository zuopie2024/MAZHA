part of '../player_view.dart';

/// 播放器功能面板：线路选择 / 更多设置。
///
/// 两条硬规则（UI-2C-6 最终裁定）：
/// 1. 面板只承载**设置与选择**，不复制播放控制层（没有播放键、进度条、全屏）；
/// 2. 没有真实底层能力的功能必须如实标注「未实现 / 未知」，不得伪装成可用。

/// 线路选择面板：真实 [EpisodeGroup.flag]，当前线路高亮。
class PlayerLinesSheet extends StatelessWidget {
  const PlayerLinesSheet({
    super.key,
    required this.groups,
    required this.currentFlag,
  });

  final List<EpisodeGroup> groups;
  final String currentFlag;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    return _SheetShell(
      title: '线路',
      subtitle: '${groups.length} 条线路',
      child: ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (BuildContext context, int index) {
          final EpisodeGroup group = groups[index];
          final bool selected = group.flag == currentFlag;
          return _SheetRow(
            tokens: tokens,
            label: group.flag,
            trailing: '${group.episodes.length} 集',
            selected: selected,
            onTap: () => Navigator.of(context).pop(group.flag),
          );
        },
      ),
    );
  }
}

/// 「更多」面板：画面比例 / 倍速 / 方向锁 / 音轨·字幕·解码·HDR / 能力信息。
///
/// 比例与倍速是真实能力（走 [PlayerAspectMode] 与 `setPlaybackSpeed`）；
/// 方向锁在 UI-2C-6-3 才接系统方向锁，这里**明确标为未实现**；
/// 音轨/字幕/解码/HDR 当前 `video_player` 与内核都不暴露接口，统一标「未知」。
class PlayerMoreSheet extends StatelessWidget {
  const PlayerMoreSheet({
    super.key,
    required this.aspectMode,
    required this.aspectLabels,
    required this.speed,
    required this.host,
    required this.duration,
    required this.mediaAspect,
    required this.buffered,
  });

  final PlayerAspectMode aspectMode;
  final List<String> aspectLabels;
  final double speed;
  final String host;
  final Duration duration;
  final double mediaAspect;
  final double buffered;

  static const List<double> _speeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2, 3];

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    return _SheetShell(
      title: '更多',
      subtitle: '画面与播放设置',
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: <Widget>[
          _SectionLabel(text: '画面比例', tokens: tokens),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (int i = 0; i < kAspectLabels.length; i++)
                _SheetChip(
                  tokens: tokens,
                  label: kAspectLabels[i],
                  selected: PlayerAspectMode.values[i] == aspectMode,
                  onTap: () => Navigator.of(context)
                      .pop<_MoreResult>(_MoreResult.aspect(PlayerAspectMode.values[i])),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _SectionLabel(text: '播放速度', tokens: tokens),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final double value in _speeds)
                _SheetChip(
                  tokens: tokens,
                  label: '${value}x',
                  selected: (value - speed).abs() < 0.001,
                  onTap: () => Navigator.of(context)
                      .pop<_MoreResult>(_MoreResult.speed(value)),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _SectionLabel(text: '播放能力', tokens: tokens),
          const SizedBox(height: 8),
          _CapabilityRow(
            tokens: tokens,
            label: '方向锁',
            value: '未实现',
            note: '系统方向锁在 UI-2C-6-3 接入',
            available: false,
          ),
          _CapabilityRow(
            tokens: tokens,
            label: '音轨',
            value: '未知',
            note: '内核未提供轨道接口',
            available: false,
          ),
          _CapabilityRow(
            tokens: tokens,
            label: '字幕',
            value: '未知',
            note: '内核未提供字幕接口',
            available: false,
          ),
          _CapabilityRow(
            tokens: tokens,
            label: '解码方式',
            value: '未知',
            note: '无硬解 / 软解状态接口',
            available: false,
          ),
          _CapabilityRow(
            tokens: tokens,
            label: 'HDR',
            value: '未知',
            note: '无 HDR 能力接口',
            available: false,
          ),
          const SizedBox(height: 18),
          _SectionLabel(text: '能力信息', tokens: tokens),
          const SizedBox(height: 8),
          _InfoRow(tokens: tokens, label: '片源主机', value: host.isEmpty ? '未知' : host),
          _InfoRow(tokens: tokens, label: '时长', value: _formatDuration(duration)),
          _InfoRow(
            tokens: tokens,
            label: '画面比',
            value: mediaAspect <= 0 ? '未知' : mediaAspect.toStringAsFixed(2),
          ),
          _InfoRow(
            tokens: tokens,
            label: '已缓冲',
            value: '${(buffered.clamp(0, 1) * 100).round()}%',
          ),
        ],
      ),
    );
  }
}

/// 「更多」面板的返回值：只回传用户真正点选的设置。
class _MoreResult {
  const _MoreResult.aspect(this.aspect) : speed = null;
  const _MoreResult.speed(this.speed) : aspect = null;

  final PlayerAspectMode? aspect;
  final double? speed;
}

/// 面板外壳：统一圆角、抓手条、标题，与选集面板同一套视觉。
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    return SafeArea(
      top: false,
      child: Material(
        color: tokens.pageSurface,
        borderRadius: AppRadius.top(PlayerMetrics.radiusPanel),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            PlayerMetrics.gapL,
            10,
            PlayerMetrics.gapL,
            PlayerMetrics.gapL,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: ShapeDecoration(
                    color: tokens.onPanel.withValues(alpha: 0.18),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    title,
                    style: AppTextStyle.title3
                        .of(context, emphasized: true)
                        .copyWith(color: tokens.onPanel),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    subtitle,
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: tokens.onPanelMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text, required this.tokens});

  final String text;
  final PlayerTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyle.caption1
          .of(context, emphasized: true)
          .copyWith(color: tokens.onPanelMuted),
    );
  }
}

/// 可选胶囊（比例 / 倍速）。
class _SheetChip extends StatelessWidget {
  const _SheetChip({
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final PlayerTokens tokens;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: AnimatedContainer(
          duration: PlayerMotion.line,
          curve: PlayerMotion.curveEnter,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected
                ? tokens.accentContainer
                : tokens.onPanel.withValues(alpha: 0.06),
            shape: const StadiumBorder(),
          ),
          child: Text(
            label,
            style: AppTextStyle.caption1
                .of(context, emphasized: selected)
                .copyWith(
                  color: selected ? tokens.onAccentContainer : tokens.onPanel,
                ),
          ),
        ),
      ),
    );
  }
}

/// 单行选择项（线路）。
class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.tokens,
    required this.label,
    required this.trailing,
    required this.selected,
    required this.onTap,
  });

  final PlayerTokens tokens;
  final String label;
  final String trailing;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: ShapeDecoration(
          color: selected
              ? tokens.accentContainer
              : tokens.onPanel.withValues(alpha: 0.06),
          shape: AppShape.all(PlayerMetrics.radiusControl),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 18,
              color: selected ? tokens.onAccentContainer : tokens.onPanelMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.body
                    .of(context, emphasized: selected)
                    .copyWith(
                      color: selected ? tokens.onAccentContainer : tokens.onPanel,
                    ),
              ),
            ),
            Text(
              trailing,
              style: AppTextStyle.caption2.of(context).copyWith(
                color: selected
                    ? tokens.onAccentContainer
                    : tokens.onPanelMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 能力项：只有明确不可用/未知时才用低饱和度；不得用可点样式伪装。
class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({
    required this.tokens,
    required this.label,
    required this.value,
    required this.note,
    required this.available,
  });

  final PlayerTokens tokens;
  final String label;
  final String value;
  final String note;
  final bool available;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: AppTextStyle.caption1.of(context).copyWith(
                color: tokens.onPanel,
              ),
            ),
          ),
          Expanded(
            child: Text(
              note,
              style: AppTextStyle.caption2.of(context).copyWith(
                color: tokens.onPanelMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: tokens.onPanel.withValues(alpha: 0.08),
              shape: const StadiumBorder(),
            ),
            child: Text(
              value,
              style: AppTextStyle.caption2.of(context).copyWith(
                color: tokens.onPanelMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.tokens,
    required this.label,
    required this.value,
  });

  final PlayerTokens tokens;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: AppTextStyle.caption1.of(context).copyWith(
                color: tokens.onPanelMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1.of(context).copyWith(
                color: tokens.onPanel,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
