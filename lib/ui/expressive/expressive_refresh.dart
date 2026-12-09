import 'dart:async';
import 'dart:math' as math;

import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';

/// 下拉刷新的生命周期阶段 —— 全仓唯一一套刷新状态机。
///
/// P4-4 之前这里是「Bunpod 的 `ExpressiveRefreshIndicator` + 它自带的
/// `RefreshIndicatorStatus`」，物理量（`SpringDescription.withDampingRatio(
/// stiffness: 1500)`）写在 vendor 包里，与 P3-2 的四级弹簧并行；Reduced Motion
/// 也进不去。P4-4 起把**机制**抽出来按 MAZHA 重建：
///
/// * 手势判定、阈值、阻尼、过冲公式沿用原机制（见下面常量注释）；
/// * 位移弹簧改用 [ExpressiveSpringProfile.standard]（临界阻尼、无回弹），
///   Reduced Motion 下直接跳到目标位置，不播弹簧；
/// * 越过阈值时给一次 `snap` 触觉（只有用户手势能触发，自动完成不震）；
/// * 阶段对外暴露，页面可以据此显示「下拉刷新中」，但**不允许**再写第二套
///   下拉状态机。
enum ExpressiveRefreshPhase {
  /// 没有手势，也没有刷新。
  idle,

  /// 正在下拉，未到阈值。
  drag,

  /// 已越过阈值，松手就会刷新。
  armed,

  /// onRefresh 正在执行。
  refreshing,

  /// 刷新结束 / 取消，正在回弹到 0。
  settling,
}

/// 下拉刷新（MAZHA 实现）。
///
/// 机制（与 Bunpod `expressive_refresh_indicator` 同源，参数一致）：
/// * 原始拖动距离乘 [dragMultiplier]（0.5）做阻尼；
/// * 阻尼后位移到 [threshold]（80dp）即进入 armed；
/// * 超过阈值后按 `1 + (t - t²/4)` 压住过冲，最多到 [maxOvershoot]（2.0）；
/// * 只有带 `dragDetails` 的 `ScrollStart/Update` 才算起手（`jumpTo`、
///   惯性滚动不算），且只在列表贴边时开始；
/// * refreshing 期间再次下拉不会重复触发。
class ExpressiveRefresh extends StatefulWidget {
  const ExpressiveRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.edgeOffset = 0,
    this.semanticsLabel,
    this.onPhaseChange,
    this.enableHaptics = true,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  /// 指示器起始/裁切位置相对列表顶部的偏移（状态栏、固定头部高度）。
  final double edgeOffset;

  final String? semanticsLabel;

  /// 阶段变化回调；只在阶段真的变化时触发。
  final ValueChanged<ExpressiveRefreshPhase>? onPhaseChange;

  /// 是否在越过阈值时给一次 `snap` 触觉（默认开）。
  final bool enableHaptics;

  final ScrollNotificationPredicate notificationPredicate;

  @override
  State<ExpressiveRefresh> createState() => ExpressiveRefreshState();
}

