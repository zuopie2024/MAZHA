import 'dart:async';
import 'dart:ui' show DisplayFeature, FlutterView, Rect;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_api.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/line_ranker.dart';
import 'package:m3_catvod/catvod/media_plan.dart';
import 'package:m3_catvod/catvod/pan_identity.dart';
import 'package:m3_catvod/catvod/pan_line_label.dart';
import 'package:m3_catvod/catvod/position_key.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';
import 'package:m3_catvod/ui/player/controller/subtitle_carry.dart';
import 'package:m3_catvod/ui/player/widgets/subtitle_overlay.dart';
import 'package:m3_catvod/catvod/pending_playback.dart';
import 'package:m3_catvod/catvod/playback_error_diagnostics.dart';
import 'package:m3_catvod/catvod/playback_guard.dart';
import 'package:m3_catvod/catvod/playback_recovery.dart';
import 'package:m3_catvod/catvod/playback_refresh.dart';
import 'package:m3_catvod/catvod/cloud_drive_provider.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart'
    show QuarkAuthRequired, SourcePlayException;
import 'package:m3_catvod/catvod/route_context.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_bridge.dart';
import 'package:m3_catvod/dev/hls_probe.dart';
import 'package:m3_catvod/diag/diag_event.dart' hide MediaKind;
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/log_safe.dart';
import 'package:m3_catvod/diag/playback_diag.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_entry.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_hub.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_models.dart';
import 'package:m3_catvod/dev/fold_probe/fold_test_page.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/subtitle_providers.dart';
import 'package:m3_catvod/ui/immersive.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/cat_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/pan/pan_login_center.dart'
    show showPanLoginForProvider;
import 'package:m3_catvod/ui/player/controller/player_facade.dart';
import 'package:m3_catvod/ui/player/controller/player_orientation.dart';
import 'package:m3_catvod/ui/player/controller/player_quality.dart';
import 'package:m3_catvod/ui/player/controller/player_snapshot.dart';
import 'package:m3_catvod/ui/player/controller/player_state_mapper.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/controller/playback_error_text.dart';
import 'package:m3_catvod/ui/player/controller/playback_sequencer.dart';
import 'package:m3_catvod/ui/player/player_fold_memory.dart';
import 'package:m3_catvod/ui/player/player_palette.dart';
import 'package:m3_catvod/ui/player/player_theme.dart';
import 'package:m3_catvod/ui/player/player_watch_status.dart';
import 'package:m3_catvod/ui/player/player_window.dart';
import 'package:m3_catvod/ui/player/stage_v2/aspect_cycle.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_more_sheet.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';
import 'package:m3_catvod/ui/player/player_layout_decision.dart';
import 'package:m3_catvod/ui/player/player_logo_title.dart';
import 'package:m3_catvod/ui/player/player_attitude.dart';
import 'package:m3_catvod/ui/player/controller/screen_brightness.dart';
import 'package:m3_catvod/ui/player/controller/player_level_gesture.dart';
import 'package:m3_catvod/ui/player/controller/system_volume.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_level_slider.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_player_stage.dart';
import 'package:m3_catvod/ui/player/stage_v2/scrub_preview.dart';
import 'package:m3_catvod/ui/system_overlay.dart';
import 'package:m3_catvod/ui/player/widgets/player_media_info.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/app_strings.dart';
import 'panels/player_audio_panel.dart';
import 'panels/player_episodes_panel.dart';
import 'panels/player_panel.dart';
import 'panels/player_quality_panel.dart';
import 'panels/player_subtitle_panel.dart';
import 'panels/track_text.dart';
import 'widgets/player_time_label.dart';

import 'package:m3_catvod/ui/feedback/message_capsule.dart';

import 'controller/next_line.dart';
import 'controller/player_hud_actions.dart';
import '../../l10n/player_option_strings.dart';

import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart'
    show sanitizeErrorText;
import 'package:m3_catvod/ui/player/stage_v2/ref_logo.dart';
import 'package:m3_catvod/ui/player/player_logo_url.dart';

part 'layouts/player_landscape_layout.dart';
part 'layouts/player_portrait_layout.dart';
part 'panels/player_library_panel.dart';
part 'panels/player_option_sheets.dart';
part 'panels/player_track_panel.dart';
part 'widgets/player_bottom_controls.dart';
part 'widgets/player_buffering_pill.dart';
part 'widgets/player_center_controls.dart';
part 'widgets/player_ended_view.dart';
part 'widgets/player_episode_grid.dart';
part 'widgets/player_error_view.dart';
part 'widgets/player_gesture_layer.dart';
part 'widgets/player_info_panel.dart';
part 'widgets/player_loading_view.dart';
part 'widgets/player_progress_bar.dart';
part 'widgets/player_stage.dart';
part 'widgets/player_status_overlay.dart';
part 'widgets/player_timeline.dart';
part 'widgets/player_top_bar.dart';
part 'widgets/player_top_controls.dart';
part 'widgets/player_hud_bar.dart';
part 'widgets/player_video_surface.dart';

/// 四态共用的一组比例档位名（顶栏胶囊、传输条、布局都读它）。
const List<String> kAspectLabels = <String>['自适应', '16:9', '4:3', '充满'];

/// 播放页：内核 `playerContent(flag, id)` → ExoPlayer。
///
/// 交互（对齐 FlClash 那种「浮层控制条 + 手势」的手感）：
/// - 单击：显隐控制层；**双击：播放/暂停**
/// - 左右拖动：快进/快退（松手才 seek，先出预览）
/// - 左半屏上下滑：亮度（遮罩模拟）；右半屏上下滑：音量
/// - 底部玻璃控制条：播放/暂停、进度、倍速、选集、全屏
/// - 传了 `vod` 时可切线路 / 选集，不用退回详情页
///
/// 结构（UI-2A）：这里只做**页面级**的事 —— 取数、路由上下文日志、观看记录、
/// 切线路/选集；播放状态与控件分别落在 `PlayerStage` 与 `widgets/` 下。
class PlayerView extends ConsumerStatefulWidget {
  const PlayerView({
    super.key,
    required this.siteKey,
    required this.flag,
    required this.episodeId,
    required this.vodName,
    this.subtitleQuery = '',
    required this.episodeName,
    this.episodeUrl,
    this.vod,
    this.route,
    this.isLive = false,
    this.hasNextChannel = false,
    this.initialContent,
  });

  final String siteKey;
  final String flag;

  /// 直播频道：不写观看记录、不存播放进度。
  ///
  /// 直播没有「续播」语义；不区分的话「我的 → 继续观看」会被频道名占满，
  /// 观看记录里也会混进一堆 `CCTV1 · 还剩 1 分钟`。
  final bool isLive;

  /// 直播：同一分组里还有下一个频道 —— 失败卡上给「下一个频道」入口。
  final bool hasNextChannel;

  /// 当前集的身份（与内核/历史同一口径）。选集高亮与观看记录都用它。
  final String episodeId;

  /// 真正下发给播放器的地址；当前站点的身份与地址一致，留空表示同 [episodeId]。
  final String? episodeUrl;

  /// 影视名（真实 `Vod.vodName`）与当前集名（真实 `Episode.name`），分开传，不再拼字符串。
  final String vodName;

  /// 字幕检索的原始片名（P8h+，可为空）：优先用它，再退回 [vodName]。
  final String subtitleQuery;
  final String episodeName;
  final Vod? vod;

  /// S9：这次播放的路由身份（站点/轨道/指纹/线路）。没有就是 null，不做推断。
  final RouteContext? route;

