part of '../player_view.dart';

/// 播放舞台：拥有 PlayerFacade、控制层状态、手势与生命周期。
///
/// 与重构前的差异**只在内部结构**：
/// - 不再在每次 `_onTick` 里 `setState()`；进度相关的局部用
///   `ValueListenableBuilder` 订阅 `PlayerFacade.snapshot`，只重建底栏；
/// - controller 的创建/监听/释放收敛到 facade，页面只持有 facade。
///
/// UI-2C-1：影视名/集名/路由上下文/画面比例都从页面按真实数据传进来，
/// 舞台**不再自己推断**站点、轨道或指纹。
class PlayerStage extends ConsumerStatefulWidget {
  const PlayerStage({
    super.key,
    required this.siteKey,
    required this.url,
    required this.headers,
    required this.vodName,
    required this.episodeName,
    required this.flag,
    required this.episodeId,
    required this.autoPlay,
    required this.initialPosition,
    required this.vod,
    this.mediaInfo,
    this.tint,
    required this.onPositionChanged,
    this.subtitleCues,
    this.subtitleFontScale = 1,
    this.subtitleDelayMs = 0,
    this.subtitleQuery = '',
    this.isLive = false,
    required this.onSwitchEpisode,
    required this.onBack,
    required this.onRetry,
    required this.onReparse,
    required this.onRefreshSession,
    this.onSwitchLine,
    this.onNextChannel,
    this.onPlaybackError,
    this.episodeUrl,
    this.route,
    this.onFacadeReady,
    this.onPickSubtitle,
    // P5-3-3：字幕语言标签与「关闭字幕」回调（都由 PlayerView 维护真值）。
    this.subtitleLanguage,
    this.onDisableSubtitle,
    this.initialSpeed = 1.0,
    this.initialAspectIndex = 0,
    this.onSpeedChanged,
    this.onAspectChanged,
    // P5-3-2：选集面板的三态快照（全部由 PlayerView 维护，舞台只负责透传）。
    this.confirmedEpisodeId,
    this.pendingEpisodeId,
    this.failedEpisodeId,
    this.episodeSwitchError,
  });

  final String siteKey;
  final String url;
  final Map<String, String> headers;

  /// 影视名（真实 `Vod.vodName`）。
  final String vodName;

  /// 当前集名（真实 `Episode.name`，不是从标题里切出来的）。
  final String episodeName;
  final String flag;

  /// 当前集的身份（详情页/内核给出的真实 episode url）。
  /// 选集面板靠它高亮「当前集」，不允许用固定字符串或猜测替代。
  final String episodeId;

  /// 真正下发给播放器的地址；为空时与 [episodeId] 相同（当前站点两者一致）。
  final String? episodeUrl;
  final bool autoPlay;
  final int initialPosition;

  /// 换集时把用户上一集设过的倍速/画面比例带过来。
  ///
  /// 舞台是 `ValueKey('flag|episodeId|epoch')` 的，换集等于整块重建（连播放器
  /// 都新建），所以这两个值只能由外层 `PlayerView` 记着、重建后再喂回来；
  /// 不给默认值的话用户每换一集都要重新点一次 1.5×。
  final double initialSpeed;
  final int initialAspectIndex;

  /// 用户在本舞台里改了倍速/画面比例时回报给外层，供下一集沿用。
  final ValueChanged<double>? onSpeedChanged;
  final ValueChanged<int>? onAspectChanged;

  /// 已确认在播的集（`episode.url`）；null 表示播放器还没就绪过。
  final String? confirmedEpisodeId;

  /// 正在加载的目标集。
  final String? pendingEpisodeId;

  /// 上一次切集失败落在哪一集。
  final String? failedEpisodeId;

  /// 上一次切集失败的原因（已脱敏）。
  final String? episodeSwitchError;
  final Vod? vod;

  /// 竖屏播放页视频下方的影视信息区（TMDB 与站源真实字段）。
  final Widget? mediaInfo;

  /// 当前作品海报提取的主色；为空表示取色不可用（保持中性底色）。
  final Color? tint;

  /// 这次播放的路由身份（站点/轨道/指纹/线路），由页面对齐后传入，舞台只读。
  final RouteContext? route;
  final void Function(int positionMs, int durationMs) onPositionChanged;

  /// 字幕轨道（P8h）：为空表示这一集没有字幕，不渲染任何东西。
  /// 位置由 stage 自己的 snapshot 提供，player_view 只负责把轨道取回来。
  final List<SubtitleCue>? subtitleCues;

  final double subtitleFontScale;

  /// 直播：底栏不画进度条、不写「剩余」（HLS 的 duration 只是滑动窗口）。
  final bool isLive;

  /// 字幕来源（P8n）：TMDB 原始片名，检索页用它当默认检索词。
  final String subtitleQuery;

  /// 正数表示字幕延后出现（用户手动修音画不同步）。
  final int subtitleDelayMs;
  final void Function(String flag, Episode episode) onSwitchEpisode;
  final VoidCallback onBack;

  /// Batch 2：三种会话动作语义不同，页面各自实现，舞台只负责触发。
  /// - [onRetry]：当前播放失败后重建播放器重试（页面侧限次数）；
  /// - [onReparse]：重新向站源/网盘取当前集播放地址；
  /// - [onRefreshSession]：只重建播放器会话，保持影片/集/线路不变。
  final VoidCallback onRetry;
  final VoidCallback onReparse;
  final VoidCallback onRefreshSession;

  /// 换一条线路（P8 线路恢复）：只有站源给了不止一条非空线路时才非空。
  /// 失败文案一直写着「换一条线路试试」，自动恢复回到上限时用户需要这个入口。
  final VoidCallback? onSwitchLine;

  /// 直播失败：同一分组里还有下一个频道（点播恒为 null）。
  final VoidCallback? onNextChannel;

  /// C2：播放失败时的原始错误文本（页面据此分类并决定恢复动作）。
  ///
  /// 只在文本**变化**时回调一次，页面不需要自己去重。
  final ValueChanged<String>? onPlaybackError;
  final ValueChanged<PlayerFacade>? onFacadeReady;

  /// 字幕来源（P8n）：用户在检索页选中一条候选后回调播放页，由页面下载并生效。
  final Future<void> Function(SubtitleOffer offer)? onPickSubtitle;

  /// P5-3-3：已加载字幕的语言标签（没有字幕时为 null）；面板只显示事实。
  final String? subtitleLanguage;

  /// P5-3-3：面板里的「关闭字幕」——清 cue 与手选记忆都在播放页做。
  final Future<void> Function()? onDisableSubtitle;

  @override
  ConsumerState<PlayerStage> createState() => PlayerStageState();
}

