import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「这台设备展开时窗口有多宽」的记忆。
///
/// 合盖时系统不再派发 FoldingFeature（外屏没有折痕），`DisplayManager` 也只返回
/// 当前点亮的那块屏，框架层拿不到「设备已合盖」的直接事实。唯一稳定可复用的
/// 证据是：**曾经在展开态量到过更大的窗口宽度**。
///
/// 因此这里只做一件事：把见过的最大窗口宽度记下来（可跨进程持久化），
/// 供 [PlayerWindowInfo.of] 在姿态未知时判断「现在的窗口是不是被折小了」。
/// 这是回退推断，不改变 posture（仍为 unknown）。
class PlayerFoldMemory {
  PlayerFoldMemory._();

  static const String _key = 'player.unfolded_width_dp';

  /// 已记住的展开态宽度（dp）；null = 还没量到过。
  static double? knownUnfoldedWidth;

  static bool _loaded = false;

  /// 读一次持久化值（幂等）。
  static Future<void> ensureLoaded() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final double? saved = prefs.getDouble(_key);
      if (saved != null && saved > 0) {
        knownUnfoldedWidth =
            knownUnfoldedWidth == null || saved > knownUnfoldedWidth!
                ? saved
                : knownUnfoldedWidth;
      }
    } catch (error) {
      debugPrint('PLAYER fold memory load failed: $error');
    }
  }

  /// 记住一个展开态宽度；只有更大时才更新并落盘。
  static Future<void> remember(double widthDp) async {
    if (widthDp <= 0) {
      return;
    }
    final double? known = knownUnfoldedWidth;
    if (known != null && widthDp <= known + 0.5) {
      return;
    }
    knownUnfoldedWidth = widthDp;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_key, widthDp);
      debugPrint('PLAYER fold memory remember=${widthDp.toStringAsFixed(1)}dp');
    } catch (error) {
      debugPrint('PLAYER fold memory save failed: $error');
    }
  }
}
