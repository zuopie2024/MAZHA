part of '../player_view.dart';

/// 音轨 / 视频轨选择面板。
///
/// 硬规则（与「更多」面板一致）：
/// 1. 只显示内核**真实返回**的轨道，读不到就显示空状态与原因；
/// 2. 点选走真实切换接口，切换后重新读一次，选中态与内核一致；
/// 3. 切换失败不静默——把真实原因显示在列表下方。
class PlayerTrackSheet extends StatefulWidget {
  const PlayerTrackSheet({
    super.key,
    required this.controller,
    required this.audio,
    required this.sourceLabel,
    this.subtitleSection,
  });

  final VideoPlayerController? controller;

  /// true = 音轨，false = 视频轨。
  final bool audio;

  /// 片源标识（只用于显示，不参与任何判断）。
  final String sourceLabel;

  /// 音轨面板底部追加的字幕区（P8i）：字幕状态 + 手动搜索入口。
  /// 只在音轨页显示——轨道面板是「轨道」的统一入口，不为字幕再占一个 HUD 位。
  final Widget? subtitleSection;

  @override
  State<PlayerTrackSheet> createState() => _PlayerTrackSheetState();
}

class _PlayerTrackSheetState extends State<PlayerTrackSheet> {
  PlayerTracks _tracks = const PlayerTracks();
  bool _loading = true;
  bool _switching = false;
  String _actionError = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final PlayerTracks tracks = await readPlayerTracks(widget.controller, format: playerTrackFormatOf(AppStrings.of(context)));
    if (!mounted) {
      return;
    }
    setState(() {
      _tracks = tracks;
      _loading = false;
    });
    sourceLog(
      'SOURCE_03_B player.tracks kind=${widget.audio ? 'audio' : 'video'} '
      'count=${widget.audio ? tracks.audio.length : tracks.video.length} '
      'supported=${widget.audio ? tracks.audioSupported : tracks.videoSupported} '
      'error=${widget.audio ? tracks.audioError : tracks.videoError}',
    );
  }

  Future<void> _select(PlayerTrackOption option) async {
    if (_switching || option.selected) {
      return;
    }
    setState(() {
      _switching = true;
      _actionError = '';
    });
    unawaited(ExpressiveHaptics.selection());
    final PlayerTracks next = widget.audio
        ? await selectAudioTrackById(widget.controller, option.id, format: playerTrackFormatOf(AppStrings.of(context)))
        : await selectVideoTrackById(widget.controller, option.id, format: playerTrackFormatOf(AppStrings.of(context)));
    if (!mounted) {
      return;
    }
    final String failure = widget.audio ? next.audioError : next.videoError;
    setState(() {
      _tracks = next;
      _switching = false;
      _actionError = failure;
    });
    sourceLog(
      'SOURCE_03_B player.tracks.select kind=${widget.audio ? 'audio' : 'video'} '
      'id.len=${option.id.length} ok=${failure.isEmpty} err=$failure',
    );
  }

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final List<PlayerTrackOption> list = widget.audio ? _tracks.audio : _tracks.video;
    final bool supported = widget.audio ? _tracks.audioSupported : _tracks.videoSupported;
    final String readError = widget.audio ? _tracks.audioError : _tracks.videoError;
    final String title = widget.audio ? playerString(AppStrings.of(context), 'player.p27') : playerString(AppStrings.of(context), 'player.p28');

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          PlayerMetrics.gapL,
          0,
          PlayerMetrics.gapL,
          PlayerMetrics.gapL,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: AppTextStyle.title3
                        .of(context, emphasized: true)
                        .copyWith(color: tokens.onPanel),
                  ),
                ),
                if (widget.sourceLabel.isNotEmpty)
                  Flexible(
                    child: Text(
                      widget.sourceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: tokens.onPanelMuted),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (_loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  playerString(AppStrings.of(context), 'player.p47'),
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted),
                ),
              )
            else if (!supported)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  playerString(AppStrings.of(context), 'player.p48'),
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted),
                ),
              )
            else if (readError.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  playerString(AppStrings.of(context), 'player.p49'),
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted),
                ),
              )
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  widget.audio ? playerString(AppStrings.of(context), 'player.p50') : playerString(AppStrings.of(context), 'player.p51'),
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: list.length,
                  itemBuilder: (BuildContext context, int index) {
                    final PlayerTrackOption option = list[index];
                    return _TrackRow(
                      option: option,
                      tokens: tokens,
                      busy: _switching,
                      onTap: () => unawaited(_select(option)),
                    );
                  },
                ),
              ),
            if (_actionError.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  playerString(AppStrings.of(context), 'player.p52'),
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted),
                ),
              ),
            if (widget.audio && widget.subtitleSection != null) ...<Widget>[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1),
              ),
              widget.subtitleSection!,
            ],
          ],
        ),
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.option,
    required this.tokens,
    required this.busy,
    required this.onTap,
  });

  final PlayerTrackOption option;
  final PlayerTokens tokens;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: busy ? 0.6 : 1,
      child: InkWell(
        key: ValueKey<String>('player-track-${option.id}'),
        borderRadius: AppRadius.all(14),
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(
            children: <Widget>[
              Icon(
                option.selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: option.selected ? tokens.onPanel : tokens.onPanelMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      option.label,
                      style: AppTextStyle.callout
                          .of(context)
                          .copyWith(color: tokens.onPanel),
                    ),
                    if (option.detail.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        option.detail,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: tokens.onPanelMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
