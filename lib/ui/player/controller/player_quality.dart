import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/ui/player/controller/player_quality_bridge.dart';
import 'package:video_player/video_player.dart';

/// 播放器清晰度（视频轨道）状态模型 —— P5-3-4-α。
///
/// 设计依据：`docs/roadmap/P5_3_4_ALPHA_DESIGN.md` §5.1.3 / §6.1 / §7 / §8。
///
/// 三条不可回退的硬规则：
/// 1. **`isSelected` 不能独立证明模式**：ABR 也会选中一个具体档，
///    所以「选中」只写 [PlayerQualityState.selectedLevelId]，绝不写 mode。
/// 2. **`await selectVideoTrack(...)` 返回 ≠ 成功**：插件 5 s 超时是静默的，
///    成功唯一判据是有界回读后目标档 `isSelected == true`。
/// 3. **`selectVideoTrack(null)` 返回 ≠ 自动已恢复**：自动模式只能由内核策略状态
///    （`overrides` 中无 VIDEO）确认；确认不了就停在 `unknown`。
enum PlayerQualityKind {
  /// 多档（同一 TrackGroup 内多个 Format，或存在多个 TrackGroup）。
  ladder,

  /// 单档：内核确实只给了一条视频轨。
  single,

  /// 内核不支持 / 读失败 / 没有数据 —— 一律如实说「不支持」，不给假档位。
  unsupported,
}

/// 视频轨道的选择模式。
enum PlayerQualitySelectionMode {
  /// 有证据表明当前没有 VIDEO override（内核自动选择 / ABR）。
  automatic,

  /// 有证据表明当前存在 VIDEO override（手动指定了某一档）。
  manual,

  /// 没有可读证据。UI 不得把它显示成自动。
  unknown,
}

/// 模式结论的证据强度。
enum PlayerQualityModeEvidence {
  /// 由内核策略状态直接读出（`overrides` / `disabledTrackTypes`）。
  kernelApi,

  /// 只证明「我们刚发过这次请求并回读确认」；之后换源/组重建可能失效。
  requestEcho,

  /// 没有证据。
  none,
}

/// 内核返回的一条视频轨（与 UI 无关的纯数据）。
@immutable
class PlayerQualityTrack {
  const PlayerQualityTrack({
    required this.id,
    required this.selected,
    this.width,
    this.height,
    this.bitrate,
    this.frameRate,
    this.codec,
    this.label,
  });

  /// 插件 id，格式固定为 `"groupIndex_trackIndex"`（`android_video_player.dart:223`）。
  final String id;
  final bool selected;
  final int? width;
  final int? height;
  final int? bitrate;
  final double? frameRate;
  final String? codec;
  final String? label;

  /// `"g_i"` 的组前缀；解析失败时为 `'0'`（不把它当质量）。
  String get groupId {
    final int cut = id.indexOf('_');
    return cut <= 0 ? '0' : id.substring(0, cut);
  }

  int get trackIndex {
    final int cut = id.indexOf('_');
    if (cut < 0) {
      return 0;
    }
    return int.tryParse(id.substring(cut + 1)) ?? 0;
  }
}

/// 一次轨道读取的结果。
@immutable
class PlayerQualityRead {
  const PlayerQualityRead({
    required this.supported,
    required this.tracks,
    this.error = '',
  });

  final bool supported;
  final List<PlayerQualityTrack> tracks;

  /// 读失败的真实原因（稳定短码或异常文本），空串表示成功。
  final String error;
}

/// 内核抽象：生产实现走 `VideoPlayerController`，测试注入假内核。
abstract class PlayerQualityKernel {
  /// 播放器实例身份。实例变了（重新解析 / 重建）就视为新会话。
  Object get identity;

  Future<PlayerQualityRead> read();

  /// 按 id 选中某一档（内部完成 id → 轨道对象 的映射）。
  Future<void> select(String id);

  /// 请求恢复自动码率（`selectVideoTrack(null)`）。
  Future<void> clearSelection();

  /// 读内核策略状态；不支持时返回 `available: false`。
  Future<PlayerQualityProbe> probe();
}

