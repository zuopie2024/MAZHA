import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../common/tilt_sensor.dart';

/// 播放器方向策略（UI-2C-6-R1 §6）。
///
/// 三状态 + 一个显式指定：
/// - [follow]：播放器自己按姿态切横竖（系统自动旋转关闭也生效）；
/// - [freeze]：冻结按下时的界面方向；
/// - [lockLandscape] / [lockPortrait]：锁定指定方向。
enum PlayerOrientationPolicy {
  follow,
  freeze,
  lockLandscape,
  lockPortrait;

  String get label => switch (this) {
    PlayerOrientationPolicy.follow => '自动跟随',
    PlayerOrientationPolicy.freeze => '锁定当前',
    PlayerOrientationPolicy.lockLandscape => '锁定横屏',
    PlayerOrientationPolicy.lockPortrait => '锁定竖屏',
  };
}

/// 播放器自己的姿态识别 + 方向下发。
///
/// 硬约束（R1 §6）：
/// 1. 只用公开传感器（`com.m3catvod/sensors`，已有通道），不读系统自动旋转开关；
/// 2. 姿态判定带阈值与稳定窗口，防抖（抖动 / 临界角反复切换）；
/// 3. 合盖由调用方传入 [apply] 的 `folded`，优先级最高——合盖永远是横屏；
/// 4. 真正下发的是 `SystemChrome.setPreferredOrientations`（应用级），
///    **不改系统全局旋转设置**，退出时恢复为空列表（交回系统）。
class PlayerOrientationController extends ChangeNotifier {
  PlayerOrientationController() {
    _subscription = tiltStream().listen(_onTilt, onError: (Object _) {});
  }

  /// |dx| 超过它才认为设备已经转倒（约 33°；小于它保持现状）。
  static const double _rollThreshold = 0.55;

  /// 判定需要稳定这么久才真正下发，避免临界角抖动。
  static const Duration _stableFor = Duration(milliseconds: 700);

  bool _folded = false;
  bool _windowLandscape = true;
  // P3-2 纠偏：默认锁竖屏；横屏只在「全屏」动作里显式下发（见 PlayerStage）。
  PlayerOrientationPolicy _policy = PlayerOrientationPolicy.lockPortrait;

  /// [freeze] 状态下冻结的方向（true = 横屏）。
  bool _frozenLandscape = true;

  /// 跟随模式下当前判定的姿态方向（true = 横屏）。
  bool _sensorLandscape = true;
  DateTime? _lastCandidateAt;
  bool? _candidateLandscape;

  StreamSubscription<({double dx, double dy})>? _subscription;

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
      PlayerOrientationPolicy.follow => _sensorLandscape,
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
    return p == PlayerOrientationPolicy.lockLandscape ||
        p == PlayerOrientationPolicy.follow;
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

  /// 用户在右下角方向菜单里选了一个策略。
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
    if (next == PlayerOrientationPolicy.follow) {
      // 回到跟随：以当前窗口方向作为起点，避免一上来就猛转。
      _sensorLandscape = _windowLandscape;
      _candidateLandscape = null;
      _lastCandidateAt = null;
    }
    debugPrint(
      'PLAYER orient policy=${_policy.name} '
      'frozen=${_frozenLandscape ? 'landscape' : 'portrait'} '
      'window=${_windowLandscape ? 'landscape' : 'portrait'}',
    );
    notifyListeners();
    _apply(preferLandscape: _folded || effectiveLandscape);
  }

  void _onTilt(({double dx, double dy}) tilt) {
    // 合盖或非跟随态：不消费传感器，保持界面稳定。
    if (_folded || _policy != PlayerOrientationPolicy.follow) {
      return;
    }
    final bool? candidate = tilt.dx.abs() <= _rollThreshold
        ? null
        : tilt.dx > 0;
    if (candidate == null) {
      // 回到死区：清掉候选，但**不改**当前方向（迟滞）。
      _candidateLandscape = null;
      _lastCandidateAt = null;
      return;
    }
    if (candidate == _sensorLandscape) {
      _candidateLandscape = null;
      _lastCandidateAt = null;
      return;
    }
    final DateTime now = DateTime.now();
    if (_candidateLandscape != candidate) {
      _candidateLandscape = candidate;
      _lastCandidateAt = now;
      return;
    }
    final DateTime? since = _lastCandidateAt;
    if (since == null || now.difference(since) < _stableFor) {
      return;
    }
    _sensorLandscape = candidate;
    _candidateLandscape = null;
    _lastCandidateAt = null;
    debugPrint(
      'PLAYER orient follow -> ${candidate ? 'landscape' : 'portrait'} '
      'dx=${tilt.dx.toStringAsFixed(2)}',
    );
    notifyListeners();
    _apply(preferLandscape: candidate);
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
    _subscription?.cancel();
    _subscription = null;
    // 退出播放器：交回系统（不改系统设置，只是不再强制）。
    unawaited(SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]));
    super.dispose();
  }
}
