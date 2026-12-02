part of '../player_view.dart';

/// C 态（展开竖屏）：Cinema 竖屏结构 —— 视频贴顶 + 单一控制层 + 信息/剧集区。
///
/// UI-2C-6-1 纠偏要点（相对 UI-2C-4-CONTINUE 的旧结构）：
/// - **只保留一套控制**：时间轴、播放键、比例入口各一处。旧版「视频内迷你时间轴 +
///   中央播放键 + 底部 [PlayerTransportBar]」把同一批功能放了两遍，这里全部收进
///   一层 chrome（顶栏 / 中央 / 底栏），点视频显露、自动隐藏后回到纯净画面；
/// - **不再有独立沉浸开关**：C 态进入即沉浸式观影状态，视频区默认不挂常驻工具条，
///   信息区与真实剧集网格固定在画面下方，不压画面；
/// - **选集入口唯一**：只在顶栏出现一次（打开的是同一张 [player_episodes_sheet]，
///   面板内部只负责浏览与选择，不复制播放控制）；
/// - 所有数据仍来自真实状态：`PlayerSnapshot`（时间/缓冲/播放态）、`PlayerAspectMode`
///   （比例）、`EpisodeGroup`/`flag`（线路与集数）、`EpisodeWatchInfo`（观看状态）。
class PlayerPortraitLayout extends StatelessWidget {
  const PlayerPortraitLayout({
    super.key,
    required this.window,
    required this.video,
    required this.aspectRatio,
    required this.snapshot,
    required this.preview,
    required this.aspectLabel,
    required this.title,
    required this.subtitle,
    required this.synopsis,
    required this.groups,
    required this.flag,
    required this.currentEpisodeId,
    required this.watches,
    required this.controlsVisible,
    required this.locked,
    required this.ready,
    required this.phase,
    required this.errorText,
    required this.onBack,
    required this.onTogglePlay,
    required this.onSeekRelative,
    required this.onPreview,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onCycleAspect,
    required this.onToggleControls,
    required this.onSelectEpisode,
    required this.onFlagSelected,
    required this.onOpenLibrary,
    this.mediaInfo,
    this.tint,
    required this.onOpenMore,
    required this.onToggleFullscreen,
    required this.onToggleLock,
    required this.onReplay,
    required this.hasNext,
    required this.onNext,
    this.hasPrev = false,
    this.onPrev,
    this.onRefreshSession,
    this.onRetry,
    this.onReparse,
    this.onOpenAudioTracks,
    this.isLive = false,
    this.onSwitchLine,
    this.switchLineLabel = '换一条线路',
  });

  /// 直播：底栏不写「剩余」，时间只写「直播 + 已播」。
  final bool isLive;

  final PlayerWindowInfo window;

  /// 已按比例裁好的视频画面（含亮度遮罩），由舞台传入，controller 不变。
  final Widget video;

  /// 真实画面比例（跟随 `PlayerAspectMode`）。
  final double aspectRatio;

  /// 唯一随时间变化的状态源；只有时间轴 / 中央键 / 状态层订阅它。
  final ValueListenable<PlayerSnapshot> snapshot;

  /// 拖动预览位置（上层持有）。
  final Duration? preview;

  final String aspectLabel;
  final String title;

  /// 集名 · 线路 · 观看状态（真实，没有就不写）。
  final String subtitle;

  final String synopsis;
  final List<EpisodeGroup> groups;
  final String flag;
  final String currentEpisodeId;
  final Map<String, EpisodeWatchInfo> watches;

  final bool controlsVisible;

  /// 控制层锁定（不是屏幕方向锁）：锁住后 chrome 只留解锁按钮。
  final bool locked;

  final bool ready;
  final PlayerPhase phase;
  final String errorText;

  final VoidCallback onBack;
  final VoidCallback onTogglePlay;
  final ValueChanged<int> onSeekRelative;
  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onCycleAspect;
  final VoidCallback onToggleControls;
  final void Function(String flag, Episode episode) onSelectEpisode;
  final ValueChanged<String> onFlagSelected;

