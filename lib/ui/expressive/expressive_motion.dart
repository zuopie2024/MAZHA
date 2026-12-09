import 'dart:async';

import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import 'expressive_haptics.dart';

export 'expressive_haptics.dart'
    show ExpressiveHapticLevel, ExpressiveHaptics, ExpressiveHapticsSession;

/// 一个"按压会形变"的可交互表面。
///
/// 这是 M3 Expressive 的核心交互质感：按下时形状收紧（round → squarer），
/// 松手弹回；弹簧来自 motor 的 Material 弹簧令牌，系统开启"减少动效"时
/// 直接跳变，不做任何弹跳。
///
/// 只负责"形状 + 命中 + 状态层"，具体内容由 [child] 决定，
/// 因此按钮、标签、卡片、播放器控制键都能复用它，避免每个组件各写一套按压逻辑。
class MotionPressable extends StatefulWidget {
  const MotionPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.enabled = true,
    this.restRadius = ExpressiveTokens.cornerMd,
    this.pressedRadius,
    this.pressedScale = 1.0,
    this.color,
    this.overlayColor,
    this.semanticLabel,
    this.haptic = true,
    this.hapticLevel = ExpressiveHapticLevel.press,
    this.cursor = SystemMouseCursors.click,
    this.tier = ExpressiveMotionTier.light,
    this.motion,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final bool enabled;

  /// 静止时的 squircle 半径。
  final double restRadius;

  /// 按下时的半径；为空则按 [ExpressiveTokens.pressedCornerOf] 推导。
  final double? pressedRadius;

  /// 按下时轻微内缩，默认不缩（真实按钮用形变，不用缩放）。
  final double pressedScale;

  final Color? color;
  final Color? overlayColor;
  final String? semanticLabel;
  final bool haptic;

  /// 触觉语义；默认 [ExpressiveHapticLevel.press]。
  ///
  /// 同一个形变表面可能承载不同语义（例如可切换的图标按钮要用 toggle），
  /// 由控件声明，避免各页面绕过统一入口直接调 `HapticFeedback`。
  final ExpressiveHapticLevel hapticLevel;

  final MouseCursor cursor;

  /// 语义等级；默认轻量反馈。
  final ExpressiveMotionTier tier;

  /// 显式覆盖弹簧（仅特殊物理场景，必须写理由）。
  final Motion? motion;

  @override
  State<MotionPressable> createState() => _MotionPressableState();
}

class _MotionPressableState extends State<MotionPressable> {
  bool _down = false;
  bool _hover = false;

  bool get _interactive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _setDown(bool value) {
    if (!_interactive) return;
    if (_down == value) return;
    setState(() => _down = value);
    if (value && widget.haptic) {
      unawaited(ExpressiveHaptics.play(widget.hapticLevel));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final Motion spring =
        widget.motion ??
        ExpressiveSpringProfile.motionFor(widget.tier, reduce: reduce);
    final double rest = widget.restRadius;
    final double pressed =
        widget.pressedRadius ?? ExpressiveTokens.pressedCornerOf(rest);
    // 减少动效下仍然收角（这是反馈，不是装饰位移），只是弹簧改为临界阻尼。
    final double target = _down ? pressed : rest;

    final Color base = widget.color ?? Colors.transparent;
    final Color overlay =
        widget.overlayColor ??
        (ThemeData.estimateBrightnessForColor(
                  _effectiveBackground(context, base),
                ) ==
                Brightness.dark
            ? Colors.white
            : ExpressiveColors.stateLayer(cs));

    Widget surface = SingleMotionBuilder(
      motion: spring,
      value: target,
      builder: (BuildContext context, double radius, Widget? child) {
        return ExpressiveShape.clip(radius: radius, child: child!);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(color: base),
        child: AnimatedContainer(
          duration: ExpressiveTokens.durationInstant,
          color: _down
              ? overlay.withValues(alpha: ExpressiveTokens.statePress)
              : (_hover && _interactive
                    ? overlay.withValues(alpha: ExpressiveTokens.stateHover)
                    : Colors.transparent),
          child: widget.child,
        ),
      ),
    );

    if (widget.pressedScale != 1.0) {
      surface = AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: ExpressiveTokens.durationInstant,
        curve: AppMotionCurves.press,
        child: surface,
      );
    }

    // 命中区下限做在组件内部：视觉尺寸可以小，但手势区域不小于 48dp。
    // Align(widthFactor/heightFactor: 1) 让命中目标「长到至少 48dp、但不再变大」；
    // 用 Center 会让它在有界高度（Column/列表行）里铺满父级，把整行撑高。
    final Widget hitTarget = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: ExpressiveTokens.minTapTarget,
        minHeight: ExpressiveTokens.minTapTarget,
      ),
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: surface,
      ),
    );

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: _interactive ? widget.cursor : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _interactive ? widget.onTap : null,
          onLongPress: _interactive ? widget.onLongPress : null,
          onSecondaryTap: _interactive ? widget.onSecondaryTap : null,
          onTapDown: (_) => _setDown(true),
          onTapUp: (_) => _setDown(false),
          onTapCancel: () => _setDown(false),
          child: hitTarget,
        ),
      ),
    );
  }

  static Color _effectiveBackground(BuildContext context, Color base) {
    if (base.a > 0.01) return base;
    return Theme.of(context).colorScheme.surface;
  }
}

/// 一组与 MAZHA 品牌一致的过渡曲线（配合弹簧使用，不叠加延迟）。
abstract final class AppMotionCurves {
  static const Curve press = Curves.easeOutCubic;
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;

  /// 形状形变使用的强调曲线（无弹簧时的降级路径）。
  static const Curve morph = Curves.easeInOutCubicEmphasized;
}
