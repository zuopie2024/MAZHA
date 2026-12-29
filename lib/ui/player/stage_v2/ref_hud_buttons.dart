import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/material_glass_components.dart'
    show MaterialGlassMediaControls;
import 'package:m3_catvod/ui/material_glass_motion.dart';
import 'package:m3_catvod/ui/motion.dart';

import 'ref_hud_surface.dart';
import 'ref_hud_tokens.dart';

/// P5-4-R4：播放器 HUD 控件（M3 Expressive + 全局液态玻璃 + 全局动态取色）。
///
/// 与 R3 的差别：
/// - 右上 Floating Toolbar 四段：字幕 / 音轨 / 比例 / 更多；
/// - 画面比例从右下移到 Toolbar（纯图标，不显示文字）；
/// - 右下改为「选集」胶囊（与左下锁定胶囊同族形态）；
/// - 中央三段控制组不再有实心强调色色板：玻璃开启时透明，仅图标用强调色；
///   玻璃关闭时回退 M3 正常容器（中央段 `primary` 实底）；
/// - 颜色一律来自全局 `ColorScheme`（`scheme.primary`），不再使用媒体调色板；
/// - 所有按钮统一「按下缩放 + 触觉 + M3 ink」的按压反馈，热区不随动画缩放。

/// 按下时轻微缩小（形态反馈与点击热区分离：热区由外层固定尺寸决定）。
///
/// P5-4-R6（G 阶段）：按下/焦点/悬停的 state layer 必须**按控件自身轮廓裁剪**。
/// 旧实现把 `InkWell` 直接放在 `PlayerHudSurface` 的透明 `Material` 里，`Material`
/// 不裁剪、`InkWell` 也没有 border/splashFactory 形状 → 水波按矩形包围盒铺开，
/// 就是用户看到的「点击后周围出现四方块阴影」。这里改为：
/// - 自带 `Material(transparency, shape, clipBehavior: Clip.antiAlias)`，把 ink 层
///   裁到控件自身的圆角形状里；
/// - `InkWell` 传同一个 `borderRadius`，水波/高亮沿轮廓走；
/// - Focus 用 Material 的 `shape.side` 画克制的轮廓线（不关闭焦点反馈）；
/// - `Listener` 继续提供按下时的整体缩放（Reduced Motion 下为 0 时长）。
class _PressScale extends StatefulWidget {
  const _PressScale({
    required this.child,
    required this.onTap,
    this.haptic,
    this.borderRadius = BorderRadius.zero,
  });

  final Widget child;
  final VoidCallback onTap;
  final ExpressiveHapticLevel? haptic;

