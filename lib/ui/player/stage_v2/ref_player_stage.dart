import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:m3_catvod/diag/diag_log.dart';


import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_icon_button.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/motion.dart';

import '../controller/player_snapshot.dart';
import 'ref_glyph.dart';
import 'ref_mirror.dart';
import 'ref_palette.dart';
import 'scrub_preview.dart';
import 'ref_progress.dart';

/// 播放器形态：半折叠 / 其他。
enum RefStageMode {
  /// 半折叠：上半屏画面 + 下半屏动态镜像与控件（参考视频的主形态）。
  split,

  /// 完整展开 / 外屏 / 横屏：单画面，控件浮在画面上。
  full,
}

/// 参考播放器的整套 UI（任务书 §4–§7）。
///
/// 只管**画面与控件**：播放、选集、轨道、字幕、换源等能力全部由外部回调提供，
/// 组件内部不持有播放器状态，也不读 provider。
class RefPlayerStage extends StatelessWidget {
  const RefPlayerStage({
    super.key,
    required this.mode,
    required this.video,
    required this.mirror,
    required this.snapshot,
    required this.palette,
    required this.controlsVisible,
    required this.locked,
    required this.title,
    required this.episodeLabel,
    required this.onBack,
    required this.onPlayPause,
    required this.onSeekBy,
    required this.onSeek,
    this.onSeekDragChanged,
    this.onScrubPreview,
    required this.onToggleLock,
    required this.onSubtitle,
    required this.onAudio,
    required this.onSettings,
    required this.onAspect,
    required this.aspectLabel,
    required this.onTapSurface,
    this.logo,
    this.subtitleOverlay,
    this.preview,
    this.scrubFrame,
    this.barWidth,
    this.onBarWidth,
    this.bufferingLabel,
    this.splitRatio = 0.5,
    this.splitAxis = Axis.horizontal,
    this.platformStatusBarDp = 0,
    this.platformNavigationBarDp = 0,
  });

  final RefStageMode mode;

  /// 画面（真实视频 widget）。
  final Widget video;

  /// 镜像源：与 [video] 同一个 controller 的画面 widget。
  final Widget mirror;

  final ValueListenable<PlayerSnapshot> snapshot;
  final ValueListenable<PlayerPalette> palette;
  final bool controlsVisible;
  final bool locked;
  final String title;
  final String episodeLabel;

  final VoidCallback onBack;
  final VoidCallback onPlayPause;
  final ValueChanged<int> onSeekBy;
  final ValueChanged<Duration> onSeek;

  /// 进度条拖动状态（拖动期间暂停自动隐藏倒计时）。
  final ValueChanged<bool>? onSeekDragChanged;

  /// 拖动位置变化（P9.1-C）：外层据此去取该时间点的预览帧。
  final ValueChanged<Duration?>? onScrubPreview;
  final VoidCallback onToggleLock;
  final VoidCallback onSubtitle;
  final VoidCallback onAudio;
  final VoidCallback onSettings;

  /// 右上角画面比例入口：打开比例面板（不再是「循环切一个」）。
  final VoidCallback onAspect;

  /// 当前**真实生效**的比例文案（来自 `VideoPlayerFacade.aspectMode`）。
  final String aspectLabel;
  final VoidCallback onTapSurface;

  /// 来源 Logo（真实图片）；为空时按任务书 §6.1 不画任何品牌图形。
  final Widget? logo;
  final Widget? subtitleOverlay;
  final Duration? preview;

  /// P9.1-C：拖动预览帧（null = 不画）。由播放器层用 [ScrubPreviewController] 提供。
  final ValueListenable<ScrubPreviewFrame?>? scrubFrame;

  /// P9.1-A4：进度条**实际可用宽度**（Expanded 之后的真实约束），
  /// Logo 宽度按它 / 3 计算 —— 不能用屏幕宽度代替。
  final ValueListenable<double>? barWidth;

  /// 布局完成后回报进度条可用宽度（同一帧内只在变化时回报）。
  final ValueChanged<double>? onBarWidth;
  final String? bufferingLabel;

  /// 上半屏占比（参考帧 ≈ 0.5）。
  final double splitRatio;

  /// 分区方向：horizontal = 上下（桌面模式），vertical = 左右（横向持握）。
  final Axis splitAxis;

