import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 内核「视频选择策略」探针结果（P5-3-4-α）。
///
/// 这三个字段是**唯一**能证明「当前视频轨道是自动还是手动」的证据源：
/// media3 的 `TrackSelectionParameters.overrides` / `disabledTrackTypes`。
/// Flutter 插件（video_player 2.14.1 / video_player_android 2.12.2）不转发这两个
/// 字段，所以由 MAZHA 自己的 Android 通道读取（见 `QualityProbeBridge.kt`）。
///
/// 读不到就是 [available] = false —— 调用方**不得**把「读不到」当成自动。
@immutable
class PlayerQualityProbe {
  const PlayerQualityProbe({
    required this.available,
    this.hasVideoOverride,
    this.videoDisabled,
    this.reason = '',
  });

  /// 通道不可用 / 播放器实例没绑定 / 反射失败：全部收敛到这里。
  const PlayerQualityProbe.unavailable(String reason)
      : this(available: false, reason: reason);

  /// 是否**成功**读到了策略状态。
  final bool available;

  /// 是否存在类型为 VIDEO 的 `TrackSelectionOverride`。
  ///
  /// - `true`  → 视频轨道被人为指定（manual）
  /// - `false` → 没有任何视频覆盖（automatic）
  /// - `null`  → 未知（仅在 [available] = false 时出现）
  final bool? hasVideoOverride;

  /// `disabledTrackTypes` 是否包含 VIDEO（切换分辨率时内核会短暂进入该状态）。
  final bool? videoDisabled;

  /// 不可用原因（稳定短码或异常文本），仅用于诊断与 UI 兜底文案。
  final String reason;

  bool get overrideKnown => available && hasVideoOverride != null;

  @override
  String toString() =>
      'PlayerQualityProbe(available: $available, hasVideoOverride: $hasVideoOverride, '
      'videoDisabled: $videoDisabled, reason: $reason)';
}

/// 「读策略状态 / 清除视频覆盖」的原生入口。
///
/// 抽象出来是为了两件事：
/// - 单测可以注入假实现，不需要真机也不需要 Android；
/// - 平台不支持时能明确返回 [PlayerQualityProbe.unavailable]，而不是假装成功。
abstract class PlayerQualityBridge {
  /// 读当前播放器实例的策略状态。
  Future<PlayerQualityProbe> probe(int playerId);

  /// 清除视频覆盖（只清 VIDEO），随后回读并返回**清除后**的真实状态。
  Future<PlayerQualityProbe> clearVideoOverrides(int playerId);
}

/// 非 Android 平台 / 通道缺失时的兜底：永远「不可用」。
class UnsupportedPlayerQualityBridge implements PlayerQualityBridge {
  const UnsupportedPlayerQualityBridge();

  @override
  Future<PlayerQualityProbe> probe(int playerId) async =>
      const PlayerQualityProbe.unavailable('unsupported_platform');

  @override
  Future<PlayerQualityProbe> clearVideoOverrides(int playerId) async =>
      const PlayerQualityProbe.unavailable('unsupported_platform');
}

/// Android 侧的实现：`mazha/quality` 通道。
///
/// 约定（两端必须一致）：
/// - 入参：`{'playerId': int}` —— 取自 `VideoPlayerController.playerId`，
///   与 `VideoPlayerPlugin.videoPlayers` 的 key 是同一个值（Dart 插件
///   `createWithOptions` 已确认返回 `TexturePlayerIds.playerId`）。
/// - 出参：`{'available': bool, 'hasVideoOverride': bool?, 'videoDisabled': bool?, 'reason': String}`
///   `available` 为 false 时其余字段可缺省。
class MethodChannelPlayerQualityBridge implements PlayerQualityBridge {
  const MethodChannelPlayerQualityBridge({
    this.channel = const MethodChannel('mazha/quality'),
  });

  final MethodChannel channel;

  @override
  Future<PlayerQualityProbe> probe(int playerId) async {
    return _invoke('probe', playerId);
  }

  @override
  Future<PlayerQualityProbe> clearVideoOverrides(int playerId) async {
    return _invoke('clearVideoOverrides', playerId);
  }

  Future<PlayerQualityProbe> _invoke(String method, int playerId) async {
    try {
      final Map<Object?, Object?>? raw =
          await channel.invokeMapMethod<Object?, Object?>(
        method,
        <String, Object?>{'playerId': playerId},
      );
      if (raw == null) {
        return const PlayerQualityProbe.unavailable('empty_result');
      }
      final bool available = raw['available'] == true;
      if (!available) {
        return PlayerQualityProbe.unavailable(
          '${raw['reason'] ?? 'unavailable'}',
        );
      }
      return PlayerQualityProbe(
        available: true,
        hasVideoOverride: raw['hasVideoOverride'] as bool?,
        videoDisabled: raw['videoDisabled'] as bool?,
        reason: '${raw['reason'] ?? ''}',
      );
    } on MissingPluginException {
      return const PlayerQualityProbe.unavailable('no_channel');
    } on PlatformException catch (error) {
      return PlayerQualityProbe.unavailable(
        '${error.code}${error.message == null ? '' : ':${error.message}'}',
      );
    } on Object catch (error) {
      return PlayerQualityProbe.unavailable('$error');
    }
  }
}

/// 当前平台可用的探针实现。
PlayerQualityBridge resolvePlayerQualityBridge() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const MethodChannelPlayerQualityBridge();
  }
  return const UnsupportedPlayerQualityBridge();
}