class PlayerStageState extends ConsumerState<PlayerStage>
    with WidgetsBindingObserver {
  late final PlayerFacade _facade;

  /// P5-3-4-α：清晰度「模式 + 档位」的唯一状态源。
  ///
  /// 面板与舞台共用同一个控制器：档位每次都用内核回读确认，
  /// 模式（自动/手动/未知）来自原生策略读取，读不到就停在 unknown。
  PlayerQualityController? _quality;

  bool _ready = false;
  bool _showControls = true;
  bool _locked = false;
  bool _boosting = false;
  bool _fullscreen = false;

  /// UI-2C-6-R1 §6：方向策略内核（姿态跟随 / 锁定），不碰系统全局旋转。
  late final PlayerOrientationController _orientation;

  double _speedBeforeBoost = 1;
  double _brightness = 1; // 1 = 正常，0.2 = 最暗（遮罩）
  double _volume = 1;

  /// 亮度/音量手势反馈：仅在竖直拖动期间出现，停手后自动淡出。
  _PlayerLevelKind? _levelHudKind;
  double _levelHudValue = 1;
  Timer? _levelHudTimer;
  bool _wasPlayingBeforeBackground = false;
  double _mediaAspect = 16 / 9;

  /// 进度条专用的 M3 Expressive 色板（任务书 §6.2：只有进度条用它）。
  final ValueNotifier<PlayerPalette> _palette = ValueNotifier<PlayerPalette>(
    PlayerPalette.fallback,
  );

  /// 当前色板对应的「来源|地址」，避免每次 build 重复提色。
  String? _paletteKey;
  String? _lastLogoLog;

  /// Jetpack WindowManager 报上来的真实折叠信息（MediaQuery 常常为空）。
  FoldSnapshot? _foldSnapshot;

  /// P8.4：加速度计判定的人怎么拿（portrait / landscape / unknown）。
  final DeviceAttitudeTracker _attitude = DeviceAttitudeTracker();

  /// 已经下发给系统的方向，避免每帧重复调用 SystemChrome。
  String _appliedOrientations = '';

  /// 当前作品的标题 Logo（TMDB），由 build 解析后塞进来。
  String? _mediaLogoUrl;

  /// TMDB 查询状态只落盘一次（loading → data/error），便于真机核对链路。
  String? _lastTmdbLog;

  /// P9.1-C：拖动预览帧调度器（吸附 / 单飞 / 负缓存都在它内部）。
  final ScrubPreviewController _scrub =
      ScrubPreviewController(log: (String line) => sourceLog(line));

  /// P9.1-A4：进度条实际可用宽度（由舞台内的 LayoutBuilder 回报）。
  /// Logo 宽度 = 这个值 / 3，而不是屏幕宽度，也不是固定 220dp。
  final ValueNotifier<double> _barWidth = ValueNotifier<double>(0);
  /// P8 验收：上一次落盘的窗口判定，避免每帧重复写日志。
  String? _lastWindowLog;
  Size? _videoSize;
  PlayerPhase _phase = PlayerPhase.initializing;

  /// Batch 2：结束态是否已处理过（单集循环 / 自动下一集 / 停留只触发一次）。
  bool _endedHandled = false;
  String _errorText = '';
  DateTime? _lastSavedAt;
  int _savedPositionMs = -1;
  int _savedDurationMs = -1;
  bool _dupLogged = false;
  bool _notReadyLogged = false;
  Duration? _seekPreview;
  Duration _mediaDuration = Duration.zero;
  Timer? _hideTimer;
  Timer? _diag;
  Timer? _wait;

  /// P2-08B2-1：舞台所在的路由（用于区分「离开页面」与「同页重建」）。
  ModalRoute<dynamic>? _hostRoute;

  /// B 态相对跳转后收起预览用的短定时器。
  Timer? _seekPreviewTimer;
  int _diagTicks = 0;

  /// 只读的「这一集看过没有」；查询失败时保持 unknown，不冒充结果。
  EpisodeWatchInfo _watch = const EpisodeWatchInfo.unknown();

  /// 历史查询的取消令牌：页面退出或切集后，旧结果不再写回。
  int _watchToken = 0;

  /// 上一次记录过的窗口指纹：同一窗口状态不重复打日志。
  String _windowTag = '';

  /// 最近一帧算出的真实窗口模型（折叠测试页只读，不做任何推断）。
  PlayerWindowInfo? _lastWindow;

  /// UI-2C-4-R1：物理姿态来自系统 WindowInfoTracker，**不是**窗口尺寸。
  /// 正式包也订阅（纯观测，无 UI）；通道不可用时保持 unknown。
  PlayerPhysicalPosture _posture = PlayerPhysicalPosture.unknown;
  PostureSource _postureSource = PostureSource.none;
  String _postureNote = '';

  /// 该窗口能拿到的最大尺寸（dp）；用于日志与排查。
  Size? _maxWindowSize;

  /// 应用是否跑在设备最大的那块屏上（合盖时跑在外屏 → false）。
  bool? _onLargestDisplay;
  Rect? _hingeRect;
  HingeAxis _hingeAxis = HingeAxis.none;
  StreamSubscription<FoldSnapshot>? _foldSub;

  /// 当前线路下每集的真实观看状态（按 episode url 索引），C/D 态剧集网格用。
  Map<String, EpisodeWatchInfo> _episodeWatches =
      const <String, EpisodeWatchInfo>{};

  /// 批量历史的取消令牌：切线路后旧结果不再写回。
  int _watchMapToken = 0;

  static const List<String> _aspectLabels = <String>[
    '自适应',
    '16:9',
    '4:3',
    '充满',
  ];

  static int _indexOfAspect(PlayerAspectMode mode) => switch (mode) {
    PlayerAspectMode.auto => 0,
    PlayerAspectMode.ratio16x9 => 1,
    PlayerAspectMode.ratio4x3 => 2,
    PlayerAspectMode.fill => 3,
  };

  static PlayerAspectMode _aspectOfIndex(int index) => switch (index) {
    1 => PlayerAspectMode.ratio16x9,
    2 => PlayerAspectMode.ratio4x3,
    3 => PlayerAspectMode.fill,
    _ => PlayerAspectMode.auto,
  };

  String get _layoutTitle => widget.vodName.isEmpty
      ? widget.episodeName
      : '${widget.vodName} · ${widget.episodeName}';

  /// B 态次级信息：真实集名 + 真实线路 + 真实观看状态（没有就不写）。
  String get _layoutSubtitle {
    final List<String> parts = <String>[
      if (widget.episodeName.isNotEmpty) widget.episodeName,
      // 站点给的 flag 本身通常就是「线路1/线路2」，不要再加前缀凑成「线路 线路1」。
      widget.flag,
    ];
    switch (_watch.state) {
      case EpisodeWatchState.watched:
        parts.add('已看完');
      case EpisodeWatchState.inProgress:
        // 进度为 0 时不写「已看 0%」，那是噪声不是信息。
        if (_watch.progress > 0.005) {
          parts.add('已看 ${(_watch.progress * 100).round()}%');
        }
      case EpisodeWatchState.unwatched:
      case EpisodeWatchState.unknown:
        break;
    }
    return parts.join(' · ');
  }

  /// 当前线路的真实集数；拿不到就是 0（B 态据此隐藏「选集」入口）。
  int get _episodeCount {
    final Vod? vod = widget.vod;
    if (vod == null) {
      return 0;
    }
    for (final EpisodeGroup group in vod.episodeGroups) {
      if (group.flag == widget.flag) {
        return group.episodes.length;
      }
    }
    return 0;
  }

  @override
  void initState() {
    unawaited(_watchFoldProbe());
    // P8.4：物理方向来自加速度计（复用 com.m3catvod/sensors），
    // 不复用 MediaQuery.orientation —— 那是窗口宽高关系，不是人怎么拿。
    _attitude.addListener(_onAttitudeChanged);
    _attitude.start();
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // UI-2C-6-R1 §6：播放器内部的方向策略（姿态跟随 / 锁定），
    // 不读也不改系统全局自动旋转设置。
    _orientation = PlayerOrientationController();
    _orientation.addListener(_onOrientationChanged);
    final RouteContext? route = widget.route;
    debugPrint(
      'PLAYER stage create site=${widget.siteKey} '
      'track=${route?.track ?? 'UNKNOWN'} '
      'fp=${(route?.fingerprint ?? '').isEmpty ? '-' : route!.fingerprint} '
      'flag=${widget.flag} '
      'ep.len=${widget.episodeName.length} '
      'id.len=${widget.episodeId.length} '
      'url.len=${widget.url.length}',
    );
    // P2-08B2-1：记住所在路由，dispose 时据此判断「是离开页面」还是「重建」。
    _hostRoute = ModalRoute.of(context);
    unawaited(_enterImmersive());
    _facade = VideoPlayerFacade(url: widget.url, headers: widget.headers);
    widget.onFacadeReady?.call(_facade);
    _facade.snapshot.addListener(_onSnapshot);

    // 只读历史：这一集看过没有。带取消令牌，页面退出后结果不再回写。
    unawaited(_queryWatch());
    // C/D 态剧集网格：整条线路的真实观看状态（同一份历史，只读）。
    unawaited(_refreshWatches());

    // UI-2C-4 补充：把真实运行对象暴露给折叠测试页（仅 Debug 生效）。
    if (kFoldProbe) {
      FoldProbeHub.instance.attach(identityHashCode(this), _probeSnapshot);
    }

    // UI-2C-4-R1：订阅系统窗口信息，拿到**物理姿态**（折叠/展平/半开）。
    // 这是纯观测通道：不改系统设置、不重建播放器；通道不存在时保持 unknown。
    unawaited(_watchPosture());
    // 记住展开态宽度（合盖回退判断要用）；读到后若与首帧不同就重建一次。
    unawaited(
      PlayerFoldMemory.ensureLoaded().then((_) {
        if (mounted) {
          setState(() {});
        }
      }),
    );

    // 起播前留痕：init 迟迟不返回时，区分「一直在等首包」还是「已经 ready 但画面卡」。
    final startedAt = DateTime.now();
    _wait = Timer.periodic(const Duration(seconds: 3), (t) {
      if (!mounted || _ready) {
        t.cancel();
        return;
      }
      debugPrint(
        'PLAYER wait t=${DateTime.now().difference(startedAt).inSeconds}s',
      );
    });

    _facade
        .initialize()
        .then((_) async {
          _wait?.cancel();
          final PlayerSnapshot v = _facade.snapshot.value;
          debugPrint(
            'PLAYER init ok dur=${v.duration} size=${v.sizeLabel} aspect=${v.aspectRatio}',
          );
          // P2-08B1：起播成功的真实坐标（时长/分辨率），失败另有 playback_error。
          PlaybackDiag.instance.emit(
            DiagEvent.playerInitialized,
            stage: DiagStage.playback,
            outcome: DiagOutcome.success,
            payload: <String, Object?>{
              'ms': DateTime.now().difference(startedAt).inMilliseconds,
              'dur_ms': v.duration.inMilliseconds,
              'width': v.size?.width.round() ?? 0,
              'height': v.size?.height.round() ?? 0,
            },
          );
          _logState('after-init');
          _startDiag();
          if (!mounted) {
            return;
          }
          setState(() {
            _ready = true;
            _mediaAspect = v.aspectRatio;
            _videoSize = v.size;
            _mediaDuration = v.duration;
          });
          if (widget.initialPosition > 0) {
            _facade.seekTo(Duration(milliseconds: widget.initialPosition));
          }
          if (widget.autoPlay) {
            _facade.play();
          }
          // 换集重建后把上一集用户设过的倍速/画面比例带回来（真机 defect：
          // 连看剧集时每换一集都要重新点一次 1.5×）。
          if ((widget.initialSpeed - 1.0).abs() > 0.01) {
            await _facade.setPlaybackSpeed(widget.initialSpeed);
            debugPrint(
              'PLAYER speed restore want=${widget.initialSpeed} '
              'got=${_facade.snapshot.value.playbackSpeed}',
            );
          }
          if (widget.initialAspectIndex != 0) {
            await _facade.setAspectMode(
              _aspectOfIndex(widget.initialAspectIndex),
            );
            debugPrint(
              'PLAYER aspect restore want=${widget.initialAspectIndex} '
              'got=${_facade.aspectMode.value.name}',
            );
          }
          _scheduleHide();
        })
        .catchError((Object e, StackTrace s) {
          debugPrint('PLAYER init failed: $e');
          debugPrint('PLAYER init detail $s');
          final DiagErrorSummary diagError = DiagErrorSummary.of(e);
          PlaybackDiag.instance.emit(
            DiagEvent.playbackError,
            stage: DiagStage.playback,
            outcome: DiagOutcome.failed,
            payload: <String, Object?>{
              'cls': diagError.cls,
              'code': diagError.code,
              'msg_digest': diagError.digest,
              'stage_name': 'stage_init',
            },
          );
          _wait?.cancel();
          if (mounted) {
            setState(() => _ready = false);
          }
        });
  }

  /// 唯一的「节流保存」入口：读快照，不额外监听 controller。
  ///
  /// UI-2B-1：节流口径从「位置差 ≥5s」改成「距上次保存 ≥5s」——
  /// 向后 seek 后位置差会变负，旧口径会长时间不落盘；时间戳口径不区分方向。
  /// 同时在这里把真实 `PlayerSnapshot` 收敛成 [PlayerPhase]（只有变化时才 setState）。
  void _onSnapshot() {
    if (!mounted) {
      return;
    }
    final PlayerSnapshot s = _facade.snapshot.value;
    _mediaDuration = s.duration;

    final PlayerPhase phase = PlayerStateMapper.phaseOf(s);
    final String errorText = s.errorDescription;
    final String previousError = _errorText;
    if (phase != _phase || errorText != _errorText) {
      debugPrint(
        'PLAYER phase ${_phase.name} -> ${phase.name} err=${errorText.isEmpty ? '-' : errorText}',
      );
      if (phase == PlayerPhase.playing && _phase != PlayerPhase.playing) {
        sourceLog(
          'SOURCE_03_B media3.ready pos=${s.position.inMilliseconds} '
          'dur=${s.duration.inMilliseconds}',
        );
      }
      setState(() {
        _phase = phase;
        _errorText = errorText;
      });
      if (errorText.isNotEmpty && errorText != previousError) {
        widget.onPlaybackError?.call(errorText);
      }
    }

    // Batch 2：结束只处理一次。`_endedHandled` 在离开 ended 后重新武装，
    // 防止同一次播放结束被快照高频回调触发多次（循环 / 自动下一集竞争）。
    if (phase == PlayerPhase.ended) {
      _handleEnded();
    } else if (_endedHandled) {
      _endedHandled = false;
    }

    final DateTime now = DateTime.now();
    final DateTime? last = _lastSavedAt;
    if (last == null || now.difference(last) >= const Duration(seconds: 5)) {
      final int posMs = s.position.inMilliseconds;
      final int durMs = s.duration.inMilliseconds;
      // P2 诊断：把缓冲水位与缓冲态一起落盘，用来区分「下载不够快」和
      // 「下好了但没消费」。只读快照，不影响播放行为。
      final PlayerSnapshot vs = _facade.snapshot.value;
      sourceLog(
        'SOURCE_03_B media3.buffered pos=$posMs '
        'buf=${vs.bufferedPosition.inMilliseconds} dur=$durMs '
        'buffering=${vs.isBuffering} playing=${vs.isPlaying}',
      );
      // 位置还停在 0（未真正起播/未就绪）不落库：否则 prepare 失败或刚起播时
      // 会写出一条「00:00 / 00:00」的无效记录，还会把该片原有的有效进度覆盖掉。
      if (posMs <= 0) {
        if (!_notReadyLogged) {
          _notReadyLogged = true;
          sourceLog(
            'SOURCE_03_B history.skip reason=pos-zero '
            'site=${widget.siteKey} ep.len=${widget.episodeId.length} '
            'pos=$posMs dur=$durMs',
          );
        }
        return;
      }
      final bool changed =
          posMs != _savedPositionMs || durMs != _savedDurationMs;
      // 暂停/缓冲时位置不动：同一位置只留一次 dup 痕迹，之后不再重复落库。
      if (!changed && _dupLogged) {
        return;
      }
      _lastSavedAt = now;
      _dupLogged = !changed;
      debugPrint(
        'PLAYER save pos=$posMs dur=$durMs${changed ? '' : ' dup=true'}',
      );
      if (changed) {
        sourceLog('SOURCE_03_B media3.position pos=$posMs dur=$durMs');
      }
      if (!changed) {
        return;
      }
      _savedPositionMs = posMs;
      _savedDurationMs = durMs;
      widget.onPositionChanged(posMs, durMs);
    }
  }

  /// 只读查询「这一集看过没有」。
  ///
  /// 失败 → [EpisodeWatchState.unknown]（不冒充已看/未看）；
  /// 查询期间页面已销毁或已切集 → 丢弃结果（token 不匹配）。
  Future<void> _queryWatch() async {
    final int token = ++_watchToken;
    final String vodId = widget.vod?.vodId ?? widget.episodeId;
    final EpisodeWatchInfo info = await queryEpisodeWatch(
      ref.read(watchHistoryProvider.notifier),
      siteKey: widget.siteKey,
      vodId: vodId,
      flag: widget.flag,
      episodeUrl: widget.episodeId,
    );
    if (!mounted || token != _watchToken) {
      debugPrint(
        'PLAYER watch dropped token=$token now=$_watchToken mounted=$mounted',
      );
      return;
    }
    _watch = info;
    debugPrint(
      'PLAYER watch site=${widget.siteKey} flag=${widget.flag} ${info.tag}',
    );
  }

  /// 订阅系统的窗口信息流，维护物理姿态。
  ///
  /// 只做观测：不写系统设置、不重建播放器、不影响播放。
  /// 通道不可用（非 Android / 旧包）时保持 unknown，分类自动落到窗口回退。
  Future<void> _watchPosture() async {
    final FoldSnapshot? first = await FoldProbeBridge.instance.snapshot();
    if (first != null) {
      _applyPosture(first);
    }
    try {
      _foldSub = FoldProbeBridge.instance.events().listen(
        _applyPosture,
        onError: (Object error) {
          debugPrint('PLAYER posture stream error: $error');
        },
      );
    } catch (error) {
      debugPrint('PLAYER posture subscribe failed: $error');
    }
  }

  /// 把一次系统快照映射成姿态 + 铰链几何（dp，和窗口尺寸同单位）。
  void _applyPosture(FoldSnapshot snap) {
    if (!mounted) {
      return;
    }
    final double dpr = snap.density <= 0 ? 1 : snap.density;
    final PlayerPhysicalPosture posture = snap.posture;
    final FoldFeature? hinge = snap.hingeFeature;
    final Rect? rect = hinge == null
        ? null
        : Rect.fromLTRB(
            hinge.left / dpr,
            hinge.top / dpr,
            hinge.right / dpr,
            hinge.bottom / dpr,
          );
    final HingeAxis axis = hinge == null
        ? HingeAxis.none
        : (hinge.orientation.toUpperCase().contains('VERTICAL')
              ? HingeAxis.vertical
              : HingeAxis.horizontal);
    // 最大窗口尺寸 / 屏幕归属也会影响分类（合盖回退判断），变化时同样要重建。
    final Size? maxWindow = (snap.maxPx.width > 0 && snap.maxPx.height > 0)
        ? Size(snap.maxPx.width / dpr, snap.maxPx.height / dpr)
        : _maxWindowSize;
    final bool? onLargest = snap.onLargestDisplay;
    final bool changed =
        posture != _posture ||
        rect != _hingeRect ||
        axis != _hingeAxis ||
        maxWindow != _maxWindowSize ||
        onLargest != _onLargestDisplay;
    _posture = posture;
    _postureSource = PostureSource.windowManager;
    _postureNote = posture == PlayerPhysicalPosture.unknown
        ? 'no-folding-feature'
        : '';
    _maxWindowSize = maxWindow;
    _onLargestDisplay = onLargest;
    _hingeRect = rect;
    _hingeAxis = axis;
    if (changed) {
      debugPrint(
        'PLAYER posture ${_posture.label} src=${_postureSource.label} '
        'features=${snap.features.length} '
        'max=${_maxWindowSize == null ? '-' : '${_maxWindowSize!.width.toInt()}x${_maxWindowSize!.height.toInt()}'} '
        'disp=${snap.displayId} onLargest=${snap.onLargestDisplay} '
        'displays=${snap.displays.length} '
        'hinge=${hinge == null ? '-' : '${hinge.type}/${hinge.state}/'
                  '${hinge.orientation} bounds=[${hinge.left},${hinge.top},'
                  '${hinge.right},${hinge.bottom}]'}',
      );
      setState(() {});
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
      'aspect=${v.aspectRatio} aspectMode=${_facade.aspectMode.value.name} '
      'watch=${_watch.state.name} posture=${_posture.label} '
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

  /// UI-2C-2：播放器不再主动改方向。
  ///
  /// 只保留沉浸式系统栏，方向完全交给窗口与系统设置（尊重用户旋转锁）。
  Future<void> _enterImmersive() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _setAspect(int index) async {
    unawaited(ExpressiveHaptics.selection());
    final PlayerAspectMode mode = _aspectOfIndex(index);
    await _facade.setAspectMode(mode);
    debugPrint(
      'PLAYER aspect want=${mode.name} got=${_facade.aspectMode.value.name}',
    );
    widget.onAspectChanged?.call(index);
    _scheduleHide();
  }

  /// 倍速：下发到真实 controller，再回读 `playbackSpeed` 校验是否真的生效。
  ///
  /// UI-2B-1：不再用本地 `_speed` 冒充显示值——界面只读 `PlayerSnapshot.playbackSpeed`。
  Future<void> _setSpeed(double speed) async {
    unawaited(ExpressiveHaptics.selection());
    await _facade.setPlaybackSpeed(speed);
    // 平台通道回包与该值进入 `VideoPlayerValue` 之间有极小延迟，等一拍再回读。
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final double got = _facade.snapshot.value.playbackSpeed;
    final bool ok = (got - speed).abs() < 0.01;
    debugPrint('PLAYER speed want=$speed got=$got ok=$ok');
    if (ok) {
      widget.onSpeedChanged?.call(speed);
    }
    _scheduleHide();
  }

  void _startBoost() {
    if (!_ready) {
      return;
    }
    _speedBeforeBoost = _facade.snapshot.value.playbackSpeed;
    _facade.setPlaybackSpeed(2);
    ExpressiveHaptics.selection();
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
    unawaited(ExpressiveHaptics.press());
    if (_facade.snapshot.value.isPlaying) {
      await _facade.pause();
    } else {
      await _facade.play();
    }
    _scheduleHide();
  }

  Future<void> _toggleFullscreen() async {
    unawaited(ExpressiveHaptics.press());
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    debugPrint(
      'PLAYER fullscreen ${next ? 'on' : 'off'} '
      'layout=${_lastWindow?.layout.name}',
    );
    // P3-2 纠偏：默认竖屏；只有主动进入全屏才切横屏，退出全屏恢复竖屏。
    if (next) {
      _orientation.selectPolicy(PlayerOrientationPolicy.lockLandscape);
    } else {
      _orientation.selectPolicy(PlayerOrientationPolicy.lockPortrait);
    }
    await SystemChrome.setEnabledSystemUIMode(
      next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  /// 方向控制：三态切换（自动跟随 / 锁定当前 / 锁定横竖）。

  void _onOrientationChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 「选集 · 线路」统一面板：从左侧真实位移推入（UI-2C-6-R1 §3）。
  ///
  /// 面板自身承载真实线路与真实剧集；选完之后用真实 `episodeId` 切集，
  /// 播放会话由舞台持有 → 面板开关不重建 Player。
  Future<void> _openLibrary() async {
    final Vod? vod = widget.vod;
    if (vod == null || vod.episodeGroups.isEmpty) {
      debugPrint(
        'PLAYER library skip vod=${vod == null ? 'null' : 'ok'} '
        'groups=${vod?.episodeGroups.length ?? 0}',
      );
      return;
    }
    _hideTimer?.cancel();
    if (_showControls) {
      setState(() => _showControls = false);
    }
    debugPrint(
      'PLAYER library open current=${widget.episodeId} '
      'flag=${widget.flag} groups=${vod.episodeGroups.length}',
    );
    await showPlayerEpisodesPanel(
      context: context,
      groups: vod.episodeGroups,
      currentFlag: widget.flag,
      // 已确认在播优先；还没确认过（首帧/刚换集）才退回请求的这一集。
      currentEpisodeId: widget.confirmedEpisodeId ?? widget.episodeId,
      pendingEpisodeId: widget.pendingEpisodeId,
      failedEpisodeId: widget.failedEpisodeId,
      switchError: widget.episodeSwitchError,
      watches: _episodeWatches,
      onSelect: widget.onSwitchEpisode,
    );
  }

  PageRoute<T> _sidePanelRoute<T>({
    required bool fromLeft,
    required WidgetBuilder builder,
  }) {
    return PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      barrierLabel: '关闭面板',
      transitionDuration: PlayerMotion.sheetIn,
      reverseTransitionDuration: PlayerMotion.sheetOut,
      pageBuilder: (_, _, _) => builder(context),
      transitionsBuilder:
          (
            BuildContext context,
            Animation<double> animation,
            Animation<double> secondary,
            Widget child,
          ) {
            final Animation<double> curved = CurvedAnimation(
              parent: animation,
              curve: PlayerMotion.curveSheet,
              reverseCurve: PlayerMotion.curveExit,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: Offset(fromLeft ? -1 : 1, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            );
          },
    );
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
    // 取消在途历史查询：页面已销毁，结果不再回写。
    _watchToken++;
    debugPrint(
      'PLAYER stage dispose id.len=${widget.episodeId.length} '
      'phase=${_phase.name}',
    );
    _hideTimer?.cancel();
    _diag?.cancel();
    _wait?.cancel();
    _seekPreviewTimer?.cancel();
    _foldSub?.cancel();
    _quality?.dispose();
    _quality = null;
    _attitude.removeListener(_onAttitudeChanged);
    _attitude.dispose();
    // P2-08B2-1：舞台销毁 = 播放控制器真正释放。只在「离开页面」时记一次
    // `playback_released`；横竖屏切换等重建（路由仍是当前页）不记，避免误报。
    final ModalRoute<dynamic>? host = _hostRoute;
    if (host != null && !host.isCurrent) {
      PlaybackDiag.instance.endSession('stage_dispose');
    }
    // UI-2C-4 补充：解绑折叠测试探针（只解自己，不误伤新舞台）。
    if (kFoldProbe) {
      FoldProbeHub.instance.detach(identityHashCode(this));
    }
    // P3-2：退出播放页恢复竖屏（应用默认竖屏）。
    // P8.2：退出播放页不强行锁竖屏 —— 交回系统（尊重用户的旋转锁）。
    // 强行 portraitUp 会让「展开横屏」「半折叠横向持握」永远回不到真实方向。
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final PlayerSnapshot s = _facade.snapshot.value;
    widget.onPositionChanged(
      s.position.inMilliseconds,
      s.duration.inMilliseconds,
    );
    _hideTimer?.cancel();
    _orientation.removeListener(_onOrientationChanged);
    _orientation.dispose();
    _facade.snapshot.removeListener(_onSnapshot);
    _facade.dispose();
    // P8.1：调色板 notifier 与舞台同生命周期，必须一起释放（否则每进一次播放页
    // 泄漏一个 ValueNotifier 及其监听者）。
    _palette.dispose();
    _scrub.dispose();
    _barWidth.dispose();
    super.dispose();
  }

  /// UI-2C-4 补充：把真实运行对象摊平成只读快照给折叠测试页。
  ///
  /// 只读现成对象（facade / controller / snapshot / 窗口模型），不触发任何播放操作；
  /// 正式包不会调用（调用点在 `kFoldProbe` 里；不带 define 时整段被摇树删除）。
  PlayerProbeSnapshot? _probeSnapshot() {
    final PlayerWindowInfo? window = _lastWindow;
    if (window == null) {
      return null;
    }
    final PlayerSnapshot s = _facade.snapshot.value;
    final VideoPlayerController? controller = _facade.controller;
    final String layout = window.layout.label;
    return PlayerProbeSnapshot(
      stageId: identityHashCode(this),
      facadeId: identityHashCode(_facade),
      controllerId: controller == null ? 0 : identityHashCode(controller),
      urlHash: foldUrlHash(widget.url),
      layout: layout,
      layoutSource: switch (window.layoutSource) {
        LayoutSource.posture => 'posture',
        LayoutSource.foldedHeuristic => 'folded-heuristic',
        LayoutSource.windowFallback => 'window-fallback',
      },
      posture: window.posture.label,
      postureSource: switch (window.postureSource) {
        PostureSource.windowManager => 'window-manager',
        PostureSource.none => 'none',
      },
      windowTag: window.tag,
      windowDp: window.size,
      orientation: window.isLandscape ? 'landscape' : 'portrait',
      railWidth: window.railWidth,
      foldCount: window.hasHinge ? 1 : 0,
      flag: widget.flag,
      episodeId: widget.episodeId,
      episodeName: widget.episodeName,
      phase: _phase.name,
      isPlaying: s.isPlaying,
      positionMs: s.position.inMilliseconds,
      durationMs: s.duration.inMilliseconds,
      speed: s.playbackSpeed,
      volume: s.volume,
      watchState: _watch.state.name,
    );
  }

  /// 来源 Logo（任务书 §6.1）：只认真实数据。
  ///
  /// 优先级：当前条目的图片 → 订阅配置的品牌 `logo` → 空。
  /// **绝不**用 MAZHA 自己的图标冒充来源品牌。
  /// 当前**播放源**的 Logo（不是 MAZHA 应用 Logo，也不是影片海报）。
  ///
  /// P8.2：TVBox 配置里的 `logo` 经常是**相对路径**（`./logo.png`、`images/a.png`），
  /// 直接丢给 `Image.network` 必然失败，这正是 2386 上「配了 Logo 却不显示」的原因。
  /// 这里按订阅地址解析成绝对 URL；解析不出来就返回 null（交给海报取色）。
  /// 播放器上显示的**影视标题 Logo**（TMDB `images.logos`，已按语言挑选）。
  ///
  /// 订阅的 `TvBoxConfig.logo` 是**点播源**品牌标识，不是这部作品的身份，
  /// 从这里移除它的展示链路（P8.3 §2.1）。
  String? _logoUrl() {
    final String? url = _mediaLogoUrl;
    return (url != null && url.isNotEmpty) ? url : null;
  }

  /// TMDB 的字标在 `w500` 下本来就小（常见 500×130），放大到 34dp 画布会糊。
  /// 尺寸段升级的实现放在 `player_logo_url.dart`，便于单独测试。
  static String _hiResLogoUrl(String url) => hiResLogoUrl(url);

  /// 影视标题 Logo（P8.5 §4）：用当前作品名 + 年份问 TMDB（官方线路 → 映匣 Worker）。
  ///
  /// P8.3 只建了字段没接线，`_mediaLogoUrl` 一直是 null，真机自然什么都不显示——
  /// 这正是「代码已写但功能没上」的那类问题。这里把 provider 真正接进来，并把
  /// AsyncValue 的三种状态（loading / data / error）连同 URL 一起落盘。
  void _wireTitleLogo() {
    final String rawTitle = widget.vodName.trim();
    final String title = logoTitleOf(widget.vodName);
    if (title.isEmpty) {
      _mediaLogoUrl = null;
      if (_lastTmdbLog != 'no-title') {
        _lastTmdbLog = 'no-title';
        sourceLog('PLAYER tmdb state=skip reason=empty-title');
      }
      _logLogoOnce(null);
      return;
    }
    final String year = widget.vod?.vodYear ?? '';
    final AsyncValue<TmdbInfo?> state = ref.watch(
      tmdbInfoProvider(TmdbQuery(title: title, year: year)),
    );
    final String url = _hiResLogoUrl((state.asData?.value?.logoUrl ?? '').trim());
    _mediaLogoUrl = url.isEmpty ? null : url;
    final String phase = state.isLoading
        ? 'loading'
        : state.hasError
        ? 'error'
        : 'data';
    final String key = '$phase|$url';
    if (_lastTmdbLog != key) {
      _lastTmdbLog = key;
      final Object? err = state.error;
      sourceLog(
        'PLAYER tmdb state=$phase raw=$rawTitle query=$title year=$year '
        'id=${state.asData?.value?.id ?? -1} '
        'kind=${state.asData?.value?.kind.name ?? "none"} '
        'logo=${url.isEmpty ? "none" : url} '
        'err=${err == null ? "none" : err.toString().split("\n").first}',
      );
    }
    _logLogoOnce(_logoUrl());
  }

  /// 真机折叠信息：优先 Jetpack WindowManager 的 FoldingFeature。
  ///
  /// MediaQuery.displayFeatures 在三星上经常是空的（真机日志里一直是
  /// `fold=unknown hinge=none`），所以这里单独接 `m3catvod/fold_probe`。
  /// 只读、不改系统设置，取不到就保持 null（上层按未知降级）。
  Future<void> _watchFoldProbe() async {
    try {
      final FoldSnapshot? snap = await FoldProbeBridge.instance.snapshot();
      if (!mounted || snap == null) {
        return;
      }
      _logFoldProbe(snap);
      setState(() => _foldSnapshot = snap);
    } catch (error) {
      sourceLog('FOLDPROBE snapshot failed: $error');
    }
  }

  void _logFoldProbe(FoldSnapshot snap) {
    final FoldFeature? feature = _separatingFeature(snap);
    final String features = snap.features
        .map(
          (FoldFeature f) =>
              '${f.kind}:${f.state}:${f.orientation}:sep=${f.isSeparating}'
              ':bounds=(${f.left},${f.top},${f.right},${f.bottom})',
        )
        .join('|');
    sourceLog(
      'FOLDPROBE source=${snap.source} orient=${snap.orientation} '
      'rot=${snap.rotationDegrees} window=${snap.windowPx.width.toInt()}x'
      '${snap.windowPx.height.toInt()} features=${snap.features.length} '
      'separating=${feature == null ? "none" : feature.orientation} '
      'detail=$features',
    );
  }

  FoldFeature? _separatingFeature(FoldSnapshot? snap) {
    if (snap == null) {
      return null;
    }
    for (final FoldFeature f in snap.features) {
      if (f.isSeparating) {
        return f;
      }
    }
    return null;
  }

  /// Logo 链路只落盘一次，便于真机核对「到底有没有拿到 URL」。
  void _logLogoOnce(String? url) {
    if (_lastLogoLog == url) {
      return;
    }
    _lastLogoLog = url;
    final bool has = url != null && url.isNotEmpty;
    sourceLog(
      'PLAYER logo kind=${has ? "tmdb-title" : "none"} '
      'resolved=${has ? url : "none"}'
      '${has ? "" : " reason=no-tmdb-logo"}',
    );
  }

  Widget? _logoWidget() {
    final String? url = _logoUrl();
    if (url == null) {
      return null;
    }
    // A4：可见宽度 = 进度条实际可用宽度 / 3；高度由内容长宽比推出。
    // 进度条宽度要等舞台布局完成才有值，所以这里跟一个 ValueListenableBuilder。
    return ValueListenableBuilder<double>(
      valueListenable: _barWidth,
      builder: (BuildContext context, double barWidth, Widget? _) {
        final double width = playerLogoVisibleWidth(barWidth);
        if (width <= 0) {
          return const SizedBox.shrink();
        }
        return PlayerLogoImage(url: url, width: width);
      },
    );
  }

  /// 影视字标变化时重算色板；已有缓存则同步命中，不阻塞首帧。
  ///
  /// 颜色规则（P9.1-A §2 强制）：**字标主色 → 无字标时纯白**。
  /// 海报取色已经从播放器彻底移除——海报只代表作品，不代表播放器控件。
  void _ensurePalette() {
    final String? logo = _logoUrl();
    if (logo == null) {
      if (_paletteKey != null) {
        _paletteKey = null;
        _palette.value = PlayerPalette.white;
      }
      return;
    }
    final String key = 'logo|$logo';
    if (_paletteKey == key) {
      return;
    }
    _paletteKey = key;
    final PlayerPalette? hit = PlayerPaletteCache.peek(logo);
    if (hit != null) {
      _palette.value = hit.withSource('logo');
      return;
    }
    unawaited(
      PlayerPaletteCache.resolve(logo, source: 'logo').then((
        PlayerPalette palette,
      ) {
        if (!mounted || _paletteKey != key) {
          return;
        }
        // 取色失败（死链/超时/全透明）也走纯白，绝不回退到海报。
        if (palette.primary == PlayerPalette.fallback.primary) {
          sourceLog('PLAYER logo.color white-fallback url=$logo');
          _palette.value = PlayerPalette.white;
          return;
        }
        _palette.value = palette;
      }),
    );
  }

  /// 「更多设置」：把低频功能收进参考面板（任务书 §7）。
  ///
  /// 面板只负责收集点击，真正的能力仍走既有链路：
  /// 选集 → `_openLibrary()`；字幕/音轨 → 既有选择器；换源/刷新/重新解析
  /// → 页面注入的回调；画面比例与倍速 → 舞台自己的 `_setAspect`/`_setSpeed`。
  Future<void> _openRefMore() async {
    if (!mounted) {
      return;
    }
    final PlayerSnapshot s = _facade.snapshot.value;
    final RefMoreAction? action = await showPlayerPanel<RefMoreAction>(
      context: context,
      title: '更多',
      summary: '低频功能都收在这里',
      semanticsLabel: '关闭更多设置',
      child: RefMoreSheet(
        aspectLabel: _aspectLabels[_indexOfAspect(_facade.aspectMode.value)],
        speedLabel: '${s.playbackSpeed.toStringAsFixed(2)}x',
        qualitySummary: _qualitySummary(),
        locked: _locked,
        hasEpisodes: true,
        hasLines: widget.onSwitchLine != null,
        tracksSummary: s.isInitialized ? '音频 / 字幕可切换' : '尚未就绪',
        subtitleSummary: (widget.subtitleCues?.isEmpty ?? true)
            ? '无外挂字幕'
            : '已加载字幕',
        onAction: (RefMoreAction a) => Navigator.of(context).pop(a),
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case RefMoreAction.episodes:
        await _openLibrary();
      case RefMoreAction.quality:
        await _openQuality();
      case RefMoreAction.aspect:
        await _setAspect((_indexOfAspect(_facade.aspectMode.value) + 1) % _aspectLabels.length);
      case RefMoreAction.speed:
        final List<double> speeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2, 3];
        final double now = _facade.snapshot.value.playbackSpeed;
        final int i = speeds.indexWhere((double v) => (v - now).abs() < 0.01);
        await _setSpeed(speeds[(i < 0 ? 2 : i + 1) % speeds.length]);
      case RefMoreAction.switchLine:
        widget.onSwitchLine?.call();
      case RefMoreAction.refreshSession:
        widget.onRefreshSession?.call();
      case RefMoreAction.reparse:
        widget.onReparse?.call();
      case RefMoreAction.subtitle:
        await _openSubtitlePicker();
      case RefMoreAction.audio:
        await _openTracks();
      case RefMoreAction.lock:
        _toggleLock();
    }
  }

  void _onAttitudeChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  /// 把决策器要求的方向真正下发给系统。
  ///
  /// 只在「结论变了」时调用 `SystemChrome`，避免旋转过程中反复重排；
  /// 空列表 = 不干预（交还系统/用户的方向锁）。
  void _applyOrientation(PlayerLayoutDecision decision) {
    final String key =
        decision.requestedOrientations.map((DeviceOrientation o) => o.name).join(',');
    if (key == _appliedOrientations) {
      return;
    }
    _appliedOrientations = key;
    if (decision.requestedOrientations.isEmpty) {
      SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    } else {
      SystemChrome.setPreferredOrientations(decision.requestedOrientations);
    }
    sourceLog(
      'POSTURE form=${decision.form.name} attitude=${decision.attitude.name} '
      'controls=${decision.controls.name} mirror=${decision.showMirror} '
      'axis=${decision.mirrorAxis.name} orient=${key.isEmpty ? "system" : key} '
      'confidence=${decision.confidence.toStringAsFixed(2)} '
      'reason=${decision.reason} fallback=${decision.fallbackReason ?? "none"}',
    );
  }

  /// P8 验收：把 PlayerWindowInfo 的判定落盘一次（同一状态不重复刷日志）。
  void _logWindowOnce(
    PlayerWindowInfo window,
    bool mirror, [
    PlayerLayoutDecision? decision,
  ]) {
    final Size screen = MediaQuery.sizeOf(context);
    final EdgeInsets pad = MediaQuery.paddingOf(context);
    final String key = '${window.posture}|${window.postureSource}|'
        '${window.fold}|${window.hingeAxis}|${window.layout}|$mirror|'
        '${screen.width.toStringAsFixed(1)}x${screen.height.toStringAsFixed(1)}|'
        '${decision?.form.name ?? "none"}|${decision?.mirrorAxis.name ?? "none"}';
    if (_lastWindowLog == key) {
      return;
    }
    _lastWindowLog = key;
    sourceLog(
      'PLAYERWIN posture=${window.posture.name} '
      'src=${window.postureSource.name} fold=${window.fold.name} '
      'hinge=${window.hingeAxis.name} layout=${window.layout.name} '
      'form=${decision?.form.name ?? "none"} '
      'axis=${decision?.mirrorAxis.name ?? "none"} '
      'controls=${decision?.controls.name ?? "none"} '
      'assumed=${decision?.hingeAssumed ?? false} '
      'reason=${decision?.reason ?? "none"} '
      'mirror=$mirror mq=${screen.width.toStringAsFixed(1)}x${screen.height.toStringAsFixed(1)} '
      'padTop=${pad.top.toStringAsFixed(1)} padBottom=${pad.bottom.toStringAsFixed(1)} '
      'dpr=${MediaQuery.devicePixelRatioOf(context).toStringAsFixed(2)}',
    );
  }

  /// 参考播放器的正式 UI（任务书 §5–§7）。
  Widget _refStage(PlayerWindowInfo window) {
    _wireTitleLogo();
    _scrub.begin(widget.url, headers: widget.headers);
    _ensurePalette();
    // 任务书 §3.3 / §3.4：**只有真·半折叠**才渲染镜像。
    //
    // 旧写法 `split = layout == foldedCinema` 把「外屏/合盖」也算成了半折叠
    // （外屏是靠窗口宽度启发式判出来的 foldedCinema），于是外屏也去渲染倒影，
    // 正是本轮要纠正的错误。这里改成两条与姿态/几何直接相关的判据：
    //   1) 系统真实上报的 HALF_OPEN 姿态；
    //   2) 观测到铰链且铰链是水平方向（叙事里半折叠是上下两半）。
    // 外屏（无论竖横）两条都不满足 → 走 full，不创建镜像纹理。
    // P8.2：单一布局决策器。姿态 / 方向 / 窗口 / 铰链都在这里收口，不许再散落 if。
    final FoldFeature? probeFeature = _separatingFeature(_foldSnapshot);
    final Axis? probeAxis = probeFeature == null
        ? null
        : (probeFeature.orientation.toLowerCase().contains('vertical')
              ? Axis.vertical
              : Axis.horizontal);
    final Rect? probeBounds = probeFeature == null
        ? null
        : Rect.fromLTRB(
            probeFeature.left.toDouble(),
            probeFeature.top.toDouble(),
            probeFeature.right.toDouble(),
            probeFeature.bottom.toDouble(),
          );
    final PlayerLayoutDecision decision = PlayerLayoutDecision.of(
      window,
      insets: MediaQuery.paddingOf(context),
      probeHingeAxis: probeAxis,
      probeHingeBounds: probeBounds,
      attitude: _attitude.attitude,
    );
    _applyOrientation(decision);
    final bool split = decision.showMirror;
    _logWindowOnce(window, split, decision);
    final PlayerAspectMode mode = _facade.aspectMode.value;
    final Widget surface = PlayerVideoSurface(
      controller: _facade.controller,
      aspectMode: mode,
      mediaAspect: _mediaAspect,
      videoSize: _videoSize,
      ready: _ready,
      brightness: _brightness,
    );
    final Widget mirrorSurface = PlayerVideoSurface(
      controller: _facade.controller,
      aspectMode: mode,
      mediaAspect: _mediaAspect,
      videoSize: _videoSize,
      ready: _ready,
      brightness: 1,
    );
    return RefPlayerStage(
      mode: split ? RefStageMode.split : RefStageMode.full,
      video: _withVideoSubtitle(_withGestures(surface)),
      mirror: mirrorSurface,
      snapshot: _facade.snapshot,
      palette: _palette,
      controlsVisible: _showControls,
      locked: _locked,
      title: widget.vodName,
      episodeLabel: widget.episodeName,
      logo: _logoWidget(),
      splitAxis: decision.mirrorAxis,
      preview: _seekPreview,
      scrubFrame: _scrub.frames,
      barWidth: _barWidth,
      onBarWidth: (double w) {
        if ((_barWidth.value - w).abs() > 0.5) {
          _barWidth.value = w;
        }
      },
      onScrubPreview: (Duration? at) {
        if (at == null) return;
        final Duration total = _facade.snapshot.value.duration;
        unawaited(_scrub.request(position: at, duration: total));
      },
      bufferingLabel: (_ready && _facade.snapshot.value.isBuffering)
          ? '缓冲中…'
          : null,
      onBack: () => widget.onBack(),
      onPlayPause: () => unawaited(_togglePlay()),
      onSeekBy: (int seconds) => _seekRelative(seconds * 1000),
      onSeek: _commitSeek,
      onSeekDragChanged: (bool dragging) {
        // P8.5 §3.4：拖动进度条时暂停自动隐藏，松手后重新计时。
        _hideTimer?.cancel();
        if (!dragging) {
          _scheduleHide();
        }
      },
      onToggleLock: _toggleLock,
      onSubtitle: () => unawaited(_openSubtitlePicker()),
      onAudio: () => unawaited(_openTracks()),
      onSettings: () => unawaited(_openRefMore()),
      onDisplayMode: () => unawaited(
        _setAspect((_indexOfAspect(mode) + 1) % _aspectLabels.length),
      ),
      onTapSurface: () {
        // P8.5 §3.3：锁定（隐藏其余控制）时，触摸**只负责唤醒**，不做切换，
        // 否则用户点一下又把控件藏起来，等于把自己锁死。
        if (_locked) {
          if (!_showControls) {
            setState(() => _showControls = true);
          }
          return;
        }
        setState(() => _showControls = !_showControls);
        _scheduleHide();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // UI-2C-2：每帧按真实窗口数据更新布局模型；只在状态变化时留痕（去重）。
    final MediaQueryData mq = MediaQuery.of(context);
    // UI-2C-3 修 P3-3：窗口日志带来源标记。
    // `fullscreen` = 这块绘制面就是整个渲染视图；`inset` = 分屏 / 自由窗口。
    // 说明：Flutter 侧无法把「真机折叠」与「外部工具改了尺寸」分开，
    // 两者都只是尺寸变化；真机铰链只能在 folds=hinge 时才成立。
    final FlutterView view = View.of(context);
    final Size physical = view.devicePixelRatio <= 0
        ? mq.size
        : view.physicalSize / view.devicePixelRatio;
    final bool wholeView =
        (physical.width - mq.size.width).abs() < 1.5 &&
        (physical.height - mq.size.height).abs() < 1.5;
    final PlayerWindowInfo window = PlayerWindowInfo.of(
      size: mq.size,
      orientation: mq.orientation,
      folds: <Rect>[
        for (final DisplayFeature f in mq.displayFeatures) f.bounds,
      ],
      physicalSize: physical,
      source: wholeView ? 'fullscreen' : 'inset',
      // UI-2C-4-R1：四态分类只信物理姿态；MediaQuery 的 displayFeatures
      // 在展平态（bounds=0×0）会被 Flutter 丢掉，不能当姿态来源。
      posture: _posture,
      postureSource: _postureSource,
      postureNote: _postureNote,
      // 姿态未知时（外屏不派发 DisplayFeature）用「应用是否跑在最大屏上」判断
      // 是不是被折起来了；只作回退推断，不写进 posture。
      onLargestDisplay: _onLargestDisplay,
      knownUnfoldedWidth: PlayerFoldMemory.knownUnfoldedWidth,
      knownUnfoldedShortest: PlayerFoldMemory.knownUnfoldedShortest,
      maxSize: _maxWindowSize,
      hingeOverride: _hingeRect,
      hingeAxisOverride: _hingeAxis,
      // UI-2C-6-2：D 态 50/50 要用真实可用宽度 → 扣掉左右安全区。
      safeInsets: EdgeInsets.only(
        left: mq.padding.left,
        right: mq.padding.right,
      ),
    );
    if (window.tag != _windowTag) {
      _windowTag = window.tag;
      debugPrint('PLAYER window ${window.tag}');
    }
    // 记住「展开态有多宽」：合盖时系统不给 FoldingFeature，只能靠这条回退。
    final bool expandedNow =
        _posture == PlayerPhysicalPosture.flat || _onLargestDisplay == true;
    if (expandedNow) {
      final double widthDp = mq.size.width;
      final double shortestDp = mq.size.shortestSide;
      final double? known = PlayerFoldMemory.knownUnfoldedWidth;
      final double? knownShort = PlayerFoldMemory.knownUnfoldedShortest;
      final bool wider = known == null || widthDp > known + 0.5;
      final bool longer = knownShort == null || shortestDp > knownShort + 0.5;
      if (wider || longer) {
        unawaited(PlayerFoldMemory.remember(widthDp, shortestDp: shortestDp));
      }
    }
    // 侧栏 / 全屏日志要打印真实档位，因此无条件缓存最近一次窗口信息。
    _lastWindow = window;
    // UI-2C-6-R1 §6：把窗口姿态同步给方向策略（合盖恒横屏优先）。
    _orientation.sync(
      folded: window.layout == PlayerLayoutState.foldedCinema,
      landscapeNow: window.isLandscape,
    );
    // 手势层只包住视频画面（见 `_withGestures`）：信息区 / 面板入口的按钮
    // 不能被页级手势吞掉，否则点「选集 / 线路 / 更多」只会切换控制层显隐。
    final Widget staged = AnimatedSwitcher(
      // 窗口 A/B/C/D 切换：只做一次短淡入，不缩放整幅画面，
      // 避免「换窗口时画面跳一下」；播放会话由 stage 持有，天然不重建。
      duration: PlayerMotion.window,
      switchInCurve: PlayerMotion.curveEnter,
      switchOutCurve: PlayerMotion.curveExit,
      layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
        fit: StackFit.expand,
        children: <Widget>[...previous, ?current],
      ),
      child: KeyedSubtree(
        key: ValueKey<String>(window.layout.name),
        child: switch (window.layout) {
          // P-REF：四种形态统一走参考播放器 UI（任务书 §8）。
          // 半折叠 = split（上半屏画面 + 下半屏镜像与控件），其余 = full。
          // 旧的 A/B/C/D 布局构建器保留在下方仅作回退参考，不再接线。
          PlayerLayoutState.foldedCinema ||
          PlayerLayoutState.expandedCinema ||
          PlayerLayoutState.expandedSplit ||
          PlayerLayoutState.expandedPortrait => _refStage(window),
        },
      ),
    );
    // 亮度/音量反馈叠在布局之上：只读本次手势数值，不参与布局与命中。
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        staged,
        // 字幕叠在画面之上、亮度/音量 HUD 之下：只读 snapshot，不改播放状态。
        // 竖屏 C 态的画面只占上半屏，字幕由 `_withVideoSubtitle` 贴进画面区，
        // 这里只在「整页就是画面」的布局里铺满。
        if (window.layout != PlayerLayoutState.expandedPortrait &&
            (widget.subtitleCues?.isNotEmpty ?? false))
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<PlayerSnapshot>(
                valueListenable: _facade.snapshot,
                builder:
                    (BuildContext context, PlayerSnapshot snap, Widget? _) =>
                        SubtitleOverlay(
                          cues: widget.subtitleCues!,
                          positionMs:
                              snap.position.inMilliseconds +
                              widget.subtitleDelayMs,
                          fontScale: widget.subtitleFontScale,
                        ),
              ),
            ),
          ),
        if (_levelHudKind != null)
          Positioned(
            left: _levelHudKind == _PlayerLevelKind.brightness ? 24 : null,
            right: _levelHudKind == _PlayerLevelKind.volume ? 24 : null,
            // 落在**画面区**内（不是整页中心），避免压住片名与选集入口。
            top: 120,
            child: IgnorePointer(
              child: _PlayerLevelHud(
                kind: _levelHudKind!,
                value: _levelHudValue,
              ),
            ),
          ),
      ],
    );
  }

  /// 视频手势层：单击唤出/收起控制层、双击播放暂停、长按临时倍速、
  /// 横滑预览进度、竖滑左亮度右音量。**只包视频画面**，不覆盖信息区与面板入口，
  /// 否则那些按钮的点击会被页级手势抢走（UI-2C-6 统一收口时发现的真实缺陷）。
  Widget _withGestures(Widget video) {
    return PlayerGestureLayer(
      onTap: () {
        setState(() => _showControls = !_showControls);
        if (!_locked) {
          _scheduleHide();
        }
      },
      onDoubleTap: _togglePlay,
      onLongPressStart: _startBoost,
      onLongPressEnd: _stopBoost,
      onHorizontalDragUpdate: (DragUpdateDetails details) {
        if (!_ready) {
          return;
        }
        final double delta = details.primaryDelta ?? 0;
        final Duration base = _seekPreview ?? _facade.snapshot.value.position;
        final Duration next =
            base + Duration(milliseconds: (delta * 400).round());
        final Duration clamped = next < Duration.zero
            ? Duration.zero
            : (next > _mediaDuration ? _mediaDuration : next);
        setState(() {
          _seekPreview = clamped;
          _showControls = true;
        });
      },
      onHorizontalDragEnd: () {
        final Duration? target = _seekPreview;
        if (target != null) {
          unawaited(ExpressiveHaptics.press());
          _facade.seekTo(target);
        }
        setState(() => _seekPreview = null);
        _scheduleHide();
      },
      onVerticalDragUpdate: (DragUpdateDetails details) {
        final double dy = -(details.primaryDelta ?? 0);
        final bool isLeft = details.localPosition.dx < context.size!.width / 2;
        setState(() {
          if (isLeft) {
            _brightness = (_brightness + dy / 300).clamp(0.2, 1.0);
            _levelHudValue = _brightness;
          } else {
            _volume = (_volume + dy / 300).clamp(0.0, 1.0);
            _facade.setVolume(_volume);
            _levelHudValue = _volume;
          }
          // 交互动画：拖动期间常显（数值随手指连续变化），停手 1.2s 后淡出。
          _levelHudKind = isLeft
              ? _PlayerLevelKind.brightness
              : _PlayerLevelKind.volume;
          _levelHudTimer?.cancel();
          _levelHudTimer = Timer(const Duration(milliseconds: 1200), () {
            if (mounted) {
              setState(() => _levelHudKind = null);
            }
          });
          _showControls = true;
        });
      },
      onVerticalDragEnd: _scheduleHide,
      child: video,
    );
  }

  /// 旧控件组合（四态迁移完成后已无调用方，保留用于回退排查）。
  // ignore: unused_element
  Widget _legacyStack(BuildContext context) {
    final bool glass = LiquidGlassScope.of(context);
    final Widget stack = Stack(
      fit: StackFit.expand,
      children: [
        PlayerVideoSurface(
          controller: _facade.controller,
          aspectMode: _facade.aspectMode.value,
          mediaAspect: _mediaAspect,
          videoSize: _videoSize,
          ready: _ready,
          brightness: _brightness,
        ),
        if (_showControls)
          ValueListenableBuilder<PlayerAspectMode>(
            valueListenable: _facade.aspectMode,
            builder: (context, mode, _) => PlayerTopControls(
              title: _layoutTitle,
              flag: widget.flag,
              aspectLabels: _aspectLabels,
              aspectIndex: _indexOfAspect(mode),
              locked: _locked,
              hasVod: widget.vod != null,
              onBack: widget.onBack,
              onAspectSelected: _setAspect,
              onOpenMore: () {
                unawaited(_openMore());
              },
              onToggleLock: () {
                ExpressiveHaptics.selection();
                setState(() => _locked = !_locked);
                if (!_locked) {
                  _scheduleHide();
                }
              },
              onOpenEpisodes: _openLibrary,
            ),
          ),
        // 拖动预览
        if (_seekPreview != null)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: ShapeDecoration(
                color: PlayerTokens.of(context).panelSurfaceStrong,
                shape: AppShape.all(14),
              ),
              child: Text(
                '${_formatDuration(_seekPreview!)} / -${_formatDuration(_mediaDuration - _seekPreview!)}',
                style: AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: PlayerTokens.of(context).onPanel),
              ),
            ),
          ),
        // 播放结束：只提供「重播」，不实现自动下一集（本阶段禁止）。
        if (_phase == PlayerPhase.ended)
          PlayerEndedView(
            title: _layoutTitle,
            onReplay: () {
              unawaited(ExpressiveHaptics.press());
              _facade.seekTo(Duration.zero);
              _facade.play();
            },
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
                speed: snapshot.playbackSpeed,
                glass: glass,
                isLive: widget.isLive,
                onSeek: (value) {
                  unawaited(ExpressiveHaptics.press());
                  _facade.seekTo(value);
                },
                onSpeedSelected: _setSpeed,
                onTogglePlay: _togglePlay,
                onToggleFullscreen: _toggleFullscreen,
              ),
            ),
          ),
        // 持续缓冲：来自真实 isBuffering，位置避开顶部控制条
        if (_phase == PlayerPhase.buffering && _ready)
          const PositionedDirectional(
            top: 76,
            end: 16,
            child: PlayerBufferingPill(),
          ),
        // 运行时错误：真实 errorDescription；为空时不显示任何伪造文案。
        // 用卡片形态，保留顶栏——失败了还能换线路/选集再试。
        if (_phase == PlayerPhase.failed)
          PlayerErrorView(
            message: _errorText,
            onBack: widget.onBack,
            dense: true,
            live: widget.isLive,
            actionLabel: '重试',
            onAction: widget.onRetry,
            secondaryActionLabel: '重新解析',
            onSecondaryAction: widget.onReparse,
            tertiaryActionLabel: widget.onSwitchLine != null
                ? '换一条线路'
                : (widget.onNextChannel == null ? null : '下一个频道'),
            onTertiaryAction: widget.onSwitchLine ?? widget.onNextChannel,
          ),
      ],
    );
    return stack;
  }

  /// B 态（折叠横屏）：UI-1 定稿的 Cinema 布局，数据全部来自真实状态。
  ///
  /// 只在 `layout == foldedLandscape` 时启用；A/C/D 继续走原来的控件，
  /// 保证「只迁移 B 态」这条边界不被悄悄越过。
  Widget _cinematicStage(PlayerWindowInfo window) {
    // 比例与倍速都是真实可变的：用 ValueListenable 包住布局，
    // 只在这两者变化时重建（播放进度仍由布局内部的 ValueListenableBuilder 订阅）。
    return ValueListenableBuilder<PlayerAspectMode>(
      valueListenable: _facade.aspectMode,
      builder: (context, mode, _) => PlayerLandscapeLayout(
        window: window,
        isLive: widget.isLive,
        onSwitchLine: widget.onSwitchLine ?? widget.onNextChannel,
        switchLineLabel: widget.onSwitchLine != null ? '换一条线路' : '下一个频道',
        video: _withGestures(
          PlayerVideoSurface(
            controller: _facade.controller,
            aspectMode: mode,
            mediaAspect: _mediaAspect,
            videoSize: _videoSize,
            ready: _ready,
            brightness: _brightness,
          ),
        ),
        controlsVisible: _showControls,
        locked: _locked,
        ready: _ready,
        title: widget.vodName.isEmpty ? widget.episodeName : widget.vodName,
        subtitle: _layoutSubtitle,
        flag: widget.flag,
        episodeCount: _episodeCount,
        aspectLabels: _aspectLabels,
        aspectIndex: _indexOfAspect(mode),
        preview: _seekPreview,
        phase: _phase,
        errorText: _errorText,
        snapshot: _facade.snapshot,
        onBack: widget.onBack,
        onTogglePlay: _togglePlay,
        onSeekRelative: _seekRelative,
        onSeekPreview: (target) => setState(() => _seekPreview = target),
        onSeekCommit: (target) {
          unawaited(ExpressiveHaptics.press());
          _facade.seekTo(target);
          setState(() => _seekPreview = null);
          _scheduleHide();
        },
        onSpeedSelected: _setSpeed,
        onCycleAspect: _cycleAspect,
        onOpenLibrary: _openLibrary,
        onOpenMore: _openMore,
        onToggleFullscreen: _toggleFullscreen,
        hasNext: _hasNext,
        onNext: _playNext,
        onRefreshSession: widget.onRefreshSession,
        onRetry: widget.onRetry,
        onReparse: widget.onReparse,
        onOpenAudioTracks: () => unawaited(_openTracks()),
        onToggleLock: () {
          unawaited(ExpressiveHaptics.selection());
          setState(() => _locked = !_locked);
          if (!_locked) {
            _scheduleHide();
          }
        },
        onReplay: _replay,
      ),
    );
  }

  /// 把字幕叠在**视频画面**里（竖屏 C 态专用）。
  ///
  /// 真机 2234 的教训：`PlayerStage` 的最外层 Stack 覆盖整页（画面 + 信息区），
  /// 字幕贴在它底部会掉到白色信息区，看着像"字幕跑到页面下方"。
  Widget _withVideoSubtitle(Widget child) {
    final List<SubtitleCue>? cues = widget.subtitleCues;
    if (cues == null || cues.isEmpty) return child;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        child,
        IgnorePointer(
          child: ValueListenableBuilder<PlayerSnapshot>(
            valueListenable: _facade.snapshot,
            builder: (BuildContext context, PlayerSnapshot snap, Widget? _) =>
                SubtitleOverlay(
                  cues: cues,
                  positionMs:
                      snap.position.inMilliseconds + widget.subtitleDelayMs,
                  fontScale: widget.subtitleFontScale,
                  bottomInset: 24,
                ),
          ),
        ),
      ],
    );
  }

  /// 当前线路的真实剧集组（没有就返回空表，网格自然为空）。
  List<EpisodeGroup> get _groups =>
      widget.vod?.episodeGroups ?? const <EpisodeGroup>[];

  /// 真实简介（去 HTML），没有就空串。
  String get _synopsis => playerPlainSynopsis(widget.vod?.vodContent ?? '');

  /// 竖屏视频区要用的画面比例：跟随真实档位。
  double get _effectiveAspect => switch (_facade.aspectMode.value) {
    PlayerAspectMode.auto => _mediaAspect,
    PlayerAspectMode.ratio16x9 => 16 / 9,
    PlayerAspectMode.ratio4x3 => 4 / 3,
    PlayerAspectMode.fill => _mediaAspect,
  };

  /// C 态（展开竖屏）：Cinema 竖屏信息布局 + 真实剧集网格。
  ///
  /// UI-2C-6-1：取消独立沉浸开关 —— C 态本身就是沉浸式观影结构
  /// （视频贴顶、控制层按需浮现、信息与网格固定在画面下方）。
  Widget _portraitStage(PlayerWindowInfo window) {
    return ValueListenableBuilder<PlayerAspectMode>(
      valueListenable: _facade.aspectMode,
      builder: (BuildContext context, PlayerAspectMode mode, _) =>
          PlayerPortraitLayout(
            window: window,
            isLive: widget.isLive,
            onSwitchLine: widget.onSwitchLine ?? widget.onNextChannel,
            switchLineLabel: widget.onSwitchLine != null ? '换一条线路' : '下一个频道',
            // 字幕必须叠在**画面区**内：竖屏 C 态画面只占上半屏，
            // 整页铺满会让字幕落到下方信息区（真机 2234 实测）。
            video: _withVideoSubtitle(
              _withGestures(
                PlayerVideoSurface(
                  controller: _facade.controller,
                  aspectMode: mode,
                  mediaAspect: _mediaAspect,
                  videoSize: _videoSize,
                  ready: _ready,
                  brightness: _brightness,
                ),
              ),
            ),
            aspectRatio: _effectiveAspect,
            snapshot: _facade.snapshot,
            preview: _seekPreview,
            aspectLabel: _aspectLabels[_indexOfAspect(mode)],
            title: widget.vodName,
            subtitle: _layoutSubtitle,
            synopsis: _synopsis,
            mediaInfo: widget.mediaInfo,
            groups: _groups,
            flag: widget.flag,
            currentEpisodeId: widget.episodeId,
            watches: _episodeWatches,
            controlsVisible: _showControls,
            locked: _locked,
            hasPrev: _hasPrev,
            onPrev: _playPrev,
            onRefreshSession: widget.onRefreshSession,
            ready: _ready,
            phase: _phase,
            errorText: _errorText,
            onBack: widget.onBack,
            onTogglePlay: _togglePlay,
            onSeekRelative: _seekRelative,
            onPreview: (Duration target) =>
                setState(() => _seekPreview = target),
            onSeek: _commitSeek,
            onSpeedSelected: _setSpeed,
            onCycleAspect: _cycleAspect,
            onToggleControls: () {
              if (_locked) {
                setState(() => _showControls = !_showControls);
                return;
              }
              setState(() => _showControls = !_showControls);
              _scheduleHide();
            },
            onSelectEpisode: _onGridSelect,
            onFlagSelected: _switchLine,
            onOpenLibrary: _openLibrary,
            onOpenMore: _openMore,
            onToggleFullscreen: _toggleFullscreen,
            hasNext: _hasNext,
            onNext: _playNext,
            onToggleLock: _toggleLock,
            onReplay: _replay,
            onRetry: widget.onRetry,
            onReparse: widget.onReparse,
            onOpenAudioTracks: () => unawaited(_openTracks()),
          ),
    );
  }

  /// D 态（展开横屏）：与 B/C 同一套 Cinema 架构（UI-2C-6-R1 §5.2）。
  ///
  /// 不再默认打开 50/50 侧栏：默认干净画面，选集/线路从左侧面板按需推入。
  Widget _splitStage(PlayerWindowInfo window) => _cinematicStage(window);

  /// 时间轴落位（A/C/D 与 B 态共用同一套语义：先清预览再 seek）。
  void _commitSeek(Duration target) {
    unawaited(ExpressiveHaptics.press());
    _facade.seekTo(target);
    setState(() => _seekPreview = null);
    _scheduleHide();
  }

  /// 锁定/解锁（顶栏那把锁）。
  void _toggleLock() {
    unawaited(ExpressiveHaptics.selection());
    setState(() => _locked = !_locked);
    if (!_locked) {
      _scheduleHide();
    }
  }

  /// 重播（结束态）：用户主动点「重播」。
  void _replay() {
    unawaited(ExpressiveHaptics.press());
    _restartCurrent();
  }

  /// 从 0 重播当前集。自动单集循环与手动重播共用，不产生额外触感反馈。
  void _restartCurrent() {
    _endedHandled = false;
    _facade.seekTo(Duration.zero);
    _facade.play();
  }

  /// 结束态裁决：单集循环 > 自动下一集 > 停在结束态（Batch 2）。
  ///
  /// 只由 `_onSnapshot` 在相位进入 `ended` 时调用一次，`_endedHandled` 兜住重复回调。
  void _handleEnded() {
    if (_endedHandled) {
      return;
    }
    _endedHandled = true;
    final PlaybackSettings settings = ref.read(playbackSettingsProvider);
    final PlayerEndBehavior behavior = PlaybackSequencer.resolveEnd(
      loopCurrent: settings.loopCurrent,
      autoNext: settings.autoNext,
      hasNext: _hasNext,
    );
    sourceLog(
      'SOURCE_03_B player.end behavior=${behavior.name} '
      'loop=${settings.loopCurrent} autoNext=${settings.autoNext} '
      'hasNext=$_hasNext',
    );
    switch (behavior) {
      case PlayerEndBehavior.replayCurrent:
        _restartCurrent();
      case PlayerEndBehavior.playNext:
        _playNext(haptic: false);
      case PlayerEndBehavior.stayAtEnd:
        break;
    }
  }

  /// 「更多」面板：从右侧真实位移推入，紧凑布局（UI-2C-6-R1 §4）。
  ///
  /// 比例与倍速走真实接口；全屏与锁定控制层是真实动作；
  /// 音轨/字幕/解码/HDR 没有内核接口 → 如实标未知，不做假开关。
  /// 音轨面板（P8j）：HUD 第三项的唯一落点。
  ///
  /// 面板自己读内核真实轨道、自己调切换接口；这里只负责打开，不做任何猜测。
  /// 轨道读不到/内核不支持时，面板显示真实原因（不是"点了没反应"）。
  /// 清晰度面板（P5-3-4-α）：视频质量模式的唯一入口。
  ///
  /// 状态全部交给 [PlayerQualityController]：它读内核真实轨道、按需读原生策略、
  /// 每次选择都做有界回读确认。这里只做「绑定当前播放器 + 打开面板」。
  Future<void> _openQuality() async {
    unawaited(ExpressiveHaptics.press());
    _hideTimer?.cancel();
    if (_showControls) {
      setState(() => _showControls = false);
    }
    final PlayerQualityController qc = _qualityController();
    sourceLog(
      'SOURCE_03_B player.quality open hasController=${_facade.controller != null} '
      'levels=${qc.state.levels.length} mode=${qc.state.mode.name}',
    );
    await showPlayerQualityPanel(
      context: context,
      controller: qc,
      sourceLabel: widget.vodName.isEmpty ? null : widget.vodName,
    );
  }

  /// 取得（或重建）与当前播放器实例绑定的质量控制器。
  ///
  /// 换集/切源会重建 facade，内核身份变化时控制器自己会作废状态，
  /// 但控制器实例本身复用（面板打开即刷新，不继承旧档位）。
  PlayerQualityController _qualityController() {
    final PlayerQualityController? existing = _quality;
    final VideoPlayerQualityKernel kernel =
        VideoPlayerQualityKernel(_facade.controller);
    if (existing == null) {
      final PlayerQualityController created = PlayerQualityController(kernel);
      _quality = created;
      return created;
    }
    existing.bind(kernel);
    return existing;
  }

  /// 「更多」面板里的清晰度摘要：只说已经确认过的事实。
  String _qualitySummary() {
    final PlayerQualityState? st = _quality?.state;
    if (st == null || st.loading) {
      return '读取中';
    }
    if (st.kind == PlayerQualityKind.unsupported) {
      return '不可用';
    }
    if (st.kind == PlayerQualityKind.single) {
      return '单一档位';
    }
    final PlayerQualityLevel? level = st.selectedLevel;
    final String title = level?.resolutionLabel ?? '未知分辨率';
    return switch (st.mode) {
      PlayerQualitySelectionMode.automatic => '$title · 自动',
      PlayerQualitySelectionMode.manual => '$title · 手动',
      PlayerQualitySelectionMode.unknown => title,
    };
  }

  Future<void> _openTracks({bool audio = true}) async {
    unawaited(ExpressiveHaptics.press());
    _hideTimer?.cancel();
    if (_showControls) {
      setState(() => _showControls = false);
    }
    final VideoPlayerController? controller = _facade.controller;
    sourceLog(
      'SOURCE_03_B player.tracks open hasController=${controller != null} '
      'kind=${audio ? 'audio' : 'video'}',
    );
    if (audio) {
      // P5-3-3：音轨只有一个面板，走 showPlayerPanel 的统一外壳。
      await showPlayerAudioPanel(
        context: context,
        controller: controller,
        sourceLabel: widget.flag,
      );
      return;
    }
    // 视频轨（清晰度）仍是老面板：能力边界属 P5-3-4，本轮不动。
    await Navigator.of(context).push<void>(
      _sidePanelRoute(
        fromLeft: false,
        builder: (_) => PlayerTrackSheet(
          controller: controller,
          audio: false,
          sourceLabel: widget.flag,
        ),
      ),
    );
  }

  /// 字幕来源（P8n）：打开检索页，选中一条就交给播放页下载生效。
  ///
  /// 检索词优先级与自动取字幕一致：用户填的检索词 > TMDB 原始片名 > 片名；
  /// 页面自己再搜一次，这里只负责把「当前最可能搜到的词」带过去。
  Future<void> _openSubtitlePicker() async {
    // P5-3-3：整页检索并入统一面板；面板自己检索、自己显示加载/失败，
    // 选中后回调播放页下载并生效；播放页没给 onPickSubtitle 时面板不装作可用。
    final Future<void> Function(SubtitleOffer offer)? onPick =
        widget.onPickSubtitle;
    final SubtitleSettings prefs = ref.read(subtitleSettingsProvider);
    final List<String> candidates = subtitleSearchCandidates(
      widget.vodName,
      originalTitle: widget.subtitleQuery,
      query: prefs.query,
    );
    final String initial = candidates.isEmpty
        ? widget.vodName
        : candidates.first;
    sourceLog(
      'SOURCE_03_B player.subtitle panel open kw=$initial '
      'pickable=${onPick != null}',
    );
    _hideTimer?.cancel();
    if (_showControls) {
      setState(() => _showControls = false);
    }
    await showPlayerSubtitlePanel(
      context: context,
      service: ref.read(subtitleServiceProvider),
      initialQuery: initial,
      currentLanguage: widget.subtitleLanguage,
      currentCueCount: widget.subtitleCues?.length ?? 0,
      onPick: onPick,
      onDisable: widget.onDisableSubtitle,
    );
  }

  Future<void> _openMore() async {
    unawaited(ExpressiveHaptics.press());
    _hideTimer?.cancel();
    if (_showControls) {
      setState(() => _showControls = false);
    }
    final PlayerSnapshot snap = _facade.snapshot.value;
    // 轨道摘要要显示的是「现在内核里真实有什么」，打开面板前现读一次。
    final PlayerTracks tracks = await readPlayerTracks(_facade.controller);
    if (!mounted) {
      return;
    }
    final PlaybackSettings playback = ref.read(playbackSettingsProvider);
    final _MoreResult? result = await Navigator.of(context).push<_MoreResult>(
      _sidePanelRoute(
        fromLeft: false,
        builder: (_) => PlayerMorePanel(
          aspectMode: _facade.aspectMode.value,
          speed: snap.playbackSpeed,
          host: Uri.tryParse(widget.url)?.host ?? '',
          duration: snap.duration,
          mediaAspect: _mediaAspect,
          buffered: snap.bufferFraction,
          orientationLabel: orientationLabelOf(
            _orientation.policy,
            AppStrings.of(context),
          ),
          folded: _lastWindow?.layout == PlayerLayoutState.foldedCinema,
          locked: _locked,
          tracks: tracks,
          volume: _volume,
          hasPrevious: _hasPrev,
          hasNext: _hasNext,
          episodesKnown: _episodesKnown,
          autoNext: playback.autoNext,
          loopCurrent: playback.loopCurrent,
          subtitleCount: widget.subtitleCues?.length ?? 0,
          subtitleFontScale: ref.watch(subtitleSettingsProvider).fontScale,
          subtitleDelayMs: ref.watch(subtitleSettingsProvider).delayMs,
          onVolumeChanged: (double v) {
            // 面板里拖音量：立即生效，同时同步手势音量的基准值。
            _volume = v.clamp(0.0, 1.0);
            _facade.setVolume(_volume);
            sourceLog(
              'SOURCE_03_B player.volume value=${_volume.toStringAsFixed(2)}',
            );
          },
        ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    // 「更多」只保留面板独有的动作：倍速与两个播放行为开关。
    final double? speed = result.speed;
    if (speed != null) {
      await _setSpeed(speed);
    }
    if (result.toggleLoop) {
      final notifier = ref.read(playbackSettingsProvider.notifier);
      final bool next = !ref.read(playbackSettingsProvider).loopCurrent;
      notifier.setLoopCurrent(next);
      sourceLog('SOURCE_03_B player.loop set=$next');
    }
    if (result.toggleAutoNext) {
      final notifier = ref.read(playbackSettingsProvider.notifier);
      final bool next = !ref.read(playbackSettingsProvider).autoNext;
      notifier.setAutoNext(next);
      sourceLog('SOURCE_03_B player.autonext set=$next');
    }
    if (result.openVideoTracks) {
      await _openTracks(audio: false);
    }
    // 字幕来源（P8n）：面板只说「去挑一条」，下载与生效在这里做。
    if (result.openSubtitlePicker) {
      await _openSubtitlePicker();
    }
    // 字幕字号/延迟（P8m）：面板只回传增量，累加、钳制、落盘都在这里。
    final double? fontDelta = result.subtitleFontDelta;
    if (fontDelta != null) {
      final notifier = ref.read(subtitleSettingsProvider.notifier);
      final double current = ref.read(subtitleSettingsProvider).fontScale;
      final double next = clampSubtitleFontScale(current + fontDelta);
      await notifier.setFontScale(next);
      sourceLog('SOURCE_03_B player.subtitle font=${next.toStringAsFixed(1)}');
    }
    final int? delayDelta = result.subtitleDelayDelta;
    if (delayDelta != null) {
      final notifier = ref.read(subtitleSettingsProvider.notifier);
      final int current = ref.read(subtitleSettingsProvider).delayMs;
      final int next = clampSubtitleDelay(current + delayDelta);
      await notifier.setDelay(next);
      sourceLog('SOURCE_03_B player.subtitle delay=${next}ms');
    }
  }

  /// 音轨 / 视频轨面板：读内核真实轨道，点选即切换（不重建播放器）。
  /// 结束态的「下一集」/面板里的「下一集」：只在真实存在时被调用。
  /// 当前线路里真实的下一集（按 episodeId 定位，不猜不拼）。
  Episode? get _nextEpisode =>
      PlaybackSequencer.nextEpisode(_groups, widget.flag, widget.episodeId);

  /// 当前线路里真实的上一集；第一集 / 定位失败时为 null。
  Episode? get _prevEpisode =>
      PlaybackSequencer.previousEpisode(_groups, widget.flag, widget.episodeId);

  bool get _hasNext => _nextEpisode != null;

  bool get _hasPrev => _prevEpisode != null;

  /// 是否真的拿到了当前集的选集列表：没有列表时不能谎称「已是第一集」。
  bool get _episodesKnown =>
      PlaybackSequencer.indexOf(_groups, widget.flag, widget.episodeId) >= 0;
  void _playNext({bool haptic = true}) {
    final Episode? next = _nextEpisode;
    if (next == null) {
      return;
    }
    if (haptic) {
      unawaited(ExpressiveHaptics.press());
    }
    debugPrint('PLAYER next id.len=${next.url.length} flag=${widget.flag}');
    widget.onSwitchEpisode(widget.flag, next);
  }

  /// 「上一集」：同一线路内按真实顺序回退，不跨线路、不拼 URL。
  void _playPrev() {
    final Episode? prev = _prevEpisode;
    if (prev == null) {
      return;
    }
    unawaited(ExpressiveHaptics.press());
    debugPrint('PLAYER prev id.len=${prev.url.length} flag=${widget.flag}');
    widget.onSwitchEpisode(widget.flag, prev);
  }

  /// 剧集网格点选：走页面已有的切集链路（真实 episodeId）。
  void _onGridSelect(String flag, Episode episode) {
    unawaited(ExpressiveHaptics.press());
    debugPrint(
      'PLAYER grid select flag=$flag id.len=${episode.url.length} '
      'current=${episode.url == widget.episodeId}',
    );
    widget.onSwitchEpisode(flag, episode);
  }

  /// 侧栏/信息区切线路：取该线路首集，走同一条切集链路。
  void _switchLine(String flag) {
    if (flag == widget.flag) {
      return;
    }
    for (final EpisodeGroup group in _groups) {
      if (group.flag != flag || group.episodes.isEmpty) {
        continue;
      }
      unawaited(ExpressiveHaptics.selection());
      debugPrint(
        'PLAYER line switch from=${widget.flag} to=$flag '
        'episodes=${group.episodes.length}',
      );
      widget.onSwitchEpisode(flag, group.episodes.first);
      return;
    }
  }

  /// 整条线路的真实观看状态（批量、只读）。
  Future<void> _refreshWatches() async {
    final Vod? vod = widget.vod;
    if (vod == null) {
      return;
    }
    final int token = ++_watchMapToken;
    final Map<String, EpisodeWatchInfo> result = await queryEpisodeWatches(
      ref.read(watchHistoryProvider.notifier),
      siteKey: widget.siteKey,
      vodId: vod.vodId,
      flag: widget.flag,
    );
    if (!mounted || token != _watchMapToken) {
      return;
    }
    setState(() => _episodeWatches = result);
    debugPrint(
      'PLAYER watch map flag=${widget.flag} entries=${result.length} '
      'watched=${result.values.where((EpisodeWatchInfo w) => w.state == EpisodeWatchState.watched).length}',
    );
  }

  /// 快进/快退 N 毫秒（B 态中央键）：真实 seek，先出预览再落位。
  void _seekRelative(int deltaMs) {
    final PlayerSnapshot s = _facade.snapshot.value;
    if (!s.isInitialized || !s.hasDuration) {
      return;
    }
    final int targetMs = (s.position.inMilliseconds + deltaMs).clamp(
      0,
      s.duration.inMilliseconds,
    );
    final Duration target = Duration(milliseconds: targetMs);
    setState(() => _seekPreview = target);
    unawaited(ExpressiveHaptics.press());
    _facade.seekTo(target);
    debugPrint(
      'PLAYER seek relative delta=$deltaMs from=${s.position.inMilliseconds} '
      'to=$targetMs',
    );
    // 预览卡短暂停留后收起，避免长期盖住画面。
    _seekPreviewTimer?.cancel();
    _seekPreviewTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) {
        setState(() => _seekPreview = null);
      }
    });
  }

  /// 比例循环切换（顶栏胶囊用）：自适应 → 16:9 → 4:3 → 充满 → 自适应。
  void _cycleAspect() {
    final int next =
        (_indexOfAspect(_facade.aspectMode.value) + 1) % _aspectLabels.length;
    _setAspect(next);
  }
}

