import 'package:shared_preferences/shared_preferences.dart';

import 'playback_diag.dart';

/// SOURCE-P2-08B2-2：诊断开关的持久化。
///
/// 默认值沿用 B1 的行为（开启）。关闭时直接落 `PlaybackDiag.enabled = false`，
/// 而 [PlaybackDiag.emit] / [PlaybackDiag.emitProxy] 的第一行就是该开关判断，
/// 所以普通事件与代理事件会一起停写 —— 不是只把 UI 藏起来。
class DiagSettings {
  DiagSettings._();

  static const String kEnabledKey = 'playback_diag_enabled_v1';

  /// 读取开关并应用到 [PlaybackDiag]；返回当前值。启动时调用一次。
  static Future<bool> load({
    SharedPreferences? prefs,
    PlaybackDiag? diag,
  }) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    final bool enabled = p.getBool(kEnabledKey) ?? true;
    (diag ?? PlaybackDiag.instance).enabled = enabled;
    return enabled;
  }

  /// 写入开关并立即生效；返回写入后的值。
  static Future<bool> setEnabled(
    bool value, {
    SharedPreferences? prefs,
    PlaybackDiag? diag,
  }) async {
    final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
    await p.setBool(kEnabledKey, value);
    final PlaybackDiag target = diag ?? PlaybackDiag.instance;
    target.enabled = value;
    if (!value) {
      // 关掉前把队列里已有的行刷完，避免半截文件。
      await target.flush();
    }
    return value;
  }
}