  /// 与控件外形一致的裁剪形状（圆角/胶囊/分段形状）。
  final BorderRadius borderRadius;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final Duration d = ExpressiveSpringProfile.durationFor(context);
    return Listener(
      onPointerDown: (_) {
        if (!_down) setState(() => _down = true);
      },
      onPointerUp: (_) {
        if (_down) setState(() => _down = false);
      },
      onPointerCancel: (_) {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedScale(
        scale: _down && !reduce ? MaterialGlassMotion.pressScaleValue : 1,
        duration: reduce ? Duration.zero : d,
        curve: Curves.easeOut,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double height = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : 48;
            final BorderRadius pressed = BorderRadius.circular(
              MaterialGlassMotion.pressCorner(height),
            );
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: _down && !reduce ? 1 : 0),
              duration: reduce ? Duration.zero : d,
              curve: Curves.easeOut,
              builder: (BuildContext context, double t, Widget? _) {
                final RoundedRectangleBorder shape = RoundedRectangleBorder(
                  borderRadius: BorderRadius.lerp(
                    widget.borderRadius,
                    pressed,
                    t,
                  )!,
                  side: _focused
                      ? BorderSide(color: scheme.primary, width: 2)
                      : BorderSide.none,
                );
                return Material(
                  type: MaterialType.transparency,
                  shape: shape,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: widget.borderRadius,
                    focusColor: scheme.primary.withValues(alpha: 0.16),
                    hoverColor: scheme.onSurface.withValues(alpha: 0.08),
                    splashColor: scheme.onSurface.withValues(alpha: 0.12),
                    highlightColor: scheme.onSurface.withValues(alpha: 0.08),
                    onFocusChange: (bool f) {
                      if (f != _focused) setState(() => _focused = f);
                    },
                    onTap: () {
                      final ExpressiveHapticLevel level =
                          widget.haptic ?? ExpressiveHapticLevel.selection;
                      unawaited(ExpressiveHaptics.play(level));
                      widget.onTap();
                    },
                    child: widget.child,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// 左上：横向椭圆返回按钮。
class PlayerHudBackButton extends StatelessWidget {
  const PlayerHudBackButton({
    super.key,
    required this.onTap,
    this.label = '返回',
  });

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double w = PlayerHudTokens.backIcon + PlayerHudTokens.backPadH * 2;
    return Semantics(
      button: true,
      label: label,
      child: SizedBox(
        height: PlayerHudTokens.minTapTarget,
        child: Center(
          child: PlayerHudSurface(
            borderRadius: BorderRadius.circular(PlayerHudTokens.backRadius),
            child: _PressScale(
              onTap: onTap,
              haptic: ExpressiveHapticLevel.press,
              borderRadius: BorderRadius.circular(PlayerHudTokens.backRadius),
              child: SizedBox(
                width: w,
                height: PlayerHudTokens.backHeight,
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: PlayerHudTokens.backIcon,
                  color: PlayerHudTokens.foreground(scheme),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 画面比例图标（随真实生效档位变化）。Toolbar 段的图标与语义都取这里。
abstract final class PlayerAspectGlyph {
  static IconData iconFor(String label) => switch (label) {
    '自适应' => Icons.fit_screen_rounded,
    '16:9' => Icons.crop_16_9_rounded,
    '4:3' => Icons.crop_7_5_rounded,
    '充满' => Icons.fullscreen_rounded,
    _ => Icons.aspect_ratio_rounded,
  };
}

/// 右上：M3 Expressive Floating Toolbar —— 字幕 / 音轨 / 比例 / 更多 四段相连。
class PlayerHudToolbar extends StatelessWidget {
  const PlayerHudToolbar({
    super.key,
    required this.onSubtitle,
    required this.onAudio,
    required this.onAspect,
    required this.onMore,
    required this.aspectLabel,
    this.subtitleActive = false,
    this.audioActive = false,
    this.aspectPending = false,
  });

  final VoidCallback onSubtitle;
  final VoidCallback onAudio;
  final VoidCallback onAspect;
  final VoidCallback onMore;

  /// 当前真实比例文案（只用于语义与图标选择，界面不显示文字）。
  final String aspectLabel;
  final bool subtitleActive;
  final bool audioActive;

  /// 比例切换中的状态反馈（`_cycleAspect` 的 150ms 过渡窗口）。
  final bool aspectPending;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double seg = PlayerHudTokens.toolbarSegment;
    final Radius outer = Radius.circular(PlayerHudTokens.toolbarRadius);
    const Radius inner = Radius.circular(PlayerHudTokens.toolbarInnerRadius);
    final Widget seam = SizedBox(
      width: PlayerHudTokens.toolbarSeam,
      child: Center(
        child: Container(
          width: 1,
          height: PlayerHudTokens.toolbarHeight * 0.42,
          color: scheme.onSurface.withValues(alpha: 0.14),
        ),
      ),
    );
    return SizedBox(
      height: PlayerHudTokens.toolbarHeight,
      child: PlayerHudSurface(
        borderRadius: BorderRadius.circular(PlayerHudTokens.toolbarRadius),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _ToolbarSegment(
              icon: Icons.subtitles_rounded,
              label: '字幕',
              size: seg,
              active: subtitleActive,
              borderRadius: BorderRadius.only(
                topLeft: outer,
                bottomLeft: outer,
                topRight: inner,
                bottomRight: inner,
              ),
              onTap: onSubtitle,
            ),
            seam,
            _ToolbarSegment(
              icon: Icons.queue_music_rounded,
              label: '音轨',
              size: seg,
              active: audioActive,
              borderRadius: const BorderRadius.all(inner),
              onTap: onAudio,
            ),
            seam,
            _ToolbarSegment(
              icon: PlayerAspectGlyph.iconFor(aspectLabel),
              label: '画面比例 $aspectLabel，点按切换下一个',
              size: seg,
              active: aspectPending,
              busy: aspectPending,
              borderRadius: const BorderRadius.all(inner),
              onTap: onAspect,
            ),
            seam,
            _ToolbarSegment(
              icon: Icons.more_horiz_rounded,
              label: '更多设置',
              size: seg,
              borderRadius: BorderRadius.only(
                topRight: outer,
                bottomRight: outer,
                topLeft: inner,
                bottomLeft: inner,
              ),
              onTap: onMore,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarSegment extends StatelessWidget {
  const _ToolbarSegment({
    required this.icon,
    required this.label,
    required this.size,
    required this.onTap,
    this.active = false,
    this.busy = false,
    this.borderRadius = BorderRadius.zero,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onTap;
  final bool active;
  final bool busy;

  /// 该分段在 Connected button group 中的轮廓（按压/焦点裁剪形状）。
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: _PressScale(
        onTap: onTap,
        haptic: ExpressiveHapticLevel.selection,
        borderRadius: borderRadius,
        child: SizedBox(
          width: size,
          height: PlayerHudTokens.toolbarHeight,
          child: busy
              ? Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: ExpressiveLoadingIndicator(
                      size: 20,
                      color: PlayerHudTokens.accent(scheme),
                    ),
                  ),
                )
              : Icon(
                  icon,
                  size: PlayerHudTokens.toolbarIcon,
                  color: active
                      ? PlayerHudTokens.accent(scheme)
                      : PlayerHudTokens.foreground(scheme),
                ),
        ),
      ),
    );
  }
}

/// 中央：相连的三段式播放控制组（−10 / 播放暂停 / +10）。
///
/// **透明液态玻璃**（R4 §五）：
/// - 玻璃开启：整个组是同一个透明液态表面，中央段**不画实底**，只用强调色图标
///   与一层极淡的强调色薄膜（alpha 0.12）表示主次；
/// - 玻璃关闭：中央段回退 M3 正常容器（`primary` 实底 + `onPrimary` 图标）。
class PlayerPlaybackGroup extends StatelessWidget {
  const PlayerPlaybackGroup({
    super.key,
    required this.playing,
    required this.buffering,
    required this.onPlayPause,
    required this.onSeekBy,
    this.width = 224,
  });

  final bool playing;
  final bool buffering;
  final VoidCallback onPlayPause;
  final ValueChanged<int> onSeekBy;
  final double width;

  /// 中央段在玻璃下的强调薄膜透明度（足够显示主次，又不遮住后方画面）。
  static const double heroFilmAlpha = 0.12;

  /// 中央段的填充色：玻璃开启 → 透明薄膜；关闭 → 不透明 primary 实底。
  static Color heroFill(ColorScheme scheme, {required bool glass}) =>
      glass ? scheme.primary.withValues(alpha: heroFilmAlpha) : scheme.primary;

  /// 中央段的图标色：玻璃开启 → 强调色；关闭 → onPrimary。
  static Color heroForeground(ColorScheme scheme, {required bool glass}) =>
      glass ? scheme.primary : scheme.onPrimary;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool glass = PlayerHudSurface.glassOf(context);
    // 正式播放器启用液态玻璃时走 SDF 并集控制条（MaterialGlassMediaControls）：
    // 侧键随播放/暂停展开与收拢，途中通过 GooSurface 融合；停止/禁用玻璃时保留下方实色回退。
    if (glass) {
      return MaterialGlassMediaControls(
        key: const ValueKey<String>('player-sdf-media-controls'),
        playing: playing,
        buffering: buffering,
        onPlayingChanged: (_) => onPlayPause(),
        onReplay: () => onSeekBy(-10),
        onForward: () => onSeekBy(10),
      );
    }
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final Duration fade = ExpressiveSpringProfile.durationFor(context);
    final Radius outer = Radius.circular(PlayerHudTokens.groupRadius);
    const Radius inner = Radius.circular(PlayerHudTokens.groupInnerRadius);
    final BorderRadius sideLeft = BorderRadius.only(
      topLeft: outer,
      bottomLeft: outer,
      topRight: inner,
      bottomRight: inner,
    );
    final BorderRadius sideRight = BorderRadius.only(
      topRight: outer,
      bottomRight: outer,
      topLeft: inner,
      bottomLeft: inner,
    );
    const BorderRadius heroRadius = BorderRadius.all(inner);
    final Color sideFill = PlayerHudTokens.groupSideFill(scheme, glass: glass);
    return SizedBox(
      width: width,
      child: PlayerHudSurface(
        borderRadius: BorderRadius.circular(PlayerHudTokens.groupRadius),
        child: SizedBox(
          height: PlayerHudTokens.groupHeight,
          child: Row(
            children: <Widget>[
              Expanded(
                flex: PlayerHudTokens.groupSideFlexInt,
                child: _GroupSegment(
                  label: '后退 10 秒',
                  onTap: () => onSeekBy(-10),
                  icon: Icons.replay_10_rounded,
                  iconSize: PlayerHudTokens.groupIcon,
                  foreground: PlayerHudTokens.foreground(scheme),
                  fill: sideFill,
                  borderRadius: sideLeft,
                ),
              ),
              Expanded(
                flex: PlayerHudTokens.groupHeroFlexInt,
                child: _GroupSegment(
                  label: playing ? '暂停' : '播放',
                  primary: true,
                  fill: heroFill(scheme, glass: glass),
                  foreground: heroForeground(scheme, glass: glass),
                  borderRadius: heroRadius,
                  onTap: onPlayPause,
                  iconSize: PlayerHudTokens.groupHeroIcon,
                  child: AnimatedSwitcher(
                    duration: reduce ? Duration.zero : fade,
                    switchInCurve: AppMotion.enter,
                    switchOutCurve: AppMotion.exit,
                    transitionBuilder: (Widget child, Animation<double> a) =>
                        reduce
                        ? FadeTransition(opacity: a, child: child)
                        : FadeTransition(
                            opacity: a,
                            child: ScaleTransition(
                              scale: Tween<double>(
                                begin: 0.86,
                                end: 1,
                              ).animate(a),
                              child: child,
                            ),
                          ),
                    child: buffering
                        ? SizedBox(
                            key: const ValueKey<String>('buffering'),
                            width: 22,
                            height: 22,
                            child: ExpressiveLoadingIndicator(
                              size: 22,
                              color: heroForeground(scheme, glass: glass),
                            ),
                          )
                        : Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            key: ValueKey<bool>(playing),
                            size: PlayerHudTokens.groupHeroIcon,
                            color: heroForeground(scheme, glass: glass),
                          ),
                  ),
                ),
              ),
              Expanded(
                flex: PlayerHudTokens.groupSideFlexInt,
                child: _GroupSegment(
                  label: '前进 10 秒',
                  onTap: () => onSeekBy(10),
                  icon: Icons.forward_10_rounded,
                  iconSize: PlayerHudTokens.groupIcon,
                  foreground: PlayerHudTokens.foreground(scheme),
                  fill: sideFill,
                  borderRadius: sideRight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupSegment extends StatelessWidget {
  const _GroupSegment({
    required this.label,
    required this.onTap,
    this.icon,
    this.child,
    this.iconSize = PlayerHudTokens.groupIcon,
    this.foreground,
    this.primary = false,
    this.fill,
    this.borderRadius = BorderRadius.zero,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? child;
  final double iconSize;
  final Color? foreground;
  final bool primary;
  final Color? fill;

  /// 该分段在连续控制组中的轮廓（填充 / 按压 / 焦点裁剪形状）。
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: _PressScale(
        onTap: onTap,
        haptic: primary
            ? ExpressiveHapticLevel.press
            : ExpressiveHapticLevel.selection,
        borderRadius: borderRadius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill ?? const Color(0x00000000),
            borderRadius: borderRadius,
          ),
          child: Center(
            child: child ?? Icon(icon, size: iconSize, color: foreground),
          ),
        ),
      ),
    );
  }
}

/// 左下：锁定胶囊。
class PlayerLockCapsule extends StatelessWidget {
  const PlayerLockCapsule({
    super.key,
    required this.locked,
    required this.onTap,
  });

  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: locked,
      label: locked ? '解锁' : '锁定',
      child: SizedBox(
        height: PlayerHudTokens.minTapTarget,
        child: Center(
          child: PlayerHudSurface(
            borderRadius: BorderRadius.circular(PlayerHudTokens.capsuleRadius),
            child: _PressScale(
              onTap: onTap,
              haptic: ExpressiveHapticLevel.toggle,
              borderRadius: BorderRadius.circular(
                PlayerHudTokens.capsuleRadius,
              ),
              child: Container(
                height: PlayerHudTokens.capsuleHeight,
                constraints: const BoxConstraints(
                  minWidth: PlayerHudTokens.capsuleMinWidth,
                ),
                decoration: locked
                    ? BoxDecoration(
                        color: PlayerHudTokens.accent(scheme),
                        borderRadius: BorderRadius.circular(
                          PlayerHudTokens.capsuleRadius,
                        ),
                      )
                    : null,
                child: Icon(
                  locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: PlayerHudTokens.capsuleIcon,
                  color: locked
                      ? PlayerHudTokens.onAccent(scheme)
                      : PlayerHudTokens.foreground(scheme),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 右下：选集胶囊（与锁定胶囊同族形态；沿用「更多」面板里选集的同一图标
/// `Icons.grid_view_rounded`，不再另画一套字形）。
class PlayerEpisodesCapsule extends StatelessWidget {
  const PlayerEpisodesCapsule({
    super.key,
    required this.onTap,
    this.label = '选集',
  });

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: PlayerHudTokens.minTapTarget,
        child: Center(
          child: PlayerHudSurface(
            borderRadius: BorderRadius.circular(PlayerHudTokens.capsuleRadius),
            child: _PressScale(
              onTap: onTap,
              haptic: ExpressiveHapticLevel.selection,
              borderRadius: BorderRadius.circular(
                PlayerHudTokens.capsuleRadius,
              ),
              child: Container(
                height: PlayerHudTokens.capsuleHeight,
                padding: const EdgeInsets.symmetric(
                  horizontal: PlayerHudTokens.capsulePadH,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.grid_view_rounded,
                      size: PlayerHudTokens.capsuleIcon,
                      color: PlayerHudTokens.foreground(scheme),
                    ),
                    const SizedBox(width: PlayerHudTokens.capsuleTextGap),
                    Text(
                      label,
                      style: TextStyle(
                        color: PlayerHudTokens.foreground(scheme),
                        fontSize: PlayerHudTokens.capsuleLabelFontSize,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