  /// 已解析好的首帧播放数据（兼容性认证 harness 使用）。
  ///
  /// 有状态站源的 `playerContent` 可能只能成功一次：若验证程序先解析一遍再
  /// 进播放页，第二次请求会得到空地址，造成“解析成功但播放失败”的假象。
  /// 仅在首个 query 上使用；切集/换线后仍走正常 `playerProvider`。
  final PlayerContent? initialContent;

  @override
  ConsumerState<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends ConsumerState<PlayerView> {
  /// 当前播放上下文：切线路/选集后仍保留站点与指纹，只换 flag 与 episode。
  RouteContext? get _context =>
      widget.route?.copyWith(flag: _flag, episodeUrl: _episodeId);

  late String _flag = widget.flag;
  late String _episodeId = widget.episodeId;
  late String _episodeUrl = widget.episodeUrl ?? widget.episodeId;
  late String _episodeName = widget.episodeName;

  /// P5-3-2：**已确认在播**的那一集（`episode.url`）。
  ///
  /// 只有播放器 facade 就绪（地址取到、播放器建起来）才置位；切集失败或还在
  /// 加载时它停留在旧的一集 —— 面板据此区分「正在播放 / 正在加载 / 切换失败」，
  /// 不用 `_episodeId`（那是**请求**的集）冒充「已经在播」。
  String? _confirmedEpisodeUrl;

  /// 正在加载的目标集；为空表示没有在途切集。
  String? _pendingEpisodeUrl;

  /// 最近一次切集失败落在哪一集、原因（已脱敏），供面板如实展示。
  String? _failedEpisodeUrl;
  String? _switchError;

  bool _loggedContext = false;

  /// Batch 2：会话代数。只重建播放器（同 URL / 同集 / 同线路）时 +1，
  /// 让 `PlayerStage` 按新 key 重建，从而拿到新的 ExoPlayer 实例。
  int _sessionEpoch = 0;

  /// 失败重试计数：同一集最多 3 次，切集后归零，避免无限重试。
  int _attempts = 0;
  bool _reparsing = false;
  String _attemptKey = '';

  /// B2：播放任务代数。新的选集/内容开始时 +1，用于拒绝过期的刷新结果。
  int _taskGeneration = 0;

  /// B2：最近一次成功刷新得到的播放数据，只对同一 queryKey 生效。
  String? _refreshedKey;
  PlayerContent? _refreshedContent;
  String? _reparseError;
  String? _primedQueryKey;

  /// B2：当前播放位置（毫秒）。换线/刷新重建舞台时用于续播；新任务归零。
  int _livePositionMs = 0;
  String? _resumeCarryKey;
  int _resumeCarryMs = 0;

  /// B2：同一会话 epoch 内只处理一次错误，避免错误风暴重复消耗恢复预算。
  String _errorHandledKey = '';

  /// B2：换线预取在途标记，避免并发切换多条线路。
  bool _lineSwitchInFlight = false;

  /// C2：本轮播放任务的恢复预算（次数 + 窗口）。自动换线/刷新/重建引擎
  /// 共享同一份；只有新的播放任务（选集/新内容）才重置。
  final RecoveryBudget _recovery = RecoveryBudget();

  /// C4：本轮会话内每条线路的失败次数。只用于排序与「别再自动回到它」。
  final Map<String, int> _lineFailures = <String, int>{};

  /// C1：播放页生命周期内复用的内核 API 引用（dispose 里不能再读 ref）。
  CatVodApi? _api;

  /// 用户手点过的线路。非空时自动恢复不得覆盖用户选择。
  String? _manualFlag;

  /// 页面级错误（取数失败 / 地址为空）时没有 `PlayerStage`，
  /// 也就没人负责把方向从横屏恢复回来 —— 这里补一次，且只做一次。
  bool _orientationRestored = false;

  /// 网盘线路缺授权时的动作：弹这一家的原生二维码，扫码成功回来后
  /// invalidate 同一个 playerProvider，让它按原站点/线路/目标原样重放 —— 用户
  /// 不需要退回列表再点一次。
  Future<void> _authorizePlayback(
    PanProvider provider,
    PlayerQuery query,
  ) async {
    debugPrint('PAN auth open provider=${panProviderId(provider)}');
    final bool? ok = await showPanLoginForProvider(context, provider);
    if (!mounted) {
      return;
    }
    debugPrint(
      'PAN auth result provider=${panProviderId(provider)} ok=${ok == true}',
    );
    if (ok == true) {
      // E-W1：授权回来后取出之前记下的同一条待恢复请求（只取同一条，取不到就是
      // 过期/已被别的剧集覆盖 —— 那种情况不重放，避免串集）。
      final PendingPlaybackContext? pending = ref
          .read(pendingPlaybackProvider.notifier)
          .take(query);
      debugPrint('SOURCE_03_C pending.resume ${pending?.toString() ?? "none"}');
      // 换了凭据：重取同一个播放请求，成功就接着看，失败仍落在错误页上。
      ref.invalidate(playerProvider(query));
    } else {
      // 用户取消：把请求清掉，后台不会自己再发起。
      ref.read(pendingPlaybackProvider.notifier).clear();
    }
  }

  /// 从播放错误中取回「哪一家需要授权」。分享播放的 provider 藏在
  /// [SourcePlayException.cause] 里；错误消息本身不含任何凭据。
  PanProvider? _panAuthProviderFor(Object error) {
    final Object? cause = error is SourcePlayException ? error.cause : error;
    if (cause is! CloudDriveException || !cause.needsAuth) {
      return null;
    }
    return switch (cause.providerId) {
      'quark' => PanProvider.quark,
      'aliyun' => PanProvider.aliyun,
      'baidu' => PanProvider.baidu,
      'uc' => PanProvider.uc,
      'pan115' => PanProvider.pan115,
      _ => null,
    };
  }

  void _restoreOrientation() {
    if (_orientationRestored) {
      return;
    }
    _orientationRestored = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 空列表 = 交回系统（尊重旋转锁）；不要用 DeviceOrientation.values。
      SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      debugPrint('PLAYER page restore orientation (error path)');
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialContent != null) {
      _primedQueryKey = _queryKeyOf(_query);
    }
    // P8.2：进播放页不再锁竖屏。方向交给系统与窗口约束决定，
    // 播放器自己按 PlayerLayoutDecision 重新排布（旋转不重建控制器）。
    unawaited(
      SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]),
    );
    debugPrint(
      'PLAYER page create site=${widget.siteKey} flag=$_flag '
      'vod.len=${widget.vodName.length} ep.len=${_episodeName.length} '
      'id.len=${_episodeId.length}',
    );
    // P2-08B1：一次播放操作 = 一个诊断会话。只写本地诊断文件，
    // 不带 URL 与参数值；sid 由 PlaybackDiag 生成，与业务无关。
    _api = ref.read(catVodRepositoryProvider).api;
    unawaited(_logProxyState('enter'));
    final PlaybackDiag diag = PlaybackDiag.instance;
    diag.startSession(site: widget.siteKey, flag: _flag);
    diag.emit(
      DiagEvent.sourceSelected,
      stage: DiagStage.resolve,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'id_kind': 'episode',
        'id_len': _episodeId.length,
      },
    );
    diag.emit(
      DiagEvent.playerStarted,
      stage: DiagStage.playback,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{'ep_len': _episodeName.length, 'ms': 0},
    );
  }

  @override
  void dispose() {
    debugPrint(
      'PLAYER page dispose site=${widget.siteKey} flag=$_flag '
      'id.len=${_episodeId.length}',
    );
    // P2-08B1/P2-08B2-1：页面退出即结束会话（只记时长与原因）。
    // `endSession` 对同一 sid 幂等：重复 dispose / 重复退出不会重复记录。
    unawaited(_logProxyState('exit'));
    _guardListener?.call();
    _guardListener = null;
    _guardClock?.stop();
    final PlaybackDiag closer = PlaybackDiag.instance;
    closer.endSession('dispose');
    // P8.1：退出时记一次图片缓存水位 —— 用来区分「正常缓存」与「真正泄漏」。
    final ImageCache cache = PaintingBinding.instance.imageCache;
    sourceLog(
      'SOURCE_03_D memcache stage=exit '
      'images=${cache.currentSize} '
      'bytes=${cache.currentSizeBytes} '
      'live=${cache.liveImageCount} '
      'pending=${cache.pendingImageCount}',
    );
    super.dispose();
  }

  /// C1：记录本地代理的真实状态（端口 / 在途流 / 连接数）。
  ///
  /// 进页面与出页面各记一条：退出后 `streams/conns` 应归零，端口不再监听。
  Future<void> _logProxyState(String stage) async {
    // dispose 时 widget 已卸载，`ref.read` 会抛 Bad state；
    // 所以 api 在 initState 里就抓在字段上。
    final CatVodApi? api = _api;
    if (api == null) {
      return;
    }
    try {
      final ProxyStatus? status = await api.proxyStatus();
      sourceLog(
        'SOURCE_03_D proxy.state stage=$stage '
        '${status == null ? 'unavailable' : status.summary()}',
      );
    } on Object catch (error) {
      sourceLog('SOURCE_03_D proxy.state stage=$stage error=$error');
    }
  }

  void _switchTo(
    String flag,
    Episode episode, {
    bool manual = false,
    bool lineSwitch = false,
  }) {
    ExpressiveHaptics.selection();
    // P2-08B1：切集/换线是同一会话内的新 epoch，不新开会话。
    PlaybackDiag.instance.nextEpoch();
    // 换集必须清掉上一集的字幕：cue 的时间轴是按上一集算的，套到新一集上
    // 会对不上（真机上表现为「字幕内容跟画面无关」）；同时把 `_subtitleTried`
    // 复位，新一集才有机会重新取一次。
    final bool episodeChanged = _subtitleCarry.isEpisodeChange(
      previousUrl: _episodeUrl,
      nextUrl: episode.url,
    );
    final bool flagChanged = flag != _flag;
    // 换线必须“还是同一集”：用户在同一张选集面板里连线路带剧集一起换，
    // 属于新的播放任务（新预算、新进度），不能把上一集的进度带过去。
    final bool isLineSwitch = !episodeChanged && (lineSwitch || flagChanged);
    if (isLineSwitch) {
      // B2：换线属于同一个播放任务（同一集 / 同一线路族），恢复预算继续
      // 累计，不因为换了 flag 就清零；进度由 carry 带到新线路的同一个位置键。
      _resumeCarryKey = _resumeKeyFor(flag, episode.url);
      _resumeCarryMs = _livePositionMs;
    } else {
      // 新播放任务（换集 / 用户重新选内容）：预算与进度从头开始。
      _recovery.beginNewTask();
      _livePositionMs = 0;
      _resumeCarryKey = null;
      _resumeCarryMs = 0;
    }
    _taskGeneration++;
    _refreshedKey = null;
    _refreshedContent = null;
    _reparseError = null;
    _errorHandledKey = '';
    if (manual) {
      _manualFlag = flag;
    }
    setState(() {
      _flag = flag;
      _episodeId = episode.url;
      _episodeUrl = episode.url;
      _episodeName = episode.name;
      _attempts = 0;
      _attemptKey = '';
      // P5-3-2：新的目标集进入「加载中」；上一集的失败原因作废。
      // `_confirmedEpisodeUrl` 在这里**不动** —— 只有真的播起来才更新。
      _pendingEpisodeUrl = episode.url;
      _failedEpisodeUrl = null;
      _switchError = null;
      if (episodeChanged) {
        _subtitle = null;
        _subtitleTried = false;
      }
    });
    if (episodeChanged) {
      sourceLog(
        'SUBTITLE reset reason=episode_change ep=${logDescribeRef(episode.url)} '
        'manual=${_subtitleCarry.hasManual ? 'kept' : 'auto'}',
      );
      unawaited(_loadSubtitle());
    }
    sourceLog(
      'SOURCE_03_D line.select flag=$_flag manual=$manual '
      'pinned=${_manualFlag ?? '-'}',
    );
    final RouteContext? ctx = _context;
    if (ctx != null) {
      debugPrint('ROUTECTX stage=LINE_SWITCH ${ctx.tag}');
    }
  }

  /// 当前播放请求的身份（站点 / 线路 / 集）。三种会话动作都以它为准。
  /// 直链持续低速 → 已请求「换壳内 /chunk 取流」。一旦置位就不再自动改回，
  /// 避免代理本身不畅时来回跳；换集/换线路由 [_switchTo] 重置。
  bool _forceProxy = false;

  /// P8h：字幕轨道。为空表示这一集没有字幕（或用户关掉了）。
  SubtitleTrack? _subtitle;

  /// 只尝试一次，失败不反复重试（字幕取不到不该拖慢播放）。
  bool _subtitleTried = false;

  /// 换集时字幕怎么处置（清旧 cue + 记住手选那条），判定在 `SubtitleCarry` 里。
  final SubtitleCarry _subtitleCarry = SubtitleCarry();

  /// 用户设过的倍速/画面比例：舞台按 `flag|episodeId|epoch` 建 key，
  /// 换集等于整块重建，所以这两个值必须记在**这一层**，重建后再喂回舞台，
  /// 否则连看剧集时每换一集都要重新点一次 1.5×。
  double _preferredSpeed = 1.0;
  int _preferredAspectIndex = 0;

  /// 直链低速采样会话（只看时间域：缓冲前沿增长 vs 播放速度）。
  PlaybackGuard? _guard;
  Stopwatch? _guardClock;
  VoidCallback? _guardListener;

  /// 站源是否走 jar 蜘蛛：命中 `csp_` 前缀即视为 jar 线路（与 SiteCompat 一致）。
  bool get _isJarSpider => widget.siteKey.startsWith('csp_');

  /// 是否网盘直链：夸克/阿里站点，或本集 id 是网盘规范身份。
  bool get _isDriveCdn =>
      widget.siteKey.startsWith('quark') ||
      widget.siteKey == 'aliyun' ||
      panCanonicalId(_episodeId) != null;

  /// P8h：按用户偏好自动取一次字幕。
  ///
  /// 三条纪律：只在开启时取、失败只记日志不弹窗、不阻塞起播（异步且不 await 播放）。
  Future<void> _loadSubtitle() async {
    if (_subtitleTried) {
      return;
    }
    _subtitleTried = true;
    // 用户已经挑过一条字幕：换集时沿用它，而不是重新按片名猜一条。
    final SubtitleOffer? manual = _subtitleCarry.offerForReload();
    if (manual != null) {
      await _applySubtitleOffer(manual, silent: true);
      return;
    }
    final SubtitleSettings prefs = ref.read(subtitleSettingsProvider);
    final List<String> candidates = subtitleSearchCandidates(
      widget.vodName,
      originalTitle: widget.subtitleQuery,
      query: prefs.query,
    );
    if (!prefs.enabled || candidates.isEmpty) {
      return;
    }
    final SubtitleService service = ref.read(subtitleServiceProvider);
    try {
      List<SubtitleOffer> offers = const <SubtitleOffer>[];
      String keyword = candidates.first;
      for (final String candidate in candidates) {
        keyword = candidate;
        offers = await service.search(candidate);
        if (offers.isNotEmpty) {
          break;
        }
      }
      final SubtitleOffer? offer = pickPreferredOffer<SubtitleOffer>(
        offers,
        labelOf: (SubtitleOffer o) => o.language,
        downloadsOf: (SubtitleOffer o) => o.downloads ?? 0,
        preference: prefs.language,
      );
      if (offer == null) {
        sourceLog('SUBTITLE none kw=$keyword offers=${offers.length}');
        return;
      }
      final SubtitleTrack track = await service.load(offer);
      if (!mounted) {
        return;
      }
      setState(() => _subtitle = track);
      sourceLog(
        'SUBTITLE ok kw=$keyword lang=${track.language} cues=${track.cues.length} '
        'fallback=${track.usedFallbackDecode} truncated=${track.truncated}',
      );
    } on SubtitleException catch (error) {
      sourceLog('SUBTITLE fail code=${error.code} detail=${error.detail}');
    } catch (error) {
      sourceLog('SUBTITLE fail $error');
    }
  }

  /// P8n：用户在字幕来源页选了一条候选字幕，这里负责下载、解码、生效。
  ///
  /// 与自动取字幕的区别只有来源：这里用的是用户明确点选的那一条，
  /// 不再按语言偏好重排；失败照样只记日志 + 提示，不静默装作成功。
  /// 关闭当前字幕（P5-3-3）：清 cue 与手选记忆，但**不改**用户的自动取字幕偏好。
  ///
  /// 面板关的是「这一条字幕」，不是「以后都不要字幕」——后者在播放设置里。
  Future<void> _disableSubtitle() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _subtitle = null;
      _subtitleTried = false;
    });
    _subtitleCarry.forget();
    sourceLog('SUBTITLE clear reason=user_disable');
  }

  /// 调试构建里若选了 HLS 测试源，就用它替换真实地址（正式构建恒等于 [url]）。
  ///
  /// 只用编译期 `kHlsProbe` + 固定预置源，不提供任意 URL 输入；默认构建里
  /// 整个分支被消掉，`hlsProbeSelection` 也恒为 null。
  String _probeUrlOr(String url) {
    if (!kHlsProbe) {
      return url;
    }
    final HlsProbePreset? probe = hlsProbeSelection.value;
    if (probe == null) {
      return url;
    }
    sourceLog(
      'SOURCE_03_B hlsprobe source=${probe.id} variants=${probe.variants}',
    );
    return probe.url;
  }

  Future<void> _applySubtitleOffer(
    SubtitleOffer offer, {
    bool silent = false,
  }) async {
    final SubtitleService service = ref.read(subtitleServiceProvider);
    try {
      final SubtitleTrack track = await service.load(offer);
      if (!mounted) {
        return;
      }
      setState(() => _subtitle = track);
      _subtitleCarry.remember(offer);
      sourceLog(
        'SUBTITLE manual lang=${track.language} cues=${track.cues.length} '
        'fallback=${track.usedFallbackDecode} truncated=${track.truncated} '
        'silent=$silent',
      );
      if (!silent) {
        AppFeedback.info(
          context,
          '已切换字幕：${track.language.isEmpty ? '未标注语言' : track.language}',
        );
      }
    } on SubtitleException catch (error) {
      sourceLog(
        'SUBTITLE manual fail code=${error.code} detail=${error.detail}',
      );
      if (mounted) {
        AppFeedback.info(context, '这条字幕下载失败：${error.code}');
      }
    } catch (error) {
      sourceLog('SUBTITLE manual fail $error');
      if (mounted) {
        AppFeedback.info(context, '这条字幕加载失败');
      }
    }
  }

  void _bindPlaybackGuard(PlayerFacade facade) {
    // P5-3-2：facade 就绪 = 这一集的地址取到了、播放器建起来了。
    // 这是「切集成功」的唯一判定点：只有这里才把 `_episodeUrl` 认成「正在播放」，
    // 面板的 selected 语义与「正在播放」播报都读它。
    _confirmEpisodePlaying();
    _guardClock?.stop();
    _guardClock = Stopwatch()..start();
    _guard = PlaybackGuard();
    sourceLog(
      'PLAYER guard bind site=${widget.siteKey} drive=$_isDriveCdn '
      'jar=$_isJarSpider forceProxy=$_forceProxy',
    );
    _guardListener?.call();
    void onTick() => _onGuardTick(facade);
    facade.snapshot.addListener(onTick);
    _guardListener = () => facade.snapshot.removeListener(onTick);
    // P8h：播放器就绪后才去取字幕，取不到不影响播放。
    unawaited(_loadSubtitle());
  }

  /// 记录「这一集已经在播」并清掉在途标记。
  ///
  /// 只改字段、不 `setState`：它只影响下一次打开选集面板时读到的快照，
  /// 不参与本帧构建；在 `onFacadeReady` 回调里触发重建反而可能踩到 build 中 setState。
  void _confirmEpisodePlaying() {
    // B2：这一次播起来了 —— 清掉错误去重标记；有实质播放进展时按窗口
    // 开启新一轮恢复预算（同窗口内不续命，避免「恢复一次播几秒就重置」）。
    _errorHandledKey = '';
    _recovery.noteProgress(DateTime.now());
    final bool changed =
        _confirmedEpisodeUrl != _episodeUrl ||
        _pendingEpisodeUrl != null ||
        _switchError != null;
    if (!changed) {
      return;
    }
    // 恢复成功：同集重试计数重新开始（自动恢复次数仍由 RecoveryBudget 约束）。
    _attempts = 0;
    _attemptKey = '';
    _confirmedEpisodeUrl = _episodeUrl;
    _pendingEpisodeUrl = null;
    _failedEpisodeUrl = null;
    _switchError = null;
    sourceLog('PLAYER episode.confirm ep=${logDescribeRef(_episodeUrl)}');
  }

  /// 切集失败：清掉在途标记、记下失败的是哪一集与脱敏原因。
  ///
  /// 只改字段（理由同 [_confirmEpisodePlaying]）：面板下一次打开时读到真实状态。
  void _markEpisodeSwitchFailed(String message) {
    final String reason = sanitizeErrorText(message, maxLength: 120);
    _pendingEpisodeUrl = null;
    _failedEpisodeUrl = _episodeUrl;
    _switchError = reason;
    sourceLog(
      'PLAYER episode.fail ep=${logDescribeRef(_episodeUrl)} '
      'confirmed=${_confirmedEpisodeUrl == null ? '-' : 'kept'} '
      'reason=${logDescribeRef(reason)}',
    );
  }

  /// 每 ≥500ms 采一次：缓冲前沿涨了多少、播放器是否在缓冲。
  ///
  /// 只有「网盘直链 + jar 蜘蛛 + 还没换过壳内取流」三条同时成立才可能触发；
  /// 触发后把 [_forceProxy] 置位并 invalidate 同一个 provider，由
  /// `forceProxy` 走壳内 serve host 的 `/chunk`。
  void _onGuardTick(PlayerFacade facade) {
    final PlaybackGuard? guard = _guard;
    final Stopwatch? clock = _guardClock;
    if (guard == null || clock == null || !mounted) {
      return;
    }
    final Duration elapsed = clock.elapsed;
    if (elapsed < const Duration(milliseconds: 500)) {
      return;
    }
    clock.reset();
    final PlayerSnapshot snapshot = facade.snapshot.value;
    final PlaybackGuardAction action = guard.recordBufferedAdvance(
      buffered: snapshot.bufferedPosition,
      elapsed: elapsed,
      buffering: snapshot.isBuffering,
      playbackSpeed: snapshot.playbackSpeed,
      isDriveCdn: _isDriveCdn,
      isJarSpider: _isJarSpider,
      alreadyRetried: _forceProxy,
    );
    if (action != PlaybackGuardAction.switchToChunk) {
      return;
    }
    sourceLog(
      'PLAYER guard switch=chunk ${guard.toString()} '
      'flag=$_flag buffered=${snapshot.bufferedPosition.inSeconds}s',
    );
    guard.reset();
    setState(() => _forceProxy = true);
  }

  ({String siteKey, String flag, String id, bool forceProxy}) get _query => (
    siteKey: widget.siteKey,
    flag: _flag,
    id: _episodeId,
    forceProxy: _forceProxy,
  );

  String _queryKeyOf(
    ({String siteKey, String flag, String id, bool forceProxy}) query,
  ) => '${query.siteKey}|${query.flag}|${query.id}|${query.forceProxy}';

  String _resumeKeyFor(String flag, String episodeId) => playbackPositionKey(
    siteKey: widget.siteKey,
    flag: flag,
    episodeUrl: episodeId,
  );

  /// B2：同一 query 下，优先使用最近一次成功刷新得到的播放数据。
  PlayerContent? _effectiveContent(
    ({String siteKey, String flag, String id, bool forceProxy}) query,
    PlayerContent? fallback,
  ) {
    if (_refreshedKey == _queryKeyOf(query) && _refreshedContent != null) {
      return _refreshedContent;
    }
    return fallback;
  }

  /// 重试：只重建播放器会话，重取同一个地址；同集最多 3 次。
  void _retryPlayback() {
    if (_attemptKey != '$_flag|$_episodeId') {
      _attemptKey = '$_flag|$_episodeId';
      _attempts = 0;
    }
    if (_attempts >= 3) {
      debugPrint('PLAYER retry blocked attempts=$_attempts key=$_attemptKey');
      ExpressiveFeedback.error(context, '已重试 3 次仍未成功，换一条线路或重新解析试试');
      return;
    }
    _attempts++;
    sourceLog(
      'SOURCE_03_B player.retry attempt=$_attempts '
      'flag=$_flag ep.len=${_episodeId.length}',
    );
    setState(() => _sessionEpoch++);
  }

  /// 刷新：重建播放器会话，影片 / 集 / 线路都不变，也不重新取地址。
  void _refreshSession() {
    sourceLog('SOURCE_03_B player.session.refresh epoch=$_sessionEpoch');
    setState(() => _sessionEpoch++);
  }

  /// 重新解析：真的向站源 / 网盘重取当前集播放地址（不是复制旧直链）。
  /// 夸克链路会走 `_playQuark` 重新换直链，不清授权、不改 `quark:file:<fid>`。
  ///
  /// 重取完成后必须再重建一次播放器会话：否则地址虽然刷新了，播放器仍挂在
  /// 旧会话上（真机验证时确实出现了「解析了但没重播」）。`_reparsing` 防连点。
  Future<void> _reparse() async {
    if (_reparsing) {
      return;
    }
    _reparsing = true;
    final int generation = _taskGeneration;
    final ({String siteKey, String flag, String id, bool forceProxy}) query =
        _query;
    final String queryKey = _queryKeyOf(query);
    final PlayerContent? current = _effectiveContent(
      query,
      ref.read(playerProvider(query)).asData?.value,
    );
    sourceLog(
      'SOURCE_03_B player.reparse flag=$_flag ep.len=${_episodeId.length}',
    );
    try {
      // B2：直接向仓库重取当前集地址。不要 ref.refresh(playerProvider)：
      // 它会把正在播放的 provider 置成 error，从而用错误页顶掉当前舞台。
      final PlayerContent refreshed = await ref
          .read(catVodRepositoryProvider)
          .player(
            siteKey: query.siteKey,
            flag: query.flag,
            id: query.id,
            forceProxy: query.forceProxy,
          )
          .timeout(const Duration(seconds: 25));
      if (!mounted) {
        return;
      }
      if (generation != _taskGeneration || queryKey != _queryKeyOf(_query)) {
        sourceLog('SOURCE_03_B player.reparse stale ignored');
        return;
      }
      final PlaybackRefreshResult planned = planPlaybackRefresh(
        current: current,
        refreshed: refreshed,
      );
      if (!planned.applied) {
        final String reason = planned.error ?? '刷新失败';
        setState(() => _reparseError = reason);
        sourceLog(
          'SOURCE_03_B player.reparse rejected reason=${logDescribeRef(reason)}',
        );
        ExpressiveFeedback.info(context, '重新解析失败：$reason');
        return;
      }
      final PlayerContent fresh = planned.content!;
      final String freshUrl = fresh.url.isNotEmpty ? fresh.url : fresh.playUrl;
      setState(() {
        _refreshedKey = queryKey;
        _refreshedContent = fresh;
        _reparseError = null;
        _attempts = 0;
        _attemptKey = '';
        _pendingEpisodeUrl = _episodeUrl;
        _failedEpisodeUrl = null;
        _switchError = null;
        _errorHandledKey = '';
        // 重建舞台会再次读 initialPosition：把当前播放位置带过去，不闪回 0。
        _resumeCarryKey = _resumeKeyFor(_flag, _episodeId);
        _resumeCarryMs = _livePositionMs;
        _sessionEpoch++;
      });
      sourceLog(
        'SOURCE_03_B player.reparse ok changed=${planned.changed} '
        'url.len=${freshUrl.length} parse=${fresh.parse} '
        'hdr=${fresh.header.length}',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      if (generation != _taskGeneration || queryKey != _queryKeyOf(_query)) {
        sourceLog('SOURCE_03_B player.reparse stale failure ignored');
        return;
      }
      final String reason = sanitizeErrorText('$error', maxLength: 120);
      setState(() => _reparseError = reason);
      sourceLog(
        'SOURCE_03_B player.reparse failed reason=${logDescribeRef(reason)}',
      );
      ExpressiveFeedback.info(context, '重新解析失败：$reason');
    } finally {
      _reparsing = false;
    }
  }

  /// C4：把站源的线路列表翻成候选（只放**能观测到**的事实）。
  List<LineCandidate> _lineCandidates() {
    final List<EpisodeGroup> groups =
        widget.vod?.episodeGroups ?? const <EpisodeGroup>[];
    return <LineCandidate>[
      for (final EpisodeGroup g in groups)
        LineCandidate(
          flag: g.flag,
          name: g.label,
          episodeCount: g.episodes.length,
          hasMediaHint:
              g.episodes.isNotEmpty && g.episodes.first.url.startsWith('http'),
          failureCount: _lineFailures[g.flag] ?? 0,
          lastFailure: _lineFailures[g.flag] == null ? null : '本会话内失败',
        ),
    ];
  }

  /// 自动恢复时选下一条线路：跳过当前线路、跳过已到失败上限的线路。
  RankedLine? _rankNextLine() => const LineRanker().pickNext(
    _lineCandidates(),
    currentFlag: _flag,
    manualFlag: _manualFlag,
  );

  /// 除当前线路外还有没有别的非空线路 —— 决定失败卡上是否出现「换一条线路」。
  bool get _hasOtherLine =>
      nextEpisodeGroup(
        widget.vod?.episodeGroups ?? const <EpisodeGroup>[],
        currentFlag: _flag,
      ) !=
      null;

  /// B2：先预取目标线路的对应集，解析成功后才切换 —— 目标线路解析失败时
  /// 保持当前有效播放不动，只记录失败并提示用户。
  Future<void> _prefetchAndSwitch(
    EpisodeGroup target,
    Episode episode, {
    required bool manual,
  }) async {
    if (_lineSwitchInFlight) {
      return;
    }
    _lineSwitchInFlight = true;
    final int generation = _taskGeneration;
    final String fromFlag = _flag;
    final ({String siteKey, String flag, String id, bool forceProxy})
    targetQuery = (
      siteKey: widget.siteKey,
      flag: target.flag,
      id: episode.url,
      forceProxy: _forceProxy,
    );
    try {
      ref.invalidate(playerProvider(targetQuery));
      await ref
          .read(playerProvider(targetQuery).future)
          .timeout(const Duration(seconds: 25));
      if (!mounted) {
        return;
      }
      if (_taskGeneration != generation || _flag != fromFlag) {
        return;
      }
      _switchTo(target.flag, episode, manual: manual, lineSwitch: true);
    } catch (error) {
      if (!mounted) {
        return;
      }
      if (_taskGeneration != generation || _flag != fromFlag) {
        return;
      }
      final String reason = sanitizeErrorText('$error', maxLength: 120);
      _lineFailures[target.flag] = (_lineFailures[target.flag] ?? 0) + 1;
      sourceLog(
        'SOURCE_03_D line.prefetch.failed to=${target.flag} '
        'reason=${logDescribeRef(reason)}',
      );
      ExpressiveFeedback.info(
        context,
        error is QuarkAuthRequired || _panAuthProviderFor(error) != null
            ? '目标线路需要授权，已保持当前播放'
            : '目标线路解析失败，已保持当前播放',
      );
    } finally {
      _lineSwitchInFlight = false;
    }
  }

  /// 选集面板回调：同线路换集直接切；换线路先预取目标线路（失败保持当前播放）。
  void _onStageEpisodeSelected(String flag, Episode episode) {
    if (flag == _flag) {
      _switchTo(flag, episode);
      return;
    }
    final List<EpisodeGroup> groups =
        widget.vod?.episodeGroups ?? const <EpisodeGroup>[];
    for (final EpisodeGroup g in groups) {
      if (g.flag == flag) {
        unawaited(_prefetchAndSwitch(g, episode, manual: true));
        return;
      }
    }
    // 理论上不会发生（面板的线路来自同一份 groups）；保底仍走统一切换路径。
    _switchTo(flag, episode, manual: true, lineSwitch: true);
  }

  /// C4：换到指定线路，严格按当前集名匹配；匹配不上一律不切换、不回落第 1 集。
  Future<void> _switchToRanked(RankedLine line) async {
    final List<EpisodeGroup> groups =
        widget.vod?.episodeGroups ?? const <EpisodeGroup>[];
    EpisodeGroup? target;
    for (final EpisodeGroup g in groups) {
      if (g.flag == line.flag) {
        target = g;
        break;
      }
    }
    if (target == null || target.episodes.isEmpty) {
      sourceLog('SOURCE_03_D line.switch.skip flag=${line.flag} reason=empty');
      return;
    }
    final EpisodeMatchResult match = matchEpisodeInGroup(
      target,
      episodeName: _episodeName,
    );
    if (!match.matched) {
      sourceLog(
        'SOURCE_03_D line.switch.skip to=${line.flag} '
        'reason=episode-unmatched',
      );
      ExpressiveFeedback.info(context, '目标线路没有找到当前集，已保持当前播放');
      return;
    }
    final Episode episode = match.episode!;
    sourceLog(
      'SOURCE_03_D line.switch from=$_flag to=${line.flag} '
      'match=${match.kind.name} reason=${line.explain}',
    );
    await _prefetchAndSwitch(target, episode, manual: false);
  }

  /// C2：播放器报错 → 分类 → 决策 → 执行（不造新按钮，只走已有入口）。
  ///
  /// 硬约束：解码器/格式错误不刷地址；用户取消后不自动复活；手动选定的
  /// 线路不被自动覆盖；只有「换线路」允许自动执行。
  void _onPlaybackError(String message) {
    final PlaybackFailure failure = classifyPlaybackFailure(raw: message);
    _handlePlaybackFailure(message, failure);
  }

  /// P10-C1：优先使用结构化诊断（原生真实 HTTP 状态码/错误符号），
  /// 与旧的字符串入口共用去重键、失败计数、预算与恢复策略。
  void _onPlaybackErrorDiagnostics(PlaybackErrorDiagnostics diagnostics) {
    _handlePlaybackFailure(
      diagnostics.displayText,
      diagnostics.toPlaybackFailure(),
      diagnostics: diagnostics,
    );
  }

  void _handlePlaybackFailure(
    String message,
    PlaybackFailure failure, {
    PlaybackErrorDiagnostics? diagnostics,
  }) {
    // B2：同一会话 epoch 只处理一次错误，避免错误风暴反复消耗恢复预算；
    // 正在重新解析时新报错也不抢先执行动作，由刷新结果决定下一步。
    if (_reparsing) {
      sourceLog('SOURCE_03_D recover ignore reason=reparsing flag=$_flag');
      return;
    }
    final String handledKey =
        '$_taskGeneration|$_flag|$_episodeId|$_sessionEpoch';
    if (_errorHandledKey == handledKey) {
      sourceLog('SOURCE_03_D recover ignore reason=duplicate flag=$_flag');
      return;
    }
    _errorHandledKey = handledKey;
    // P5-3-2：这一集的播放失败了 —— 它不再是「加载中」，也没资格被标成「正在播放」。
    // `_confirmedEpisodeUrl` 保持不变：面板继续显示上一集（或空），失败的那一集
    // 用错误色 + 「切换失败」播报，绝不冒充成功。
    _markEpisodeSwitchFailed(message);
    final int count = (_lineFailures[_flag] ?? 0) + 1;
    _lineFailures[_flag] = count;
    final bool isPanSite =
        widget.siteKey.startsWith('quark') || widget.siteKey == 'aliyun';
    final RankedLine? next = _rankNextLine();
    final RecoveryDecision decision = const RecoveryPlanner().plan(
      failure: failure,
      budget: _recovery,
      hasAuthorizationEntry: isPanSite,
      hasNextLine: next != null,
      manualLinePinned: _manualFlag != null,
    );
    sourceLog(
      'SOURCE_03_D recover kind=${failure.kind.name} '
      'status=${failure.statusCode ?? '-'} '
      'category=${diagnostics?.category.wire ?? 'legacy'} '
      'source=${diagnostics?.errorSource ?? '-'} '
      'stage=${diagnostics?.requestStage ?? '-'} '
      'retryable=${diagnostics?.isRetryable ?? '-'} '
      'action=${decision.action.name} auto=${decision.allowAuto} '
      'flag=$_flag fails=$count next=${next?.flag ?? '-'} '
      'reason=${decision.reason}',
    );
    switch (decision.action) {
      case RecoveryAction.stop:
      case RecoveryAction.askUser:
      case RecoveryAction.refreshAuthorization:
        // 授权走已有的扫码入口（`QuarkAuthRequired` 分支），这里不动。
        return;
      case RecoveryAction.retrySame:
        if (!_recovery.tryConsume(RecoveryAction.retrySame)) {
          sourceLog('SOURCE_03_D recover blocked action=retrySame flag=$_flag');
          return;
        }
        _retryPlayback();
      case RecoveryAction.reResolveAddress:
        if (!_recovery.tryConsume(RecoveryAction.reResolveAddress)) {
          sourceLog(
            'SOURCE_03_D recover blocked action=reResolveAddress flag=$_flag',
          );
          return;
        }
        unawaited(_reparse());
      case RecoveryAction.switchLine:
        if (!decision.allowAuto || next == null) {
          return;
        }
        if (!_recovery.tryConsume(RecoveryAction.switchLine)) {
          sourceLog(
            'SOURCE_03_D recover blocked action=switchLine flag=$_flag',
          );
          return;
        }
        unawaited(_switchToRanked(next));
    }
  }

  /// 失败卡上的「换一条线路」：用户手动要求换线时**不受**自动恢复预算与
  /// 手动钉线限制 —— 他已经明确表达了「这条不行」。
  ///
  /// B2：严格按当前集名匹配（精确 / 归一化唯一命中）；匹配不上明确提示并
  /// 保持当前播放，绝不按下标盲切或回落第 1 集。
  Future<void> _switchToNextLine() async {
    final List<EpisodeGroup> groups =
        widget.vod?.episodeGroups ?? const <EpisodeGroup>[];
    final EpisodeGroup? target = nextEpisodeGroup(groups, currentFlag: _flag);
    if (target == null) {
      sourceLog(
        'SOURCE_03_D line.manual.skip from=$_flag reason=no-other-line',
      );
      return;
    }
    final EpisodeMatchResult match = matchEpisodeInGroup(
      target,
      episodeName: _episodeName,
    );
    if (!match.matched) {
      sourceLog(
        'SOURCE_03_D line.manual.skip to=${target.flag} '
        'reason=episode-unmatched',
      );
      ExpressiveFeedback.info(context, '目标线路没有找到当前集，已保持当前播放');
      return;
    }
    final Episode episode = match.episode!;
    sourceLog(
      'SOURCE_03_D line.manual from=$_flag to=${target.flag} '
      'match=${match.kind.name} ep=${episode.name}',
    );
    await _prefetchAndSwitch(target, episode, manual: true);
  }

  @override
  /// 唯一的选集入口：底部抽屉（线路 + 全部集数都在里面）。
  ///
  /// 选中后走 [_switchTo]，改的是 `_flag/_episodeId/_episodeUrl` 三个真实字段，
  /// `playerProvider(_query)` 随之换 key → 真的重新取地址，而不是只改高亮。
  void _openEpisodeSheet(String flag) {
    final List<EpisodeGroup> groups =
        widget.vod?.episodeGroups ?? const <EpisodeGroup>[];
    if (groups.isEmpty) {
      return;
    }
    unawaited(
      showPlayerEpisodesPanel(
        context: context,
        groups: groups,
        currentFlag: flag,
        // 已确认在播优先；还没确认过（首帧）才退回「请求的这一集」。
        currentEpisodeId: _confirmedEpisodeUrl ?? _episodeId,
        pendingEpisodeId: _pendingEpisodeUrl,
        failedEpisodeId: _failedEpisodeUrl,
        switchError: _switchError,
        onSelect: _onStageEpisodeSelected,
      ),
    );
  }

  /// 猜你喜欢：仍然进入同一套 UnifiedDetailView。
  Future<void> _openRecommendation(TmdbCard card) async {
    final String keyword = card.title.trim();
    if (keyword.isEmpty) return;
    ExpressiveHaptics.press();
    final NavigatorState navigator = Navigator.of(context);
    List<AggregateHit> hits;
    try {
      hits = await ref.read(aggregateSearchProvider(keyword).future);
    } catch (_) {
      hits = const <AggregateHit>[];
    }
    if (!mounted) return;
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: card.title, year: card.year, hits: hits),
      ),
    );
  }

  Widget build(BuildContext context) {
    final query = _query;
    final settings = ref.watch(playbackSettingsProvider);
    final tokens = PlayerTokens.of(context);
    // 动态色：当前作品海报 → 页面信息区底色（取不到就保持中性，不伪造）。
    final String poster = widget.vod?.vodPic ?? '';
    final Color? tint = ref
        .watch(playerPosterPaletteProvider(poster))
        .value
        ?.primary;
    // 身份快照：闭包捕获的是「这一帧的线路/集」，不是可变的 _flag/_episodeId。
    // 否则切线路时，旧 stage 被 dispose 时的最后一次保存会写到新线路的记录上。
    final saveFlag = _flag;
    final saveEpisodeId = _episodeId;
    final saveEpisodeName = _episodeName;
    final saveVodId = widget.vod?.vodId ?? _episodeId;
    final saveVodName = widget.vod?.vodName ?? widget.vodName;
    // 夸克资源用规范身份作续播键：分享入口（quark://pwdId/fid）与自有盘入口
    // （quarkown://fid）指向同一个文件，必须落在同一个键上，否则两边互相覆盖成 0。
    // 拼键规则与详情页共用 `playbackPositionKey`（唯一实现，避免两边拼错就静默读不到）。
    final String legacyPositionKey = legacyPlaybackPositionKey(
      siteKey: widget.siteKey,
      flag: saveFlag,
      episodeUrl: saveEpisodeId,
    );
    final String savePositionKey = playbackPositionKey(
      siteKey: widget.siteKey,
      flag: saveFlag,
      episodeUrl: saveEpisodeId,
    );
    // 旧版位置键继续可读：规范键没命中时回退到迁移前的键，不丢老进度。
    // 历史记录里有这一集的总时长时才做「已看完」判断：看完的一集从 0 开始，
    // 不把用户直接送到片尾（时长未知就不猜，交给 PlaybackPosition 的上限兜底）。
    final int initialPosition = () {
      final notifier = ref.read(playbackSettingsProvider.notifier);
      final int knownDuration = () {
        final List<WatchRecord> records = ref.read(watchHistoryProvider);
        for (final WatchRecord record in records) {
          if (record.episodeUrl == saveEpisodeId &&
              record.siteKey == widget.siteKey &&
              record.durationMs > 0) {
            return record.durationMs;
          }
        }
        return 0;
      }();
      final int? duration = knownDuration > 0 ? knownDuration : null;
      final int fresh = notifier.positionOf(
        savePositionKey,
        durationMs: duration,
      );
      if (fresh > 0 || savePositionKey == legacyPositionKey) {
        return fresh;
      }
      return notifier.positionOf(legacyPositionKey, durationMs: duration);
    }();
    // 播放页主体：正式包与 UI-2C-3 完全一致（body 直接就是 stage）。
    // 仅兼容性认证 harness 会传入已解析的首帧数据；只对首个 query 生效。
    final bool usePrimed =
        widget.initialContent != null && _primedQueryKey == _queryKeyOf(query);
    final AsyncValue<PlayerContent> resolution = usePrimed
        ? AsyncValue<PlayerContent>.data(widget.initialContent!)
        : ref.watch(playerProvider(query));
    final Widget stage = resolution.when(
      loading: () => const ExpressivePageLoading(),
      error: (error, _) {
        _restoreOrientation();
        // 网盘线路缺授权：不给一句「文件找不到」就完事，直接把这一家的扫码入口
        // 摆在错误页上；授权成功后 invalidate 同一个 provider，按原请求重放。
        final PanProvider? authProvider = error is QuarkAuthRequired
            ? PanProvider.quark
            : _panAuthProviderFor(error);
        if (authProvider != null) {
          return PlayerErrorView(
            message: '$error',
            actionLabel: '去扫码授权',
            onAction: () => unawaited(_authorizePlayback(authProvider, query)),
            onBack: () => Navigator.of(context).maybePop(),
          );
        }
        return PlayerErrorView(
          message: '$error',
          actionLabel: '重试',
          onAction: () => ref.invalidate(playerProvider(query)),
          onBack: () => Navigator.of(context).maybePop(),
        );
      },
      data: (content) {
        // B2：成功刷新得到的播放数据优先于 provider 的旧值（同一 query）。
        final PlayerContent effective = _effectiveContent(query, content)!;
        final url = effective.url.isNotEmpty
            ? effective.url
            : effective.playUrl;
        if (!_loggedContext) {
          _loggedContext = true;
          final RouteContext? ctx = _context;
          if (ctx != null) {
            debugPrint(
              'ROUTECTX stage=PLAY ${ctx.tag} '
              'url.len=${url.length} parse=${effective.parse}',
            );
          } else {
            debugPrint('ROUTECTX stage=PLAY missing site=${widget.siteKey}');
          }
        }
        if (url.isEmpty) {
          _restoreOrientation();
          // 取不到地址分两种：可选解析器但没解析出地址（可重新解析），
          // 以及这条线路根本没有直链（重试无意义，只能换线路）。
          final bool needsParser = effective.jx.isNotEmpty;
          return PlayerErrorView(
            message: _reparseError != null
                ? '重新解析失败：$_reparseError'
                : needsParser
                ? '该源要求解析器：${effective.jx}'
                : '这条线路没有直链，换一条线路再试',
            actionLabel: needsParser ? '重新解析' : '返回换线路',
            onAction: needsParser
                ? () => unawaited(_reparse())
                : () => Navigator.of(context).maybePop(),
            onBack: () => Navigator.of(context).maybePop(),
          );
        }
        sourceLog(
          'SOURCE_03_B header.map n=${effective.header.length} '
          'keys=${effective.header.keys.join('|')}',
        );
        final int stageInitialPosition =
            _resumeCarryKey == savePositionKey &&
                _resumeCarryMs > initialPosition
            ? _resumeCarryMs
            : initialPosition;
        return PlayerStage(
          key: ValueKey(
            '$saveFlag|$saveEpisodeId|$_sessionEpoch|'
            '${kHlsProbe ? (hlsProbeSelection.value?.id ?? '-') : '-'}',
          ),
          siteKey: widget.siteKey,
          url: _probeUrlOr(url),
          headers: kHlsProbe && hlsProbeSelection.value != null
              ? const <String, String>{}
              : effective.header,
          mediaKind: effective.transport?.kind,
          vodName: widget.vodName,
          episodeName: saveEpisodeName,
          flag: saveFlag,
          episodeId: saveEpisodeId,
          episodeUrl: _episodeUrl,
          autoPlay: settings.autoPlay,
          // 直播没有可信总时长：进度条与「剩余」都不显示（见 player_time_label.dart）。
          isLive: widget.isLive,
          subtitleCues: _subtitle?.cues,
          subtitleFontScale: ref.watch(subtitleSettingsProvider).fontScale,
          subtitleDelayMs: ref.watch(subtitleSettingsProvider).delayMs,
          subtitleQuery: widget.subtitleQuery,
          onPickSubtitle: _applySubtitleOffer,
          subtitleLanguage: _subtitle?.language,
          onDisableSubtitle: _disableSubtitle,
          initialPosition: stageInitialPosition,
          initialSpeed: _preferredSpeed,
          initialAspectIndex: _preferredAspectIndex,
          onSpeedChanged: (double speed) => _preferredSpeed = speed,
          onAspectChanged: (int index) => _preferredAspectIndex = index,
          vod: widget.vod,
          // P5-3-2：选集面板要如实区分「在播 / 加载中 / 切换失败」。
          confirmedEpisodeId: _confirmedEpisodeUrl,
          pendingEpisodeId: _pendingEpisodeUrl,
          failedEpisodeId: _failedEpisodeUrl,
          episodeSwitchError: _switchError,
          mediaInfo: PlayerMediaInfo(
            vod: widget.vod,
            tmdb: ref
                .watch(
                  tmdbInfoProvider(
                    TmdbQuery(
                      title: widget.vodName,
                      year: widget.vod?.vodYear ?? '',
                    ),
                  ),
                )
                .value,
            onOpenRecommendation: _openRecommendation,
          ),
          tint: tint,
          route: widget.route?.copyWith(
            flag: saveFlag,
            episodeUrl: saveEpisodeId,
          ),
          onPositionChanged: (position, duration) {
            // P5-3-2：播放位置真的往前走了 = 这一集确实在播。
            // 换集时 facade 不一定重建，`onFacadeReady` 不会再来一次，
            // 所以这里必须补一个「已经在播」的确认点，否则面板会永远停在「正在加载」。
            if (position > 0) {
              _confirmEpisodePlaying();
            }
            // 观看记录：同一集更新进度，不同集插到最前面。
            // 直播两样都不做：既没有续播语义，也会把频道塞进「继续观看」。
            if (!widget.isLive) {
              if (position > 0) {
                _livePositionMs = position;
              }
              ref
                  .read(playbackSettingsProvider.notifier)
                  .savePosition(
                    savePositionKey,
                    position,
                    durationMs: duration,
                  );
              final vod = widget.vod;
              ref
                  .read(watchHistoryProvider.notifier)
                  .upsert(
                    WatchRecord(
                      sourceKey:
                          ref.read(activeSourceProvider).value?.sourceKey ?? '',
                      origin: ref.read(activeSourceProvider).value?.url ?? '',
                      siteKey: widget.siteKey,
                      vodId: saveVodId,
                      vodName: saveVodName,
                      vodPic: vod?.vodPic ?? '',
                      flag: saveFlag,
                      episodeName: saveEpisodeName,
                      episodeUrl: saveEpisodeId,
                      positionMs: position,
                      durationMs: duration,
                      updatedAt: DateTime.now().millisecondsSinceEpoch,
                      routeTrack: widget.route?.track ?? '',
                      routeFingerprint: widget.route?.fingerprint ?? '',
                    ),
                  );
            }
          },
          onSwitchEpisode: _onStageEpisodeSelected,
          onRetry: _retryPlayback,
          onReparse: () => unawaited(_reparse()),
          onSwitchLine: _hasOtherLine
              ? () => unawaited(_switchToNextLine())
              : null,
          onNextChannel: widget.isLive && widget.hasNextChannel
              ? () => Navigator.of(context).maybePop(true)
              : null,
          onRefreshSession: _refreshSession,
          onPlaybackError: _onPlaybackError,
          onPlaybackErrorDiagnostics: _onPlaybackErrorDiagnostics,
          onFacadeReady: _bindPlaybackGuard,
          onBack: () => Navigator.of(context).maybePop(),
        );
      },
    );
    return MazhaSystemOverlayRegion(
      // 播放器永远是暗底全屏：状态栏图标固定浅色，不受深浅主题影响，
      // 也不会在进出播放器时闪一下（E2）。
      forceDark: true,
      child: Scaffold(
        backgroundColor: tokens.canvas,
        // UI-2C-4 补充：折叠测试入口只在带 M3_FOLD_PROBE 的内部测试包里编入；
        // 常量条件为 false 时整个 Stack 分支被编译器消除，正式包 body 仍是 stage。
        // A5-R5：播放器全局沉浸式（隐藏系统状态栏，退出/失焦时恢复），
        // 只影响系统 UI 可见性，不改变 body 的布局约束。
        body: ImmersiveScope(
          child: kFoldProbe
              ? Stack(
                  children: <Widget>[
                    Positioned.fill(child: stage),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _FoldTestEntry(),
                    ),
                  ],
                )
              : stage,
        ),
      ),
    );
  }
}

/// 右侧边缘的极小入口：只进测试页，不参与播放交互。
class _FoldTestEntry extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Opacity(
        opacity: 0.35,
        child: Material(
          color: const Color(0x66000000),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => Navigator.of(context).push(FoldTestPage.route()),
            child: const SizedBox(
              width: 30,
              height: 74,
              child: Center(
                child: Text(
                  '折\n叠',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    height: 1.15,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
