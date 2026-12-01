import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/watch_progress.dart';

/// 播放设置（与外观设置分开，对应「我的 → 播放设置」那一页）。
class PlaybackSettings {
  const PlaybackSettings({
    this.autoPlay = true,
    this.rememberPosition = true,
    this.gestureSeek = true,
    this.hardwareDecode = true,
    this.autoNext = true,
    this.loopCurrent = false,
  });

  final bool autoPlay;
  final bool rememberPosition;
  final bool gestureSeek;
  final bool hardwareDecode;

  /// 播完自动下一集（Batch 2）。默认开，与 FongMi 5.8.7 的默认一致。
  final bool autoNext;

  /// 单集循环（Batch 2）。默认关；开启后**优先于**自动下一集。
  final bool loopCurrent;

  PlaybackSettings copyWith({
    bool? autoPlay,
    bool? rememberPosition,
    bool? gestureSeek,
    bool? hardwareDecode,
    bool? autoNext,
    bool? loopCurrent,
  }) => PlaybackSettings(
    autoPlay: autoPlay ?? this.autoPlay,
    rememberPosition: rememberPosition ?? this.rememberPosition,
    gestureSeek: gestureSeek ?? this.gestureSeek,
    hardwareDecode: hardwareDecode ?? this.hardwareDecode,
    autoNext: autoNext ?? this.autoNext,
    loopCurrent: loopCurrent ?? this.loopCurrent,
  );

  Map<String, Object?> toJson() => {
    'autoPlay': autoPlay,
    'rememberPosition': rememberPosition,
    'gestureSeek': gestureSeek,
    'hardwareDecode': hardwareDecode,
    'autoNext': autoNext,
    'loopCurrent': loopCurrent,
  };

  factory PlaybackSettings.fromJson(Map<String, Object?> json) =>
      PlaybackSettings(
        autoPlay: json['autoPlay'] as bool? ?? true,
        rememberPosition: json['rememberPosition'] as bool? ?? true,
        gestureSeek: json['gestureSeek'] as bool? ?? true,
        hardwareDecode: json['hardwareDecode'] as bool? ?? true,
        autoNext: json['autoNext'] as bool? ?? true,
        loopCurrent: json['loopCurrent'] as bool? ?? false,
      );

  /// 从落盘的极简 JSON 串解析。老版本没有 `autoNext` / `loopCurrent` 两个键时
  /// 按默认值补齐（autoNext=true、loopCurrent=false），不把老用户的设置读坏。
  factory PlaybackSettings.fromRaw(String raw) => PlaybackSettings(
    autoPlay: raw.contains('"autoPlay":true'),
    rememberPosition: raw.contains('"rememberPosition":true'),
    gestureSeek: raw.contains('"gestureSeek":true'),
    hardwareDecode: raw.contains('"hardwareDecode":true'),
    autoNext: !raw.contains('"autoNext":false'),
    loopCurrent: raw.contains('"loopCurrent":true'),
  );
}

class PlaybackNotifier extends Notifier<PlaybackSettings> {
  static const _key = 'playback_settings';
  static const _positionPrefix = 'play_position_';
  SharedPreferences? _prefs;

  @override
  PlaybackSettings build() => const PlaybackSettings();

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs?.getString(_key);
    if (raw == null || raw.isEmpty) {
      return;
    }
    // 极简解析：只认 true/false 几个键，避免引 json 依赖。
    // 新键（autoNext / loopCurrent）缺失时按默认值补齐，兼容老落盘数据。
    state = PlaybackSettings.fromRaw(raw);
  }

  void _save(PlaybackSettings next) {
    state = next;
    final raw =
        '{'
        '"autoPlay":${next.autoPlay},'
        '"rememberPosition":${next.rememberPosition},'
        '"gestureSeek":${next.gestureSeek},'
        '"hardwareDecode":${next.hardwareDecode},'
        '"autoNext":${next.autoNext},'
        '"loopCurrent":${next.loopCurrent}'
        '}';
    _prefs?.setString(_key, raw);
  }

  void setAutoPlay(bool value) => _save(state.copyWith(autoPlay: value));

  void setRememberPosition(bool value) =>
      _save(state.copyWith(rememberPosition: value));

  void setGestureSeek(bool value) => _save(state.copyWith(gestureSeek: value));

  void setHardwareDecode(bool value) =>
      _save(state.copyWith(hardwareDecode: value));

  void setAutoNext(bool value) => _save(state.copyWith(autoNext: value));

  void setLoopCurrent(bool value) => _save(state.copyWith(loopCurrent: value));

  /// 播放进度（按 源+线路+剧集 记），rememberPosition 关闭时不落盘。
  int positionOf(String key, {int? durationMs}) {
    if (!state.rememberPosition) {
      return 0;
    }
    final int raw = _prefs?.getInt('$_positionPrefix$key') ?? 0;
    // 已看完的一集不该再「续播到片尾」：时长已知且播到 95% 以上时从 0 开始。
    // 口径与历史卡「已看完」标记共用 watch_progress.dart，避免两处各判一次。
    final int clamped = PlaybackPosition.clamp(raw, durationMs: durationMs);
    return resumeStartFor(positionMs: clamped, durationMs: durationMs ?? 0);
  }

  Future<void> savePosition(
    String key,
    int milliseconds, {
    int? durationMs,
  }) async {
    if (!state.rememberPosition || _prefs == null) {
      return;
    }
    final int value = PlaybackPosition.clamp(
      milliseconds,
      durationMs: durationMs,
    );
    if (value <= 0) {
      await _prefs!.remove('$_positionPrefix$key');
      return;
    }
    await _prefs!.setInt('$_positionPrefix$key', value);
  }
}

/// 播放进度的取值范围校验（2.12-1 的缺陷修复）。
///
/// 旧实现把任意整数原样落盘：负数、超过片子时长的值（比如换集后残留的
/// 3 小时进度）都会被当成有效续播点，起播直接 seek 到片尾。
/// 这里给出唯一口径：**负值归零、超过已知时长按时长截断、未知时长按 12 小时封顶**。
abstract final class PlaybackPosition {
  /// 未知时长时的上限（12 小时，够覆盖任何单集）。
  static const int maxUnknownDurationMs = 12 * 60 * 60 * 1000;

  static int clamp(int milliseconds, {int? durationMs}) {
    if (milliseconds <= 0) {
      return 0;
    }
    final int cap = (durationMs != null && durationMs > 0)
        ? durationMs
        : maxUnknownDurationMs;
    return milliseconds > cap ? cap : milliseconds;
  }
}

final playbackSettingsProvider =
    NotifierProvider<PlaybackNotifier, PlaybackSettings>(PlaybackNotifier.new);
