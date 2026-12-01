import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/detail/detail_accent.dart';
import 'package:m3_catvod/ui/detail/detail_dynamic_colors.dart';

/// 消息的语气，决定胶囊底色的渐变配色。
///
/// 只影响颜色与图标，不改变调用方的业务判断：成功 / 失败仍由调用方决定。
enum MessageTone { info, success, warning, error }

/// MAZHA 全局消息反馈：顶部悬浮胶囊。
///
/// 设计要点：
/// - 一条消息 = 一个漂浮胶囊，永远不占页面布局；
/// - 从顶部安全区滑入，退出用同一曲线反向播放，不做瞬间消失；
/// - 同一时间只显示一条，后续消息排队等待（不叠成一摞）；
/// - 相同文案在 [duplicateWindow] 内只保留一条，避免连点刷屏；
/// - 背景是该语气对应的低饱和渐变，并做极缓慢的横向流动，
///   不闪烁、不跳色，文字始终保持高对比且没有下划线。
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
      tone: MessageTone.success,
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
      tone: MessageTone.info,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void warning(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      context,
      message: message,
      icon: Icons.warning_amber_rounded,
      tone: MessageTone.warning,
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
      tone: MessageTone.error,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: const Duration(seconds: 4),
    );
  }

  static void show(
    BuildContext context, {
    required String message,
    IconData icon = Icons.check_circle_rounded,
    MessageTone tone = MessageTone.info,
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
        tone: tone,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      ),
    );
    _pump();
  }

  /// 启动提示等「同一进程只该出现一次」的场景用这个包一层。
  ///
  /// 只做去重记忆，不改变文案与业务含义；调用方仍需自己决定是否真的触发。
  static final Set<String> _seenOnce = <String>{};

  /// 同一个 [key] 在一个进程生命周期内只会弹一次。
  static void once(
    BuildContext context, {
    required String key,
    required String message,
    IconData icon = Icons.info_rounded,
    MessageTone tone = MessageTone.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    if (!_seenOnce.add(key)) {
      return;
    }
    show(
      context,
      message: message,
      icon: icon,
      tone: tone,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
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
        tone: next.tone,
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
    _seenOnce.clear();
  }
}

class _Pending {
  const _Pending({
    required this.overlay,
    required this.message,
    required this.icon,
    required this.tone,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
  });

  final OverlayState overlay;
  final String message;
  final IconData icon;
  final MessageTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
}

/// 每种语气的一对渐变色：低饱和、深底，保证白字读得清。
/// 语气决定色相方向，海报主色决定这层色的实际来源（P2G-A3）。
///
/// 先把语气底色压成低饱和深底，再把海报主色按语气强度混进去：
/// 同一作品内主色稳定 => 胶囊稳定；换作品 => 整枚胶囊跟着换色。
List<Color> _toneColors(MessageTone tone, Color accent) {
  final List<Color> base;
  final double strength;
  switch (tone) {
    case MessageTone.success:
      base = const <Color>[
        Color(0xFF10231B),
        Color(0xFF1E3A2C),
        Color(0xFF16402F),
      ];
      strength = 0.42;
    case MessageTone.warning:
      base = const <Color>[
        Color(0xFF241B10),
        Color(0xFF3A2A12),
        Color(0xFF2C2410),
      ];
      strength = 0.36;
    case MessageTone.error:
      base = const <Color>[
        Color(0xFF26141A),
        Color(0xFF3B1A22),
        Color(0xFF2A121B),
      ];
      strength = 0.34;
    case MessageTone.info:
      base = const <Color>[
        Color(0xFF1B1A22),
        Color(0xFF2A2740),
        Color(0xFF1F2236),
      ];
      strength = 0.30;
  }
  final HSLColor hsl = HSLColor.fromColor(accent);
  final Color tint = hsl
      .withLightness(hsl.lightness.clamp(0.18, 0.46))
      .withSaturation(hsl.saturation.clamp(0.15, 0.70))
      .toColor();
  return <Color>[
    for (int i = 0; i < base.length; i++)
      Color.alphaBlend(
        tint.withValues(alpha: strength * (i == 1 ? 1.0 : 0.72)),
        base[i],
      ),
  ];
}

IconData _toneIcon(MessageTone tone) {
  switch (tone) {
    case MessageTone.success:
      return Icons.check_circle_rounded;
    case MessageTone.warning:
      return Icons.warning_amber_rounded;
    case MessageTone.error:
      return Icons.error_outline_rounded;
    case MessageTone.info:
      return Icons.info_rounded;
  }
}

class _MessageCapsule extends StatefulWidget {
  const _MessageCapsule({
    required this.message,
    required this.icon,
    required this.tone,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
    required this.onGone,
  });

  final String message;
  final IconData icon;
  final MessageTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onGone;

  @override
  State<_MessageCapsule> createState() => _MessageCapsuleState();
}

class _MessageCapsuleState extends State<_MessageCapsule>
    with TickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 200),
  );

  /// 缓慢的渐变位移：14 秒一个来回，肉眼几乎察觉不到流动，不会跳色。
  /// 主色变化时用短过渡渐变，不做周期性漂移（P2G-A1）。

  Timer? _timer;
  bool _hiding = false;

  @override
  void initState() {
    super.initState();
    AppFeedback._active = this;
    _entrance.forward();
    _timer = Timer(widget.duration, hideNow);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _entrance.dispose();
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
    await _entrance.reverse();
    if (!mounted) {
      return;
    }
    widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final CurvedAnimation curve = CurvedAnimation(
      parent: _entrance,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final ThemeData theme = Theme.of(context);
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
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(
                      end:
                          DetailDynamicScope.maybeOf(context)?.accent ??
                          DetailAccentScope.maybeOf(context)?.color ??
                          theme.colorScheme.primary,
                    ),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    builder:
                        (BuildContext context, Color? accent, Widget? child) {
                          final List<Color> colors = _toneColors(
                            widget.tone,
                            accent ?? theme.colorScheme.primary,
                          );
                          return DecoratedBox(
                            // 渐变固定三段，不再做周期漂移；换作品时靠色值过渡。
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: colors,
                                stops: const <double>[0.0, 0.52, 1.0],
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: child,
                          );
                        },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            widget.icon == _toneIcon(widget.tone)
                                ? widget.icon
                                : widget.icon,
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              widget.message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              // 明确关掉下划线：胶囊里任何文字都不画线。
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white,
                                fontSize: 13.5,
                                height: 1.28,
                                decoration: TextDecoration.none,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (widget.actionLabel != null) ...<Widget>[
                            const SizedBox(width: 6),
                            TextButton(
                              onPressed: () {
                                widget.onAction?.call();
                                hideNow();
                              },
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                foregroundColor: const Color(0xFFD7C4FF),
                                textStyle: theme.textTheme.labelLarge?.copyWith(
                                  decoration: TextDecoration.none,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(widget.actionLabel!),
                            ),
                          ],
                        ],
                      ),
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

/// 让渐变在胶囊内部缓慢横移，位移幅度很小，不产生闪烁或跳变。