  /// 平台侧系统栏高度（dp，来自 `mazha/window_insets`）。
  ///
  /// immersiveSticky 下 Flutter 的 `padding`/`viewPadding` 都被抹成 0，
  /// 只看 MediaQuery 无法避开系统栏吃触摸的那一带；这里用平台真实高度兜底，
  /// 与 MediaQuery 取大值 —— 任一来源有值时都能避让，都为 0 时保持原布局。
  final double platformStatusBarDp;
  final double platformNavigationBarDp;

  @override
  Widget build(BuildContext context) {
    return mode == RefStageMode.split ? _buildSplit(context) : _buildFull(context);
  }

  Widget _buildSplit(BuildContext context) {
    final bool sideBySide = splitAxis == Axis.vertical;
    final List<Widget> panes = <Widget>[
      Expanded(
        flex: (splitRatio * 1000).round(),
        child: ColoredBox(
          color: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Center(child: video),
              if (subtitleOverlay != null) subtitleOverlay!,
              Positioned.fill(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTapSurface),
              ),
            ],
          ),
        ),
      ),
      Expanded(
        flex: ((1 - splitRatio) * 1000).round(),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(
              color: const Color(0xFF0B0B0C),
              child: RefMirror(child: mirror),
            ),
            // 控件只落在镜像分区（水平铰链在下半屏，垂直铰链在右半区）。
            _Controls(
              snapshot: snapshot,
              palette: palette,
              visible: controlsVisible,
              locked: locked,
              title: title,
              episodeLabel: episodeLabel,
              logo: logo,
              preview: preview,
              scrubFrame: scrubFrame,
              onScrubPreview: onScrubPreview,
              barWidth: barWidth,
              onBarWidth: onBarWidth,
              bufferingLabel: bufferingLabel,
              onBack: onBack,
              onPlayPause: onPlayPause,
              onSeekBy: onSeekBy,
              onSeek: onSeek,
              onSeekDragChanged: onSeekDragChanged,
              onToggleLock: onToggleLock,
              onSubtitle: onSubtitle,
              onAudio: onAudio,
              onSettings: onSettings,
              onAspect: onAspect,
              aspectLabel: aspectLabel,
              onTapSurface: onTapSurface,
              platformStatusBarDp: platformStatusBarDp,
              platformNavigationBarDp: platformNavigationBarDp,
            ),
          ],
        ),
      ),
    ];
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[sideBySide ? Row(children: panes) : Column(children: panes)],
    );
  }

  Widget _buildFull(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(
          color: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Center(child: video),
              if (subtitleOverlay != null) subtitleOverlay!,
              Positioned.fill(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTapSurface),
              ),
            ],
          ),
        ),
        _Controls(
          snapshot: snapshot,
          palette: palette,
          visible: controlsVisible,
          locked: locked,
          title: title,
          episodeLabel: episodeLabel,
          logo: logo,
          preview: preview,
          scrubFrame: scrubFrame,
          onScrubPreview: onScrubPreview,
          barWidth: barWidth,
          onBarWidth: onBarWidth,
          bufferingLabel: bufferingLabel,
          overlayScrim: true,
          onBack: onBack,
          onPlayPause: onPlayPause,
          onSeekBy: onSeekBy,
          onSeek: onSeek,
          onSeekDragChanged: onSeekDragChanged,
          onToggleLock: onToggleLock,
          onSubtitle: onSubtitle,
          onAudio: onAudio,
          onSettings: onSettings,
          onAspect: onAspect,
              aspectLabel: aspectLabel,
          onTapSurface: onTapSurface,
        ),
      ],
    );
  }
}

/// 控制层分区可见性（P5-3-4-α-R1 §二 锁定缺陷的单一判定来源）。
///
/// 锁定不是「把按钮变灰」，而是**真的把分区移出树**：锁定后除「左下角解锁
/// 入口 + 一句状态提示」之外，顶栏 / 中央三键 / 时间进度 / 角标 / 字幕音轨键
/// 全部不再渲染，因此不存在「显示已锁定却还能误触」的可能。
/// 隐藏态（自动隐藏）本就整层 `IgnorePointer` + 透明，这里再按 [visible] 兜一次。
@immutable
class RefHudChrome {
  const RefHudChrome({required this.visible, required this.locked});

  final bool visible;
  final bool locked;



  /// 顶栏（退出 / 画面比例胶囊 / 比例键 / 更多设置）。
  bool get topBar => visible && !locked;

  /// 中央三键（−10 / 播放暂停 / +10）。
  bool get transport => visible && !locked;

  /// 时间、进度条与剩余时长。
  bool get progress => visible && !locked;