/// 一档清晰度（UI 直接消费）。
@immutable
class PlayerQualityLevel {
  const PlayerQualityLevel({
    required this.id,
    required this.groupIndex,
    required this.trackIndex,
    required this.selected,
    this.width,
    this.height,
    this.bitrate,
    this.frameRate,
    this.codec,
    this.label,
  });

  final String id;
  final int groupIndex;
  final int trackIndex;
  final bool selected;
  final int? width;
  final int? height;
  final int? bitrate;
  final double? frameRate;
  final String? codec;
  final String? label;

  /// 分辨率短标签（`1080p`）；内核没给高度时**不猜**，返回 null。
  String? get resolutionLabel {
    final int? h = height;
    if (h == null || h <= 0) {
      return null;
    }
    return '${h}p';
  }

  /// 详情：只拼内核实有的字段，缺就是缺。
  String get detail {
    final List<String> parts = <String>[];
    if (width != null && height != null && width! > 0 && height! > 0) {
      parts.add('$width×$height');
    }
    final int? bitrate = this.bitrate;
    if (bitrate != null && bitrate > 0) {
      parts.add('${(bitrate / 1000).round()} kbps');
    }
    final double? fps = frameRate;
    if (fps != null && fps > 0) {
      parts.add('${fps.toStringAsFixed(fps == fps.roundToDouble() ? 0 : 2)} fps');
    }
    final String? codec = this.codec?.trim();
    if (codec != null && codec.isNotEmpty) {
      parts.add(codec);
    }
    return parts.join(' · ');
  }
}

/// 同一 TrackGroup 内的档位集合（多 TrackGroup 时 UI 分组展示，不合并）。
@immutable
class PlayerQualityGroup {
  const PlayerQualityGroup({required this.index, required this.levels});

  final int index;
  final List<PlayerQualityLevel> levels;

  bool get adaptive => levels.length > 1;
}

/// 面板状态快照（不可变；每次变更整体替换，避免半更新）。
@immutable
class PlayerQualityState {
  const PlayerQualityState({
    this.kind = PlayerQualityKind.unsupported,
    this.groups = const <PlayerQualityGroup>[],
    this.mode = PlayerQualitySelectionMode.unknown,
    this.evidence = PlayerQualityModeEvidence.none,
    this.selectedLevelId,
    this.pendingLevelId,
    this.error = '',
    this.note = '',
    this.loading = true,
  });

  final PlayerQualityKind kind;
  final List<PlayerQualityGroup> groups;
  final PlayerQualitySelectionMode mode;
  final PlayerQualityModeEvidence evidence;

  /// 当前**实际**选中的档（来自内核 `isSelected`），与 mode 完全解耦。
  final String? selectedLevelId;

  /// 正在切换的目标档；非空期间其余档不可点。
  final String? pendingLevelId;

  /// 真实错误（空串 = 没有错误）。
  final String error;

  /// 非错误提示（例如「无法确认自动模式已恢复」）。
  final String note;

  final bool loading;

  List<PlayerQualityLevel> get levels => <PlayerQualityLevel>[
        for (final PlayerQualityGroup g in groups) ...g.levels,
      ];

  int get levelCount => levels.length;

  bool get hasLadder => kind == PlayerQualityKind.ladder;

  PlayerQualityLevel? get selectedLevel {
    final String? id = selectedLevelId;
    if (id == null) {
      return null;
    }
    for (final PlayerQualityLevel level in levels) {
      if (level.id == id) {
        return level;
      }
    }
    return null;
  }

  PlayerQualityState copyWith({
    PlayerQualityKind? kind,
    List<PlayerQualityGroup>? groups,
    PlayerQualitySelectionMode? mode,
    PlayerQualityModeEvidence? evidence,
    String? selectedLevelId,
    bool clearSelectedLevel = false,
    String? pendingLevelId,
    bool clearPendingLevel = false,
    String? error,
    String? note,
    bool? loading,
  }) {
    return PlayerQualityState(
      kind: kind ?? this.kind,
      groups: groups ?? this.groups,
      mode: mode ?? this.mode,
      evidence: evidence ?? this.evidence,
      selectedLevelId: clearSelectedLevel
          ? null
          : (selectedLevelId ?? this.selectedLevelId),
      pendingLevelId:
          clearPendingLevel ? null : (pendingLevelId ?? this.pendingLevelId),
      error: error ?? this.error,
      note: note ?? this.note,
      loading: loading ?? this.loading,
    );
  }
}

