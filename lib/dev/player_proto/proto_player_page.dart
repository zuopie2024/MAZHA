import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeature;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:m3_catvod/dev/player_proto/proto_model.dart';
import 'package:m3_catvod/dev/player_proto/proto_sheets.dart';
import 'package:m3_catvod/dev/player_proto/proto_tokens.dart';
import 'package:m3_catvod/dev/player_proto/proto_widgets.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// Cinema × Expressive 播放器**设计原型**（UI-1 定稿）。
///
/// 明确边界：
///  · 不接真实播放器（无 video_player）、不读站点、不碰 RouteContext 真实链路；
///  · 时间轴与状态为模拟值，仅用于评审布局、层级、动效与状态表达；
///  · 只在 `--dart-define=M3_UI_PROTO=true` 且非 release 构建下作为独立入口启动；
///  · 「设计评审」入口只在 Debug 构建出现（Profile/Release 由 `kDebugMode` 常量裁剪）。
///
/// 定稿修订（UI-1 final）：
///  · A 折叠竖屏：视频贴顶 + 下方信息区（片名/集数/简介 3 行可展开/线路+选集快捷入口），无相关推荐；
///  · B 折叠横屏：保持原沉浸通栏，不做额外视觉调整；
///  · C 展开竖屏：视频贴顶 + 信息区，简介 3 行可展开，剧集首屏限 2 行可展开，新增沉浸模式；
///  · D 展开横屏：侧栏由 420 固定改为按窗口宽度自适应（<800 无常驻 / 360 / 380 / 400），并避让真实铰链。
class ProtoPlayerPage extends StatefulWidget {
  const ProtoPlayerPage({super.key});

  @override
  State<ProtoPlayerPage> createState() => _ProtoPlayerPageState();
}

