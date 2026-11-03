import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/route_context.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/cat_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// 播放页：内核 `playerContent(flag, id)` → ExoPlayer。
///
/// 交互（对齐 FlClash 那种「浮层控制条 + 手势」的手感）：
/// - 单击：显隐控制层；**双击：播放/暂停**
/// - 左右拖动：快进/快退（松手才 seek，先出预览）
/// - 左半屏上下滑：亮度（遮罩模拟）；右半屏上下滑：音量
/// - 底部玻璃控制条：播放/暂停、进度、倍速、选集、全屏
/// - 传了 `vod` 时可切线路 / 选集，不用退回详情页
class PlayerView extends ConsumerStatefulWidget {
  PlayerView({
    super.key,
    required this.siteKey,
    required this.flag,
    required this.episodeId,
    required this.title,
    this.vod,
    this.route,
  });

  final String siteKey;
  final String flag;
  final String episodeId;
  final String title;
  final Vod? vod;

  /// S9：这次播放的路由身份（站点/轨道/指纹/线路）。没有就是 null，不做推断。
  final RouteContext? route;

  @override
  ConsumerState<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends ConsumerState<PlayerView> with WidgetsBindingObserver {
  VideoPlayerController? _routeController;
  bool _loggedContext = false;

  /// 当前播放上下文：切线路/选集后仍保留站点与指纹，只换 flag 与 episode。
  RouteContext? get _context =>
      widget.route?.copyWith(flag: _flag, episodeUrl: _episodeId);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _routeController?.pause();
      _routeController?.setVolume(0);
    }
  }

  late String _flag = widget.flag;
  late String _episodeId = widget.episodeId;
  late String _title = widget.title;

  String get _positionKey => '${widget.siteKey}|$_flag|$_episodeId';

  void _switchTo(String flag, Episode episode) {
    Haptics.select();
    setState(() {
      _flag = flag;
      _episodeId = episode.url;
      _title = episode.name;
    });
    final RouteContext? ctx = _context;
    if (ctx != null) {
      debugPrint('ROUTECTX stage=LINE_SWITCH ${ctx.tag}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = (siteKey: widget.siteKey, flag: _flag, id: _episodeId);
    final settings = ref.watch(playbackSettingsProvider);
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: ref
          .watch(playerProvider(query))
          .when(
            loading: () => const Center(child: CommonCircleLoading.page()),
            error: (error, _) => _ErrorLayer(
              message: '$error',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            data: (content) {
              final url = content.url.isNotEmpty
                  ? content.url
                  : content.playUrl;
              if (!_loggedContext) {
                _loggedContext = true;
                final RouteContext? ctx = _context;
                if (ctx != null) {
                  debugPrint(
                    'ROUTECTX stage=PLAY ${ctx.tag} '
                    'url.len=${url.length} parse=${content.parse}',
                  );
                } else {
                  debugPrint('ROUTECTX stage=PLAY missing site=${widget.siteKey}');
                }
              }
              if (url.isEmpty) {
                return _ErrorLayer(
                  message: content.jx.isEmpty
                      ? '这条线路没有直链，换一条线路再试'
                      : '该源要求解析器：${content.jx}',
                  onBack: () => Navigator.of(context).maybePop(),
                );
              }
              return _VideoStage(
                key: ValueKey('$_flag|$_episodeId'),
                url: url,
                onControllerReady: (c) => _routeController = c,
                headers: content.header,
                title: _title,
                flag: _flag,
                autoPlay: settings.autoPlay,
                initialPosition: ref
                    .read(playbackSettingsProvider.notifier)
                    .positionOf(_positionKey),
                vod: widget.vod,
                onPositionChanged: (position, duration) {
                  ref
                      .read(playbackSettingsProvider.notifier)
                      .savePosition(_positionKey, position);
                  // 观看记录：同一集更新进度，不同集插到最前面
                  final vod = widget.vod;
                  ref
                      .read(watchHistoryProvider.notifier)
                      .upsert(
                        WatchRecord(
                          siteKey: widget.siteKey,
                          vodId: vod?.vodId ?? _episodeId,
                          vodName: vod?.vodName ?? widget.title,
                          vodPic: vod?.vodPic ?? '',
                          flag: _flag,
                          episodeName: _title,
                          episodeUrl: _episodeId,
                          positionMs: position,
                          durationMs: duration,
                          updatedAt: DateTime.now().millisecondsSinceEpoch,
                          routeTrack: widget.route?.track ?? '',
                          routeFingerprint: widget.route?.fingerprint ?? '',
                        ),
                      );
                },
                onSwitchEpisode: _switchTo,
                onBack: () => Navigator.of(context).maybePop(),
              );
            },
          ),
    );
  }
}

class _ErrorLayer extends StatelessWidget {
  const _ErrorLayer({required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: const Color(0xFFFFFFFF)),
            ),
          ),
        ),
        PositionedDirectional(
          top: 0,
          start: 0,
          child: SafeArea(
            child: IconButton(
              onPressed: onBack,
              icon: const GlyphIcon(
                AppGlyphs.arrowBack,
                color: Color(0xFFFFFFFF),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoStage extends StatefulWidget {
  const _VideoStage({
    super.key,
    required this.url,
    required this.headers,
    required this.title,
    required this.flag,
    required this.autoPlay,
    required this.initialPosition,
    required this.vod,
    required this.onPositionChanged,
    required this.onSwitchEpisode,
    this.onControllerReady,
    required this.onBack,
  });

  final String url;
  final Map<String, String> headers;
  final String title;
  final String flag;
  final bool autoPlay;
  final int initialPosition;
  final Vod? vod;
  final void Function(int positionMs, int durationMs) onPositionChanged;
  final void Function(String flag, Episode episode) onSwitchEpisode;
  final ValueChanged<VideoPlayerController>? onControllerReady;
  final VoidCallback onBack;

  @override
  State<_VideoStage> createState() => _VideoStageState();
}

class _VideoStageState extends State<_VideoStage> with WidgetsBindingObserver {
  bool _locked = false;
  bool _boosting = false;
  double _speedBeforeBoost = 1;
  bool _wasPlayingBeforeBackground = false;
  double? _aspectRatio;
  int _aspectIndex = 0;

  static const List<String> _aspectLabels = <String>[
    '自适应',
    '16:9',
    '4:3',
    '充满',
  ];

  double get _bufferFraction {
    final buffered = _controller.value.buffered;
    if (buffered.isEmpty) {
      return 0;
    }
    final total = _controller.value.duration.inMilliseconds;
    if (total <= 0) {
      return 0;
    }
    final end = buffered.last.end.inMilliseconds;
    return (end / total).clamp(0.0, 1.0);
  }

  void _setAspect(int index) {
    Haptics.select();
    setState(() {
      _aspectIndex = index;
      _aspectRatio = switch (index) {
        1 => 16 / 9,
        2 => 4 / 3,
        _ => null,
      };
    });
  }

  void _setSpeed(double speed) {
    Haptics.select();
    setState(() => _speed = speed);
    _controller.setPlaybackSpeed(speed);
    _scheduleHide();
  }

  void _startBoost() {
    if (!_ready) {
      return;
    }
    _speedBeforeBoost = _controller.value.playbackSpeed;
    _controller.setPlaybackSpeed(2);
    Haptics.select();
    setState(() {
      _boosting = true;
      _showControls = true;
    });
  }

  void _stopBoost() {
    if (!_boosting) {
      return;
    }
    _controller.setPlaybackSpeed(_speedBeforeBoost);
    setState(() => _boosting = false);
    _scheduleHide();
  }
  void _cycleAspect() {
    Haptics.select();
    setState(() {
      _aspectIndex = (_aspectIndex + 1) % _aspectLabels.length;
      _aspectRatio = switch (_aspectIndex) {
        1 => 16 / 9,
        2 => 4 / 3,
        _ => null,
      };
    });
  }
  late final VideoPlayerController _controller;
  bool _ready = false;
  bool _showControls = true;
  bool _fullscreen = false;
  double _speed = 1;
  double _brightness = 1; // 1 = 正常，0.2 = 最暗（遮罩）
  double _volume = 1;
  int _lastSaved = 0;
  Duration? _seekPreview;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enterLandscape();
    _controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      httpHeaders: widget.headers,
    );
    // 起播前也留痕：init 迟迟不返回时，用它能区分「一直在等首包」还是「已经 ready 但画面卡」。
    final startedAt = DateTime.now();
    _wait = Timer.periodic(const Duration(seconds: 3), (t) {
      if (!mounted || _ready) {
        t.cancel();
        return;
      }
      debugPrint('PLAYER wait t=${DateTime.now().difference(startedAt).inSeconds}s');
    });
    _controller
        .initialize()
        .then((_) {
          _wait?.cancel();
          final v = _controller.value;
          debugPrint('PLAYER init ok dur=${v.duration} size=${v.size} '
              'aspect=${v.aspectRatio}');
          _logState('after-init');
          _startDiag();
          if (!mounted) {
            return;
          }
          setState(() => _ready = true);
          if (widget.initialPosition > 0) {
            _controller.seekTo(Duration(milliseconds: widget.initialPosition));
          }
          if (widget.autoPlay) {
            _controller.play();
          }
          _scheduleHide();
        })
        .onError((Object e, StackTrace s) {
          final v = _controller.value;
          debugPrint('PLAYER init failed: $e');
          debugPrint('PLAYER init detail err=${v.errorDescription} '
              'buffering=${v.isBuffering} init=${v.isInitialized}');
          if (mounted) {
            setState(() => _ready = false);
          }
        });
    _controller.addListener(_onTick);
  }

  /// 播放器状态诊断：只打日志，不影响播放。
  Timer? _diag;
  Timer? _wait;
  int _diagTicks = 0;

  void _logState(String tag) {
    final v = _controller.value;
    final bufferedEnd = v.buffered.isEmpty ? Duration.zero : v.buffered.last.end;
    final uri = Uri.tryParse(widget.url);
    debugPrint('PLAYER state[$tag] pos=${v.position.inMilliseconds} '
        'buf=${bufferedEnd.inMilliseconds} dur=${v.duration.inMilliseconds} '
        'init=${v.isInitialized} playing=${v.isPlaying} '
        'buffering=${v.isBuffering} err=${v.errorDescription} '
        'size=${v.size.width}x${v.size.height} '
        'host=${uri?.host} qlen=${uri?.query.length ?? 0}');
  }

  void _startDiag() {
    _diag?.cancel();
    _diag = Timer.periodic(const Duration(seconds: 2), (t) {
      if (!mounted || _diagTicks >= 15) {
        t.cancel();
        return;
      }
      _diagTicks++;
      _logState('t${_diagTicks * 2}s');
    });
  }

  void _onTick() {
    if (!mounted) {
      return;
    }
    setState(() {});
    final position = _controller.value.position.inMilliseconds;
    if (position - _lastSaved >= 5000) {
      _lastSaved = position;
      widget.onPositionChanged(position, _controller.value.duration.inMilliseconds);
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_showControls) {
      return;
    }
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _showControls = false;
          _seekPreview = null;
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台必须真正停播：pause() 之外还要把音量归零，
    // 否则部分 ExoPlayer 后端在 onPause 后仍继续喂音频帧（没画面只有声音）。
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _wasPlayingBeforeBackground = _controller.value.isPlaying;
        _controller.pause();
        _controller.setVolume(0);
      case AppLifecycleState.resumed:
        _controller.setVolume(_volume);
        if (_wasPlayingBeforeBackground) {
          _controller.play();
          _wasPlayingBeforeBackground = false;
        }
    }
  }

  Future<void> _enterLandscape() async {
    await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void deactivate() {
    // 退出播放页会先走 deactivate，再走 dispose。这里就把声音掐掉，
    // 避免「页面已经退回详情、声音还在播」的幽灵播放。
    _hideTimer?.cancel();
    _controller
      ..pause()
      ..setVolume(0);
    super.deactivate();
  }

  void dispose() {
    _hideTimer?.cancel();
    _diag?.cancel();
    _wait?.cancel();
    _controller
      ..pause()
      ..setVolume(0);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    widget.onPositionChanged(
      _controller.value.position.inMilliseconds,
      _controller.value.duration.inMilliseconds,
    );
    _controller
      ..removeListener(_onTick)
      ..dispose();
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  Future<void> _toggleFullscreen() async {
    Haptics.tap();
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    if (next) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _togglePlay() async {
    Haptics.tap();
    if (_controller.value.isPlaying) {
      await _controller.pause();
    } else {
      await _controller.play();
    }
    setState(() {});
    _scheduleHide();
  }

  void _cycleSpeed() {
    Haptics.select();
    const speeds = [1.0, 1.25, 1.5, 2.0, 0.75];
    final index = speeds.indexOf(_speed);
    _speed = speeds[(index + 1) % speeds.length];
    _controller.setPlaybackSpeed(_speed);
    setState(() {});
  }

  Future<void> _openEpisodes() async {
    final vod = widget.vod;
    if (vod == null) {
      return;
    }
    Haptics.tap();
    final result = await showModalBottomSheet<(String, Episode)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EpisodeSheet(
        vod: vod,
        currentFlag: widget.flag,
        currentEpisodeUrl: null,
      ),
    );
    if (result != null) {
      widget.onSwitchEpisode(result.$1, result.$2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = LiquidGlassScope.of(context);
    final position = _seekPreview ?? _controller.value.position;
    final duration = _controller.value.duration;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_locked) {
          setState(() => _showControls = !_showControls);
          return;
        }
        setState(() => _showControls = !_showControls);
        _scheduleHide();
      },
      onLongPressStart: (_) => _startBoost(),
      onLongPressEnd: (_) => _stopBoost(),
      onLongPressCancel: _stopBoost,
      onDoubleTap: _togglePlay,
      onHorizontalDragUpdate: (details) {
        if (!_ready) {
          return;
        }
        final delta = details.primaryDelta ?? 0;
        final base = _seekPreview ?? _controller.value.position;
        final next = base + Duration(milliseconds: (delta * 400).round());
        final clamped = next < Duration.zero
            ? Duration.zero
            : (next > duration ? duration : next);
        setState(() {
          _seekPreview = clamped;
          _showControls = true;
        });
      },
      onHorizontalDragEnd: (_) {
        final target = _seekPreview;
        if (target != null) {
          Haptics.tap();
          _controller.seekTo(target);
        }
        setState(() => _seekPreview = null);
        _scheduleHide();
      },
      onVerticalDragUpdate: (details) {
        final dy = -(details.primaryDelta ?? 0);
        final isLeft = (details.localPosition.dx <
            MediaQuery.sizeOf(context).width / 2);
        setState(() {
          if (isLeft) {
            _brightness = (_brightness + dy / 300).clamp(0.2, 1.0);
          } else {
            _volume = (_volume + dy / 300).clamp(0.0, 1.0);
            _controller.setVolume(_volume);
          }
          _showControls = true;
        });
      },
      onVerticalDragEnd: (_) => _scheduleHide(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 画面
          Center(
            child: _ready
                ? AspectRatio(
                    aspectRatio: _aspectRatio ?? _controller.value.aspectRatio,
                    child: VideoPlayer(_controller),
                  )
                : const CommonCircleLoading.page(),
          ),
          // 亮度遮罩
          IgnorePointer(
            child: ColoredBox(
              color: Color.fromRGBO(0, 0, 0, 1 - _brightness),
            ),
          ),
          // 顶端
          if (_showControls)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xCC000000), Color(0x00000000)],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () {
                          Haptics.tap();
                          widget.onBack();
                        },
                        icon: const GlyphIcon(
                          AppGlyphs.arrowBack,
                          color: Color(0xFFFFFFFF),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.callout
                                  .of(context, emphasized: true)
                                  .copyWith(color: const Color(0xFFFFFFFF)),
                            ),
                            Text(
                              '线路：${widget.flag}',
                              style: AppTextStyle.caption2.of(context).copyWith(
                                color: const Color(0xCCFFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 比例（M3 菜单，FongMi 播放页同位置）
                      MenuAnchor(
                        builder: (context, controller, child) => IconButton(
                          onPressed: () {
                            Haptics.tap();
                            controller.isOpen
                                ? controller.close()
                                : controller.open();
                          },
                          icon: Center(
                            child: Text(
                              _aspectLabels[_aspectIndex],
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFFFFFFF),
                              ),
                            ),
                          ),
                        ),
                        menuChildren: <Widget>[
                          for (var i = 0; i < _aspectLabels.length; i++)
                            MenuItemButton(
                              leadingIcon: Icon(
                                i == _aspectIndex
                                    ? Icons.check_circle_rounded
                                    : Icons.circle_outlined,
                                size: 18,
                              ),
                              onPressed: () => _setAspect(i),
                              child: Text(_aspectLabels[i]),
                            ),
                        ],
                      ),
                      // 锁定（FongMi 播放页右上角那枚锁）
                      IconButton(
                        onPressed: () {
                          Haptics.select();
                          setState(() => _locked = !_locked);
                          if (!_locked) {
                            _scheduleHide();
                          }
                        },
                        icon: Icon(
                          _locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                          color: const Color(0xFFFFFFFF),
                        ),
                      ),
                      if (widget.vod != null)
                        IconButton(
                          onPressed: _openEpisodes,
                          icon: const GlyphIcon(
                            CatGlyphs.episodes,
                            color: Color(0xFFFFFFFF),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          // 拖动预览
          if (_seekPreview != null)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: ShapeDecoration(
                  color: const Color(0xCC000000),
                  shape: AppShape.all(14),
                ),
                child: Text(
                  '${_format(_seekPreview!)} / ${_format(duration)}',
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: const Color(0xFFFFFFFF)),
                ),
              ),
            ),
          // 底部控制条
          if (_showControls && _ready)
            PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 12,
              child: Builder(
                builder: (context) {
                  final bar = Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _M3ProgressBar(
                          position: position,
                          duration: duration,
                          buffer: _bufferFraction,
                          onSeek: (value) {
                            Haptics.tap();
                            _controller.seekTo(value);
                            setState(() {});
                          },
                        ),
                        Row(
                          children: [
                            IconButton.filledTonal(
                              onPressed: _togglePlay,
                              icon: GlyphIcon(
                                _controller.value.isPlaying
                                    ? CatGlyphs.pause
                                    : CatGlyphs.play,
                                color: const Color(0xFFFFFFFF),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '${_format(position)} / ${_format(duration)}',
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: const Color(0xFFFFFFFF)),
                            ),
                            const Spacer(),
                            // 倍速（M3 菜单，FongMi 的 1.0x 位）
                            MenuAnchor(
                              builder: (context, controller, child) => TextButton(
                                onPressed: () {
                                  Haptics.tap();
                                  controller.isOpen
                                      ? controller.close()
                                      : controller.open();
                                },
                                child: Text(
                                  '${_speed == _speed.roundToDouble() ? _speed.toInt() : _speed}x',
                                  style: AppTextStyle.caption1.of(
                                    context,
                                    emphasized: true,
                                  ),
                                ),
                              ),
                              menuChildren: <Widget>[
                                for (final speed in const <double>[
                                  0.5,
                                  0.75,
                                  1,
                                  1.25,
                                  1.5,
                                  2,
                                  3,
                                ])
                                  MenuItemButton(
                                    leadingIcon: Icon(
                                      speed == _speed
                                          ? Icons.check_circle_rounded
                                          : Icons.circle_outlined,
                                      size: 18,
                                    ),
                                    onPressed: () => _setSpeed(speed),
                                    child: Text('${speed}x'),
                                  ),
                              ],
                            ),
                            IconButton.filledTonal(
                              onPressed: _togglePlay,
                              icon: GlyphIcon(
                                _controller.value.isPlaying
                                    ? CatGlyphs.pause
                                    : CatGlyphs.play,
                                color: const Color(0xFFFFFFFF),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              onPressed: _toggleFullscreen,
                              icon: const GlyphIcon(
                                CatGlyphs.fullscreen,
                                color: Color(0xFFFFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                  return glass
                      ? LiquidGlass(
                          style: LiquidGlassStyle.regular(
                            Theme.of(context).colorScheme,
                          ),
                          borderRadius: AppRadius.all(20),
                          child: bar,
                        )
                      : Container(
                          decoration: ShapeDecoration(
                            color: const Color(0x66000000),
                            shape: AppShape.all(20),
                          ),
                          child: bar,
                        );
                },
              ),
            ),
        ],
      ),
    );
  }

  String _format(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${duration.inHours > 0 ? '${duration.inHours}:' : ''}$minutes:$seconds';
  }
}

/// 玻璃控制条里的自定义进度条（比 Slider 更贴片源风格：细轨道 + 实心圆点）。
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.position,
    required this.duration,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final total = duration.inMilliseconds <= 0 ? 1 : duration.inMilliseconds;
    final ratio = (position.inMilliseconds / total).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        void seekAt(double dx) {
          final value = (dx / constraints.maxWidth).clamp(0.0, 1.0);
          onSeek(Duration(milliseconds: (value * total).round()));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => seekAt(details.localPosition.dx),
          onHorizontalDragUpdate: (details) =>
              seekAt(details.localPosition.dx),
          child: SizedBox(
            height: 24,
            child: Center(
              child: Stack(
                children: [
                  Container(
                    height: 4,
                    decoration: ShapeDecoration(
                      color: const Color(0x55FFFFFF),
                      shape: AppShape.full,
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: ratio,
                    child: Container(
                      height: 4,
                      decoration: ShapeDecoration(
                        color: const Color(0xFFFFFFFF),
                        shape: AppShape.full,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment(-1 + ratio * 2, 0),
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: ShapeDecoration(
                        color: const Color(0xFFFFFFFF),
                        shape: AppShape.full,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 选集 / 换线路底部面板。
class _EpisodeSheet extends StatefulWidget {
  const _EpisodeSheet({
    required this.vod,
    required this.currentFlag,
    this.currentEpisodeUrl,
  });

  final Vod vod;
  final String currentFlag;
  final String? currentEpisodeUrl;

  @override
  State<_EpisodeSheet> createState() => _EpisodeSheetState();
}

class _EpisodeSheetState extends State<_EpisodeSheet> {
  late String _flag = widget.currentFlag;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final groups = widget.vod.episodeGroups;
    final group = groups.firstWhere(
      (item) => item.flag == _flag,
      orElse: () => groups.isEmpty
          ? const EpisodeGroup(flag: '', episodes: [])
          : groups.first,
    );
    return DraggableScrollableSheet(
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, controller) => Material(
        color: SurfaceLevel.page.colorOf(colorScheme),
        borderRadius: AppRadius.top(28),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '选集 · ${widget.vod.vodName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title3.of(context, emphasized: true),
                    ),
                  ),
                  Text(
                    '${group.episodes.length} 集',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (groups.length > 1)
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = groups[index];
                    return ChoiceChip(
                      label: Text(item.flag),
                      selected: item.flag == _flag,
                      showCheckmark: false,
                      onSelected: (_) {
                        Haptics.select();
                        setState(() => _flag = item.flag);
                      },
                    );
                  },
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: GridView.builder(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 96,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2.1,
                ),
                itemCount: group.episodes.length,
                itemBuilder: (context, index) {
                  final episode = group.episodes[index];
                  final selected = episode.url == widget.currentEpisodeUrl;
                  return Material(
                    color: selected
                        ? colorScheme.secondaryContainer
                        : SurfaceLevel.card.colorOf(colorScheme),
                    borderRadius: AppRadius.all(12),
                    child: InkWell(
                      borderRadius: AppRadius.all(12),
                      onTap: () {
                        Haptics.tap();
                        Navigator.of(context).pop((_flag, episode));
                      },
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            episode.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote.of(
                              context,
                              emphasized: selected,
                            ),
                          ),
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
    );
  }
}

/// M3 进度条：Slider 主题 + 缓冲段（secondary track）+ 拖动时拇指放大。
class _M3ProgressBar extends StatefulWidget {
  const _M3ProgressBar({
    required this.position,
    required this.duration,
    required this.buffer,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;
  final double buffer;
  final ValueChanged<Duration> onSeek;

  @override
  State<_M3ProgressBar> createState() => _M3ProgressBarState();
}

class _M3ProgressBarState extends State<_M3ProgressBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final total = widget.duration.inMilliseconds <= 0
        ? 1
        : widget.duration.inMilliseconds;
    final value = _drag ??
        (widget.position.inMilliseconds / total).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: const Color(0xFFFFFFFF),
        inactiveTrackColor: const Color(0x3DFFFFFF),
        secondaryActiveTrackColor: const Color(0x8AFFFFFF),
        thumbColor: const Color(0xFFFFFFFF),
        overlayColor: const Color(0x33FFFFFF),
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: _drag == null ? 5 : 8,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        trackShape: const _BufferedTrackShape(),
        // M3 Expressive：滑块轨道两端圆头
        padding: const EdgeInsets.symmetric(horizontal: 2),
      ),
      child: Slider(
        value: value.toDouble(),
        secondaryTrackValue: widget.buffer.clamp(0.0, 1.0),
        onChangeStart: (v) => setState(() => _drag = v),
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) {
          widget.onSeek(Duration(milliseconds: (v * total).round()));
          setState(() => _drag = null);
        },
        activeColor: scheme.onPrimary,
        inactiveColor: const Color(0x3DFFFFFF),
      ),
    );
  }
}

/// 让 Slider 画出「已加载」与「未加载」两段轨道。
class _BufferedTrackShape extends RoundedRectSliderTrackShape {
  const _BufferedTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = true,
    double additionalActiveTrackHeight = 3,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
  }
}