/// 一次操作的结果（面板据此决定显示成功 / 失败，不靠猜）。
@immutable
class PlayerQualityOutcome {
  const PlayerQualityOutcome({
    required this.ok,
    required this.state,
    this.error = '',
    this.note = '',
  });

  final bool ok;
  final PlayerQualityState state;
  final String error;
  final String note;
}

/// 内核尚未就绪（沿用 P5-3-3 的稳定短码，UI 已能映射）。
const String playerQualityNotReady = 'player_not_ready';

/// 目标轨道在回读时已不存在（组被重建 / 已换源）。
const String playerQualityExpired = 'quality_track_expired';

/// 回读有界重试后目标档仍未选中 —— 不得当成成功。
const String playerQualityUnconfirmed = 'quality_switch_unconfirmed';

/// 自动模式请求已发出，但内核策略状态不可读，无法确认覆盖已清除。
const String playerQualityNotVerifiable = 'quality_auto_unverified';

/// 自动模式请求后仍存在 VIDEO override。
const String playerQualityOverrideRemains = 'quality_override_remains';

/// 自动模式请求期间占用 [PlayerQualityState.pendingLevelId] 的哨兵值。
///
/// 用哨兵而不是新增布尔字段：面板只需要「当前有没有请求在途 + 是哪一个」，
/// 多一个字段就多一处可能与真实状态不同步的地方。
const String playerQualityAutoPending = '__auto__';

/// 生产内核：包一层 `VideoPlayerController` + 原生策略探针。
class VideoPlayerQualityKernel implements PlayerQualityKernel {
  VideoPlayerQualityKernel(
    this.controller, {
    PlayerQualityBridge? bridge,
    this.playerIdOverride,
  }) : bridge = bridge ?? resolvePlayerQualityBridge();

  final VideoPlayerController? controller;
  final PlayerQualityBridge bridge;

  /// 测试用：直接指定 playerId（生产取 `controller.playerId`）。
  final int? playerIdOverride;

  @override
  Object get identity => controller ?? this;

  // 插件把 playerId 标成 visibleForTesting，但它是 Dart 侧唯一能对上
  // native 播放器实例的稳定标识（Android 侧 videoPlayers 就按它索引）。
  // 这里只读、不修改，故显式豁免。
  int? get playerId =>
      playerIdOverride ??
      // ignore: invalid_use_of_visible_for_testing_member
      controller?.playerId;

  @override
  Future<PlayerQualityRead> read() async {
    final VideoPlayerController? c = controller;
    if (c == null) {
      return const PlayerQualityRead(
        supported: false,
        tracks: <PlayerQualityTrack>[],
        error: playerQualityNotReady,
      );
    }
    bool supported = false;
    try {
      supported = c.isVideoTrackSupportAvailable();
    } on Object {
      supported = false;
    }
    if (!supported) {
      return const PlayerQualityRead(
        supported: false,
        tracks: <PlayerQualityTrack>[],
      );
    }
    try {
      final List<VideoTrack> raw = await c.getVideoTracks();
      return PlayerQualityRead(
        supported: true,
        tracks: <PlayerQualityTrack>[
          for (final VideoTrack t in raw)
            PlayerQualityTrack(
              id: t.id,
              selected: t.isSelected,
              width: t.width,
              height: t.height,
              bitrate: t.bitrate,
              frameRate: t.frameRate,
              codec: t.codec,
              label: t.label,
            ),
        ],
      );
    } on Object catch (error) {
      return PlayerQualityRead(
        supported: true,
        tracks: const <PlayerQualityTrack>[],
        error: '$error',
      );
    }
  }

  @override
  Future<void> select(String id) async {
    final VideoPlayerController? c = controller;
    if (c == null) {
      throw StateError(playerQualityNotReady);
    }
    final List<VideoTrack> raw = await c.getVideoTracks();
    for (final VideoTrack t in raw) {
      if (t.id == id) {
        await c.selectVideoTrack(t);
        return;
      }
    }
    throw StateError(playerQualityExpired);
  }

