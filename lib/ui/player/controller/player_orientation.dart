import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 播放器方向策略：**已删除「自动跟随」**，只保留显式三态。
///
/// - [freeze]：冻结按下时的界面方向；
/// - [lockLandscape] / [lockPortrait]：锁定指定方向。
///
/// 生产改造要点：
/// 1. 不再读姿态传感器（`tilt_sensor` 依赖已移除），因此不会有「自己转」的行为；
/// 2. 方向只由「全屏」动作与页面生命周期决定（见 `PlayerStage`），
///    退出播放器时交回系统（清空 preferredOrientations），不改系统设置；
/// 3. 折叠态不再切换布局：合上/展开共用同一套控制器与同一条时间轴。
enum PlayerOrientationPolicy {
  freeze,
  lockLandscape,
  lockPortrait,
}

/// 方向下发器：合盖恒横屏，展开时按用户策略。
class PlayerOrientationController extends ChangeNotifier {
  PlayerOrientationController();

  bool _folded = false;
  bool _windowLandscape = true;

  // 默认锁竖屏；横屏只在「全屏」动作里显式下发（见 PlayerStage）。
  PlayerOrientationPolicy _policy = PlayerOrientationPolicy.lockPortrait;

  /// [freeze] 状态下冻结的方向（true = 横屏）。
  bool _frozenLandscape = true;

  /// 最近一次真正下发的方向（去重，避免反复触发配置变更）。
  bool? _appliedLandscape;

  PlayerOrientationPolicy get policy => _policy;
  bool get isFolded => _folded;

  /// 当前应当呈现的方向（合盖恒横屏）。
  bool get effectiveLandscape {
    if (_folded) {
      return true;
    }
    return switch (_policy) {
      PlayerOrientationPolicy.freeze => _frozenLandscape,
      PlayerOrientationPolicy.lockLandscape => true,
      PlayerOrientationPolicy.lockPortrait => false,
    };
  }

  /// 合盖时哪些策略不可用（UI 上要如实标注，不能假装能选）。
  bool isPolicyAvailable(PlayerOrientationPolicy p) {
    if (!_folded) {
      return true;
    }
    return p == PlayerOrientationPolicy.lockLandscape;
  }

  /// 由舞台在每帧窗口计算后调用。
  ///
  /// [folded] 来自 `PlayerWindowInfo.layout == foldedCinema`；
  /// [landscapeNow] 是当前窗口真实方向。
  void sync({required bool folded, required bool landscapeNow}) {
    final bool foldedChanged = folded != _folded;
    _folded = folded;
    _windowLandscape = landscapeNow;
    if (foldedChanged) {
      // 合盖 = 物理竖屏设备，播放器必须横屏；展开时回到用户策略。
      debugPrint(
        'PLAYER orient folded=$folded policy=${_policy.name} '
        'target=${(folded ? true : effectiveLandscape) ? 'landscape' : 'portrait'}',
      );
      _apply(preferLandscape: true);
      return;
    }
    if (folded) {
      _apply(preferLandscape: true);
      return;
    }
    _apply(preferLandscape: effectiveLandscape);
  }

  /// 用户在方向菜单里选了一个策略。
  void selectPolicy(PlayerOrientationPolicy next) {
    if (!isPolicyAvailable(next)) {
      debugPrint('PLAYER orient policy rejected=${next.name} reason=folded');
      return;
    }
    _policy = next;
    if (next == PlayerOrientationPolicy.freeze) {
      // 冻结「按下时的界面方向」，而不是传感器方向。
      _frozenLandscape = _windowLandscape;
    }
    debugPrint(
      'PLAYER orient policy=${_policy.name} '
      'frozen=${_frozenLandscape ? 'landscape' : 'portrait'} '
      'window=${_windowLandscape ? 'landscape' : 'portrait'}',
    );
    notifyListeners();
    _apply(preferLandscape: _folded || effectiveLandscape);
  }

  void _apply({required bool preferLandscape}) {
    final bool? last = _appliedLandscape;
    if (last == preferLandscape) {
      return;
    }
    _appliedLandscape = preferLandscape;
    final List<DeviceOrientation> orientations = preferLandscape
        ? const <DeviceOrientation>[
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]
        : const <DeviceOrientation>[DeviceOrientation.portraitUp];
    unawaited(SystemChrome.setPreferredOrientations(orientations));
    debugPrint(
      'PLAYER orient apply=${preferLandscape ? 'landscape' : 'portrait'} '
      'policy=${_policy.name} folded=$_folded',
    );
  }

  @override
  void dispose() {
    // 退出播放器：交回系统（不改系统设置，只是不再强制）。
    unawaited(SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]));
    super.dispose();
  }
}
