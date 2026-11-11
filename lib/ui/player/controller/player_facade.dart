import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'package:m3_catvod/diag/diag_event.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/playback_diag.dart';

import 'player_snapshot.dart';

/// 画面比例档位（UI-2C-1：从 stage 本地状态收敛到 facade 的唯一入口）。
///
/// 四档都与真实渲染一致：
/// - [auto]：跟随视频自身宽高比（默认，行为与重构前一致）；
/// - [ratio16x9] / [ratio4x3]：按固定宽高比做 letterbox；
/// - [fill]：铺满容器（cover 裁切），不是「假装自适应」的空档位。
enum PlayerAspectMode { auto, ratio16x9, ratio4x3, fill }

/// 判断播放 URL 是否应显式声明为 HLS（B2-1）。
///
/// 只认两种**显式**信号，绝不因为 URL 里出现 "m3u8" 字样就判定：
/// 1. 查询参数 `do` 的值等于 `m3u8`（本项目本地代理的清单路由）；
/// 2. 路径以 `.m3u8` 结尾（忽略大小写）。
///
/// 判定只读 URL：不改写 URL、不丢弃查询参数、不看 headers；解析失败按非 HLS 处理。
bool isHlsSourceUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) {
    return false;
  }
  return _hasManifestDo(uri) || _pathLooksLikeHls(uri.path);
}

bool _pathLooksLikeHls(String path) => path.toLowerCase().endsWith('.m3u8');

/// 精确匹配 `do=m3u8`：`xdo=m3u8`、`q=m3u8`、`url=….m3u8` 都不算。
bool _hasManifestDo(Uri uri) {
  final String query = uri.query;
  if (query.isEmpty) {
    return false;
  }
  for (final String pair in query.split('&')) {
    if (pair.isEmpty) {
      continue;
    }
    final int eq = pair.indexOf('=');
    final String key = eq < 0 ? pair : pair.substring(0, eq);
    if (key != 'do') {
      continue;
    }
    final String raw = eq < 0 ? '' : pair.substring(eq + 1);
    return _decodeLoose(raw).trim().toLowerCase() == 'm3u8';
  }
  return false;
}

/// 只解一次百分号编码；非法序列原样返回（判定不能因为编码问题抛异常）。
String _decodeLoose(String value) {
  try {
    return Uri.decodeQueryComponent(value);
  } on ArgumentError {
    return value;
  } on FormatException {
    return value;
  }
}

/// 播放能力的最小门面。
///
/// 只暴露当前 `video_player` **已经具备**的能力：
/// initialize / play / pause / seekTo / setPlaybackSpeed / setVolume / 画面比例 / dispose / 状态监听。
/// 字幕、音轨、弹幕、解码档位等底层不存在的能力**不在这里伪造**。
abstract class PlayerFacade {
  /// 真实播放状态的只读快照（由 controller 的 listener 驱动）。
  ValueListenable<PlayerSnapshot> get snapshot;

  /// 画面渲染需要 controller 本体（`VideoPlayer` widget 的入参）。
  VideoPlayerController? get controller;

  /// 当前画面比例档位（只读，UI 只订阅不自己存）。
  ValueListenable<PlayerAspectMode> get aspectMode;

  Future<void> initialize();

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(Duration position);

  Future<void> setPlaybackSpeed(double speed);

  Future<void> setVolume(double volume);

  /// 切换画面比例：只改渲染档位，不重建 controller、不影响播放进度。
  Future<void> setAspectMode(PlayerAspectMode mode);

  Future<void> dispose();
}

