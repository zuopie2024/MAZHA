import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:m3_catvod/ui/immersive.dart';
import 'a5_gestures.dart';
import 'viewport_profile.dart';
import 'package:flutter/services.dart';

/// MAZHA Player Studio · A5
/// 初始布局回归 + 六项胶囊（仅图标）—— Apple TV 空间秩序 × tvOS 焦点 × M3 胶囊
///
/// 独立入口：flutter run -t lib/dev/player_studio/a5_main.dart
/// 不修改正式播放器 lib/ui/player/**。
void main() => runApp(const A5App());

const List<String> kA5Labels = <String>[
  '选集',
  '刷新播放',
  '音轨',
  '清晰度',
  'HDR',
  '画面比例',
];

/// 选集图标候选：0 = playlist_play（列表+播放），1 = format_list_numbered（编号列表）
const List<IconData> kPickCandidates = <IconData>[
  Icons.playlist_play_rounded,
  Icons.format_list_numbered_rounded,
];

const List<IconData> kA5Icons = <IconData>[
  Icons.playlist_play_rounded,
  Icons.refresh_rounded,
  Icons.graphic_eq_rounded,
  Icons.hd_outlined,
  Icons.hdr_on_outlined,
  Icons.aspect_ratio_rounded,
];

/// 真实能力边界：音轨/清晰度/HDR 待 B3，本批只能禁用
const List<int> kA5Disabled = <int>[2, 3, 4];

class A5App extends StatelessWidget {
  const A5App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: const A5Page(),
    );
  }
}

class A5Page extends StatefulWidget {
  const A5Page({super.key});

  @override
  State<A5Page> createState() => _A5PageState();
}

class _A5PageState extends State<A5Page> {
  static const Color _accent = Color(0xFFE7CE8B);

  Size _stage = const Size(707, 822);
  bool _outer = false;
  final GestureArbiter _arb = GestureArbiter();
  GestureFrame? _gframe;
  double _brightness = 1.0;
  double _volume = 0.7;
  int _pointerCount = 0;
  Size _lastLogged = Size.zero;
  ViewportProfile? _lastProfile;
  bool _panelOn = false;
  bool _simulateOuter = false;
  bool _chrome = true;
  bool _locked = false;
  bool _moreOpen = false;
  int _pickIcon = 0;
  bool _dragging = false;
  bool _playing = true;
  int _selected = 0;
  int _focus = 0;
  double _progress = 0.62;

