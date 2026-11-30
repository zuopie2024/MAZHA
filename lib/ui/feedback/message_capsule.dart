import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// MAZHA 全局消息反馈：顶部悬浮胶囊。
///
/// 设计要点（P2E）：
/// - 一条消息 = 一个悬浮胶囊，永远不占页面布局；
/// - 从顶部安全区滑入，退出用同一曲线反向播放，不做瞬间消失；
/// - 同一时间只显示一条，后续消息排队等待（不叠成一摞）；
/// - 相同文案在 [duplicateWindow] 内只保留一条，避免连续点击刷屏。
class AppFeedback {
  AppFeedback._();

  /// 相同文案的去重窗口。
  static const Duration duplicateWindow = Duration(milliseconds: 1200);

  static _MessageCapsuleState? _active;
  static OverlayEntry? _entry;
  static final List<_Pending> _queue = <_Pending>[];
  static String _lastText = '';
  static DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// 纯函数式去重判断，便于单测。
  static bool shouldAccept(String text, DateTime now) {
    if (text.trim() != _lastText) {
      return true;
    }
    return now.difference(_lastAt) > duplicateWindow;
  }

  static void success(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      context,
      message: message,
      icon: Icons.check_circle_rounded,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void info(
    BuildContext context,
    String message, {
    IconData icon = Icons.info_rounded,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      context,
      message: message,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void error(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      context,
      message: message,
      icon: Icons.error_outline_rounded,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: const Duration(seconds: 4),
    );
  }

  static void show(
    BuildContext context, {
    required String message,
    IconData icon = Icons.check_circle_rounded,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    final DateTime now = DateTime.now();
    if (!shouldAccept(message, now)) {
      return;
    }
    _lastText = message.trim();
    _lastAt = now;
    final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      return;
    }
    if (_active != null) {
      // 挤掉当前这条：立即收起，随后按队列播放新的。
      _active!.hideNow();
    }
    _queue.add(
      _Pending(
        overlay: overlay,
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      ),
    );
    _pump();
  }

  static void _pump() {
    if (_active != null || _queue.isEmpty) {
      return;
    }
    final _Pending next = _queue.removeAt(0);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (BuildContext context) => _MessageCapsule(
        message: next.message,
        icon: next.icon,
        actionLabel: next.actionLabel,
        onAction: next.onAction,
        duration: next.duration,
        onGone: () {
          if (entry.mounted) {
            entry.remove();
          }
          if (identical(_entry, entry)) {
            _entry = null;
          }
          _active = null;
          _pump();
        },
      ),
    );
    _entry = entry;
    next.overlay.insert(entry);
  }

  static void dismiss() {
    _active?.hideNow();
  }

  /// 测试用：清空队列与状态。
  @visibleForTesting
  static void reset() {
    _queue.clear();
    _active = null;
    _entry = null;
    _lastText = '';
    _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  }
}

class _Pending {
  const _Pending({
    required this.overlay,
    required this.message,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
  });

  final OverlayState overlay;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
}

class _MessageCapsule extends StatefulWidget {
  const _MessageCapsule({
    required this.message,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
    required this.onGone,
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onGone;

  @override
  State<_MessageCapsule> createState() => _MessageCapsuleState();
}

class _MessageCapsuleState extends State<_MessageCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 200),
  );
  Timer? _timer;
  bool _hiding = false;

  @override
  void initState() {
    super.initState();
    AppFeedback._active = this;
    _controller.forward();
    _timer = Timer(widget.duration, hideNow);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    if (identical(AppFeedback._active, this)) {
      AppFeedback._active = null;
    }
    super.dispose();
  }

  Future<void> hideNow() async {
    if (_hiding) {
      return;
    }
    _hiding = true;
    _timer?.cancel();
    await _controller.reverse();
    if (!mounted) {
      return;
    }
    widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final CurvedAnimation curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return Positioned(
      top: safe.top + 10,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.45),
            end: Offset.zero,
          ).animate(curve),
          child: FadeTransition(
            opacity: curve,
            child: _CapsuleBody(
              message: widget.message,
              icon: widget.icon,
              actionLabel: widget.actionLabel,
              onAction: widget.onAction,
            ),
          ),
        ),
      ),
    );
  }
}

class _CapsuleBody extends StatelessWidget {
  const _CapsuleBody({
    required this.message,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    const Color surface = Color(0xF21C1B20);
    const Color onSurface = Color(0xFFF3EDF7);
    return Semantics(
      liveRegion: true,
      label: message,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(999),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0x66000000),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              actionLabel == null ? 12 : 8,
              actionLabel == null ? 18 : 8,
              actionLabel == null ? 12 : 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 18, color: onSurface.withValues(alpha: 0.9)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: onSurface,
                      fontSize: 13.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (actionLabel != null) ...<Widget>[
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () {
                      onAction?.call();
                      AppFeedback.dismiss();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFD7C4FF),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      minimumSize: const Size(48, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      actionLabel!,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
