part of '../player_view.dart';

/// 播放器「更多」面板（UI-2C-6-R1 §4）。
///
/// 三条硬规则：
/// 1. 只承载**设置与能力信息**，不复制播放控制层（没有播放键、进度条、选集）；
/// 2. 没有真实底层能力的功能如实标注「未实现 / 未知」，不做假开关；
/// 3. 紧凑：宽度与高度都设上限，不遮挡过多视频主体。
///
/// 方向控制不在这个面板里——它固定在右下角（见 `_OrientationControl`）。
class PlayerMorePanel extends StatelessWidget {
  const PlayerMorePanel({
    super.key,
    required this.aspectMode,
    required this.speed,
    required this.host,
    required this.duration,
    required this.mediaAspect,
    required this.buffered,
    required this.orientationLabel,
    required this.folded,
    required this.locked,
    required this.tracks,
    required this.volume,
    required this.onVolumeChanged,
    required this.hasPrevious,
    required this.hasNext,
    required this.episodesKnown,
    required this.autoNext,
    required this.loopCurrent,
    this.subtitleCount = 0,
    this.subtitleFontScale = 1,
    this.subtitleDelayMs = 0,
  });

  final PlayerAspectMode aspectMode;
  final double speed;
  final String host;
  final Duration duration;
  final double mediaAspect;
  final double buffered;
  final String orientationLabel;
  final bool folded;
  final bool locked;

  /// 打开面板这一刻从内核读到的真实轨道快照（只用于显示摘要与是否可切换）。
  final PlayerTracks tracks;

  /// 当前音量（0–1），来自播放器真实状态。
  final double volume;

  /// 拖动音量时**立即**生效（不关闭面板），由舞台直接调内核。
  final ValueChanged<double> onVolumeChanged;

  /// 当前线路里是否存在上一集 / 下一集（按真实 episodeId 定位的结果）。
  final bool hasPrevious;
  final bool hasNext;

  /// 是否真的拿到了这一集的选集列表。从记录页直接进播放器时没有列表，
  /// 这时不能谎称「已是第一集 / 最后一集」，只能如实说没有选集列表。
  final bool episodesKnown;

  /// 播放行为状态（Batch 2）：面板上必须如实显示，不能只有开关没有状态。
  final bool autoNext;
  final bool loopCurrent;

  /// 已取到的外挂字幕条数（P8k）：0 表示这次没开或没取到，面板照实说。
  final int subtitleCount;

  /// 当前字幕字号与延迟（P8m）：面板显示真实值，点一下就把增量带回播放页。
  final double subtitleFontScale;
  final int subtitleDelayMs;

