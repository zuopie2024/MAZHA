import 'dart:async';
import 'dart:ui' show SemanticsHitTestBehavior;

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

/// 弹层从打开到销毁的六个阶段。
///
/// 整个容器**只有一个状态字段**（[MazhaSheetRoute.phase]），拖动、回弹、
/// 关闭都必须先经过这里，禁止再用若干互相独立的 bool 拼状态。
enum MazhaSheetPhase {
  /// 尚未挂载或已彻底离开屏幕。
  closed,

  /// 入场动画进行中（弹簧或 Reduced Motion 的直落）。
  opening,

  /// 完全展开、静止。
  expanded,

  /// 用户正按住抓手拖动。
  dragging,

  /// 松手后正在回弹到 `expanded` 或 `closed`。
  settling,

  /// 已决定关闭，退场动画或路由 pop 进行中。
  closing,
}

/// 把路由的拖动/阶段能力下发给内容（抓手用它，业务代码不用碰）。
class MazhaSheetScope extends InheritedWidget {
  const MazhaSheetScope({
    super.key,
    required this.phase,
    required this.draggable,
    required this.sheetHeight,
    required this.startDrag,
    required this.dragPixels,
    required this.endDrag,
    required this.cancelDrag,
    required super.child,
  });

  final ValueListenable<MazhaSheetPhase> phase;
  final bool draggable;

  /// 当前弹层实际高度（px）。拖动位移以它为分母，和路由的进度同一坐标系。
  final double Function() sheetHeight;

  final VoidCallback startDrag;
  final void Function(double pixels) dragPixels;
  final void Function(double pixelsPerSecond) endDrag;
  final VoidCallback cancelDrag;

  static MazhaSheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MazhaSheetScope>();

  @override
  bool updateShouldNotify(MazhaSheetScope oldWidget) =>
      phase != oldWidget.phase || draggable != oldWidget.draggable;
}

/// 统一弹层入口：**全软件唯一**。
///
/// 与 Bunpod 原实现的差别（P4-2 迁移，见 `third_party/bunpod/README.md`）：
/// - 弹簧只来自 [ExpressiveSpringProfile.immersive]，不再在 route 里另写
///   `MaterialSpringMotion.*`；
/// - 松手吸附与展开各触发一次 [ExpressiveHapticLevel.snap] /
///   [ExpressiveHapticLevel.expand]，同一次状态转换不重复；
/// - Reduced Motion 走临界阻尼弹簧（零过冲、约 150 ms），拖动松手直接定位；
/// - 拖动所有权只在抓手（[MazhaSheetDragHandle]），内容区滚动不被容器抢走。
Future<T?> showMazhaSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  double maxHeightFactor = 0.92,
  Color? scrimColor,
  String? barrierLabel,
  RouteSettings? settings,
  bool wrapSurface = true,
}) {
  assert(debugCheckHasMediaQuery(context));
  assert(debugCheckHasMaterialLocalizations(context));

  final MaterialLocalizations localizations = MaterialLocalizations.of(context);
  final bool reduceMotion = ExpressiveSpringProfile.reduceMotionOf(context);

  return Navigator.of(context).push(
    MazhaSheetRoute<T>(
      builder: wrapSurface
          ? (BuildContext frameContext) => MazhaSheetSurface(
              maxHeightFactor: maxHeightFactor,
              child: builder(frameContext),
            )
          : builder,
      dismissible: dismissible,
      maxHeightFactor: maxHeightFactor,
      scrimColor:
          scrimColor ??
          Theme.of(context).colorScheme.scrim.withValues(alpha: 0.42),
      reduceMotion: reduceMotion,
      barrierLabel: barrierLabel ?? localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      settings: settings,
    ),
  );
}

