import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 播放设置（与外观设置分开，对应「我的 → 播放设置」那一页）。
class PlaybackSettings {
  const PlaybackSettings({
    this.autoPlay = true,
    this.rememberPosition = true,
    this.gestureSeek = true,
    this.hardwareDecode = true,
  });

  final bool autoPlay;
  final bool rememberPosition;
  final bool gestureSeek;
  final bool hardwareDecode;

  PlaybackSettings copyWith({
    bool? autoPlay,
    bool? rememberPosition,
    bool? gestureSeek,
    bool? hardwareDecode,
  }) => PlaybackSettings(
    autoPlay: autoPlay ?? this.autoPlay,
    rememberPosition: rememberPosition ?? this.rememberPosition,
    gestureSeek: gestureSeek ?? this.gestureSeek,
    hardwareDecode: hardwareDecode ?? this.hardwareDecode,
  );

  Map<String, Object?> toJson() => {
    'autoPlay': autoPlay,
    'rememberPosition': rememberPosition,
    'gestureSeek': gestureSeek,
    'hardwareDecode': hardwareDecode,
  };

  factory PlaybackSettings.fromJson(Map<String, Object?> json) =>
      PlaybackSettings(
        autoPlay: json['autoPlay'] as bool? ?? true,
        rememberPosition: json['rememberPosition'] as bool? ?? true,
        gestureSeek: json['gestureSeek'] as bool? ?? true,
        hardwareDecode: json['hardwareDecode'] as bool? ?? true,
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
    // 极简解析：只要 true/false 四个键，避免引 json 依赖
    state = PlaybackSettings(
      autoPlay: raw.contains('"autoPlay":true'),
      rememberPosition: raw.contains('"rememberPosition":true'),
      gestureSeek: raw.contains('"gestureSeek":true'),
      hardwareDecode: raw.contains('"hardwareDecode":true'),
    );
  }

  void _save(PlaybackSettings next) {
    state = next;
    final raw = '{'
        '"autoPlay":${next.autoPlay},'
        '"rememberPosition":${next.rememberPosition},'
        '"gestureSeek":${next.gestureSeek},'
        '"hardwareDecode":${next.hardwareDecode}'
        '}';
    _prefs?.setString(_key, raw);
  }

  void setAutoPlay(bool value) => _save(state.copyWith(autoPlay: value));

  void setRememberPosition(bool value) =>
      _save(state.copyWith(rememberPosition: value));

  void setGestureSeek(bool value) => _save(state.copyWith(gestureSeek: value));

  void setHardwareDecode(bool value) =>
      _save(state.copyWith(hardwareDecode: value));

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