class ExpressiveRefreshState extends State<ExpressiveRefresh>
    with SingleTickerProviderStateMixin {
  /// 阻尼后位移到该值即 armed（Bunpod `_kPositionalThreshold`）。
  static const double threshold = 80.0;

  /// 指示器最多走多远（Bunpod `_kIndicatorMaxDistance`）。
  static const double maxDistance = 80.0;

  /// 原始拖动的阻尼系数（Bunpod `_kDragMultiplier`）。
  static const double dragMultiplier = 0.5;

  /// 过冲上限（Bunpod `_kMaxOvershootFraction`）。
  static const double maxOvershoot = 2.0;

  /// 指示器容器尺寸（Bunpod `_kIndicatorSize`）。
  static const double indicatorSize = 48.0;

  static const Duration crossfadeDuration = Duration(milliseconds: 200);

  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
  );

  ExpressiveRefreshPhase _phase = ExpressiveRefreshPhase.idle;
  double _fraction = 0;
  double _dragOffset = 0;
  bool _indicatorAtTop = true;
  bool _armedHapticSent = false;

  /// 手势代次：回弹动画的收尾回调只在「没有被新手势接管」时才允许落地。
  int _gestureSeq = 0;
  Future<void>? _pending;
  Object? _lastError;

  ExpressiveRefreshPhase get phase => _phase;

  /// 最近一次刷新的失败原因；成功后清空。页面可据此提示「刷新失败」，
  /// 但状态机本身不因为失败停住 —— 一律回到 idle。
  Object? get lastError => _lastError;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTick);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onTick)
      ..dispose();
    super.dispose();
  }

  void _onTick() {
    final double next = _controller.value;
    if (next == _fraction) {
      return;
    }
    setState(() => _fraction = next);
  }

  void _setPhase(ExpressiveRefreshPhase next) {
    if (_phase == next) {
      return;
    }
    setState(() => _phase = next);
    widget.onPhaseChange?.call(next);
  }

  /// 位移比例：阈值内线性，越过后按 `1 + (t - t²/4)` 压住过冲。
  static double fractionFor(double dragOffset) {
    final double adjusted = dragOffset * dragMultiplier;
    final double raw = adjusted / threshold;
    if (adjusted <= threshold) {
      return raw.clamp(0.0, 1.0);
    }
    final double overshoot = (raw - 1.0).clamp(0.0, 2.0);
    final double tensionPercent = overshoot - (overshoot * overshoot) / 4.0;
    return (1.0 + tensionPercent).clamp(0.0, maxOvershoot);
  }

  bool _shouldStart(ScrollNotification notification) {
    final bool dragging =
        notification is ScrollStartNotification &&
        notification.dragDetails != null;
    return dragging &&
        ((notification.metrics.axisDirection == AxisDirection.up &&
                notification.metrics.extentAfter == 0.0) ||
            (notification.metrics.axisDirection == AxisDirection.down &&
                notification.metrics.extentBefore == 0.0)) &&
        // 回弹（settling）途中再次下拉要能重新接管：Flutter 自己的
        // RefreshIndicator 同样允许打断回弹，否则用户会觉得「拉不动」。
        (_phase == ExpressiveRefreshPhase.idle ||
            _phase == ExpressiveRefreshPhase.settling) &&
        _start(notification.metrics.axisDirection);
  }

  bool _start(AxisDirection direction) {
    switch (direction) {
      case AxisDirection.down:
      case AxisDirection.up:
        _indicatorAtTop = direction == AxisDirection.down;
      case AxisDirection.left:
      case AxisDirection.right:
        // 横向滚动不支持下拉刷新。
        return false;
    }
    // 打断尚未结束的回弹动画，位置由本次手势重新决定。
    _gestureSeq++;
    _controller.stop();
    _dragOffset = 0;
    _fraction = 0;
    _armedHapticSent = false;
    _setPhase(ExpressiveRefreshPhase.drag);
    return true;
  }

  bool _handleScroll(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) {
      return false;
    }
    if (_shouldStart(notification)) {
      return false;
    }
    final bool atEdge = switch (notification.metrics.axisDirection) {
      AxisDirection.down || AxisDirection.up => true,
      AxisDirection.left || AxisDirection.right => false,
    };
    if (!atEdge &&
        (_phase == ExpressiveRefreshPhase.drag ||
            _phase == ExpressiveRefreshPhase.armed)) {
      _dismiss();
      return false;
    }
    switch (notification) {
      case ScrollUpdateNotification():
        if (_phase == ExpressiveRefreshPhase.drag ||
            _phase == ExpressiveRefreshPhase.armed) {
          _dragOffset = notification.metrics.axisDirection == AxisDirection.down
              ? _dragOffset - (notification.scrollDelta ?? 0)
              : _dragOffset + (notification.scrollDelta ?? 0);
          _applyDrag();
        }
        if (_phase == ExpressiveRefreshPhase.armed &&
            notification.dragDetails == null) {
          // iOS 回弹：overscroll 结束后 scroll 会自己弹回，此时没有 dragDetails。
          _beginRefresh();
        }
      case OverscrollNotification():
        if (_phase == ExpressiveRefreshPhase.drag ||
            _phase == ExpressiveRefreshPhase.armed) {
          _dragOffset = notification.metrics.axisDirection == AxisDirection.down
              ? _dragOffset - notification.overscroll
              : _dragOffset + notification.overscroll;
          _applyDrag();
        }
      case ScrollEndNotification():
        if (_phase == ExpressiveRefreshPhase.armed) {
          if (_fraction < 1.0) {
            _dismiss();
          } else {
            _beginRefresh();
          }
        } else if (_phase == ExpressiveRefreshPhase.drag) {
          _dismiss();
        }
      default:
        break;
    }
    return false;
  }

  bool _handleGlow(OverscrollIndicatorNotification notification) {
    if (notification.depth != 0 || !notification.leading) {
      return false;
    }
    if (_phase == ExpressiveRefreshPhase.drag) {
      notification.disallowIndicator();
      return true;
    }
    return false;
  }

  void _applyDrag() {
    double fraction = fractionFor(math.max(_dragOffset, 0));
    // armed 之后保持不低于 1，避免手指微回就被取消。
    if (_phase == ExpressiveRefreshPhase.armed) {
      fraction = math.max(fraction, 1.0);
    }
    fraction = fraction.clamp(0.0, maxOvershoot);
    if (fraction != _fraction) {
      setState(() => _fraction = fraction);
    }
    if (_phase == ExpressiveRefreshPhase.drag && fraction >= 1.0) {
      _setPhase(ExpressiveRefreshPhase.armed);
      if (widget.enableHaptics && !_armedHapticSent) {
        _armedHapticSent = true;
        // 越过阈值是"可以松手了"的确认点，属于用户动作语义 → 一次 snap。
        unawaited(ExpressiveHaptics.snap());
      }
    }
  }

  /// 触发一次刷新；已在刷新中则忽略（重复触发保护）。
  void _beginRefresh() {
    if (_phase == ExpressiveRefreshPhase.refreshing) {
      return;
    }
    // 进入刷新即作废任何仍在路上的回弹收尾回调。
    _gestureSeq++;
    _setPhase(ExpressiveRefreshPhase.refreshing);
    _lastError = null;
    _animateTo(1.0);
    // 失败的请求不该把异常甩到手势栈上：这里吞掉，交给页面的数据层去显
    // 空/错状态（P4-5 的 NullStatus），刷新本身一律回到 idle。
    // ignore: avoid_catches_without_on_clauses
    final Future<void> result = widget.onRefresh().catchError((Object error, StackTrace stack) {
      _lastError = error;
    });
    _pending = result;
    result.whenComplete(() {
      if (!mounted || _phase != ExpressiveRefreshPhase.refreshing) {
        return;
      }
      _dismiss();
    });
  }

  /// 程序化触发（例如"刷新失败后重试"按钮）。刷新中和回弹中调用会直接返回。
  Future<void> show() {
    final Future<void>? pending = _pending;
    if (_phase == ExpressiveRefreshPhase.refreshing) {
      return pending ?? Future<void>.value();
    }
    if (_phase != ExpressiveRefreshPhase.idle) {
      return Future<void>.value();
    }
    _indicatorAtTop = true;
    _dragOffset = threshold / dragMultiplier;
    _fraction = 1;
    _beginRefresh();
    return _pending ?? Future<void>.value();
  }

  void _dismiss() {
    if (_phase == ExpressiveRefreshPhase.idle) {
      return;
    }
    // 减少动效下不做回弹动画，也就不广播 settling 阶段：
    // 状态直接从 refreshing 落到 idle，避免「已经归位还在 settling」的假状态。
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    if (!reduce) {
      _setPhase(ExpressiveRefreshPhase.settling);
    }
    final int token = _gestureSeq;
    _animateTo(0).then((_) {
      if (!mounted || token != _gestureSeq) {
        // 回弹途中被新手势接管：这次收尾作废，不能回写 idle 覆盖拖动状态。
        return;
      }
      _dragOffset = 0;
      _fraction = 0;
      _armedHapticSent = false;
      _pending = null;
      _setPhase(ExpressiveRefreshPhase.idle);
    });
  }

  /// 回弹/落位：减少动效时直接跳位，不做弹簧。
  Future<void> _animateTo(double target) {
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    if (reduce) {
      _controller.value = target;
      _onTick();
      return Future<void>.value();
    }
    final SpringDescription physics =
        ExpressiveSpringProfile.physics(ExpressiveMotionTier.standard);
    _controller.value = _fraction;
    return _controller
        .animateWith(SpringSimulation(physics, _fraction, target, 0))
        .orCancel
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final Widget child = NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: NotificationListener<OverscrollIndicatorNotification>(
        onNotification: _handleGlow,
        child: widget.child,
      ),
    );
    if (_phase == ExpressiveRefreshPhase.idle) {
      return child;
    }
    return Stack(
      children: <Widget>[
        child,
        Positioned(
          top: _indicatorAtTop ? widget.edgeOffset : 0.0,
          bottom: _indicatorAtTop ? 0.0 : widget.edgeOffset,
          left: 0.0,
          right: 0.0,
          // 绘制用，不抢手势：下拉由下面的可滚动区域own。
          child: IgnorePointer(
            child: ClipRect(
              child: Align(
                alignment: _indicatorAtTop
                    ? Alignment.topCenter
                    : Alignment.bottomCenter,
                child: Builder(
                  builder: (BuildContext context) {
                    final double translate =
                        _fraction * maxDistance - indicatorSize;
                    return Transform.translate(
                      offset: Offset(
                        0.0,
                        _indicatorAtTop ? translate : -translate,
                      ),
                      child: _indicator(context),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _indicator(BuildContext context) {
    final String label = widget.semanticsLabel ?? '刷新';
    final bool refreshing = _phase == ExpressiveRefreshPhase.refreshing;
    // 刷新中：不确定时长的形变；下拉中：跟着手指的确定态（形状随进度 Morph）。
    // 交叉淡入 200ms，避免"转圈突然变大"。
    return AnimatedSwitcher(
      duration: crossfadeDuration,
      child: refreshing
          ? ExpressiveLoadingIndicator(
              key: const ValueKey<bool>(true),
              size: indicatorSize,
              contained: true,
              semanticsLabel: label,
            )
          : Transform.rotate(
              key: const ValueKey<bool>(false),
              // 过冲阶段反向自转，和第 1.0 段的手感连起来。
              angle: _fraction > 1.0 ? -(_fraction - 1.0) * math.pi : 0.0,
              child: ExpressiveLoadingIndicator(
                size: indicatorSize,
                contained: true,
                semanticsLabel: label,
                progress: _fraction.clamp(0.0, 1.0),
              ),
            ),
    );
  }
}
