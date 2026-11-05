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

  /// 展开态**短边**（dp）。合盖外屏即使被强制横屏，宽度也可能超过展开宽度，
  /// 单看宽度会漏判；短边（369dp vs 707dp）才是稳定的分辨维度。
  static const String _shortKey = 'player.unfolded_shortest_dp';

  /// 已记住的展开态宽度（dp）；null = 还没量到过。
  static double? knownUnfoldedWidth;

  /// 已记住的展开态短边（dp）；null = 还没量到过。
  static double? knownUnfoldedShortest;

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
      final double? savedShort = prefs.getDouble(_shortKey);
      if (savedShort != null && savedShort > 0) {
        knownUnfoldedShortest =
            knownUnfoldedShortest == null || savedShort > knownUnfoldedShortest!
                ? savedShort
                : knownUnfoldedShortest;
      }
    } catch (error) {
      debugPrint('PLAYER fold memory load failed: $error');
    }
  }

  /// 记住一个展开态窗口（宽 + 短边）；只有更大时才更新并落盘。
  static Future<void> remember(double sizeDp, {double? shortestDp}) async {
    if (sizeDp <= 0) {
      return;
    }
    final double? known = knownUnfoldedWidth;
    final bool wider = known == null || sizeDp > known + 0.5;
    if (wider) {
      knownUnfoldedWidth = sizeDp;
    }
    final double? knownShort = knownUnfoldedShortest;
    final bool longer =
        shortestDp != null &&
        shortestDp > 0 &&
        (knownShort == null || shortestDp > knownShort + 0.5);
    if (longer) {
      knownUnfoldedShortest = shortestDp;
    }
    if (!wider && !longer) {
      return;
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (wider) {
        await prefs.setDouble(_key, sizeDp);
      }
      if (longer) {
        await prefs.setDouble(_shortKey, shortestDp);
      }
      debugPrint(
        'PLAYER fold memory remember=${sizeDp.toStringAsFixed(1)}dp '
        'shortest=${(shortestDp ?? 0).toStringAsFixed(1)}dp',
      );
    } catch (error) {
      debugPrint('PLAYER fold memory save failed: $error');
    }
  }
}