  @override
  Future<void> clearSelection() async {
    final int? id = playerId;
    // 首选原生 media3 公开 API：只清 VIDEO override 并立刻回读（桥返回的 probe 就是回读结果）。
    if (id != null && id >= 0) {
      final PlayerQualityProbe cleared = await bridge.clearVideoOverrides(id);
      if (cleared.overrideKnown) {
        return;
      }
    }
    // 兜底：走到插件自己的 `enableAutoVideoQuality()`（`android_video_player.dart:417-427`）。
    final VideoPlayerController? c = controller;
    if (c == null) {
      throw StateError(playerQualityNotReady);
    }
    await c.selectVideoTrack(null);
  }

  @override
  Future<PlayerQualityProbe> probe() async {
    final int? id = playerId;
    if (id == null || id < 0) {
      return const PlayerQualityProbe.unavailable('no_player_id');
    }
    return bridge.probe(id);
  }
}

/// 清晰度状态机（单一实例，由播放器舞台持有；换源/换集随舞台一起重建）。
class PlayerQualityController extends ChangeNotifier {
  PlayerQualityController(
    this._kernel, {
    this.readbackAttempts = 3,
    this.readbackInterval = const Duration(milliseconds: 60),
    this.autoProbeAttempts = 3,
  });

  PlayerQualityKernel? _kernel;

  /// 有界回读：最多几次、每次间隔多久（总时长 < 1 s，设计 §6）。
  final int readbackAttempts;
  final Duration readbackInterval;
  final int autoProbeAttempts;

  PlayerQualityState _state = const PlayerQualityState();
  PlayerQualityState get state => _state;

  /// 操作代次：换源 / 重建 / dispose 时自增，旧结果一律丢弃。
  int _epoch = 0;

  /// 操作序号：同一个 epoch 内连续操作时，只有最后一次能落地。
  int _seq = 0;

  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// 绑定（或换绑）内核；身份变化视为换播放器实例 → 状态整体失效。
  void bind(PlayerQualityKernel? kernel) {
    final Object? before = _kernel?.identity;
    final Object? after = kernel?.identity;
    _kernel = kernel;
    if (before != after) {
      invalidate('kernel_changed');
    }
  }

  /// 状态失效：mode 回到 unknown，清掉选中与待切换，丢弃在途结果。
  void invalidate(String reason) {
    _epoch++;
    _seq++;
    _state = const PlayerQualityState(loading: false);
    _log('invalidate reason=$reason epoch=$_epoch');
    _notify();
  }

  /// 打开面板 / 手动刷新：只重读轨道，不改模式（除非内核策略可读）。
  Future<void> refresh({bool keepPending = false}) async {
    final PlayerQualityKernel? kernel = _kernel;
    if (kernel == null) {
      _state = const PlayerQualityState(
        kind: PlayerQualityKind.unsupported,
        loading: false,
        error: playerQualityNotReady,
      );
      _notify();
      return;
    }
    final int epoch = _epoch;
    final PlayerQualityState before = _state;
    if (!keepPending) {
      _state = _state.copyWith(loading: true, error: '', note: '');
      _notify();
    }
    final PlayerQualityRead read = await kernel.read();
    final PlayerQualityProbe probe = await kernel.probe();
    if (_disposed || epoch != _epoch) {
      return;
    }
    final PlayerQualityState next = _compose(
      read: read,
      mode: probe.overrideKnown
          ? (probe.hasVideoOverride! ? PlayerQualitySelectionMode.manual : PlayerQualitySelectionMode.automatic)
          : _modeFromEcho(before),
      evidence: probe.overrideKnown
          ? PlayerQualityModeEvidence.kernelApi
          : (before.evidence == PlayerQualityModeEvidence.requestEcho
              ? PlayerQualityModeEvidence.requestEcho
              : PlayerQualityModeEvidence.none),
      loading: false,
    );
    _state = next;
    _notify();
    _log(
      'refresh kind=${next.kind.name} levels=${next.levelCount} '
      'mode=${next.mode.name} evidence=${next.evidence.name} '
      'selected=${next.selectedLevelId} error=${next.error} '
      'probe=${probe.available}/${probe.hasVideoOverride}',
    );
  }