/// 弹簧 + 拖拽 + 触觉的弹层路由。
class MazhaSheetRoute<T> extends PopupRoute<T> {
  MazhaSheetRoute({
    required this.builder,
    this.dismissible = true,
    this.maxHeightFactor = 0.92,
    this.scrimColor,
    this.reduceMotion = false,
    this.barrierLabel,
    this.barrierOnTapHint,
    super.settings,
  });

  final WidgetBuilder builder;
  final bool dismissible;
  final double maxHeightFactor;
  final Color? scrimColor;
  final bool reduceMotion;
  final String? barrierOnTapHint;

  @override
  final String? barrierLabel;

  /// 过拖阻尼：位移按 `1/(1+过拖*100)` 衰减，弹回不是硬夹。
  static const double overdragResistance = 100;

  /// 松手判据：速度（屏高/秒）超过它一定关；否则看位置是否过半。
  static const double closeVelocity = 0.9;
  static const double closePosition = 0.5;

  /// 唯一的阶段字段（外部可监听，测试也读它）。
  final ValueNotifier<MazhaSheetPhase> phase = ValueNotifier<MazhaSheetPhase>(
    MazhaSheetPhase.closed,
  );

  double? _releaseVelocity;
  bool _popped = false;
  bool _dragging = false;
  bool _openedOnce = false;
  final GlobalKey _surfaceKey = GlobalKey();

  double get sheetHeightPx => _surfaceKey.currentContext?.size?.height ?? 1;

  @override
  Color? get barrierColor => scrimColor;

  @override
  bool get barrierDismissible => dismissible;

  @override
  Duration get transitionDuration => reduceMotion
      ? const Duration(milliseconds: 160)
      : const Duration(milliseconds: 500);

  @override
  Duration get reverseTransitionDuration => reduceMotion
      ? const Duration(milliseconds: 140)
      : const Duration(milliseconds: 350);

  @override
  Animation<double>? get animation => switch (super.animation) {
    null => null,
    final Animation<double> a => _ClampedAnimation(a),
  };

  Motion get _spring => ExpressiveSpringProfile.immersive;

  Motion get _reducedSpring =>
      ExpressiveSpringProfile.reduced(ExpressiveMotionTier.immersive);

  @override
  AnimationController createAnimationController() {
    final AnimationController controller = AnimationController.unbounded(
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      vsync: navigator!,
    );
    controller.addListener(_onTick);
    controller.addStatusListener(_onStatus);
    return controller;
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final double velocity = _releaseVelocity ?? 0;
    _releaseVelocity = null;
    final Motion motion = reduceMotion ? _reducedSpring : _spring;
    return motion.createSimulation(
      start: controller?.value ?? 0,
      end: forward ? 1 : 0,
      velocity: -velocity,
    );
  }

  /// 同一阶段转换的触觉只发一次：先比对阶段，再写阶段，最后触发。
  void _enterPhase(MazhaSheetPhase next, {ExpressiveHapticLevel? haptic}) {
    if (phase.value == next) {
      return;
    }
    phase.value = next;
    if (haptic != null) {
      unawaited(ExpressiveHaptics.play(haptic));
    }
  }

  void _onTick() {
    final AnimationController? c = controller;
    if (c == null || _popped) {
      return;
    }
    if (_dragging || phase.value == MazhaSheetPhase.dragging) {
      return;
    }
    final double value = c.value;
    if (value >= 1 - 1e-3) {
      if (phase.value != MazhaSheetPhase.expanded) {
        _enterPhase(
          MazhaSheetPhase.expanded,
          haptic: _openedOnce ? null : ExpressiveHapticLevel.expand,
        );
        _openedOnce = true;
      }
    } else if (value <= 1e-3 &&
        (phase.value == MazhaSheetPhase.settling ||
            phase.value == MazhaSheetPhase.closing)) {
      _enterPhase(MazhaSheetPhase.closed);
    }
  }

