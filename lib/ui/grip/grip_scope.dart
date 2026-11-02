import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/grip/grip_engine.dart';

/// 全局指针采集：只监听、不拦截（HitTestBehavior.translucent），
/// 因此在任何页面滑动、点击都不受影响。
class GripScope extends ConsumerWidget {
  const GripScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GripNotifier notifier = ref.read(gripProvider.notifier);

    // 用 Listener 自己的盒子尺寸 + localPosition 归一化：
    // 之前用 MediaQuery.sizeOf(context)，在折叠屏/多窗口下拿到的宽度
    // 和指针坐标不是同一个空间（实测 w=707 而 x=342），会把右半屏
    // 的点按算成左半屏。
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final Size size = Size(c.maxWidth, c.maxHeight);
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (PointerDownEvent e) => notifier.feed(
            e.localPosition,
            size,
            radius: e.radiusMax,
            action: 0,
            pointer: e.pointer,
          ),
          onPointerMove: (PointerMoveEvent e) => notifier.feed(
            e.localPosition,
            size,
            radius: e.radiusMax,
            action: 1,
            pointer: e.pointer,
          ),
          onPointerUp: (PointerUpEvent e) => notifier.feed(
            e.localPosition,
            size,
            radius: e.radiusMax,
            action: 2,
            pointer: e.pointer,
          ),
          onPointerCancel: (PointerCancelEvent e) => notifier.feed(
            e.localPosition,
            size,
            radius: e.radiusMax,
            action: 2,
            pointer: e.pointer,
          ),
          child: child,
        );
      },
    );
  }
}

/// 按握姿给一个「交互锚点」：left / center / right。
/// 只改对齐方式与位移，不重建页面、不改变导航状态。
GripSide? _lastLoggedSide;
bool? _lastLoggedCompact;

class GripAnchor extends ConsumerWidget {
  const GripAnchor({
    super.key,
    required this.child,
    this.distance = 0.16,
    this.enabled = true,
    this.duration = const Duration(milliseconds: 320),
    this.curve = Curves.easeOutCubic,
  });

  final Widget child;

  /// 左/右时横向位移占比（相对父容器宽度）。
  final double distance;
  final bool enabled;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GripSnapshot grip = ref.watch(gripProvider);
    // 展开屏：只有靠左 / 靠右，永远没有中间档。
    // 外屏（合屏 / 窄窗）：底栏本身几乎占满宽度，再横移 17% 会被切掉一截，
    // 所以这里保持居中——这是唯一的例外。
    final bool compact = grip.compact;
    final double dx = (!enabled || compact)
        ? 0
        : (grip.side == GripSide.left ? -distance : distance);
    if (grip.side != _lastLoggedSide || compact != _lastLoggedCompact) {
      _lastLoggedSide = grip.side;
      _lastLoggedCompact = compact;
      debugPrint('GRIP anchor side=${grip.side.name} compact=$compact dx=$dx');
    }
    return AnimatedSlide(
      offset: Offset(dx, 0),
      duration: duration,
      curve: curve,
      child: child,
    );
  }
}