  /// 手动选择某一档：请求 → 有界回读 → 只有目标档真的 `isSelected` 才算成功。
  Future<PlayerQualityOutcome> select(String levelId) async {
    final PlayerQualityKernel? kernel = _kernel;
    if (kernel == null) {
      return _fail(playerQualityNotReady);
    }
    if (_state.pendingLevelId != null) {
      // 切换中忽略新的点击：不做队列（避免把内核打进 150 ms 重置分支叠加）。
      return PlayerQualityOutcome(ok: false, state: _state, error: _state.error);
    }
    final int epoch = _epoch;
    final int seq = ++_seq;
    _state = _state.copyWith(
      pendingLevelId: levelId,
      error: '',
      note: '',
    );
    _notify();
    _log('select begin id=$levelId epoch=$epoch seq=$seq');

    Object? failure;
    try {
      await kernel.select(levelId);
    } on Object catch (error) {
      failure = error;
    }

    if (_disposed || epoch != _epoch || seq != _seq) {
      _log('select dropped id=$levelId (stale epoch=$epoch/$_epoch seq=$seq/$_seq)');
      return PlayerQualityOutcome(ok: false, state: _state, error: playerQualityUnconfirmed);
    }

    if (failure != null) {
      final String text = '$failure';
      final String code = text.contains(playerQualityExpired)
          ? playerQualityExpired
          : playerQualityUnconfirmed;
      _state = _state.copyWith(
        clearPendingLevel: true,
        error: code,
      );
      _notify();
      _log('select failed id=$levelId err=$text');
      return PlayerQualityOutcome(ok: false, state: _state, error: code);
    }

    // 有界回读：目标档真的被选中才算成功（插件 5 s 静默超时不可信）。
    final PlayerQualityRead read = await _readUntilSelected(kernel, levelId);
    if (_disposed || epoch != _epoch || seq != _seq) {
      return PlayerQualityOutcome(ok: false, state: _state, error: playerQualityUnconfirmed);
    }
    if (!_hasSelected(read, levelId)) {
      // 目标档消失 = 组被重建（换源/重新解析），与「超时」区分开。
      final bool gone = !read.tracks.any((PlayerQualityTrack t) => t.id == levelId);
      final String code = gone ? playerQualityExpired : playerQualityUnconfirmed;
      _state = _state.copyWith(clearPendingLevel: true, error: code);
      _notify();
      _log('select unconfirmed id=$levelId gone=$gone levels=${read.tracks.length}');
      return PlayerQualityOutcome(ok: false, state: _state, error: code);
    }

    final PlayerQualityProbe probe = await kernel.probe();
    if (_disposed || epoch != _epoch || seq != _seq) {
      return PlayerQualityOutcome(ok: false, state: _state, error: playerQualityUnconfirmed);
    }
    final PlayerQualityState next = _compose(
      read: read,
      mode: PlayerQualitySelectionMode.manual,
      // 有内核证据就用 kernelApi；没有则只能到 requestEcho（已回读确认选中）。
      evidence: probe.overrideKnown
          ? PlayerQualityModeEvidence.kernelApi
          : PlayerQualityModeEvidence.requestEcho,
      loading: false,
      pendingLevelId: null,
      clearPending: true,
    );
    _state = next;
    _notify();
    _log(
      'select confirmed id=$levelId mode=${next.mode.name} '
      'evidence=${next.evidence.name} probe=${probe.available}/${probe.hasVideoOverride}',
    );
    return PlayerQualityOutcome(ok: true, state: next);
  }

