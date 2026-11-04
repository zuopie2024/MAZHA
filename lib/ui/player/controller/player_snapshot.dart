import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// 播放器状态的**只读快照**：UI 只依赖这份数据，不直接摸 controller。
///
/// 数据全部来自 `VideoPlayerValue`（真实播放状态），不做任何模拟：
/// 位置、缓冲、时长、倍速、音量、错误、画面比例都取当前 controller 的值。
@immutable
class PlayerSnapshot {
  const PlayerSnapshot({
    this.isInitialized = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.duration = Duration.zero,
    this.playbackSpeed = 1,
    this.volume = 1,
    this.errorDescription = '',
    this.aspectRatio = 16 / 9,
    this.size,
  });

  final bool isInitialized;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final double playbackSpeed;
  final double volume;
  final String errorDescription;
  final double aspectRatio;

  /// 视频像素尺寸（来自 `VideoPlayerValue.size`），仅用于日志与排障。
  final Size? size;

  bool get hasError => errorDescription.isNotEmpty;

  /// 时长是否可用（未知时长不能参与比例计算）。
  bool get hasDuration => duration.inMilliseconds > 0;

  /// 日志用尺寸串，未就绪时为 `unknown`。
  String get sizeLabel {
    final Size? s = size;
    if (s == null || s.isEmpty) {
      return 'unknown';
    }
    return '${s.width.toStringAsFixed(0)}x${s.height.toStringAsFixed(0)}';
  }

  /// 已播放比例（0–1），时长未知时返回 0。
  double get progress {
    final int total = duration.inMilliseconds;
    if (total <= 0) {
      return 0;
    }
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  /// 已缓冲比例（0–1），来自真实 `buffered` 末段。
  ///
  /// `bufferedPosition` 在 [fromValue] 里已经按 `duration` 截断，
  /// 这里再 clamp 一次，保证 UI 拿到的比例永远不越界。
  double get bufferFraction {
    final int total = duration.inMilliseconds;
    if (total <= 0) {
      return 0;
    }
    return (bufferedPosition.inMilliseconds / total).clamp(0.0, 1.0);
  }

  bool get isEnded =>
      duration > Duration.zero && position >= duration - const Duration(milliseconds: 300);

  PlayerSnapshot copyWith({
    bool? isInitialized,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? bufferedPosition,
    Duration? duration,
    double? playbackSpeed,
    double? volume,
    String? errorDescription,
    double? aspectRatio,
    Size? size,
  }) {
    return PlayerSnapshot(
      isInitialized: isInitialized ?? this.isInitialized,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      duration: duration ?? this.duration,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      volume: volume ?? this.volume,
      errorDescription: errorDescription ?? this.errorDescription,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      size: size ?? this.size,
    );
  }

  /// 从 `VideoPlayerValue` 直接映射；这是唯一的构造入口，保证数据真实性。
  factory PlayerSnapshot.fromValue(VideoPlayerValue v) {
    final Duration duration = v.duration;
    // `VideoPlayerValue.buffered` 可能为空，末段也可能越过 duration（部分后端如此）。
    final Duration rawBuffered = v.buffered.isEmpty ? Duration.zero : v.buffered.last.end;
    final Duration buffered = duration > Duration.zero && rawBuffered > duration
        ? duration
        : rawBuffered;
    return PlayerSnapshot(
      isInitialized: v.isInitialized,
      isPlaying: v.isPlaying,
      isBuffering: v.isBuffering,
      position: v.position,
      bufferedPosition: buffered,
      duration: duration,
      playbackSpeed: v.playbackSpeed,
      volume: v.volume,
      errorDescription: v.errorDescription ?? '',
      aspectRatio: v.aspectRatio > 0 ? v.aspectRatio : 16 / 9,
      size: v.size,
    );
  }
}