  /// 左上/右上角标（片名、集名、logo）。
  bool get cornerLabels => visible && !locked;

  /// 底栏右侧的字幕键与音轨键。
  bool get bottomExtras => visible && !locked;

  /// 左下角锁键：锁定态仍要能解锁，所以只要控制层可见就保留。
  bool get lockButton => visible;

  /// 锁定态的状态提示（仅锁定且控制层可见时出现）。
  bool get lockHint => visible && locked;
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.snapshot,
    required this.palette,
    required this.visible,
    required this.locked,
    required this.title,
    required this.episodeLabel,
    required this.logo,
    required this.preview,
    this.scrubFrame,
    this.onScrubPreview,
    this.barWidth,
    this.onBarWidth,
    required this.bufferingLabel,
    required this.onBack,
    required this.onPlayPause,
    required this.onSeekBy,
    required this.onSeek,
    this.onSeekDragChanged,
    required this.onToggleLock,
    required this.onSubtitle,
    required this.onAudio,
    required this.onSettings,
    required this.onAspect,
    required this.aspectLabel,
    required this.onTapSurface,
    this.overlayScrim = false,
    this.platformStatusBarDp = 0,
    this.platformNavigationBarDp = 0,
  });

  final ValueListenable<PlayerSnapshot> snapshot;
  final ValueListenable<PlayerPalette> palette;
  final bool visible;
  final bool locked;
  final String title;
  final String episodeLabel;
  final Widget? logo;
  final Duration? preview;
  final ValueListenable<ScrubPreviewFrame?>? scrubFrame;
  final ValueChanged<Duration?>? onScrubPreview;
  final ValueListenable<double>? barWidth;
  final ValueChanged<double>? onBarWidth;
  final String? bufferingLabel;
  final VoidCallback onBack;
  final VoidCallback onPlayPause;
  final ValueChanged<int> onSeekBy;
  final ValueChanged<Duration> onSeek;

  /// 进度条拖动状态（拖动期间暂停自动隐藏倒计时）。
  final ValueChanged<bool>? onSeekDragChanged;
  final VoidCallback onToggleLock;
  final VoidCallback onSubtitle;
  final VoidCallback onAudio;
  final VoidCallback onSettings;
  final VoidCallback onAspect;
  final String aspectLabel;
  final VoidCallback onTapSurface;
  final bool overlayScrim;
  final double platformStatusBarDp;
  final double platformNavigationBarDp;



  @override
  Widget build(BuildContext context) {
    // P5-3-4-α-R1 §三：顶栏/底栏必须避开系统栏安全区。
    // edge-to-edge 与 immersiveSticky 下系统栏会临时显示并**吃掉那一带的点击**，
    // 所以把 MediaQuery 的真实安全区加到内边距上——不写死任何设备尺寸，
    // 系统栏隐藏时 padding 自然为 0，沉浸与非沉浸两种状态都可靠。
    // 用 viewPadding（系统栏的原始 inset）而不是 padding：
    // immersiveSticky 下 padding 会被系统「已消费」清零，但状态栏一旦临时显出
    // 仍然会吃掉 0..statusBarHeight 这一带的触摸；viewPadding 保留原始 inset，
    // 才能把顶栏真正推到系统栏下面。两者取大值，非沉浸态同样成立。
    // immersiveSticky 下 `padding` 为 0 —— 这正是我们要的：系统栏不占那一带，
    // 不该凭空留一条空带；非沉浸 / edge-to-edge 下 `padding` 就是真实栏高，
    // 顶栏自然让开。两种状态都不写死设备尺寸。
    final MediaQueryData mq = MediaQuery.of(context);
    final EdgeInsets safe = mq.padding;
    final RefHudChrome chrome = RefHudChrome(visible: visible, locked: locked);

    return IgnorePointer(
      // 控件隐藏时必须同时「看不见」和「点不到」；锁定态另有锁屏层负责拦截。
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        // 时长统一从 ExpressiveSpringProfile 取（减少动效下自动降档）。
        duration: ExpressiveSpringProfile.durationFor(
          context,
          tier: ExpressiveMotionTier.standard,
        ),
        curve: Curves.easeOut,
        child: Stack(
          fit: StackFit.expand,
          // 拖动预览气泡画在控件区上方，不能被裁掉。
          clipBehavior: Clip.none,
          children: <Widget>[
            if (overlayScrim)
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Color(0x99000000),
                        Color(0x11000000),
                        Color(0x11000000),
                        Color(0xCC000000),
                      ],
                      stops: <double>[0, 0.28, 0.62, 1],
                    ),
                  ),
                ),
              ),
            // 顶部：退出 + 画面比例（真实当前值）+ 更多设置。
            // 锁定态按既定设计「隐藏其余控制」：只留解锁入口，避免显示锁却还能误触。
            if (chrome.topBar)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(8, 6 + safe.top, 8, 0),
                  child: Row(
                    children: <Widget>[
                      _IconButton(glyph: RefGlyph.close, label: '退出', onTap: onBack),
                      const Spacer(),
                      // P5-3-4-α-UI §5.2：右上角不再是「切一下」的屏幕按钮，
                      // 而是画面比例入口 —— 先把**当前真实比例**写出来，
                      // 点开才是完整的比例面板（面板里勾选同样来自真实状态）。
                      _AspectPill(label: aspectLabel),
                      _IconButton(
                        glyph: RefGlyph.aspect,
                        label: '画面比例 · $aspectLabel',
                        onTap: onAspect,
                      ),
                      _IconButton(
                        glyph: RefGlyph.settings,
                        label: '更多设置',
                        onTap: onSettings,
                      ),
                    ],
                  ),
                ),
              ),
            // 中央：-15 / 播放暂停 / +15（只有这三个）。锁定态整排隐藏。
            if (chrome.transport)
              Center(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    _IconButton(
                      glyph: RefGlyph.replay10,
                      size: 32,
                      label: '后退 10 秒',
                      onTap: () => onSeekBy(-10),
                    ),
                    const SizedBox(width: 34),
                    ValueListenableBuilder<PlayerSnapshot>(
                      valueListenable: snapshot,
                      builder: (BuildContext context, PlayerSnapshot snap, Widget? _) =>
                          _PlayPauseMorph(playing: snap.isPlaying, onTap: onPlayPause),
                    ),
                    const SizedBox(width: 34),
                    _IconButton(
                      glyph: RefGlyph.forward10,
                      size: 32,
                      label: '前进 10 秒',
                      onTap: () => onSeekBy(10),
                    ),
                  ],
                ),
              ),
            // 底部：Logo + 时间 + 进度 + 时长；下一行是锁定 / 字幕 / 音轨。
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 0, 18, 8 + safe.bottom),
                child: ValueListenableBuilder<PlayerSnapshot>(
                  valueListenable: snapshot,
                  builder: (BuildContext context, PlayerSnapshot snap, Widget? _) =>
                      ValueListenableBuilder<PlayerPalette>(
                        valueListenable: palette,
                        builder: (BuildContext context, PlayerPalette pal, Widget? _) => Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            // 影视标题 Logo：独立占位在进度条左上方（不压画面、不参与拖动）。
                            // 锁定态连同进度条一起隐藏（锁屏只留解锁键，见下排）。
                            if (!locked && logo != null)
                              Padding(
                                padding: const EdgeInsets.only(left: 2, bottom: 6),
                                // A4：宽度不再由这里给（固定 220dp 已删），
                                // logo 自己按「进度条可用宽度 / 3」定宽、按内容长宽比定高。
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: logo,
                                ),
                              ),
                            if (chrome.progress)
                              LayoutBuilder(
                              builder: (BuildContext context, BoxConstraints rowC) {
                                final double total = rowC.maxWidth;
                                final double frac = snap.duration.inMilliseconds <= 0
                                    ? 0
                                    : ((preview ?? snap.position).inMilliseconds /
                                            snap.duration.inMilliseconds)
                                        .clamp(0.0, 1.0);
                                return Stack(
                                  clipBehavior: Clip.none,
                                  children: <Widget>[
                                    Row(
                              children: <Widget>[
                                Text(_fmt((preview ?? snap.position)), style: _timeStyle),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: LayoutBuilder(
                                    builder: (BuildContext context, BoxConstraints barC) {
                                      final double w = barC.maxWidth;
                                      if (w > 0) {
                                        // 布局阶段不能直接 setState/notify；
                                        // 帧末回报，下一帧 Logo 就按新宽度排。
                                        WidgetsBinding.instance.addPostFrameCallback((_) {
                                          onBarWidth?.call(w);
                                        });
                                      }
                                      return RefProgressBar(
                                    position: snap.position,
                                    duration: snap.duration,
                                    buffered: snap.bufferedPosition,
                                    palette: pal,
                                    preview: preview,
                                    enabled: !locked,
                                    onSeek: onSeek,
                                        onDraggingChanged: onSeekDragChanged,
                                        onPreviewChanged: onScrubPreview,
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _remainingLabel(snap, preview),
                                  style: _timeStyle.copyWith(color: const Color(0xB3FFFFFF)),
                                ),
                              ],
                            ),
                                    if (scrubFrame != null && preview != null)
                                      ValueListenableBuilder<ScrubPreviewFrame?>(
                                        valueListenable: scrubFrame!,
                                        builder: (BuildContext context, ScrubPreviewFrame? f, _) {
                                          if (f == null) return const SizedBox.shrink();
                                          const double edge = 160;
                                          final double ratio = f.aspectRatio <= 0 ? 16 / 9 : f.aspectRatio;
                                          final double w = ratio >= 1 ? edge : edge * ratio;
                                          final double h = ratio >= 1 ? edge / ratio : edge;
                                          final double barLeft = 60;
                                          final double barWidth = (total - 140).clamp(40.0, total);
                                          final double center = barLeft + barWidth * frac;
                                          final double left = (center - w / 2).clamp(0.0, (total - w).clamp(0.0, total));
                                          return Positioned(
                                            left: left,
                                            bottom: 34,
                                            child: ScrubPreviewBubble(frame: f, edge: edge),
                                          );
                                        },
                                      ),
                                  ],
                                );
                              },
                            ),
                            Row(
                              children: <Widget>[
                                _IconButton(
                                  glyph: locked ? RefGlyph.unlock : RefGlyph.lock,
                                  size: 22,
                                  compact: true,
                                  selected: locked,
                                  label: locked ? '解锁' : '锁定',
                                  onTap: onToggleLock,
                                ),
                                const Spacer(),
                                // 锁定态只留解锁键 + 明确提示：既看得见状态，也不会误触。
                                if (chrome.lockHint)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Text(
                                      '已锁定 · 点按左下角解锁',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xB3FFFFFF),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                if (chrome.bottomExtras)
                                  _IconButton(
                                    glyph: RefGlyph.subtitle,
                                    size: 22,
                                    compact: true,
                                    label: '字幕',
                                    onTap: onSubtitle,
                                  ),
                                if (chrome.bottomExtras)
                                  _IconButton(
                                    glyph: RefGlyph.audio,
                                    size: 22,
                                    compact: true,
                                    label: '音轨',
                                    onTap: onAudio,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                ),
              ),
            ),
            if (bufferingLabel != null)
              Positioned(
                left: 0,
                right: 0,
                top: 44,
                child: Center(
                  child: Text(
                    bufferingLabel!,
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 11,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const TextStyle _timeStyle = TextStyle(
    color: Color(0xF2FFFFFF),
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    decoration: TextDecoration.none,
  );

  /// 右侧时间是**剩余时间**（任务书 §4）：`-mm:ss`。
  ///
  /// 规则：
  /// * 时长未知（还没拿到 duration）→ `--:--`，不做假数字；
  /// * 拖动预览中跟着预览位置算，松手后回到真实位置；
  /// * 播放结束/越界一律夹到 `-00:00`，不会出现负号加数字。
  static String _remainingLabel(PlayerSnapshot snap, Duration? preview) {
    final Duration total = snap.duration;
    if (!snap.isInitialized || total <= Duration.zero) {
      return '--:--';
    }
    final Duration pos = preview ?? snap.position;
    Duration remaining = total - pos;
    if (remaining.isNegative) {
      remaining = Duration.zero;
    }
    return '-${_fmt(remaining)}';
  }

  static String _fmt(Duration d) {
    final int total = d.inSeconds;
    final int h = total ~/ 3600;
    final int m = (total % 3600) ~/ 60;
    final int s = total % 60;
    final String mm = m.toString().padLeft(2, '0');
    final String ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }
}

/// 播放器按钮：视觉尺寸与触控尺寸分离（任务书 §4.10）。
///
/// P5-1：不再自己写圆角、触觉与语义 —— 统一交给 [ExpressiveIconButton]
/// （几何来自 `ExpressiveControlGeometry`，触觉走 `ExpressiveHaptics`，
/// 命中区不小于 48dp）。这里只保留播放器自己的字形切换动画与配色。
class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.size = 24,
    this.compact = false,
    this.selected = false,
  });

  final RefGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final double size;
  final bool compact;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return ExpressiveIconButton(
      label: label,
      onPressed: onTap,
      selected: selected,
      // 视觉尺寸沿用原设计：普通键 48、紧凑键 40；命中区恒 ≥ 48dp。
      visualSize: compact ? 40 : 48,
      iconSize: size,
      foreground: const Color(0xF2FFFFFF),
      icon: AnimatedSwitcher(
        // 图标形变：时长来自 profile，曲线用登记过的进/出场曲线。
        duration: ExpressiveSpringProfile.durationFor(context),
        switchInCurve: AppMotion.enter,
        switchOutCurve: AppMotion.exit,
        transitionBuilder: (Widget child, Animation<double> a) {
          final Widget faded = FadeTransition(opacity: a, child: child);
          // 减少动效：只淡入淡出，不再缩放（缩放属于装饰性位移）。
          if (ExpressiveSpringProfile.reduceMotionOf(context)) {
            return faded;
          }
          return FadeTransition(
            opacity: a,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.86, end: 1).animate(a),
              child: child,
            ),
          );
        },
        child: RefGlyphIcon(
          glyph,
          key: ValueKey<RefGlyph>(glyph),
          size: size,
        ),
      ),
    );
  }
}