  static const List<double> _speeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2, 3];

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final bool landscape = size.width >= size.height;
    final double width = landscape
        ? (size.width * 0.34).clamp(300.0, 380.0)
        : (size.width * 0.92).clamp(280.0, 460.0);

    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SizedBox(
        width: width,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.78),
          child: Material(
            color: tokens.pageSurface,
            borderRadius: AppRadius.all(PlayerMetrics.radiusPanel),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              right: false,
              top: true,
              bottom: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      PlayerMetrics.gapL,
                      PlayerMetrics.gapM,
                      PlayerMetrics.gapS,
                      0,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            playerString(AppStrings.of(context), 'player.p01'),
                            style: AppTextStyle.title3
                                .of(context, emphasized: true)
                                .copyWith(color: tokens.onPanel),
                          ),
                        ),
                        _MoreCloseButton(
                          tokens: tokens,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(
                        PlayerMetrics.gapL,
                        PlayerMetrics.gapS,
                        PlayerMetrics.gapL,
                        PlayerMetrics.gapL,
                      ),
                      children: <Widget>[
                        _SectionLabel(
                          text: playerString(
                            AppStrings.of(context),
                            'player.p03',
                          ),
                          tokens: tokens,
                        ),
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
                        const SizedBox(height: 16),
                        _SectionLabel(
                          text: playerString(
                            AppStrings.of(context),
                            'player.p04',
                          ),
                          tokens: tokens,
                        ),
                        const SizedBox(height: 6),
                        _ActionRow(
                          tokens: tokens,
                          icon: Icons.repeat_one_rounded,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p12',
                          ),
                          value: loopCurrent
                              ? playerString(
                                  AppStrings.of(context),
                                  'player.p13',
                                )
                              : playerString(
                                  AppStrings.of(context),
                                  'player.p14',
                                ),
                          onTap: () => Navigator.of(context)
                              .pop<_MoreResult>(const _MoreResult.toggleLoop()),
                        ),
                        _ActionRow(
                          tokens: tokens,
                          icon: Icons.playlist_play_rounded,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p15',
                          ),
                          value: autoNext
                              ? playerString(
                                  AppStrings.of(context),
                                  'player.p13',
                                )
                              : playerString(
                                  AppStrings.of(context),
                                  'player.p14',
                                ),
                          onTap: () => Navigator.of(context).pop<_MoreResult>(
                            const _MoreResult.toggleAutoNext(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _SectionLabel(
                          text: playerString(
                            AppStrings.of(context),
                            'player.p29',
                          ),
                          tokens: tokens,
                        ),
                        const SizedBox(height: 6),
                        _VolumeRow(
                          tokens: tokens,
                          volume: volume,
                          onChanged: onVolumeChanged,
                        ),
                        const SizedBox(height: 16),
                        _SectionLabel(
                          text: playerString(
                            AppStrings.of(context),
                            'player.p41',
                          ),
                          tokens: tokens,
                        ),
                        const SizedBox(height: 4),
                        // 视频轨（P8l）：与音轨同一套面板，但 HUD 只有一个位置，
                        // 所以入口放在这里；面板自己读内核真实轨道，不猜。
                        _ActionRow(
                          tokens: tokens,
                          icon: Icons.video_settings_rounded,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p69',
                          ),
                          value: tracks.video.isEmpty
                              ? playerString(
                                  AppStrings.of(context),
                                  'player.p59',
                                )
                              : playerStringf(
                                  AppStrings.of(context),
                                  'player.p60',
                                  <String, String>{
                                    'count': '${tracks.video.length}',
                                  },
                                ),
                          onTap: () => Navigator.of(context).pop<_MoreResult>(
                            const _MoreResult.openVideoTracks(),
                          ),
                        ),
                        // 字幕（P8k）：外挂字幕已接入，这里显示真实条数/未开启，
                        // 不再沿用「内核无字幕轨接口 · 未接入」的过期说法。
                        _InfoRow(
                          tokens: tokens,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p34',
                          ),
                          value: subtitleCount > 0
                              ? playerStringf(
                                  AppStrings.of(context),
                                  'player.p77',
                                  <String, String>{'count': '$subtitleCount'},
                                )
                              : playerString(
                                  AppStrings.of(context),
                                  'player.p78',
                                ),
                        ),
                        // 字幕来源（P8n）：自动取不到时可以手动检索并挑一条。
                        // 与上面那行信息分开——这里只负责「换一条字幕」。
                        _ActionRow(
                          tokens: tokens,
                          icon: Icons.subtitles_rounded,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p84',
                          ),
                          value: playerString(
                            AppStrings.of(context),
                            'player.p85',
                          ),
                          onTap: () => Navigator.of(context).pop<_MoreResult>(
                            const _MoreResult.openSubtitlePicker(),
                          ),
                        ),
                        // 字幕字号/延迟（P8m）：在播放页就能调，不必退出去翻设置。
                        // 显示的是当前真实值，点 − / + 只回传增量，累加与钳制在播放页做。
                        _StepperRow(
                          tokens: tokens,
                          icon: Icons.text_fields_rounded,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p79',
                          ),
                          value: '${subtitleFontScale.toStringAsFixed(1)}×',
                          onDecrease: () => Navigator.of(context)
                              .pop<_MoreResult>(
                                const _MoreResult.subtitleFont(-0.1),
                              ),
                          onIncrease: () => Navigator.of(context)
                              .pop<_MoreResult>(
                                const _MoreResult.subtitleFont(0.1),
                              ),
                        ),
                        _StepperRow(
                          tokens: tokens,
                          icon: Icons.sync_rounded,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p80',
                          ),
                          value: subtitleDelayMs == 0
                              ? playerString(
                                  AppStrings.of(context),
                                  'player.p81',
                                )
                              : playerStringf(
                                  AppStrings.of(context),
                                  subtitleDelayMs > 0
                                      ? 'player.p82'
                                      : 'player.p83',
                                  <String, String>{
                                    'seconds': (subtitleDelayMs.abs() / 1000)
                                        .toStringAsFixed(1),
                                  },
                                ),
                          onDecrease: () => Navigator.of(context)
                              .pop<_MoreResult>(
                                const _MoreResult.subtitleDelay(-500),
                              ),
                          onIncrease: () => Navigator.of(context)
                              .pop<_MoreResult>(
                                const _MoreResult.subtitleDelay(500),
                              ),
                        ),
                        _InfoRow(
                          tokens: tokens,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p42',
                          ),
                          value: host.isEmpty
                              ? playerString(
                                  AppStrings.of(context),
                                  'player.p39',
                                )
                              : host,
                        ),
                        _InfoRow(
                          tokens: tokens,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p43',
                          ),
                          value: _formatDuration(duration),
                        ),
                        _InfoRow(
                          tokens: tokens,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p44',
                          ),
                          value: mediaAspect <= 0
                              ? playerString(
                                  AppStrings.of(context),
                                  'player.p39',
                                )
                              : mediaAspect.toStringAsFixed(2),
                        ),
                        _InfoRow(
                          tokens: tokens,
                          label: playerString(
                            AppStrings.of(context),
                            'player.p45',
                          ),
                          value: '${(buffered.clamp(0, 1) * 100).round()}%',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「更多」面板的返回值：只回传用户真正点选的动作。
///
/// 2026-11 收口：上一集/下一集/重新解析/全屏/锁定/画面比例/音轨/清晰度
/// 已分别由底部胶囊或专属按钮承接，面板不再重复，因此这里只留**面板独有**的两类。
class _MoreResult {
  const _MoreResult._({
    this.speed,
    this.toggleLoop = false,
    this.toggleAutoNext = false,
    this.openVideoTracks = false,
    this.openSubtitlePicker = false,
    this.subtitleFontDelta,
    this.subtitleDelayDelta,
  });

  const _MoreResult.speed(double value) : this._(speed: value);

  const _MoreResult.toggleLoop() : this._(toggleLoop: true);

  const _MoreResult.toggleAutoNext() : this._(toggleAutoNext: true);

  /// 视频轨入口（P8l）：HUD 只有音轨一个位置，视频轨从「更多」进。
  const _MoreResult.openVideoTracks() : this._(openVideoTracks: true);

  /// 字幕来源入口（P8n）：打开字幕检索面板，手动挑一条外挂字幕。
  const _MoreResult.openSubtitlePicker() : this._(openSubtitlePicker: true);

  /// 字幕字号/延迟的增量（P8m）：播放页负责累加、钳制、落盘。
  const _MoreResult.subtitleFont(double delta)
    : this._(subtitleFontDelta: delta);

  const _MoreResult.subtitleDelay(int delta)
    : this._(subtitleDelayDelta: delta);

  final double? speed;
  final bool toggleLoop;
  final bool toggleAutoNext;
  final bool openVideoTracks;
  final bool openSubtitlePicker;
  final double? subtitleFontDelta;
  final int? subtitleDelayDelta;
}

class _MoreCloseButton extends StatelessWidget {
  const _MoreCloseButton({required this.tokens, required this.onPressed});

  final PlayerTokens tokens;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playerString(AppStrings.of(context), 'player.p46'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.onPanel.withValues(alpha: 0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.close_rounded, size: 20, color: tokens.onPanel),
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
          ExpressiveHaptics.press();
          onTap();
        },
        child: AnimatedContainer(
          duration: PlayerMotion.line,
          curve: PlayerMotion.curveEnter,
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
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

/// 一行真实动作（全屏 / 锁定控制层）——有真实效果才渲染成可点。
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.tokens,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final PlayerTokens tokens;
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  /// 边界项（第一集没有上一集、最后一集没有下一集）置灰且不可点，
  /// 只用真实可达性决定，不做「点了没反应」的假按钮。

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: true,
      child: InkWell(
        onTap: () {
          ExpressiveHaptics.press();
          onTap();
        },
        borderRadius: AppRadius.all(PlayerMetrics.radiusControl),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          margin: const EdgeInsets.symmetric(vertical: 3),
          decoration: ShapeDecoration(
            color: tokens.onPanel.withValues(alpha: 0.05),
            shape: AppShape.all(PlayerMetrics.radiusControl),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 18,
                color: tokens.onPanel.withValues(alpha: 1.0),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyle.body
                      .of(context)
                      .copyWith(color: tokens.onPanel.withValues(alpha: 1.0)),
                ),
              ),
              Text(
                value,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(
                      color: tokens.onPanelMuted.withValues(alpha: 1.0),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 步进行（P8m）：左侧标签 + 当前真实值，右侧 − / + 各回传一个增量。
///
/// 面板不自己累加、不自己钳制 —— 值属于播放页的字幕设置，这里只负责问一次。
class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.tokens,
    required this.icon,
    required this.label,
    required this.value,
    required this.onDecrease,
    required this.onIncrease,
  });

  final PlayerTokens tokens;
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: ShapeDecoration(
        color: tokens.onPanel.withValues(alpha: 0.05),
        shape: AppShape.all(PlayerMetrics.radiusControl),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: tokens.onPanel.withValues(alpha: 1.0)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: tokens.onPanel.withValues(alpha: 1.0)),
            ),
          ),
          Text(
            value,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: tokens.onPanelMuted.withValues(alpha: 1.0)),
          ),
          const SizedBox(width: 6),
          _StepperButton(
            tokens: tokens,
            icon: Icons.remove_rounded,
            semanticLabel: '$label −',
            onTap: onDecrease,
          ),
          const SizedBox(width: 4),
          _StepperButton(
            tokens: tokens,
            icon: Icons.add_rounded,
            semanticLabel: '$label +',
            onTap: onIncrease,
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.tokens,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final PlayerTokens tokens;
  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkWell(
        onTap: () {
          ExpressiveHaptics.press();
          onTap();
        },
        borderRadius: AppRadius.all(14),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(
            icon,
            size: 18,
            color: tokens.onPanel.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}

/// 能力项：只有明确不可用/未知时才用低饱和度；不得用可点样式伪装。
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
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: tokens.onPanelMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(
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

/// 音量行：拖动**立即**改真实音量（不关闭面板），并提供静音/恢复。
///
/// 边界值按内核口径处理：0 = 静音，1 = 满音量；恢复时回到静音前的值，
/// 若静音前的值本身就是 0（用户先拖到 0 再点静音），恢复到 1，不回到 0。
class _VolumeRow extends StatefulWidget {
  const _VolumeRow({
    required this.tokens,
    required this.volume,
    required this.onChanged,
  });

  final PlayerTokens tokens;
  final double volume;
  final ValueChanged<double> onChanged;

  @override
  State<_VolumeRow> createState() => _VolumeRowState();
}

class _VolumeRowState extends State<_VolumeRow> {
  late double _value = widget.volume.clamp(0.0, 1.0);
  double _restore = 1;

  @override
  void initState() {
    super.initState();
    if (_value > 0) {
      _restore = _value;
    }
  }

  @override
  void didUpdateWidget(covariant _VolumeRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部（手势音量）改了值：跟随，但不要把手势中间态覆盖成旧值。
    if ((widget.volume - oldWidget.volume).abs() > 0.001) {
      _value = widget.volume.clamp(0.0, 1.0);
      if (_value > 0) {
        _restore = _value;
      }
    }
  }

  void _apply(double v) {
    final double next = v.clamp(0.0, 1.0);
    setState(() {
      _value = next;
      if (next > 0) {
        _restore = next;
      }
    });
    widget.onChanged(next);
  }

  void _toggleMute() {
    unawaited(ExpressiveHaptics.press());
    if (_value > 0) {
      _apply(0);
    } else {
      _apply(_restore <= 0 ? 1 : _restore);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = widget.tokens;
    final int percent = (_value * 100).round();
    return Row(
      children: <Widget>[
        IconButton(
          key: const ValueKey<String>('player-volume-mute'),
          onPressed: _toggleMute,
          icon: Icon(
            _value <= 0
                ? Icons.volume_off_rounded
                : (_value < 0.5
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded),
            size: 20,
            color: tokens.onPanel,
          ),
        ),
        Expanded(
          child: Slider(
            key: const ValueKey<String>('player-volume-slider'),
            value: _value,
            divisions: 20,
            onChanged: _apply,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '$percent%',
            textAlign: TextAlign.end,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: tokens.onPanelMuted,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
          ),
        ),
      ],
    );
  }
}