  /// 唯一的「选集 · 线路」入口（UI-2C-6-R1 §3）。
  final VoidCallback onOpenLibrary;

  /// 视频下方的影视信息区（简介/预览选集/演员/平台/详细信息/猜你喜欢）。
  final Widget? mediaInfo;

  /// 作品海报主色（为空则用中性底色）。
  final Color? tint;

  /// 唯一的「更多」入口（顶栏右上角，UI-2C-6-R1 §4）。
  final VoidCallback onOpenMore;

  /// 明确的全屏入口（与「方向策略」chip 分开：那个只切方向策略，不做全屏）。
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleLock;
  final VoidCallback onReplay;
  final bool hasNext;
  final VoidCallback onNext;

  /// 上一集：与「下一集」同一套按 id 定位的队列（`PlaybackSequencer`）。
  final bool hasPrev;
  final VoidCallback? onPrev;

  /// 刷新播放：只重建播放器会话，影片/集/线路都不变（不是重新解析）。
  final VoidCallback? onRefreshSession;

  /// 失败态入口：重试 / 重新解析；为空时不渲染按钮。
  final VoidCallback? onRetry;
  final VoidCallback? onReparse;

  /// 失败态「换一条线路」：为空时不渲染（与舞台层同一口径）。
  final VoidCallback? onSwitchLine;

  /// 第三个动作的文案：点播「换一条线路」，直播「下一个频道」。
  final String switchLineLabel;

  /// 音轨面板入口（P8j）：为空时 HUD 的「音轨」保持禁用并显示原因。
  final VoidCallback? onOpenAudioTracks;

  /// 六项操作的唯一分发点：只调真实回调，禁用项由 [PlayerHudBar] 挡住，
  /// 这里不为音轨/清晰度/HDR 造任何假反馈。
  void _onHudAction(PlayerHudActionId id) {
    switch (id) {
      case PlayerHudActionId.pickEpisode:
        onOpenLibrary();
      case PlayerHudActionId.refresh:
        onRefreshSession?.call();
      case PlayerHudActionId.aspectRatio:
        onCycleAspect();
      case PlayerHudActionId.audioTrack:
        onOpenAudioTracks?.call();
      case PlayerHudActionId.quality:
      case PlayerHudActionId.hdr:
        break;
    }
  }

  /// 失败/结束时控制层必须还能出来，否则用户被卡在画面里。
  bool get _persistent =>
      phase == PlayerPhase.failed || phase == PlayerPhase.ended;

  bool get _showChrome => controlsVisible || _persistent;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final Size screen = MediaQuery.sizeOf(context);
    final double aspect = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio
        : 16 / 9;

    // 画面高度按真实比例算，但最多占屏高 52%：竖屏里信息区必须还有空间。
    final double videoHeight = (screen.width / aspect).clamp(
      0.0,
      screen.height * 0.52,
    );