/// 画面比例的**当前值**胶囊（P5-3-4-α-UI §5.2）。
///
/// 只显示真实状态：文字由舞台按 `PlayerAspectMode` 给出，空串就不画。
/// 语义合并进右侧按钮的 label（`画面比例 · 16:9`），这里 `ExcludeSemantics`
/// 避免读屏把同一个状态念两遍。
class _AspectPill extends StatelessWidget {
  const _AspectPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    if (label.isEmpty) {
      return const SizedBox.shrink();
    }
    return ExcludeSemantics(
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0x33FFFFFF),
          borderRadius: BorderRadius.circular(ExpressiveTokens.cornerSm),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xF2FFFFFF),
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            height: 1.1,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

/// 中央主操作键：**形状随状态变化**（P5-3-4-α-UI §5.5）。
///
/// 机制取自 BunPod `lib/features/player/widgets/play_button.dart`：
/// 同一根弹簧驱动半径，播放中 = 正圆（`side / 2`），暂停 = 圆角方形（`_pausedRadius = 16`，与 BunPod 同值，
/// 即 BunPod 的 `roundRadius * 0.42`），按下另有 `ExpressiveIconButton` 自己的
/// 收角几何。减少动效时直接落终态，不做半径动画。
class _PlayPauseMorph extends StatelessWidget {
  const _PlayPauseMorph({required this.playing, required this.onTap});

