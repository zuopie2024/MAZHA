import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_http.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 字幕偏好：沿用 `playbackSettingsProvider` 的「一个 JSON 字符串 + 显式 load()」模式。
///
/// 注意 [load] 之前 `_prefs` 为 null，此时 [SubtitleNotifier.save] 只更新内存状态、不落盘，
/// 因此 `app.dart` 启动时必须调用一次 `load()`（与播放设置同点位）。
class SubtitleNotifier extends Notifier<SubtitleSettings> {
  static const String _key = 'subtitle_settings';
  SharedPreferences? _prefs;

  @override
  SubtitleSettings build() => const SubtitleSettings();

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final String? raw = _prefs?.getString(_key);
    if (raw == null || raw.isEmpty) {
      return;
    }
    state = SubtitleSettings.fromRaw(raw);
  }

  Future<void> _save(SubtitleSettings next) async {
    state = next;
    await _prefs?.setString(_key, jsonEncode(next.toJson()));
  }

  Future<void> setEnabled(bool value) => _save(state.copyWith(enabled: value));

  Future<void> setLanguage(SubtitleLanguagePreference value) =>
      _save(state.copyWith(language: value));

  Future<void> setFontScale(double value) =>
      _save(state.copyWith(fontScale: value));

  Future<void> setDelay(int milliseconds) =>
      _save(state.copyWith(delayMs: milliseconds));

  /// 手动检索词：留空即回到「作品名 / 原始片名」自动候选。
  Future<void> setQuery(String value) => _save(state.copyWith(query: value));
}

final subtitleSettingsProvider =
    NotifierProvider<SubtitleNotifier, SubtitleSettings>(SubtitleNotifier.new);

/// 字幕服务：真实联网取字。测试里可以 override 成注入 fetcher 的实例。
final subtitleServiceProvider = Provider<SubtitleService>((ref) {
  return SubtitleService(fetcher: HttpSubtitleFetcher().call);
});