  /// 恢复自动码率：只在**读到**「无 VIDEO override」时才允许进入 automatic。
  Future<PlayerQualityOutcome> restoreAutomatic() async {
    final PlayerQualityKernel? kernel = _kernel;
    if (kernel == null) {
      return _fail(playerQualityNotReady);
    }
    if (_state.pendingLevelId != null) {
      return PlayerQualityOutcome(ok: false, state: _state, error: _state.error);
    }
    final int epoch = _epoch;
    final int seq = ++_seq;
    _state = _state.copyWith(pendingLevelId: playerQualityAutoPending, error: '', note: '');
    _notify();
    _log('auto begin epoch=$epoch seq=$seq');

    Object? failure;
    try {
      await kernel.clearSelection();
    } on Object catch (error) {
      failure = error;
    }
    if (_disposed || epoch != _epoch || seq != _seq) {
      return PlayerQualityOutcome(ok: false, state: _state, error: playerQualityNotVerifiable);
    }
    if (failure != null) {
      _state = _state.copyWith(clearPendingLevel: true, error: playerQualityNotVerifiable);
      _notify();
      _log('auto request failed err=$failure');
      return PlayerQualityOutcome(
        ok: false,
        state: _state,
        error: playerQualityNotVerifiable,
      );
    }

    // 有界探测：等到「读得到」且「没有 VIDEO override」才算恢复。
    final PlayerQualityProbe probe = await _probeUntilCleared(kernel);
    final PlayerQualityRead read = await kernel.read();
    if (_disposed || epoch != _epoch || seq != _seq) {
      return PlayerQualityOutcome(ok: false, state: _state, error: playerQualityNotVerifiable);
    }

    if (probe.overrideKnown && probe.hasVideoOverride == false) {
      final PlayerQualityState next = _compose(
        read: read,
        mode: PlayerQualitySelectionMode.automatic,
        evidence: PlayerQualityModeEvidence.kernelApi,
        loading: false,
        clearPending: true,
      );
      _state = next;
      _notify();
      _log('auto confirmed selected=${next.selectedLevelId}');
      return PlayerQualityOutcome(ok: true, state: next);
    }

    if (probe.overrideKnown && probe.hasVideoOverride == true) {
      _state = _compose(
        read: read,
        mode: PlayerQualitySelectionMode.manual,
        evidence: PlayerQualityModeEvidence.kernelApi,
        loading: false,
        clearPending: true,
        error: playerQualityOverrideRemains,
      );
      _notify();
      _log('auto rejected: override remains');
      return PlayerQualityOutcome(
        ok: false,
        state: _state,
        error: playerQualityOverrideRemains,
      );
    }

    // 读不到策略状态：请求确实发出去了，但**不**据此宣布 automatic。
    _state = _compose(
      read: read,
      mode: PlayerQualitySelectionMode.unknown,
      evidence: PlayerQualityModeEvidence.none,
      loading: false,
      clearPending: true,
      note: playerQualityNotVerifiable,
    );
    _notify();
    _log('auto unverifiable reason=${probe.reason}');
    return PlayerQualityOutcome(
      ok: false,
      state: _state,
      note: playerQualityNotVerifiable,
      error: '',
    );
  }

  Future<PlayerQualityRead> _readUntilSelected(
    PlayerQualityKernel kernel,
    String levelId,
  ) async {
    PlayerQualityRead read = await kernel.read();
    for (int attempt = 1; attempt < readbackAttempts; attempt++) {
      if (_hasSelected(read, levelId)) {
        return read;
      }
      await Future<void>.delayed(readbackInterval);
      if (_disposed) {
        return read;
      }
      read = await kernel.read();
    }
    return read;
  }

  Future<PlayerQualityProbe> _probeUntilCleared(PlayerQualityKernel kernel) async {
    PlayerQualityProbe probe = await kernel.probe();
    for (int attempt = 1; attempt < autoProbeAttempts; attempt++) {
      if (probe.overrideKnown) {
        return probe;
      }
      await Future<void>.delayed(readbackInterval);
      if (_disposed) {
        return probe;
      }
      probe = await kernel.probe();
    }
    return probe;
  }

  bool _hasSelected(PlayerQualityRead read, String levelId) {
    for (final PlayerQualityTrack t in read.tracks) {
      if (t.id == levelId) {
        return t.selected;
      }
    }
    return false;
  }

  PlayerQualitySelectionMode _modeFromEcho(PlayerQualityState before) {
    // 没有 kernelApi 证据时，只保留我们**自己刚回读确认过**的 manual；
    // 其余一律 unknown（自动不可凭请求自证）。
    if (before.mode == PlayerQualitySelectionMode.manual &&
        before.evidence == PlayerQualityModeEvidence.requestEcho) {
      return PlayerQualitySelectionMode.manual;
    }
    return PlayerQualitySelectionMode.unknown;
  }