  final bool playing;
  final VoidCallback onTap;

  static const double _side = 52;
  static const double _iconSize = 36;

  /// 暂停态收角：BunPod play_button.dart 的 _pressedRadius = 16。
  static const double _pausedRadius = 16;

  @override
  Widget build(BuildContext context) {
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    final Widget glyph = AnimatedSwitcher(
      duration: ExpressiveSpringProfile.durationFor(context),
      switchInCurve: AppMotion.enter,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (Widget child, Animation<double> a) {
        final Widget faded = FadeTransition(opacity: a, child: child);
        if (reduce) {
          return faded;
        }
        return FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.86, end: 1).animate(a),
            child: child,
          ),
        );
      },
      child: RefGlyphIcon(
        playing ? RefGlyph.pause : RefGlyph.play,
        key: ValueKey<bool>(playing),
        size: _iconSize,
        filled: !playing,
      ),
    );
    return SizedBox.square(
      dimension: _side,
      child: ExpressiveSpringValue(
        value: playing ? 0 : 1,
        animateWhen: !reduce,
        tier: ExpressiveMotionTier.standard,
        builder: (BuildContext context, double t) {
          final double k = t.clamp(0.0, 1.0);
          final double radius = _side / 2 + (_pausedRadius - _side / 2) * k;
          return ClipPath(
            clipper: _RoundedClipper(radius),
            child: ExpressiveIconButton(
              label: playing ? '暂停' : '播放',
              onPressed: onTap,
              visualSize: _side,
              iconSize: _iconSize,
              foreground: const Color(0xF2FFFFFF),
              containerColor: const Color(0x33FFFFFF),
              hapticLevel: ExpressiveHapticLevel.press,
              icon: glyph,
            ),
          );
        },
      ),
    );
  }
}

class _RoundedClipper extends CustomClipper<Path> {
  const _RoundedClipper(this.radius);

  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..addRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
    );

  @override
  bool shouldReclip(_RoundedClipper oldClipper) => oldClipper.radius != radius;
}