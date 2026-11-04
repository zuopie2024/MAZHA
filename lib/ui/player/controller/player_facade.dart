import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'player_snapshot.dart';

/// 播放能力的最小门面。
///
/// 只暴露当前 `video_player` **已经具备**的能力：
/// initialize / play / pause / seekTo / setPlaybackSpeed / setVolume / dispose / 状态监听。
/// 字幕、音轨、弹幕、解码档位等底层不存在的能力**不在这里伪造**。
abstract class PlayerFacade {
  /// 真实播放状态的只读快照（由 controller 的 listener 驱动）。
  ValueListenable<PlayerSnapshot> get snapshot;

  /// 画面渲染需要 controller 本体（`VideoPlayer` widget 的入参）。
  VideoPlayerController? get controller;

  Future<void> initialize();

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(Duration position);

  Future<void> setPlaybackSpeed(double speed);

  Future<void> setVolume(double volume);

  Future<void> dispose();
}

/// 基于 `video_player` 的实现：把 `VideoPlayerValue` 映射成 [PlayerSnapshot]。
class VideoPlayerFacade implements PlayerFacade {
  VideoPlayerFacade({required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;

  final ValueNotifier<PlayerSnapshot> _snapshot = ValueNotifier<PlayerSnapshot>(const PlayerSnapshot());
  VideoPlayerController? _controller;
  bool _disposed = false;
  Duration _lastEmittedPosition = Duration.zero;

  @override
  ValueListenable<PlayerSnapshot> get snapshot => _snapshot;

  @override
  VideoPlayerController? get controller => _controller;

  @override
  Future<void> initialize() async {
    if (_disposed) {
      return;
    }
    final VideoPlayerController c = VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: headers);
    _controller = c;
    // 唯一监听点：controller → snapshot。UI 侧不再各自 addListener。
    c.addListener(_onValue);
    try {
      await c.initialize();
      _onValue();
    } catch (error, stack) {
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
    _snapshot.dispose();
  }
}
