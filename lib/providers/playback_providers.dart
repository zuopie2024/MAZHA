import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    final raw = '{'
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
  int positionOf(String key) {
    if (!state.rememberPosition) {
      return 0;
    }
    return _prefs?.getInt('$_positionPrefix$key') ?? 0;
  }

  Future<void> savePosition(String key, int milliseconds) async {
    if (!state.rememberPosition || _prefs == null) {
      return;
    }
    await _prefs!.setInt('$_positionPrefix$key', milliseconds);
  }
}

final playbackSettingsProvider =
    NotifierProvider<PlaybackNotifier, PlaybackSettings>(PlaybackNotifier.new);
