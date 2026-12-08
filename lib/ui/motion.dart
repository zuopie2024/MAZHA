import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:flutter/physics.dart';

const fadeTabDuration = Duration(milliseconds: 220);
const fadeTabCurve = Curves.easeInOut;

/// Plays [spring] over the first [seconds] of an animation, easing out the
/// remaining residual so the curve still ends exactly at 1.
class SpringCurve extends Curve {
  SpringCurve(SpringDescription spring, {required this.seconds})
    : _simulation = SpringSimulation(spring, 0, 1, 0);

  final double seconds;
  final SpringSimulation _simulation;

  late final double _residual = 1 - _simulation.x(seconds);

  @override
  double transformInternal(double t) =>
      _simulation.x(t * seconds) + _residual * t;
}

final dropletSpring = ExpressiveWidgetSprings.droplet;

/// 全局动效规范：自研动画统一从这里取时长与曲线，避免各处随手写数字。
///
/// - 状态切换（开关、分段、选中）走 [fast] + [standard]，不制造等待；
/// - 展开/收起与布局变化走 [medium]；
/// - 页面/路由过渡走 [transition]，弹窗走 [dialog]；
/// - 强调型吸附动作用 [spring]，但不叠加延迟。
abstract final class AppMotion {
  static const Duration instant = Duration(milliseconds: 120);
  static const Duration fast = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 280);
  static const Duration transition = Duration(milliseconds: 300);
  static const Duration dialog = Duration(milliseconds: 220);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve spring = Curves.easeOutBack;
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
}

/// Rises to 1 at [peak] and back, as iOS 27's droplets overshoot and swell.
double riseAndFall(double time, double peak, double sharpness) {
  if (time <= 0) {
    return 0;
  }
  final x = time / peak;
  return math.pow(x, sharpness) * math.exp(sharpness * (1 - x));
}