/// 基于 `video_player` 的实现：把 `VideoPlayerValue` 映射成 [PlayerSnapshot]。
class VideoPlayerFacade implements PlayerFacade {
  VideoPlayerFacade({required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;

  final ValueNotifier<PlayerSnapshot> _snapshot = ValueNotifier<PlayerSnapshot>(const PlayerSnapshot());
  final ValueNotifier<PlayerAspectMode> _aspectMode = ValueNotifier<PlayerAspectMode>(PlayerAspectMode.auto);
  VideoPlayerController? _controller;
  bool _disposed = false;
  Duration _lastEmittedPosition = Duration.zero;

  @override
  ValueListenable<PlayerSnapshot> get snapshot => _snapshot;

  @override
  ValueListenable<PlayerAspectMode> get aspectMode => _aspectMode;

  @override
  VideoPlayerController? get controller => _controller;

  /// 构造 controller（B2-1）：HLS 来源显式带 `formatHint`，其它保持默认（交给平台推断）。
  ///
  /// 只走 `video_player` 的公开 API：不 fork 插件、不改原生、不改 URL、不动 headers。
  @visibleForTesting
  static VideoPlayerController buildNetworkController(String url, Map<String, String> headers) {
    return VideoPlayerController.networkUrl(
      Uri.parse(url),
      httpHeaders: headers,
      formatHint: isHlsSourceUrl(url) ? VideoFormat.hls : null,
    );
  }

  @override
  Future<void> initialize() async {
    if (_disposed) {
      return;
    }
    final bool hls = isHlsSourceUrl(url);
    // P2-08B1：媒体类型只按显式信号判定（与 formatHint 同一判据）。
    PlaybackDiag.instance.emit(
      DiagEvent.mediaTypeDetected,
      stage: DiagStage.playback,
      outcome: DiagOutcome.success,
      payload: <String, Object?>{
        'kind': hls ? 'hls' : 'other',
        'by': 'url',
        'hint': hls ? 'hls' : 'none',
      },
    );
    final VideoPlayerController c = buildNetworkController(url, headers);
    _controller = c;
    sourceLog(
      'SOURCE_03_B header.datasource n=${headers.length} '
      'keys=${headers.keys.join('|')} host=${Uri.tryParse(url)?.host ?? '-'} '
      'hint=${hls ? 'hls' : '-'}',
    );
    // 唯一监听点：controller → snapshot。UI 侧不再各自 addListener。
    c.addListener(_onValue);
    try {
      await c.initialize();
      sourceLog(
        'SOURCE_03_B media3.prepare ok host=${Uri.tryParse(url)?.host ?? '-'} '
        'hdr=${headers.length}',
      );
      _onValue();
    } catch (error, stack) {
      sourceLog('SOURCE_03_B media3.prepare failed: $error');
      final DiagErrorSummary diagError = DiagErrorSummary.of(error);
      PlaybackDiag.instance.emit(
        DiagEvent.playbackError,
        stage: DiagStage.playback,
        outcome: DiagOutcome.failed,
        payload: <String, Object?>{
          'cls': diagError.cls,
          'code': diagError.code,
          'msg_digest': diagError.digest,
          'stage_name': 'media3_prepare',
        },
      );
      debugPrint('PLAYER init failed: $error');
      debugPrint('PLAYER init detail $stack');
      // UI-2B-1：优先保留 controller 给出的真实原因（如 `Source error`），
      // 只有它为空时才用兜底文案，避免把「真实错误」覆盖成泛化字符串。
      final String? detail = c.value.errorDescription;
      final String message = (detail == null || detail.trim().isEmpty) ? '初始化失败' : detail;
      _emit(PlayerSnapshot(errorDescription: message));
      rethrow;
    }
  }

  void _onValue() {
    final VideoPlayerController? c = _controller;
    if (c == null || _disposed) {
      return;
    }
    final VideoPlayerValue v = c.value;
    _lastEmittedPosition = v.position;
    _snapshot.value = PlayerSnapshot.fromValue(v);
  }

  void _emit(PlayerSnapshot s) {
    if (!_disposed) {
      _snapshot.value = s;
    }
  }

  /// 最近一次从 controller 读到的位置（供外部做节流保存，不额外监听）。
  Duration get lastPosition => _lastEmittedPosition;

  @override
  Future<void> play() async => _controller?.play();

  @override
  Future<void> pause() async => _controller?.pause();

  @override
  Future<void> seekTo(Duration position) async => _controller?.seekTo(position);

  @override
  Future<void> setPlaybackSpeed(double speed) async => _controller?.setPlaybackSpeed(speed);

  @override
  Future<void> setVolume(double volume) async => _controller?.setVolume(volume);

  @override
  Future<void> setAspectMode(PlayerAspectMode mode) async {
    if (_disposed) {
      return;
    }
    // 只改渲染档位：controller 生命周期与播放进度都不动。
    _aspectMode.value = mode;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final VideoPlayerController? c = _controller;
    _controller = null;
    if (c != null) {
      // 顺序固定：先摘监听再释放，避免 dispose 期间回调打进已卸载的 UI。
      c.removeListener(_onValue);
      try {
        await c.pause();
        await c.setVolume(0);
      } catch (_) {
        // 已释放或平台侧异常：忽略，继续走 dispose。
      }
      await c.dispose();
    }
    _aspectMode.dispose();
    _snapshot.dispose();
  }
}