/// 竖直手势的两类反馈：左亮度 / 右音量。
enum _PlayerLevelKind { brightness, volume }

/// 亮度/音量手势反馈（轻量、无文字标题）：图标 + 粗进度条 + 百分比。
///
/// 交互动画口径：
/// - 出现：160ms 从 0.9 缩放到 1.0（`easeOutCubic`），不弹跳；
/// - 变化：进度条与百分比用 90ms 线性收敛，拖动时跟手不拖影；
/// - 消失：停手 1.2s 后由舞台置空，避免在画面上长时间停留。
class _PlayerLevelHud extends StatelessWidget {
  const _PlayerLevelHud({required this.kind, required this.value});

  final _PlayerLevelKind kind;
  final double value;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final bool isBrightness = kind == _PlayerLevelKind.brightness;
    final double level = value.clamp(0.0, 1.0);
    final int percent = (level * 100).round();

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.9, end: 1),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double scale, Widget? child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        width: 124,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: ShapeDecoration(
          color: tokens.panelSurfaceStrong,
          shape: AppShape.all(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              isBrightness
                  ? Icons.light_mode_rounded
                  : (percent == 0
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded),
              size: 20,
              color: tokens.onPanel,
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: AppRadius.all(4),
              child: SizedBox(
                height: 6,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ColoredBox(color: tokens.onPanel.withValues(alpha: 0.16)),
                    FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: level,
                      child: ColoredBox(color: tokens.onPanel),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$percent%',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(
                    color: tokens.onPanel,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