  /// 把一次读取组合成完整状态（分组、排序、kind、选中档、错误）。
  PlayerQualityState _compose({
    required PlayerQualityRead read,
    required PlayerQualitySelectionMode mode,
    required PlayerQualityModeEvidence evidence,
    required bool loading,
    String? pendingLevelId,
    bool clearPending = false,
    String? error,
    String? note,
  }) {
    if (!read.supported) {
      return PlayerQualityState(
        kind: PlayerQualityKind.unsupported,
        mode: PlayerQualitySelectionMode.unknown,
        evidence: PlayerQualityModeEvidence.none,
        loading: loading,
        error: read.error.isEmpty ? '' : read.error,
        note: note ?? '',
        pendingLevelId: clearPending ? null : pendingLevelId,
      );
    }
    if (read.error.isNotEmpty && read.tracks.isEmpty) {
      return PlayerQualityState(
        kind: PlayerQualityKind.unsupported,
        mode: PlayerQualitySelectionMode.unknown,
        evidence: PlayerQualityModeEvidence.none,
        loading: loading,
        error: read.error,
        note: note ?? '',
        pendingLevelId: clearPending ? null : pendingLevelId,
      );
    }
    final List<PlayerQualityGroup> groups = _group(read.tracks);
    final int total = groups.fold<int>(0, (int sum, PlayerQualityGroup g) => sum + g.levels.length);
    final PlayerQualityKind kind = total == 0
        ? PlayerQualityKind.unsupported
        : (total == 1 ? PlayerQualityKind.single : PlayerQualityKind.ladder);
    String? selected;
    for (final PlayerQualityLevel level in <PlayerQualityLevel>[
      for (final PlayerQualityGroup g in groups) ...g.levels,
    ]) {
      if (level.selected) {
        selected = level.id;
        break;
      }
    }
    return PlayerQualityState(
      kind: kind,
      groups: groups,
      mode: mode,
      evidence: evidence,
      selectedLevelId: selected,
      pendingLevelId: clearPending ? null : pendingLevelId,
      error: error ?? (read.error.isEmpty ? '' : read.error),
      note: note ?? '',
      loading: loading,
    );
  }

  /// 按 `groupIndex` 分组；组内排序固定为「高度降 → 码率降 → trackIndex 升」。
  ///
  /// 排序**不当作质量高低**的证明，只是稳定展示顺序；缺字段的档排在后面。
  List<PlayerQualityGroup> _group(List<PlayerQualityTrack> tracks) {
    final Map<int, List<PlayerQualityLevel>> byGroup =
        <int, List<PlayerQualityLevel>>{};
    for (final PlayerQualityTrack t in tracks) {
      final int g = int.tryParse(t.groupId) ?? 0;
      byGroup.putIfAbsent(g, () => <PlayerQualityLevel>[]).add(
            PlayerQualityLevel(
              id: t.id,
              groupIndex: g,
              trackIndex: t.trackIndex,
              selected: t.selected,
              width: t.width,
              height: t.height,
              bitrate: t.bitrate,
              frameRate: t.frameRate,
              codec: t.codec,
              label: t.label,
            ),
          );
    }
    final List<int> keys = byGroup.keys.toList()..sort();
    return <PlayerQualityGroup>[
      for (final int key in keys)
        PlayerQualityGroup(
          index: key,
          levels: byGroup[key]!..sort(_compareLevels),
        ),
    ];
  }

  int _compareLevels(PlayerQualityLevel a, PlayerQualityLevel b) {
    final int byHeight = (b.height ?? -1).compareTo(a.height ?? -1);
    if (byHeight != 0) {
      return byHeight;
    }
    final int byBitrate = (b.bitrate ?? -1).compareTo(a.bitrate ?? -1);
    if (byBitrate != 0) {
      return byBitrate;
    }
    final int byIndex = a.trackIndex.compareTo(b.trackIndex);
    if (byIndex != 0) {
      return byIndex;
    }
    return a.id.compareTo(b.id);
  }

  PlayerQualityOutcome _fail(String error) {
    _state = _state.copyWith(clearPendingLevel: true, error: error, loading: false);
    _notify();
    return PlayerQualityOutcome(ok: false, state: _state, error: error);
  }

  void _notify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  void _log(String message) {
    sourceLog('SOURCE_03_B player.quality $message');
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _seq++;
    super.dispose();
  }
}
