import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

/// 生产播放器对测试页暴露的「只读探针快照」。
///
/// 全部字段来自真实运行对象：`PlayerFacade` / `VideoPlayerController` /
/// `PlayerSnapshot` / `PlayerWindowInfo`，没有任何模拟值。
@immutable
class PlayerProbeSnapshot {
  const PlayerProbeSnapshot({
    required this.stageId,
    required this.facadeId,
    required this.controllerId,
    required this.urlHash,
    required this.layout,
    required this.layoutSource,
    required this.posture,
    required this.postureSource,
    required this.windowTag,
    required this.windowDp,
    required this.orientation,
    required this.railWidth,
    required this.foldCount,
    required this.flag,
    required this.episodeId,
    required this.episodeName,
    required this.phase,
    required this.isPlaying,
    required this.positionMs,
    required this.durationMs,
    required this.speed,
    required this.volume,
    required this.watchState,
  });

  /// `identityHashCode(state)`：用来证明窗口变化没有重建舞台。
  final int stageId;

  /// `identityHashCode(facade)`：用来证明没有重建 PlayerFacade。
  final int facadeId;

  /// `identityHashCode(controller)`：用来证明没有重建 VideoPlayerController。
  final int controllerId;

  /// 下发地址的稳定短哈希：变了就说明重新请求了播放地址。
  final String urlHash;

  /// A / B / C / D。
  final String layout;

  /// `posture`（由物理姿态推出）或 `window-fallback`（姿态未知时的回退）。
  final String layoutSource;

  /// FOLDED / FLAT / HALF_OPEN / UNKNOWN —— 系统窗口信息给的物理姿态。
  final String posture;
  final String postureSource;
  final String windowTag;
  final Size windowDp;
  final String orientation;
  final double railWidth;
  final int foldCount;

  final String flag;
  final String episodeId;
  final String episodeName;
  final String phase;
  final bool isPlaying;
  final int positionMs;
  final int durationMs;
  final double speed;
  final double volume;
  final String watchState;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'stageId': stageId,
        'facadeId': facadeId,
        'controllerId': controllerId,
        'urlHash': urlHash,
        'layout': layout,
        'layoutSource': layoutSource,
        'posture': posture,
        'postureSource': postureSource,
        'windowTag': windowTag,
        'windowDp': <String, num>{
          'w': double.parse(windowDp.width.toStringAsFixed(1)),
          'h': double.parse(windowDp.height.toStringAsFixed(1)),
        },
        'orientation': orientation,
        'railWidth': railWidth,
        'foldCount': foldCount,
        'flag': flag,
        'episodeId': episodeId,
        'episodeName': episodeName,
        'phase': phase,
        'isPlaying': isPlaying,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'speed': speed,
        'volume': volume,
        'watchState': watchState,
      };

  String get tag =>
      'layout=$layout($layoutSource) posture=$posture($postureSource) '
      '${windowDp.width.round()}x${windowDp.height.round()}dp '
      'fold=$foldCount rail=${railWidth.round()} phase=$phase '
      'pos=${(positionMs / 1000).toStringAsFixed(1)}s speed=${speed}x';
}

/// 播放器 → 测试页的单向只读通道（Debug 专用）。
class FoldProbeHub {
  FoldProbeHub._();

  static final FoldProbeHub instance = FoldProbeHub._();

  PlayerProbeSnapshot? Function()? _reader;
  int? _stageId;

  bool get attached => _reader != null;

  int? get stageId => _stageId;

  void attach(int stageId, PlayerProbeSnapshot? Function() reader) {
    _stageId = stageId;
    _reader = reader;
  }

  /// 只解绑自己：避免新 stage 先 attach、旧 stage 后 dispose 时把新通道清掉。
  void detach(int stageId) {
    if (_stageId != stageId) {
      return;
    }
    _stageId = null;
    _reader = null;
  }

  PlayerProbeSnapshot? read() {
    final PlayerProbeSnapshot? Function()? reader = _reader;
    if (reader == null) {
      return null;
    }
    try {
      return reader();
    } catch (error) {
      debugPrint('FOLDPROBE hub read failed: $error');
      return null;
    }
  }
}

/// 稳定短哈希（FNV-1a 32bit）：同一 url 每次都得到同一串，用来判断地址有没有变。
String foldUrlHash(String url) {
  int hash = 0x811c9dc5;
  for (final int unit in url.codeUnits) {
    hash ^= unit & 0xff;
    hash = (hash * 0x01000193) & 0xffffffff;
    hash ^= (unit >> 8) & 0xff;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