    // 动态色只染信息区底色：视频区保持中性黑，不干扰画面。
    final Color pageColor = tint == null
        ? tokens.pageSurface
        : Color.alphaBlend(tint!.withValues(alpha: 0.10), tokens.pageSurface);
    return ColoredBox(
      color: pageColor,
      child: Column(
        children: <Widget>[
          // ① 视频：贴顶、撑满宽度，中性黑画布 + 真实比例画面。
          SizedBox(
            width: double.infinity,
            height: videoHeight,
            child: ColoredBox(
              color: tokens.canvas,
              child: SafeArea(
                bottom: false,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onToggleControls,
                      child: video,
                    ),

                    // 控制层收起后的极简时间提示：真实位置/时长，不抢画面。
                    if (!_showChrome)
                      ValueListenableBuilder<PlayerSnapshot>(
                        valueListenable: snapshot,
                        builder: (BuildContext context, PlayerSnapshot s, _) {
                          if (!s.isInitialized || !s.hasDuration) {
                            return const SizedBox.shrink();
                          }
                          return PositionedDirectional(
                            start: PlayerMetrics.gapL,
                            bottom: PlayerMetrics.gapM,
                            child: IgnorePointer(
                              child: Text(
                                // 收起控制层时的紧凑读数：右侧同样是**剩余时间**。
                                playerTimeLabel(
                                  position: s.position,
                                  duration: s.duration,
                                  isLive: isLive,
                                ),
                                style: AppTextStyle.caption2
                                    .of(context)
                                    .copyWith(
                                      color: tokens.onMediaMuted,
                                      fontFeatures: const <FontFeature>[
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ),
                          );
                        },
                      ),

                    // 顶栏：返回 + 片名/次级信息 + 比例 + 选集 + 控制层锁定
                    PositionedDirectional(
                      top: 0,
                      start: 0,
                      end: 0,
                      child: _ChromeFade(
                        visible: _showChrome,
                        fromTop: true,
                        child: _PortraitTopBar(
                          title: title,
                          subtitle: subtitle,
                          aspectLabel: aspectLabel,
                          episodeCount: _episodeCount,
                          locked: locked,
                          tokens: tokens,
                          onBack: onBack,
                          onCycleAspect: onCycleAspect,
                          onOpenMore: onOpenMore,
                          onToggleFullscreen: onToggleFullscreen,
                          lineLabel: flag,
                          onToggleLock: onToggleLock,
                        ),
                      ),
                    ),

                    // 中央控制：整套播放操作只在这里出现一次
                    if (ready && !locked)
                      Center(
                        child: _ChromeFade(
                          visible: _showChrome && !_persistent,
                          child: ValueListenableBuilder<PlayerSnapshot>(
                            valueListenable: snapshot,
                            builder:
                                (BuildContext context, PlayerSnapshot s, _) =>
                                    PlayerCenterControls(
                                      isPlaying: s.isPlaying,
                                      enabled: s.isInitialized,
                                      onTogglePlay: onTogglePlay,
                                      onSeekRelative: onSeekRelative,
                                    ),
                          ),
                        ),
                      ),

                    // 拖动/相对跳转预览
                    if (preview != null)
                      Align(
                        alignment: const Alignment(0, -0.45),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: ShapeDecoration(
                            color: tokens.panelSurfaceStrong,
                            shape: AppShape.all(12),
                          ),
                          child: Text(
                            playerTimeLabel(
                              position: preview!,
                              duration: snapshot.value.duration,
                              isLive: isLive,
                            ),
                            style: AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: tokens.onPanel),
                          ),
                        ),
                      ),

                    // 底栏：唯一的时间轴 + 倍速 + 全屏（选集/比例只在顶栏）
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      bottom: 0,
                      child: _ChromeFade(
                        visible: _showChrome && !locked,
                        fromTop: false,
                        child: ValueListenableBuilder<PlayerSnapshot>(
                          valueListenable: snapshot,
                          builder:
                              (
                                BuildContext context,
                                PlayerSnapshot s,
                                _,
                              ) => Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  _PortraitBottomBar(
                                    hudActions: buildPlayerHudActions(
                                      canPickEpisode: _episodeCount > 0,
                                      canRefresh: onRefreshSession != null,
                                      canSwitchAudio: onOpenAudioTracks != null,
                                      aspectLabel: aspectLabel,
                                    ),
                                    onHudAction: _onHudAction,
                                    position: s.position,
                                    duration: s.duration,
                                    buffered: s.bufferFraction,
                                    preview: preview,
                                    enabled: s.isInitialized && s.hasDuration,
                                    isLive: isLive,
                                    tokens: tokens,
                                    onPreview: onPreview,
                                    onSeek: onSeek,
                                    onToggleFullscreen: onToggleFullscreen,
                                  ),
                                ],
                              ),
                        ),
                      ),
                    ),

                    // 状态层：缓冲 / 失败 / 结束
                    PlayerStatusOverlay(
                      phase: phase,
                      errorText: errorText,
                      title: title,
                      onReplay: onReplay,
                      onBack: onBack,
                      hasNext: hasNext,
                      onNext: onNext,
                      onRetry: onRetry,
                      onReparse: onReparse,
                      onSwitchLine: onSwitchLine,
                      switchLineLabel: switchLineLabel,
                      isLive: isLive,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ② 信息区：片名 / 副标题 / 简介 + 选集·线路·更多 入口。
          //    UI-2C-6 统一裁定：默认不常驻剧集网格与线路列表，一律走面板主动打开。
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 24, 16),
              children: <Widget>[
                PlayerInfoPanel(
                  title: title,
                  episodeName: subtitle,
                  subtitle: subtitle,
                  synopsis: synopsis,
                  // 线路切换走「线路」面板，信息区不再常驻线路列表。
                  groups: const <EpisodeGroup>[],
                  currentFlag: flag,
                  onFlagSelected: onFlagSelected,
                ),
                const SizedBox(height: 14),
                _PortraitEntryRow(
                  tokens: tokens,
                  episodeCount: _episodeCount,
                  onOpenLibrary: onOpenLibrary,
                ),
                if (mediaInfo != null) ...<Widget>[
                  const SizedBox(height: 20),
                  mediaInfo!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  int get _episodeCount {
    for (final EpisodeGroup group in groups) {
      if (group.flag == flag) {
        return group.episodes.length;
      }
    }
    return 0;
  }
}

/// C 态顶栏：返回 + 片名/次级信息 + 比例 + 选集 + 控制层锁定。
///
/// 锁定时只留解锁按钮（与 B 态 [PlayerTopBar] 语义一致），避免锁住后还能误触。
class _PortraitTopBar extends StatelessWidget {
  const _PortraitTopBar({
    required this.title,
    required this.subtitle,
    required this.aspectLabel,
    required this.episodeCount,
    required this.locked,
    required this.tokens,
    required this.onBack,
    required this.onCycleAspect,
    required this.onOpenMore,
    required this.onToggleFullscreen,
    required this.onToggleLock,
    this.lineLabel = '',
  });

  final String title;
  final String subtitle;
  final String aspectLabel;
  final int episodeCount;
  final bool locked;
  final PlayerTokens tokens;
  final VoidCallback onBack;
  final VoidCallback onCycleAspect;
  final VoidCallback onOpenMore;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleLock;

  /// 当前线路名（真实 `EpisodeGroup.flag`），空则不出线路胶囊。
  final String lineLabel;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              tokens.scrimTop,
              tokens.scrimTop.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: Padding(
              padding: const EdgeInsets.only(top: 8, right: 12),
              child: _CinemaIconButton(
                icon: Icons.lock_rounded,
                tokens: tokens,
                tooltip: '解锁',
                onPressed: onToggleLock,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            tokens.scrimTop,
            tokens.scrimTop.withValues(alpha: 0),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 22),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _CinemaIconButton(
                icon: Icons.arrow_back_rounded,
                tokens: tokens,
                tooltip: '返回',
                onPressed: onBack,
              ),
              const SizedBox(width: PlayerMetrics.gapM),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.title3
                            .of(context, emphasized: true)
                            .copyWith(color: tokens.onMedia),
                      ),
                      if (subtitle.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: tokens.onMediaMuted),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // 右上角：更多 + 控制层锁定（全屏已移到右下角，比例在胶囊里）。
              _CinemaIconButton(
                icon: Icons.more_horiz_rounded,
                tokens: tokens,
                tooltip: '更多',
                onPressed: onOpenMore,
              ),
              const SizedBox(width: 4),
              _CinemaIconButton(
                icon: locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                tokens: tokens,
                tooltip: locked ? '解锁' : '锁定',
                onPressed: onToggleLock,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// C 态底栏：唯一的时间轴（左已播 / 右剩余）+ 六项图标胶囊 + 右下全屏。
///
/// 播放/暂停在中央控制区、选集在胶囊第一项——这里刻意不做第二份，
/// 保证「一套进度条、一套播放键、一套选集入口」。
class _PortraitBottomBar extends StatelessWidget {
  const _PortraitBottomBar({
    required this.position,
    required this.duration,
    required this.buffered,
    required this.preview,
    required this.hudActions,
    required this.onHudAction,
    required this.enabled,
    required this.tokens,
    required this.onPreview,
    required this.onSeek,
    required this.onToggleFullscreen,
    this.isLive = false,
  });

  final Duration position;
  final Duration duration;
  final double buffered;
  final Duration? preview;

  /// 六项操作（选集第一）：占用时间轴下方一行，进度条位置与宽度不变。
  final List<PlayerHudAction> hudActions;
  final ValueChanged<PlayerHudActionId> onHudAction;

  /// 时长可用才允许拖动（没有时长说明源还没就绪）。
  final bool enabled;

  /// 直播：不画进度条、不写「剩余」。
  final bool isLive;

  final PlayerTokens tokens;
  final ValueChanged<Duration> onPreview;
  final ValueChanged<Duration> onSeek;

  /// 右下角唯一的全屏入口（原「自动跟随」方向三态已删除）。
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final Duration shown = preview ?? position;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            tokens.scrimBottom,
            tokens.scrimBottom.withValues(alpha: 0),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          PlayerMetrics.gutter,
          26,
          PlayerMetrics.gutter,
          PlayerMetrics.gapM,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  isLive
                      ? playerTimeLabel(
                          position: position,
                          duration: duration,
                          isLive: true,
                        )
                      : _formatDuration(shown),
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: tokens.onMedia,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PlayerTimeline(
                    position: position,
                    duration: duration,
                    buffered: buffered,
                    preview: preview,
                    onPreview: onPreview,
                    onCommit: onSeek,
                    enabled: enabled,
                  ),
                ),
                const SizedBox(width: 12),
                // 右侧显示**剩余时间**（总时长 − 当前/拖动位置），带负号。
                // 直播的 duration 只是 HLS 滑动窗口，剩余会是负数，直接不显示。
                if (!isLive)
                  Text(
                    '-${_formatDuration(duration - shown < Duration.zero ? Duration.zero : duration - shown)}',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(
                          color: tokens.onMediaMuted,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                  ),
              ],
            ),
            const SizedBox(height: PlayerMetrics.gapS),
            Row(
              children: <Widget>[
                // 六项操作：图标胶囊，无文字；选集排第一。
                Expanded(
                  child: PlayerHudBar(
                    dense: true,
                    tokens: tokens,
                    actions: hudActions,
                    onAction: onHudAction,
                  ),
                ),
                const SizedBox(width: 8),
                // 右下角唯一入口：全屏（原「自动跟随」三态已删除）。
                _CinemaIconButton(
                  icon: Icons.fullscreen_rounded,
                  tokens: tokens,
                  tooltip: '全屏',
                  onPressed: onToggleFullscreen,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// C 态信息区的入口行：唯一的「选集 · 线路」（UI-2C-6-R1 §3）。
///
/// 三种姿态共用同一个面板；「更多」只保留在顶栏右上角一处。
class _PortraitEntryRow extends StatelessWidget {
  const _PortraitEntryRow({
    required this.tokens,
    required this.episodeCount,
    required this.onOpenLibrary,
  });

  final PlayerTokens tokens;
  final int episodeCount;
  final VoidCallback onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: PlayerMetrics.gapS,
      runSpacing: PlayerMetrics.gapS,
      children: <Widget>[
        IntrinsicWidth(
          child: _CinemaChip(
            label: episodeCount > 0 ? '选集 · 线路 · $episodeCount' : '选集 · 线路',
            tokens: tokens,
            onPanel: true,
            onPressed: onOpenLibrary,
          ),
        ),
      ],
    );
  }
}
