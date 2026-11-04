part of '../player_view.dart';

/// 播放舞台：拥有 PlayerFacade、控制层状态、手势与生命周期。
///
/// 与重构前的差异**只在内部结构**：
/// - 不再在每次 `_onTick` 里 `setState()`；进度相关的局部用
///   `ValueListenableBuilder` 订阅 `PlayerFacade.snapshot`，只重建底栏；
/// - controller 的创建/监听/释放收敛到 facade，页面只持有 facade。
class PlayerStage extends StatefulWidget {
  const PlayerStage({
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
    required this.onBack,
    this.onFacadeReady,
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
  final VoidCallback onBack;
  final ValueChanged<PlayerFacade>? onFacadeReady;

  @override
  State<PlayerStage> createState() => PlayerStageState();
}

class PlayerStageState extends State<PlayerStage> with WidgetsBindingObserver {
  late final PlayerFacade _facade;

  bool _ready = false;
  bool _showControls = true;
  bool _locked = false;
  bool _boosting = false;
  bool _fullscreen = false;
  double _speedBeforeBoost = 1;
  double _speed = 1;
  double _brightness = 1; // 1 = 正常，0.2 = 最暗（遮罩）
  double _volume = 1;
  bool _wasPlayingBeforeBackground = false;
  double? _aspectRatio;
  double _mediaAspect = 16 / 9;
  int _aspectIndex = 0;
  int _lastSaved = 0;
  Duration? _seekPreview;
  Duration _mediaDuration = Duration.zero;
  Timer? _hideTimer;
  Timer? _diag;
  Timer? _wait;
  int _diagTicks = 0;

  static const List<String> _aspectLabels = <String>['自适应', '16:9', '4:3', '充满'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enterLandscape();
    _facade = VideoPlayerFacade(url: widget.url, headers: widget.headers);
    widget.onFacadeReady?.call(_facade);
    _facade.snapshot.addListener(_onSnapshot);

    // 起播前留痕：init 迟迟不返回时，区分「一直在等首包」还是「已经 ready 但画面卡」。
    final startedAt = DateTime.now();
    _wait = Timer.periodic(const Duration(seconds: 3), (t) {
      if (!mounted || _ready) {
        t.cancel();
        return;
      }
      debugPrint('PLAYER wait t=${DateTime.now().difference(startedAt).inSeconds}s');
    });

    _facade.initialize().then((_) {
      _wait?.cancel();
      final PlayerSnapshot v = _facade.snapshot.value;
      debugPrint('PLAYER init ok dur=${v.duration} size=${v.sizeLabel} aspect=${v.aspectRatio}');
      _logState('after-init');
      _startDiag();
      if (!mounted) {
        return;
      }
      setState(() {
        _ready = true;
        _mediaAspect = v.aspectRatio;
        _mediaDuration = v.duration;
      });
      if (widget.initialPosition > 0) {
        _facade.seekTo(Duration(milliseconds: widget.initialPosition));
      }
      if (widget.autoPlay) {
        _facade.play();
      }
      _scheduleHide();
    }).catchError((Object e, StackTrace s) {
      debugPrint('PLAYER init failed: $e');
      debugPrint('PLAYER init detail $s');
      _wait?.cancel();
      if (mounted) {
        setState(() => _ready = false);
      }
    });
  }

  /// 唯一的「节流保存」入口：读快照，不额外监听 controller。
  void _onSnapshot() {
    if (!mounted) {
      return;
    }
    final PlayerSnapshot s = _facade.snapshot.value;
    _mediaDuration = s.duration;
    final int position = s.position.inMilliseconds;
    if (position - _lastSaved >= 5000) {
      _lastSaved = position;
      widget.onPositionChanged(position, s.duration.inMilliseconds);
    }
  }

  void _logState(String tag) {
    final PlayerSnapshot v = _facade.snapshot.value;
    final uri = Uri.tryParse(widget.url);
    debugPrint(
      'PLAYER state[$tag] pos=${v.position.inMilliseconds} '
      'buf=${v.bufferedPosition.inMilliseconds} dur=${v.duration.inMilliseconds} '
      'init=${v.isInitialized} playing=${v.isPlaying} '
      'buffering=${v.isBuffering} speed=${v.playbackSpeed} vol=${v.volume} '
      'err=${v.errorDescription} '
      'aspect=${v.aspectRatio} '
      'host=${uri?.host} qlen=${uri?.query.length ?? 0}',
    );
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

  Future<void> _enterLandscape() async {
    await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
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
    _facade.setPlaybackSpeed(speed);
    _scheduleHide();
  }

  void _startBoost() {
    if (!_ready) {
      return;
    }
    _speedBeforeBoost = _facade.snapshot.value.playbackSpeed;
    _facade.setPlaybackSpeed(2);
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
    _facade.setPlaybackSpeed(_speedBeforeBoost);
    setState(() => _boosting = false);
    _scheduleHide();
  }

  Future<void> _togglePlay() async {
    unawaited(Haptics.tap());
    if (_facade.snapshot.value.isPlaying) {
      await _facade.pause();
    } else {
      await _facade.play();
    }
    _scheduleHide();
  }

  Future<void> _toggleFullscreen() async {
    unawaited(Haptics.tap());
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

  Future<void> _openEpisodes() async {
    final vod = widget.vod;
    if (vod == null) {
      return;
    }
    unawaited(Haptics.tap());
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台必须真正停播：pause() 之外还要把音量归零，
    // 否则部分 ExoPlayer 后端在 onPause 后仍继续喂音频帧（没画面只有声音）。
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _wasPlayingBeforeBackground = _facade.snapshot.value.isPlaying;
        _facade.pause();
        _facade.setVolume(0);
      case AppLifecycleState.resumed:
        _facade.setVolume(_volume);
        if (_wasPlayingBeforeBackground) {
          _facade.play();
          _wasPlayingBeforeBackground = false;
        }
    }
  }

  @override
  void deactivate() {
    // 退出播放页会先走 deactivate：这里就把声音掐掉，
    // 避免「页面已经退回详情、声音还在播」的幽灵播放。
    _hideTimer?.cancel();
    _facade.pause();
    _facade.setVolume(0);
    super.deactivate();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _diag?.cancel();
    _wait?.cancel();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final PlayerSnapshot s = _facade.snapshot.value;
    widget.onPositionChanged(s.position.inMilliseconds, s.duration.inMilliseconds);
    _facade.snapshot.removeListener(_onSnapshot);
    _facade.dispose();
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = LiquidGlassScope.of(context);
    return PlayerGestureLayer(
      onTap: () {
        if (_locked) {
          setState(() => _showControls = !_showControls);
          return;
        }
        setState(() => _showControls = !_showControls);
        _scheduleHide();
      },
      onDoubleTap: _togglePlay,
      onLongPressStart: _startBoost,
      onLongPressEnd: _stopBoost,
      onHorizontalDragUpdate: (details) {
        if (!_ready) {
          return;
        }
        final delta = details.primaryDelta ?? 0;
        final base = _seekPreview ?? _facade.snapshot.value.position;
        final next = base + Duration(milliseconds: (delta * 400).round());
        final clamped = next < Duration.zero
            ? Duration.zero
            : (next > _mediaDuration ? _mediaDuration : next);
        setState(() {
          _seekPreview = clamped;
          _showControls = true;
        });
      },
      onHorizontalDragEnd: () {
        final target = _seekPreview;
        if (target != null) {
          unawaited(Haptics.tap());
          _facade.seekTo(target);
        }
        setState(() => _seekPreview = null);
        _scheduleHide();
      },
      onVerticalDragUpdate: (details) {
        final dy = -(details.primaryDelta ?? 0);
        final isLeft = (details.localPosition.dx < MediaQuery.sizeOf(context).width / 2);
        setState(() {
          if (isLeft) {
            _brightness = (_brightness + dy / 300).clamp(0.2, 1.0);
          } else {
            _volume = (_volume + dy / 300).clamp(0.0, 1.0);
            _facade.setVolume(_volume);
          }
          _showControls = true;
        });
      },
      onVerticalDragEnd: _scheduleHide,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PlayerVideoSurface(
            controller: _facade.controller,
            aspectRatio: _aspectRatio ?? _mediaAspect,
            ready: _ready,
            brightness: _brightness,
          ),
          if (_showControls)
            PlayerTopControls(
              title: widget.title,
              flag: widget.flag,
              aspectLabels: _aspectLabels,
              aspectIndex: _aspectIndex,
              locked: _locked,
              hasVod: widget.vod != null,
              onBack: widget.onBack,
              onAspectSelected: _setAspect,
              onToggleLock: () {
                Haptics.select();
                setState(() => _locked = !_locked);
                if (!_locked) {
                  _scheduleHide();
                }
              },
              onOpenEpisodes: _openEpisodes,
            ),
          // 拖动预览
          if (_seekPreview != null)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: ShapeDecoration(
                  color: const Color(0xCC000000),
                  shape: AppShape.all(14),
                ),
                child: Text(
                  '${_formatDuration(_seekPreview!)} / ${_formatDuration(_mediaDuration)}',
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: const Color(0xFFFFFFFF)),
                ),
              ),
            ),
          // 底部控制条：只有这里随播放进度重建
          if (_showControls && _ready)
            PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 12,
              child: ValueListenableBuilder<PlayerSnapshot>(
                valueListenable: _facade.snapshot,
                builder: (context, snapshot, _) => PlayerBottomControls(
                  position: _seekPreview ?? snapshot.position,
                  duration: snapshot.duration,
                  buffer: snapshot.bufferFraction,
                  isPlaying: snapshot.isPlaying,
                  speed: _speed,
                  glass: glass,
                  onSeek: (value) {
                    unawaited(Haptics.tap());
                    _facade.seekTo(value);
                  },
                  onSpeedSelected: _setSpeed,
                  onTogglePlay: _togglePlay,
                  onToggleFullscreen: _toggleFullscreen,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