class _ProtoPlayerPageState extends State<ProtoPlayerPage> {
  late final ProtoPlayback _playback = ProtoPlayback(vod: protoDemoVod());
  late final Timer _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _playback.tick());

  bool _controls = true;
  Timer? _hideTimer;
  Duration? _seekPreview;
  bool _hintVisible = false;

  /// C 态：隐藏下方信息区，视频占满（沉浸模式）。
  bool _immersive = false;

  /// A/C 态：简介展开。
  bool _synopsisOpen = false;

  /// C 态：剧集网格展开（首屏只放两行）。
  bool _gridOpen = false;

  @override
  void initState() {
    super.initState();
    _playback.addListener(_onPlayback);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _ticker.cancel();
    _playback.removeListener(_onPlayback);
    _playback.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _onPlayback() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_playback.status != ProtoStatus.playing) return; // 暂停/失败/结束不自动隐藏
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  void _flashHint() {
    setState(() => _hintVisible = true);
    Future<void>.delayed(PlayerTokens.dSpeed, () {
      if (mounted) setState(() => _hintVisible = false);
    });
  }

  Future<void> _openPanel(ProtoWindow window, WidgetBuilder builder) async {
    _hideTimer?.cancel();
    await showProtoPanel<void>(context: context, window: window, builder: builder);
    if (!mounted) return;
    setState(() => _controls = true);
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PlayerTokens.graphite,
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 真实铰链：`displayFeatures` 里竖直带状的那条（Fold6 内屏展开时存在）
          final List<Rect> folds = <Rect>[
            for (final DisplayFeature f in MediaQuery.displayFeaturesOf(context)) f.bounds,
          ];
          final ProtoWindow window = ProtoWindow.of(constraints.biggest, folds: folds);

          return window.isLandscape ? _landscape(window) : _portrait(window);
        },
      ),
    );
  }

  // ── 横屏：B（通栏）/ D（视频 + 自适应侧栏） ────────────────────────────────
  Widget _landscape(ProtoWindow window) {
    final Widget video = _videoLayer(window, allowBottomBar: true);
    if (!window.usesSideRail) {
      return Stack(fit: StackFit.expand, children: <Widget>[video, _overlays(window)]);
    }
    final Widget rail = SizedBox(width: window.railWidth, child: _sideRail(window));
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Row(
          children: window.railOnRight
              ? <Widget>[Expanded(child: video), rail]
              : <Widget>[rail, Expanded(child: video)],
        ),
        _overlays(window),
      ],
    );
  }

  // ── 竖屏：A（折叠）/ C（展开，可沉浸） ────────────────────────────────────
  Widget _portrait(ProtoWindow window) {
    final bool unfolded = window.state == ProtoWindowState.unfoldedPortrait;
    final bool showInfo = unfolded ? !_immersive : true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 视频贴顶：折叠竖屏也贴到安全区下方，不再垂直居中
        SafeArea(
          bottom: false,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: <Widget>[_videoLayer(window, allowBottomBar: false), _overlays(window)]),
          ),
        ),
        if (showInfo)
          Expanded(
            child: _infoPanel(window, extended: unfolded),
          ),
        if (showInfo) _portraitBottomBar(window),
      ],
    );
  }

  // ── 视频层：画布 + 顶部条 + 中央键 + 时间轴（横屏）+ 状态 ─────────────────
  Widget _videoLayer(ProtoWindow window, {required bool allowBottomBar}) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          onDoubleTap: () {
            _playback.toggle();
            _scheduleHide();
          },
          onHorizontalDragUpdate: (d) {
            final double width = math.max(1, window.contentWidth);
            final Duration delta = Duration(milliseconds: (d.delta.dx / width * 240000).round());
            setState(() => _seekPreview = (_seekPreview ?? _playback.position) + delta);
          },
          onHorizontalDragEnd: (_) {
            if (_seekPreview != null) _playback.seek(_seekPreview!);
            setState(() => _seekPreview = null);
            _scheduleHide();
          },
          child: ProtoVideoCanvas(
            title: '${_playback.vod.title} · ${_playback.episodeName}',
            dimmed: _controls && _playback.status == ProtoStatus.playing,
          ),
        ),
        if (_controls) _topBar(window),
        if (_controls && (_playback.status == ProtoStatus.playing || _playback.status == ProtoStatus.paused))
          _centerControls(window),
        if (_controls && allowBottomBar) _landscapeBottomBar(window),
        if (!_controls) _passiveIndicator(),
        if (_hintVisible) _seekHint(),
        _stateOverlay(window),
      ],
    );
  }

  // ── 页级覆盖层：仅评审入口（Debug）+ 侧栏展开时的遮罩 ─────────────────────
  Widget _overlays(ProtoWindow window) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: true,
        child: Stack(
          children: <Widget>[
            if (kDebugMode && window.size.height >= 460) _reviewEntry(window),
          ],
        ),
      ),
    );
  }

  // ── 顶部：返回 / 标题 / 集数 / 线路 / 更多 / 沉浸 ──────────────────────────
  Widget _topBar(ProtoWindow window) {
    final bool unfoldedPortrait = window.state == ProtoWindowState.unfoldedPortrait;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(window.isLandscape ? 24 : 16, 10, window.isLandscape ? 24 : 12, 26),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[PlayerTokens.scrimTop, Color(0x00000000)],
          ),
        ),
        child: Row(
          children: <Widget>[
            _TopIcon(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: '返回'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    _playback.vod.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_playback.episodeName} · ${_playback.line.name} · 玩偶 · LEGACY',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.alpha(PlayerTokens.textPrimary, 0.72)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _TopChip(
              icon: Icons.swap_horiz_rounded,
              text: _playback.line.name,
              onTap: () => _openPanel(window, (context) => ProtoLinesPanel(playback: _playback)),
            ),
            if (unfoldedPortrait) ...<Widget>[
              const SizedBox(width: 8),
              _TopIcon(
                icon: _immersive ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                onTap: () => setState(() => _immersive = !_immersive),
                tooltip: _immersive ? '退出沉浸' : '沉浸观看',
              ),
            ],
            const SizedBox(width: 8),
            _TopIcon(
              icon: Icons.more_horiz_rounded,
              onTap: () => _openPanel(window, (context) => const ProtoBoundaryPanel()),
              tooltip: '更多',
            ),
          ],
        ),
      ),
    );
  }

  Widget _centerControls(ProtoWindow window) {
    final bool playing = _playback.status == ProtoStatus.playing;
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          ProtoControlButton(
            icon: Icons.replay_10_rounded,
            label: '后退 10 秒',
            size: 48,
            onPressed: () {
              _playback.nudge(-10);
              _flashHint();
              _scheduleHide();
            },
          ),
          const SizedBox(width: 36),
          ProtoControlButton(
            icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            primary: true,
            size: 72,
            onPressed: () {
              _playback.toggle();
              _scheduleHide();
            },
          ),
          const SizedBox(width: 36),
          ProtoControlButton(
            icon: Icons.forward_10_rounded,
            label: '前进 10 秒',
            size: 48,
            onPressed: () {
              _playback.nudge(10);
              _flashHint();
              _scheduleHide();
            },
          ),
        ],
      ),
    );
  }

  // ── 横屏底部：时间轴 + 四入口 + 锁定 ──────────────────────────────────────
  Widget _landscapeBottomBar(ProtoWindow window) {
    final double horizontal = window.isLandscape ? 24 : 16;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(horizontal, 30, horizontal, 14),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: <Color>[PlayerTokens.scrimBottom, Color(0x00000000)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _timelineRow(context),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                _BottomEntry(
                  icon: Icons.swap_horiz_rounded,
                  label: '线路',
                  value: _playback.line.name,
                  onTap: () => _openPanel(window, (context) => ProtoLinesPanel(playback: _playback)),
                ),
                _BottomEntry(
                  icon: Icons.grid_view_rounded,
                  label: '选集',
                  value: _playback.episodeName,
                  onTap: () => _openPanel(window, (context) => ProtoEpisodesPanel(playback: _playback)),
                ),
                _BottomEntry(
                  icon: Icons.speed_rounded,
                  label: '倍速',
                  value: '${_playback.speed}×',
                  onTap: () => _openPanel(window, (context) => ProtoSettingsPanel(playback: _playback)),
                ),
                _BottomEntry(
                  icon: Icons.aspect_ratio_rounded,
                  label: '比例',
                  value: _playback.aspectLabel,
                  onTap: () {
                    _playback.cycleAspect();
                    _flashHint();
                  },
                ),
                const Spacer(),
                _TopIcon(icon: Icons.lock_open_rounded, onTap: _playback.toggleLock, tooltip: '锁定'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── 竖屏底部：只有时间轴 + 倍速/比例/锁定（线路/选集在信息区） ─────────────
  Widget _portraitBottomBar(ProtoWindow window) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      color: PlayerTokens.graphite,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _timelineRow(context),
          const SizedBox(height: 2),
          Row(
            children: <Widget>[
              _BottomEntry(
                icon: Icons.speed_rounded,
                label: '倍速',
                value: '${_playback.speed}×',
                onTap: () => _openPanel(window, (context) => ProtoSettingsPanel(playback: _playback)),
              ),
              _BottomEntry(
                icon: Icons.aspect_ratio_rounded,
                label: '比例',
                value: _playback.aspectLabel,
                onTap: () {
                  _playback.cycleAspect();
                  _flashHint();
                },
              ),
              const Spacer(),
              _TopIcon(icon: Icons.lock_open_rounded, onTap: _playback.toggleLock, tooltip: '锁定'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timelineRow(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          protoFormat(_seekPreview ?? _playback.position),
          style: AppTextStyle.caption1.of(context).copyWith(
            color: PlayerTokens.textPrimary,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ProtoTimeline(
              position: _playback.position,
              buffered: _playback.buffered,
              duration: _playback.duration,
              onSeekPreview: (d) => setState(() => _seekPreview = d),
              onSeekEnd: (d) {
                _playback.seek(d);
                setState(() => _seekPreview = null);
                _scheduleHide();
              },
            ),
          ),
        ),
        Text(
          protoFormat(_playback.duration),
          style: AppTextStyle.caption1.of(context).copyWith(
            color: PlayerTokens.textSecondary,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  // ── 信息区（A 精简 / C 完整） ─────────────────────────────────────────────
  Widget _infoPanel(ProtoWindow window, {required bool extended}) {
    final double pad = extended ? 28 : 16;
    final int total = _playback.line.episodes.length;
    final int shown = _gridOpen ? total : math.min(total, 10); // 首屏 2 行 × 5

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, extended ? 20 : 14, pad, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _playback.vod.title,
            style: (extended ? AppTextStyle.title1 : AppTextStyle.title3)
                .of(context, emphasized: true)
                .copyWith(color: PlayerTokens.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            '${_playback.episodeName} · ${_playback.line.name} · 共 $total 集',
            style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary),
          ),
          SizedBox(height: extended ? 16 : 10),
          // 简介：默认 3 行，可展开
          AnimatedSize(
            duration: PlayerTokens.dControls,
            curve: PlayerTokens.cEnter,
            alignment: Alignment.topLeft,
            child: Text(
              _playback.vod.content,
              maxLines: _synopsisOpen ? null : 3,
              style: AppTextStyle.callout.of(context).copyWith(
                color: PlayerTokens.alpha(PlayerTokens.textPrimary, 0.72),
                height: 1.55,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _synopsisOpen = !_synopsisOpen),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _synopsisOpen ? '收起' : '展开',
                style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          // 快捷入口：线路 / 选集（A、C 都在信息区，拇指可达）
          Row(
            children: <Widget>[
              _QuickEntry(
                icon: Icons.swap_horiz_rounded,
                label: '线路',
                value: _playback.line.name,
                onTap: () => _openPanel(window, (context) => ProtoLinesPanel(playback: _playback)),
              ),
              const SizedBox(width: 10),
              _QuickEntry(
                icon: Icons.grid_view_rounded,
                label: '选集',
                value: _playback.episodeName,
                onTap: () => _openPanel(window, (context) => ProtoEpisodesPanel(playback: _playback)),
              ),
            ],
          ),
          if (extended) ...<Widget>[
            const SizedBox(height: 20),
            Row(
              children: <Widget>[
                Text('剧集', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
                const SizedBox(width: 10),
                Text(_playback.line.name, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
                const Spacer(),
                if (total > 10)
                  GestureDetector(
                    onTap: () => setState(() => _gridOpen = !_gridOpen),
                    child: Text(
                      _gridOpen ? '收起' : '全部 $total 集',
                      style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: List<Widget>.generate(shown, (int i) => _episodeTile(i)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _episodeTile(int i) {
    final bool current = i == _playback.episodeIndex;
    final bool watched = _playback.line.episodes[i].watched;
    return GestureDetector(
      onTap: () => _playback.switchEpisode(i),
      child: Container(
        width: 96,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: current ? PlayerTokens.alpha(Theme.of(context).colorScheme.primary, 0.9) : PlayerTokens.cardFill,
          borderRadius: AppRadius.all(PlayerTokens.radiusControl),
          border: Border.all(color: current ? const Color(0x00000000) : PlayerTokens.hairline),
        ),
        child: Text(
          _playback.line.episodes[i].name,
          style: AppTextStyle.caption1.of(context, emphasized: current).copyWith(
            color: current ? PlayerTokens.graphite : (watched ? PlayerTokens.textSecondary : PlayerTokens.textPrimary),
          ),
        ),
      ),
    );
  }

  // ── 收起控制层时的轻量状态 ───────────────────────────────────────────────
  Widget _passiveIndicator() {
    if (_playback.status != ProtoStatus.playing) return const SizedBox.shrink();
    return Positioned(
      left: 20,
      bottom: 14,
      child: IgnorePointer(
        child: Text(
          '${protoFormat(_playback.position)} / ${protoFormat(_playback.duration)}',
          style: AppTextStyle.caption2.of(context).copyWith(
            color: PlayerTokens.alpha(PlayerTokens.textPrimary, 0.45),
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  Widget _seekHint() {
    return Align(
      alignment: const Alignment(0, -0.45),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: PlayerTokens.alpha(PlayerTokens.titaniumFloat, 0.92),
          borderRadius: AppRadius.all(PlayerTokens.radiusChip),
          border: Border.all(color: PlayerTokens.hairline),
        ),
        child: Text(
          _playback.lastNudge == null
              ? ''
              : '${_playback.lastNudge! > 0 ? '+' : ''}${_playback.lastNudge} 秒',
          style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary),
        ),
      ),
    );
  }

  // ── D：自适应宽度侧栏（宽度由 ProtoWindow 按窗口分档，铰链偏置时自动换边） ──
  Widget _sideRail(ProtoWindow window) {
    return Container(
      decoration: BoxDecoration(
        color: PlayerTokens.titaniumDark,
        border: Border(
          left: window.railOnRight ? const BorderSide(color: PlayerTokens.hairline) : BorderSide.none,
          right: window.railOnRight ? BorderSide.none : const BorderSide(color: PlayerTokens.hairline),
        ),
      ),
      child: SafeArea(
        left: !window.railOnRight,
        right: window.railOnRight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Row(
                children: <Widget>[
                  Text('剧集', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
                  const Spacer(),
                  Flexible(
                    child: Text(
                      _playback.line.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '侧栏 ${window.railWidth.toStringAsFixed(0)}dp · 窗口 ${window.size.width.toStringAsFixed(0)}dp',
                style: AppTextStyle.caption2.of(context).copyWith(color: PlayerTokens.alpha(PlayerTokens.textSecondary, 0.8)),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final int columns = math.max(3, ((window.railWidth - 40) / 82).floor());
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    itemCount: _playback.line.episodes.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      mainAxisExtent: 46,
                    ),
                    itemBuilder: (context, i) => _episodeTile(i),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 状态层 ───────────────────────────────────────────────────────────────
  Widget _stateOverlay(ProtoWindow window) {
    switch (_playback.status) {
      case ProtoStatus.initializing:
        return const Positioned.fill(child: ProtoInitializing());
      case ProtoStatus.buffering:
        return Positioned.fill(
          child: ProtoBufferingPill(
            progress: _playback.bufferProgress,
            onRetry: () => _playback.debugSetStatus(ProtoStatus.buffering),
            onSwitchLine: () => _openPanel(window, (context) => ProtoLinesPanel(playback: _playback)),
          ),
        );
      case ProtoStatus.failed:
        return Positioned.fill(
          child: ProtoErrorCard(
            message: _playback.errorText ?? '未知错误',
            onRetry: () {
              _playback.play();
              _scheduleHide();
            },
            onSwitchLine: () => _openPanel(window, (context) => ProtoLinesPanel(playback: _playback)),
            onBack: () => Navigator.of(context).maybePop(),
          ),
        );
      case ProtoStatus.ended:
        return Positioned.fill(
          child: ProtoEndedCard(
            hasNext: _playback.episodeIndex + 1 < _playback.line.episodes.length,
            onNext: () {
              _playback.switchEpisode(_playback.episodeIndex + 1);
              _scheduleHide();
            },
            onReplay: () {
              _playback.seek(Duration.zero);
              _playback.play();
              _scheduleHide();
            },
          ),
        );
      case ProtoStatus.playing:
      case ProtoStatus.paused:
        return const SizedBox.shrink();
    }
  }

  // ── 设计评审入口：仅 Debug 构建出现（Profile/Release 由常量裁剪） ──────────
  Widget _reviewEntry(ProtoWindow window) {
    // 有常驻侧栏时把入口收进视频区，避免压住侧栏里的剧集格子
    final double railOffset = window.railOnRight ? window.railWidth : 0;
    return Positioned(
      right: 16 + railOffset,
      top: 78,
      child: GestureDetector(
        onTap: () => _openPanel(window, (context) => _ReviewPanel(playback: _playback, window: window)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: PlayerTokens.alpha(PlayerTokens.titaniumFloat, 0.9),
            borderRadius: AppRadius.all(PlayerTokens.radiusChip),
            border: Border.all(color: PlayerTokens.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.tune_rounded, size: 16, color: PlayerTokens.textSecondary),
              const SizedBox(width: 6),
              Text('设计评审', style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 原型自带的状态/窗口切换器：用来在真机上逐个截图与讲解（仅 Debug）。
class _ReviewPanel extends StatelessWidget {
  const _ReviewPanel({required this.playback, required this.window});

  final ProtoPlayback playback;
  final ProtoWindow window;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('设计评审面板', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
            const SizedBox(height: 4),
            Text(
              '当前窗口：${window.state.label} · ${window.size.width.toStringAsFixed(0)}×${window.size.height.toStringAsFixed(0)}'
              ' · 侧栏 ${window.railWidth.toStringAsFixed(0)}dp · 铰链 ${window.hinge == null ? '未检测' : '${window.hinge!.width.toStringAsFixed(0)}dp'}',
              style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ProtoStatus.values.map((ProtoStatus s) {
                final bool current = playback.status == s;
                return GestureDetector(
                  onTap: () => playback.debugSetStatus(s),
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: current ? PlayerTokens.alpha(PlayerTokens.silver, 0.2) : PlayerTokens.cardFill,
                      borderRadius: AppRadius.all(PlayerTokens.radiusChip),
                      border: Border.all(color: current ? PlayerTokens.alpha(PlayerTokens.silver, 0.5) : PlayerTokens.hairline),
                    ),
                    child: Text(
                      s.label,
                      style: AppTextStyle.caption1.of(context).copyWith(
                        color: current ? PlayerTokens.textPrimary : PlayerTokens.textSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              '关闭控制层：单击画面；暂停/失败/结束时不自动隐藏；面板打开期间不自动隐藏。',
              style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopIcon extends StatelessWidget {
  const _TopIcon({required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: PlayerTokens.alpha(PlayerTokens.titaniumFloat, 0.72), shape: BoxShape.circle),
          child: Icon(icon, size: 22, color: PlayerTokens.textPrimary),
        ),
      ),
    );
  }
}

class _TopChip extends StatelessWidget {
  const _TopChip({required this.icon, required this.text, required this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: PlayerTokens.alpha(PlayerTokens.titaniumFloat, 0.72),
          borderRadius: AppRadius.all(PlayerTokens.radiusChip),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 18, color: PlayerTokens.textSecondary),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomEntry extends StatelessWidget {
  const _BottomEntry({required this.icon, required this.label, required this.value, required this.onTap});
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: PlayerTokens.alpha(PlayerTokens.silver, 0.08),
          borderRadius: AppRadius.all(PlayerTokens.radiusControl),
          border: Border.all(color: PlayerTokens.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 18, color: PlayerTokens.textSecondary),
            const SizedBox(width: 7),
            Text(label, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 92),
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 信息区的快捷入口（线路 / 选集）：比控制层胶囊更宽，适合拇指点。
class _QuickEntry extends StatelessWidget {
  const _QuickEntry({required this.icon, required this.label, required this.value, required this.onTap});
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: PlayerTokens.cardFill,
            borderRadius: AppRadius.all(PlayerTokens.radiusControl),
            border: Border.all(color: PlayerTokens.hairline),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: PlayerTokens.textSecondary),
              const SizedBox(width: 10),
              Text(label, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