  @override
  Widget build(BuildContext context) {
    return ImmersiveScope(
      child: Scaffold(
        backgroundColor: const Color(0xFF07070A),
        body: LayoutBuilder(
          builder: (BuildContext ctx, BoxConstraints c) {
            final Size deviceRoot = c.biggest;
            // 模拟外屏视口：只改变 Studio 的布局约束，不改 wm size/DPI/刷新率/displayId
            final Size root = (_simulateOuter && !kReleaseMode) ? kSimulatedOuterLandscape : deviceRoot;
            final ViewportSpec spec = resolveViewport(root);
            final bool outer = spec.profile == ViewportProfile.outerLandscape;
            final Size stage = outer ? root : const Size(707, 822);
            _outer = outer;
            _stage = stage;
            _logLayout(deviceRoot, root, spec);
            final Widget staged = Center(
              child: SizedBox(
                width: stage.width,
                height: stage.height,
                child: _stageView(),
              ),
            );
            return Stack(
              children: <Widget>[
                Positioned.fill(
                  child: _simulateOuter ? _simulatedBackdrop(staged, spec) : staged,
                ),
                if (_panelOn)
                  Positioned(
                    left: 12,
                    top: 12,
                    bottom: 12,
                    width: 216,
                    child: _panel(),
                  ),
                // 外屏横屏：面板开关下移到顶栏之下，避免与右下全屏键重叠
                Positioned(
                  right: _outer ? 22 : 14,
                  top: _outer ? 96 : null,
                  bottom: _outer ? null : 14,
                  child: _round(
                    _panelOn ? Icons.visibility_off_rounded : Icons.tune_rounded,
                    onTap: () => setState(() => _panelOn = !_panelOn),
                    size: _outer ? 32 : 40,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 模拟视口容器：真实外屏参考尺寸 + 明确边界 + 明示标注。
  Widget _simulatedBackdrop(Widget staged, ViewportSpec spec) {
    return ColoredBox(
      color: const Color(0xFF141419),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF2A2A33),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$kSimulatedOuterLabel · ${kSimulatedOuterLandscape.width.toStringAsFixed(1)}×${kSimulatedOuterLandscape.height.toStringAsFixed(1)}dp · ${spec.profile.name}',
                style: const TextStyle(fontSize: 11, color: Color(0xFFE7CE8B), letterSpacing: 0.4),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFF3A3A45), width: 1),
              ),
              child: staged,
            ),
          ],
        ),
      ),
    );
  }

  // A5-R5：运行期尺寸/视口取证（每次 root 尺寸变化打一次，不外泄业务数据）
  void _logLayout(Size deviceRoot, Size root, ViewportSpec spec) {
    if (_lastLogged == root && _lastProfile == spec.profile) return;
    _lastLogged = root;
    _lastProfile = spec.profile;
    final bool outer = spec.profile == ViewportProfile.outerLandscape;
    final double capH = outer ? 40 : 44;
    final double main = outer ? 56 : 64;
    debugPrint(
      'A5R5 device=${deviceRoot.width.toStringAsFixed(1)}x${deviceRoot.height.toStringAsFixed(1)} '
      'root=${root.width.toStringAsFixed(1)}x${root.height.toStringAsFixed(1)} '
      'profile=${spec.profile.name} simulated=$_simulateOuter '
      'video=${root.width.toStringAsFixed(1)}x${root.height.toStringAsFixed(1)} '
      'topRow=44x${(outer ? 40 : 36).toStringAsFixed(0)} center=${main.toStringAsFixed(0)} '
      'timeline=${(root.width - 44).toStringAsFixed(1)}x4 '
      'capsules=${(root.width - 44 - (outer ? 18 : 14) - (outer ? 40 : 44)).toStringAsFixed(1)}x${capH.toStringAsFixed(0)} '
      'fullscreen=${(outer ? 40 : 44).toStringAsFixed(0)} '
      'hudInset=${spec.hudInset.toStringAsFixed(0)}',
    );
  }

  // A5-R3：外屏横屏 905.1x368.8dp 专用 metrics（唯一正式支持的外屏布局）
  bool get _outerLandscape => _outer;
  int get _fadeMs => _outerLandscape ? 90 : 200;
  int get _slideMs => _outerLandscape ? 130 : 300;
  double get _capH => _outerLandscape ? 40 : 44;
  double get _capGap => _outerLandscape ? 4 : 5;
  double get _sideIcon => _outerLandscape ? 22 : 24;

  // A5-R4：舞台 = 原 HUD 层 + 手势监听层 + 手势 HUD 层
  Widget _stageView() {
    return Stack(
      children: <Widget>[
        _stageCore(),
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
          ),
        ),
        if (_gframe != null)
          Positioned.fill(child: IgnorePointer(child: _gestureHud(_gframe!))),
      ],
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointerCount += 1;
    if (_pointerCount > 1) return;
    final Size s = _stage;
    final bool ok = _arb.begin(
      e.localPosition,
      stage: s,
      locked: _locked,
      currentSeconds: _progress * 212,
      durationSeconds: 212,
      brightness: _brightness,
      volume: _volume,
    );
    if (!ok) return;
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_pointerCount > 1) return;
    final GestureFrame? f = _arb.update(e.localPosition, multPointer: _pointerCount > 1);
    if (f == null) return;
    setState(() {
      _gframe = f;
      if (f.kind == GestureKind.brightness) _brightness = f.level;
      if (f.kind == GestureKind.volume) _volume = f.level;
    });
  }

  void _onPointerUp(PointerUpEvent e) {
    _pointerCount = math.max(0, _pointerCount - 1);
    if (_pointerCount > 0) return;
    final GestureFrame? f = _arb.end(e.localPosition, multPointer: false);
    HapticFeedback.selectionClick();
    setState(() {
      if (f != null && f.kind == GestureKind.seek && 212 > 0) {
        _progress = (f.targetSeconds / 212).clamp(0.0, 1.0);
      }
      _gframe = null;
    });
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _pointerCount = math.max(0, _pointerCount - 1);
    _arb.cancel();
    setState(() => _gframe = null);
  }

  Widget _gestureHud(GestureFrame f) {
    switch (f.kind) {
      case GestureKind.seek:
        // 抬到中央三键之上，手势期间不遮挡播放/暂停键
        return Align(
          alignment: const Alignment(0, -0.34),
          child: _seekHud(f),
        );
      case GestureKind.brightness:
        return Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.only(left: _outer ? 28 : 36),
            child: _levelHud(brightness: true, level: f.level, muted: false),
          ),
        );
      case GestureKind.volume:
        return Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: EdgeInsets.only(right: _outer ? 28 : 36),
            child: _levelHud(brightness: false, level: f.level, muted: f.muted),
          ),
        );
      case GestureKind.none:
        return const SizedBox.shrink();
    }
  }

  /// A5-R5：Seek HUD 只表达「相对变化量」。
  /// 无当前时间、无目标时间、无总时长；轻量胶囊，不遮挡中央三键的布局。
  Widget _seekHud(GestureFrame f) {
    final bool forward = f.deltaSeconds >= 0;
    return IgnorePointer(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: _outer ? 16 : 18, vertical: _outer ? 8 : 10),
        decoration: BoxDecoration(
          color: const Color(0x8C0B0B0E),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
              size: _outer ? 20 : 22,
              color: _accent,
            ),
            const SizedBox(width: 8),
            Text(
              formatSignedDelta(f.deltaSeconds),
              style: TextStyle(
                fontSize: _outer ? 18 : 20,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                letterSpacing: 0.5,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A5-R5：亮度/音量 HUD = 图标 + 粗滑块 + 数值，一件轻量反馈。
  /// 左右镜像：亮度靠左（图标在上、滑块在中、数值在下），音量靠右同构。
  Widget _levelHud({required bool brightness, required double level, required bool muted}) {
    final IconData icon = brightness
        ? (level < 0.35
            ? Icons.brightness_low_rounded
            : (level < 0.75 ? Icons.brightness_medium_rounded : Icons.brightness_high_rounded))
        : (muted
            ? Icons.volume_off_rounded
            : (level < 0.5 ? Icons.volume_down_rounded : Icons.volume_up_rounded));
    final double trackW = _outer ? 84 : 96;
    final double trackH = 10;
    return IgnorePointer(
      child: SizedBox(
        width: trackW,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: _outer ? 8 : 10),
          decoration: BoxDecoration(
            color: const Color(0x8C0B0B0E),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: _outer ? 18 : 20, color: Colors.white.withValues(alpha: 0.92)),
              SizedBox(height: _outer ? 6 : 8),
              // 粗滑块：已填充段 + 未填充段，圆角连续
              SizedBox(
                width: trackW - 20,
                height: trackH,
                child: Stack(
                  children: <Widget>[
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(trackH),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: level.clamp(0.0, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: _accent,
                          borderRadius: BorderRadius.circular(trackH),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: _outer ? 5 : 6),
              Text(
                '${(level * 100).round()}%${muted ? ' · 静音' : ''}',
                style: TextStyle(
                  fontSize: _outer ? 11 : 12,
                  color: Colors.white.withValues(alpha: 0.92),
                  fontWeight: FontWeight.w500,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stageCore() {
    final double w = _stage.width;
    final bool narrow = w < 480;
    final bool short = _stage.height < 520;

    return GestureDetector(
      onTap: () => setState(() => _chrome = !_chrome),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.1, -0.4),
                radius: 1.1,
                colors: <Color>[Color(0xFF46331A), Color(0xFF07070A)],
              ),
            ),
          ),
          // 亮度调节的可视化遮罩（Studio 模拟，不改系统亮度）
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: Color.fromRGBO(0, 0, 0, (1 - _brightness) * 0.55)),
            ),
          ),
          // 顶部：返回 + 影片信息（左），锁定（右上，固定）
          AnimatedOpacity(
            duration: Duration(milliseconds: _fadeMs),
            opacity: _chrome ? 1 : 0,
            child: IgnorePointer(
              ignoring: !_chrome,
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(narrow ? 14 : 22, 12, narrow ? 14 : 22, 0),
                  child: Row(
                    children: <Widget>[
                      _round(Icons.arrow_back_rounded, onTap: () {}),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '两京十五日',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: narrow ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '第12集 · 线路K+',
                              style: TextStyle(
                                color: const Color(0xFFB6AFA3),
                                fontSize: narrow ? 10 : 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 更多：固定右侧、独立触控区（A5 遗漏，R1 恢复）
                      _round(
                        Icons.more_horiz_rounded,
                        onTap: () {
                          setState(() => _moreOpen = !_moreOpen);
                        },
                        active: _moreOpen,
                      ),
                      const SizedBox(width: 10),
                      // 锁定：固定右上角，独立于胶囊组
                      _round(
                        _locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _locked = !_locked);
                        },
                        active: _locked,
                        size: 40,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_locked)
            const Center(
              child: Icon(Icons.lock_outline_rounded, size: 24, color: Color(0x8CFFFFFF)),
            ),
          // 中央三键：退 10s ─ 播放/暂停 ─ 进 10s（以画面中心为基准，随 HUD 显隐）
          AnimatedOpacity(
            duration: Duration(milliseconds: _fadeMs),
            opacity: _chrome && !_locked ? 1 : 0,
            child: IgnorePointer(
              ignoring: !_chrome || _locked,
              child: Center(
                child: _centerTransport(narrow),
              ),
            ),
          ),
          // 底部：时间轴（独立）→ 六项胶囊 + 全屏（右下）
          AnimatedSlide(
            duration: Duration(milliseconds: _slideMs),
            curve: Curves.easeOutCubic,
            offset: _chrome ? Offset.zero : const Offset(0, 0.24),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 220),
              opacity: _chrome ? 1 : 0,
              child: IgnorePointer(
                ignoring: !_chrome,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(narrow ? 14 : 22, 0, narrow ? 14 : 22, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _timeline(narrow),
                        SizedBox(height: short ? 10 : 16),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: _outerLandscape ? 18 : 14),
                                child: _capsules(narrow),
                              ),
                            ),
                            const SizedBox(width: 12),
                            _fullscreen(narrow),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 时间轴：独立一层，Apple TV 式 4dp 轨 + 12dp 滑块；拖动时滑块变大并浮出时间
  Widget _timeline(bool narrow) {
    return Row(
      children: <Widget>[
        Text(
          _timeText(_progress * 212),
          style: TextStyle(color: const Color(0xFFEDE7DC), fontSize: narrow ? 10 : 11),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => setState(() => _dragging = true),
            onHorizontalDragUpdate: (DragUpdateDetails d) {
              final double w = MediaQuery.sizeOf(context).width;
              setState(() {
                _progress = (_progress + d.delta.dx / (w * 0.6)).clamp(0.0, 1.0);
              });
            },
            onHorizontalDragEnd: (_) => setState(() => _dragging = false),
            child: SizedBox(
              height: 26,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0x3DFFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: _progress.clamp(0.001, 1.0),
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE7DC),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment(-1 + 2 * _progress, 0),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: _dragging ? 16 : 12,
                      height: _dragging ? 16 : 12,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: <BoxShadow>[
                          BoxShadow(color: _accent.withValues(alpha: 0.35), blurRadius: 10),
                        ],
                      ),
                    ),
                  ),
                  if (_dragging)
                    Align(
                      alignment: Alignment(-1 + 2 * _progress, -1.4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xE60E0D11),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0x26FFFFFF)),
                        ),
                        child: Text(
                          _timeText(_progress * 212),
                          style: const TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          // 剩余时间 = 总时长 − 当前位置，带负号，格式与左侧一致
          '-${_timeText(212 - _progress * 212)}',
          style: TextStyle(color: const Color(0xFFB6AFA3), fontSize: narrow ? 10 : 11),
        ),
      ],
    );
  }

  String _timeText(double s) {
    final int m = (s ~/ 60);
    final int r = (s % 60).round();
    return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
  }

  // 六项胶囊：统一形态（内屏高 44dp / 外屏横屏 40dp，圆角 22、1px 描边、8% 白底），只有图标
  Widget _capsules(bool narrow) {
    return SizedBox(
      height: _capH,
      child: Row(
        children: List<Widget>.generate(6, (int i) {
          return Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: _outerLandscape ? _capGap : (narrow ? 3 : 5)),
              child: _capsule(i, narrow),
            ),
          );
        }),
      ),
    );
  }

  Widget _capsule(int i, bool narrow) {
    final bool disabled = kA5Disabled.contains(i);
    final bool selected = _selected == i;
    final bool focused = _focus == i;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: disabled
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() {
                _selected = i;
                _focus = i;
              });
            },
      child: MouseRegion(
        cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: Duration(milliseconds: _outerLandscape ? 80 : 160),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: disabled
                ? const Color(0x08FFFFFF)
                : selected
                    ? _accent.withValues(alpha: 0.18)
                    : const Color(0x14FFFFFF),
            border: Border.all(
              color: focused
                  ? _accent
                  : selected
                      ? _accent.withValues(alpha: 0.55)
                      : const Color(0x1FFFFFFF),
              width: focused ? 1.6 : 1,
            ),
          ),
          child: Center(
            child: AnimatedScale(
              // 24Hz 外屏不用回弹曲线，改为短促线性放大，避免阶梯感
              duration: Duration(milliseconds: _outerLandscape ? 80 : 150),
              curve: _outerLandscape ? Curves.easeOut : Curves.easeOutBack,
              scale: selected ? (_outerLandscape ? 1.04 : 1.06) : 1.0,
              child: Icon(
                i == 0 ? kPickCandidates[_pickIcon] : kA5Icons[i],
                size: _outerLandscape ? 22 : (narrow ? 22 : 24),
                color: disabled
                    ? const Color(0x3DFFFFFF)
                    : selected
                        ? _accent
                        : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 全屏：右下角固定，独立触控区，不与胶囊组重叠
  Widget _fullscreen(bool narrow) {
    return GestureDetector(
      onTap: () {},
      child: Container(
        width: _outerLandscape ? 40 : 44,
        height: _outerLandscape ? 40 : 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x14FFFFFF),
          border: Border.all(color: const Color(0x1FFFFFFF)),
        ),
        child: Icon(Icons.fullscreen_rounded, size: _outerLandscape ? 20 : (narrow ? 22 : 24), color: Colors.white),
      ),
    );
  }

  Widget _round(IconData icon, {VoidCallback? onTap, bool active = false, double size = 36}) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? _accent.withValues(alpha: 0.22) : const Color(0x14FFFFFF),
          border: Border.all(
            color: active ? _accent : const Color(0x1FFFFFFF),
            width: active ? 1.4 : 1,
          ),
        ),
        child: Icon(icon, size: size * 0.48, color: active ? _accent : Colors.white),
      ),
    );
  }

  // 中央三键主控制区：对称布局，中央播放键明显大于两侧 10 秒键
  Widget _centerTransport(bool narrow) {
    // 外屏横屏：主键 56、侧键区 44、三键间距 22（905.1x368.8dp 实测标定）
    final double side = _outerLandscape ? 44 : (narrow ? 38 : 44);
    final double main = _outerLandscape ? 56 : (narrow ? 56 : 64);
    final double gap = _outerLandscape ? 22 : (narrow ? 18 : 26);

    Widget seekKey(IconData icon, String label, double delta) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            _progress = (_progress + delta / 212).clamp(0.0, 1.0);
          });
        },
        child: SizedBox(
          width: side + 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: _outerLandscape ? _sideIcon : (narrow ? 22 : 24), color: Colors.white),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(fontSize: narrow ? 9 : 9.5, color: const Color(0xCCFFFFFF)),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        seekKey(Icons.replay_10_rounded, '后退 10 秒', -10),
        SizedBox(width: gap),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _playing = !_playing);
          },
          child: Container(
            width: main,
            height: main,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0x33FFFFFF),
              border: Border.all(color: const Color(0x66FFFFFF)),
            ),
            child: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: _outerLandscape ? 28 : (narrow ? 28 : 32),
              color: Colors.white,
            ),
          ),
        ),
        SizedBox(width: gap),
        seekKey(Icons.forward_10_rounded, '前进 10 秒', 10),
      ],
    );
  }

  Widget _panel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xF2101014),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x26FFFFFF)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'A5 · SIX CAPSULES',
              style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5, letterSpacing: 1.4),
            ),
            const SizedBox(height: 12),
            const Text('屏幕', style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5)),
            const SizedBox(height: 4),
            Text(
              '当前 Profile：${(_lastProfile ?? ViewportProfile.genericExpanded).name}',
              style: const TextStyle(color: Color(0xFFB9AE9B), fontSize: 10),
            ),
            Text(
              '根窗口：${_lastLogged.width.toStringAsFixed(1)}×${_lastLogged.height.toStringAsFixed(1)}dp',
              style: const TextStyle(color: Color(0xFF8A857D), fontSize: 9.5),
            ),
            const SizedBox(height: 12),
            const Text('视口模拟（仅调试构建）', style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5)),
            const SizedBox(height: 4),
            Text(
              '$kSimulatedOuterLabel · ${kSimulatedOuterLandscape.width.toStringAsFixed(1)}×${kSimulatedOuterLandscape.height.toStringAsFixed(1)}dp',
              style: const TextStyle(color: Color(0xFFB9AE9B), fontSize: 9.5),
            ),
            if (!kReleaseMode)
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _simulateOuter,
                onChanged: (bool v) => setState(() => _simulateOuter = v),
                title: const Text('模拟外屏视口', style: TextStyle(fontSize: 11)),
              ),
            const SizedBox(height: 12),
            const Text('选集图标候选', style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5)),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                for (int i = 0; i < kPickCandidates.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() => _pickIcon = i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _pickIcon == i
                              ? _accent.withValues(alpha: 0.22)
                              : const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _pickIcon == i ? _accent : const Color(0x26FFFFFF),
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(kPickCandidates[i], size: 18, color: Colors.white),
                            const SizedBox(width: 6),
                            Text(
                              i == 0 ? '候选A' : '候选B',
                              style: const TextStyle(color: Colors.white, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('锁定', style: TextStyle(fontSize: 11)),
              value: _locked,
              activeThumbColor: _accent,
              onChanged: (bool v) => setState(() => _locked = v),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('控制层', style: TextStyle(fontSize: 11)),
              value: _chrome,
              activeThumbColor: _accent,
              onChanged: (bool v) => setState(() => _chrome = v),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('拖动时间轴', style: TextStyle(fontSize: 11)),
              value: _dragging,
              activeThumbColor: _accent,
              onChanged: (bool v) => setState(() => _dragging = v),
            ),
            const SizedBox(height: 6),
            const Text(
              '六项中第 3–5 项（音轨/清晰度/HDR）\n为真实禁用：底层能力待 B3。',
              style: TextStyle(color: Color(0xFF9A948B), fontSize: 9, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}
