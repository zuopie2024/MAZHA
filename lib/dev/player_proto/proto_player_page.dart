import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:m3_catvod/dev/player_proto/proto_model.dart';
import 'package:m3_catvod/dev/player_proto/proto_sheets.dart';
import 'package:m3_catvod/dev/player_proto/proto_tokens.dart';
import 'package:m3_catvod/dev/player_proto/proto_widgets.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// Cinema × Expressive 播放器**设计原型**（UI-1）。
///
/// 明确边界：
///  · 不接真实播放器（无 video_player）、不读站点、不碰 RouteContext 真实链路；
///  · 时间轴与状态为模拟值，仅用于评审布局、层级、动效与状态表达；
///  · 只在 `--dart-define=M3_UI_PROTO=true` 下作为独立入口启动。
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
          final ProtoWindow window = ProtoWindow.of(constraints.biggest);
          final bool immersive = window.isLandscape;

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              _stage(window, immersive),
              if (window.usesSideRail && _controls) _sideRail(window),
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _toggleControls,
                  onDoubleTap: () {
                    _playback.toggle();
                    _scheduleHide();
                  },
                  onHorizontalDragUpdate: (d) {
                    final double width = math.max(1, constraints.maxWidth);
                    final Duration delta = Duration(milliseconds: (d.delta.dx / width * 240000).round());
                    final Duration next = (_seekPreview ?? _playback.position) + delta;
                    setState(() => _seekPreview = next);
                  },
                  onHorizontalDragEnd: (_) {
                    if (_seekPreview != null) _playback.seek(_seekPreview!);
                    setState(() => _seekPreview = null);
                    _scheduleHide();
                  },
                ),
              ),
              if (_controls) _topBar(window),
              // 缓冲/初始化/失败/结束时中央只保留状态卡，不与播放按钮叠在一起
              if (_controls &&
                  (_playback.status == ProtoStatus.playing || _playback.status == ProtoStatus.paused))
                _centerControls(window),
              if (_controls) _bottomBar(window),
              if (!_controls) _passiveIndicator(),
              if (_hintVisible) _seekHint(),
              // 矮窗口（折叠外屏横屏）不放大字号控件，评审入口让位给控制层
              if (constraints.biggest.height >= 460) _reviewEntry(window),
              _stateOverlay(window),
            ],
          );
        },
      ),
    );
  }

  // ── 视频舞台 ─────────────────────────────────────────────────────────────
  Widget _stage(ProtoWindow window, bool immersive) {
    final bool dimmed = _controls && _playback.status == ProtoStatus.playing;
    final Widget canvas = ProtoVideoCanvas(title: '${_playback.vod.title} · ${_playback.episodeName}', dimmed: dimmed);

    if (immersive) {
      return Positioned(
        left: 0,
        top: 0,
        right: window.usesSideRail && _controls ? 420 : 0,
        bottom: 0,
        child: AnimatedPadding(
          duration: PlayerTokens.dWindow,
          curve: PlayerTokens.cEnter,
          padding: EdgeInsets.symmetric(horizontal: window.hingeGutter / 2),
          child: canvas,
        ),
      );
    }
    if (window.state == ProtoWindowState.unfoldedPortrait) {
      // 展开竖屏：视频贴顶 + 下方信息区（标题/简介/剧集），不让 16:9 悬在大片留白中间
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(height: window.size.width * 9 / 16, child: canvas),
          Expanded(child: _portraitInfo(window)),
        ],
      );
    }
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: canvas,
      ),
    );
  }

  // ── 展开竖屏：视频下方的信息区 ───────────────────────────────────────────
  Widget _portraitInfo(ProtoWindow window) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(_playback.vod.title, style: AppTextStyle.title1.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
          const SizedBox(height: 6),
          Text(
            '${_playback.episodeName} · ${_playback.line.name} · 共 ${_playback.line.episodes.length} 集',
            style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary),
          ),
          const SizedBox(height: 18),
          Text(
            _playback.vod.content,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.callout.of(context).copyWith(color: PlayerTokens.alpha(PlayerTokens.textPrimary, 0.72), height: 1.55),
          ),
          const SizedBox(height: 22),
          Row(
            children: <Widget>[
              Text('剧集', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
              const SizedBox(width: 10),
              Text(_playback.line.name, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: List<Widget>.generate(_playback.line.episodes.length, (int i) {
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
            }),
          ),
        ],
      ),
    );
  }

  // ── 顶部：返回 / 标题 / 集数 / 线路 / 更多 ───────────────────────────────
  Widget _topBar(ProtoWindow window) {
    return Positioned(
      left: 0,
      right: window.usesSideRail ? 420 : 0,
      top: 0,
      child: AnimatedOpacity(
        opacity: 1,
        duration: PlayerTokens.dControls,
        child: Container(
          padding: EdgeInsets.fromLTRB(window.isLandscape ? 24 : 16, 12, window.isLandscape ? 24 : 12, 28),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[PlayerTokens.scrimTop, Color(0x00000000)],
            ),
          ),
          child: SafeArea(
            bottom: false,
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
                const SizedBox(width: 8),
                _TopIcon(icon: Icons.more_horiz_rounded, onTap: () => _openPanel(window, (context) => const ProtoBoundaryPanel()), tooltip: '更多'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── 中央：快退 10 / 播放暂停 / 快进 10 ──────────────────────────────────
  Widget _centerControls(ProtoWindow window) {
    final bool playing = _playback.status == ProtoStatus.playing;
    // 控件永远落在**视频区域**的中心：展开竖屏贴顶、展开横屏避开侧栏
    final double top = window.state == ProtoWindowState.unfoldedPortrait ? 0 : 0;
    final double height = window.state == ProtoWindowState.unfoldedPortrait
        ? window.size.width * 9 / 16
        : window.size.height;
    return Positioned(
      left: 0,
      top: top,
      right: window.usesSideRail ? 420 : 0,
      height: height,
      child: Center(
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
      ),
    );
  }

  // ── 底部：时间轴 + 四个入口 + 锁定 ───────────────────────────────────────
  Widget _bottomBar(ProtoWindow window) {
    final double horizontal = window.isLandscape ? 24 : 16;
    final double railOffset = window.usesSideRail ? 420 : 0;
    return Positioned(
      left: 0,
      right: railOffset,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(horizontal, 40, horizontal, window.isLandscape ? 14 : 10),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: <Color>[PlayerTokens.scrimBottom, Color(0x00000000)],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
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
              ),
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
      ),
    );
  }

  // ── 快退/快进的一次性反馈（不改变布局，不遮挡画面） ────────────────────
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

  // ── 收起控制层时的轻量状态（不显示大控制条） ──────────────────────────────
  Widget _passiveIndicator() {
    if (_playback.status != ProtoStatus.playing) return const SizedBox.shrink();
    return Positioned(
      left: 20,
      bottom: 18,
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

  // ── 展开横屏：右侧资料栏（视频主区 + 侧栏） ──────────────────────────────
  Widget _sideRail(ProtoWindow window) {
    return Positioned(
      right: 0,
      top: 0,
      bottom: 0,
      width: 420,
      child: Container(
        decoration: const BoxDecoration(
          color: PlayerTokens.titaniumDark,
          border: Border(left: BorderSide(color: PlayerTokens.hairline)),
        ),
        child: SafeArea(
          left: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Row(
                  children: <Widget>[
                    Text('剧集', style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
                    const Spacer(),
                    Text(_playback.line.name, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
                  ],
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: _playback.line.episodes.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: 46,
                  ),
                  itemBuilder: (context, i) {
                    final bool current = i == _playback.episodeIndex;
                    final bool watched = _playback.line.episodes[i].watched;
                    return GestureDetector(
                      onTap: () => _playback.switchEpisode(i),
                      child: AnimatedContainer(
                        duration: PlayerTokens.dEpisode,
                        curve: PlayerTokens.cEnter,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: current
                              ? PlayerTokens.alpha(Theme.of(context).colorScheme.primary, 0.9)
                              : (watched ? PlayerTokens.alpha(PlayerTokens.silver, 0.12) : PlayerTokens.cardFill),
                          borderRadius: AppRadius.all(PlayerTokens.radiusControl),
                          border: Border.all(
                            color: current
                                ? const Color(0x00000000)
                                : (watched ? PlayerTokens.alpha(PlayerTokens.silver, 0.28) : PlayerTokens.hairline),
                          ),
                        ),
                        child: Text(
                          _playback.line.episodes[i].name,
                          style: AppTextStyle.caption1.of(context, emphasized: current).copyWith(
                            color: current ? PlayerTokens.graphite : PlayerTokens.textPrimary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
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

  // ── 设计评审入口（仅原型） ────────────────────────────────────────────────
  Widget _reviewEntry(ProtoWindow window) {
    return Positioned(
      right: window.usesSideRail ? 440 : 16,
      top: 88,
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

/// 原型自带的状态/窗口切换器：用来在真机上逐个截图与讲解。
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
              '当前窗口：${window.state.label} · ${window.size.width.toStringAsFixed(0)}×${window.size.height.toStringAsFixed(0)} · ${window.state.breakpointNote}',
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
              constraints: const BoxConstraints(maxWidth: 132),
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
              constraints: const BoxConstraints(maxWidth: 96),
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