  /// 收起动画真正结束时才落 `closed`。
  ///
  /// `didPop` 之后 `_onTick` 会被 `_popped` 挡住（pop 后不再接受拖动/阶段推导），
  /// 所以「动画归零」这件事只能由 controller 的状态回调来确认，否则阶段会永远
  /// 停在 `closing`。
  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      _enterPhase(MazhaSheetPhase.closed);
    }
  }

  void startDrag() {
    if (_popped || !dismissible) {
      return;
    }
    _dragging = true;
    _enterPhase(MazhaSheetPhase.dragging);
  }

  void dragByFraction(double relativeDelta) {
    if (_popped || !_dragging) {
      return;
    }
    final AnimationController? c = controller;
    if (c == null) {
      return;
    }
    double delta = relativeDelta;
    if (c.value > 1) {
      final double overshoot = c.value - 1;
      delta *= 1 / (1 + overshoot * overdragResistance);
    }
    c.value = c.value - delta;
  }

  void endDrag(double relativeVelocity) {
    if (_popped || !_dragging) {
      return;
    }
    _dragging = false;
    final AnimationController? c = controller;
    if (c == null) {
      return;
    }
    final double value = c.value;

    if (value > 1) {
      final double overshoot = value - 1;
      final double damped =
          relativeVelocity / (1 + overshoot * overdragResistance);
      if (reduceMotion) {
        c.value = 1;
        _enterPhase(
          MazhaSheetPhase.expanded,
          haptic: ExpressiveHapticLevel.snap,
        );
        return;
      }
      _enterPhase(MazhaSheetPhase.settling, haptic: ExpressiveHapticLevel.snap);
      c.animateWith(
        _spring.createSimulation(start: value, end: 1, velocity: -damped),
      );
      return;
    }

    final bool close =
        relativeVelocity > closeVelocity ||
        (relativeVelocity >= -closeVelocity && value < closePosition);

    if (close) {
      _releaseVelocity = relativeVelocity;
      _enterPhase(MazhaSheetPhase.closing, haptic: ExpressiveHapticLevel.snap);
      navigator?.pop();
      return;
    }

    if (reduceMotion) {
      c.value = 1;
      _enterPhase(MazhaSheetPhase.expanded, haptic: ExpressiveHapticLevel.snap);
      return;
    }

    _enterPhase(MazhaSheetPhase.settling, haptic: ExpressiveHapticLevel.snap);
    c.animateWith(
      _spring.createSimulation(
        start: value,
        end: 1,
        velocity: -relativeVelocity,
      ),
    );
  }

  void cancelDrag() {
    if (_popped || !_dragging) {
      return;
    }
    _dragging = false;
    endDrag(0);
  }

  @override
  bool didPop(T? result) {
    _popped = true;
    _dragging = false;
    _enterPhase(MazhaSheetPhase.closing);
    return super.didPop(result);
  }

  @override
  TickerFuture didPush() {
    _enterPhase(MazhaSheetPhase.opening);
    return super.didPush();
  }

  @override
  void dispose() {
    controller?.removeListener(_onTick);
    controller?.removeStatusListener(_onStatus);
    phase.dispose();
    super.dispose();
  }

  @override
  Widget buildModalBarrier() {
    final Color? color = barrierColor;
    if (color != null && color.a != 0 && !offstage) {
      return AnimatedModalBarrier(
        color: animation!.drive(
          ColorTween(
            begin: color.withValues(alpha: 0.0),
            end: color,
          ).chain(CurveTween(curve: barrierCurve)),
        ),
        dismissible: barrierDismissible,
        semanticsLabel: barrierLabel,
        barrierSemanticsDismissible: semanticsDismissible,
        semanticsOnTapHint: barrierOnTapHint,
      );
    }
    return ModalBarrier(
      dismissible: barrierDismissible,
      semanticsLabel: barrierLabel,
      barrierSemanticsDismissible: semanticsDismissible,
      semanticsOnTapHint: barrierOnTapHint,
    );
  }

  String _routeLabel(MaterialLocalizations localizations) =>
      switch (defaultTargetPlatform) {
        TargetPlatform.iOS || TargetPlatform.macOS => '',
        _ => localizations.dialogLabel,
      };

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final String routeLabel = _routeLabel(MaterialLocalizations.of(context));
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 100),
      curve: Curves.decelerate,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
            maxWidth: ExpressiveTokens.sheetMaxWidth,
          ),
          child: AnimatedBuilder(
            animation: controller!,
            builder: (BuildContext context, Widget? child) =>
                FractionalTranslation(
                  translation: Offset(0, 1 - controller!.value),
                  child: child,
                ),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              label: routeLabel,
              explicitChildNodes: true,
              child: Semantics(
                hitTestBehavior: SemanticsHitTestBehavior.opaque,
                child: Builder(
                  builder: (BuildContext scopeContext) => MazhaSheetScope(
                    phase: phase,
                    draggable: dismissible,
                    sheetHeight: () => sheetHeightPx,
                    startDrag: startDrag,
                    dragPixels: (double pixels) {
                      final double height = sheetHeightPx;
                      if (height <= 0) {
                        return;
                      }
                      dragByFraction(pixels / height);
                    },
                    endDrag: (double pixelsPerSecond) {
                      final double height = sheetHeightPx;
                      if (height <= 0) {
                        return;
                      }
                      endDrag(pixelsPerSecond / height);
                    },
                    cancelDrag: cancelDrag,
                    child: KeyedSubtree(
                      key: _surfaceKey,
                      child: builder(scopeContext),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹层抓手：**唯一的拖动所有权**。
///
/// 内容区的滚动/点击永远归内层 `Scrollable` / 控件，容器不会无条件抢手势；
/// 这也让「内部列表拖动」与「容器拖动关闭」互不干扰。
class MazhaSheetDragHandle extends StatelessWidget {
  const MazhaSheetDragHandle({
    super.key,
    this.width = 32,
    this.height = 4,
    this.color,
    this.hitTargetHeight = 48,
  });

  final double width;
  final double height;
  final Color? color;
  final double hitTargetHeight;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget bar = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color ?? cs.onSurfaceVariant.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );

    final MazhaSheetScope? scope = MazhaSheetScope.maybeOf(context);
    if (scope == null || !scope.draggable) {
      return SizedBox(
        height: hitTargetHeight,
        child: Center(child: bar),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onVerticalDragStart: (DragStartDetails _) => scope.startDrag(),
      onVerticalDragUpdate: (DragUpdateDetails details) =>
          scope.dragPixels(details.delta.dy),
      onVerticalDragEnd: (DragEndDetails details) =>
          scope.endDrag(details.velocity.pixelsPerSecond.dy),
      onVerticalDragCancel: scope.cancelDrag,
      child: SizedBox(
        height: hitTargetHeight,
        child: Center(child: bar),
      ),
    );
  }
}

/// 弹出层的表面：圆角、容器色、抓手、安全区内边距。
class MazhaSheetSurface extends StatelessWidget {
  const MazhaSheetSurface({
    super.key,
    required this.child,
    this.handle = true,
    this.maxHeightFactor = 0.92,
    this.backgroundColor,
  });

  final Widget child;
  final bool handle;
  final double maxHeightFactor;

  /// 动态底色（详情页按海报取色时由调用点传入）；为空则用主题容器色。
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
        maxWidth: ExpressiveTokens.sheetMaxWidth,
      ),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: backgroundColor ?? cs.surfaceContainerLow,
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(ExpressiveTokens.cornerSheet),
            ),
          ),
        ),
        // Bunpod 的 route 不提供 Material 祖先；抽屉里的 InkWell / ListTile 需要它。
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (handle) const MazhaSheetDragHandle(),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 动画值钳到 0..1，供遮罩等不该吃过冲的消费者使用。
class _ClampedAnimation extends Animation<double>
    with AnimationWithParentMixin<double> {
  _ClampedAnimation(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => parent.value.clamp(0.0, 1.0);
}
