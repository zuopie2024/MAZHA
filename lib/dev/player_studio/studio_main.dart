// MAZHA 播放器视觉设计探索（隔离预览工程，不进入正式播放器）。
//
// 运行：flutter run -t lib/dev/player_studio/studio_main.dart
// 构建：flutter build apk --release -t lib/dev/player_studio/studio_main.dart
//
// 三套方案共用同一份播放器内容与同一组八项能力，只替换视觉语言：
//   A Cinema Glass        —— 悬浮玻璃层，克制、电影感
//   B Liquid Expressive   —— 动态形状与流动材质，表达力强
//   C Precision Cinema    —— 仪器化排版与刻度秩序，专业影音感
//
// 硬约束（与 B2 基线一致）：
//   · 八项顺序固定：刷新播放/上一集/下一集/重新解析/音轨/清晰度/HDR/画面比例
//   · 八项占据原「倍速」所在的控制区域，进度条始终是独立一行
//   · 音轨/清晰度/HDR 在未接入底层能力时必须是禁用态并给出原因
import 'dart:math' as math;

import 'package:flutter/material.dart';

void main() => runApp(const StudioApp());

/// 预览状态：每套方案都要能展示这六种。
enum StudioState {
  playing('播放中'),
  actions('八项展开'),
  disabled('禁用态'),
  more('更多面板'),
  locked('已锁定'),
  chromeHidden('控制层隐藏');

  const StudioState(this.label);

  final String label;
}

enum StudioTheme {
  cinemaGlass('A · Cinema Glass'),
  liquidExpressive('B · Liquid Expressive'),
  precisionCinema('C · Precision Cinema');

  const StudioTheme(this.label);

  final String label;
}

// ── 共用数据 ────────────────────────────────────────────────────────────────

const String _title = '两京十五日';
const String _subtitle = '第12集 · 线路K+';
const Duration _position = Duration(minutes: 2, seconds: 15);
const Duration _duration = Duration(minutes: 3, seconds: 32);
const double _buffered = 0.72;

class _Action {
  const _Action(this.label, this.icon, {this.enabled = true, this.reason});

  final String label;
  final IconData icon;
  final bool enabled;
  final String? reason;
}

const List<_Action> _actionsReady = <_Action>[
  _Action('刷新播放', Icons.refresh_rounded),
  _Action('上一集', Icons.skip_previous_rounded),
  _Action('下一集', Icons.skip_next_rounded),
  _Action('重新解析', Icons.auto_fix_high_rounded),
  _Action('音轨', Icons.graphic_eq_rounded, enabled: false, reason: '切换能力待 B3'),
  _Action('清晰度', Icons.hd_rounded, enabled: false, reason: '切换能力待 B3'),
  _Action('HDR', Icons.hdr_on_rounded, enabled: false, reason: 'HDR 检测待 B3'),
  _Action('画面比例', Icons.aspect_ratio_rounded),
];

/// 禁用态：把前四项也标出原因，用来检查禁用语义是否成立。
const List<_Action> _actionsDisabled = <_Action>[
  _Action('刷新播放', Icons.refresh_rounded),
  _Action('上一集', Icons.skip_previous_rounded, enabled: false, reason: '已经是第一集'),
  _Action('下一集', Icons.skip_next_rounded),
  _Action('重新解析', Icons.auto_fix_high_rounded),
  _Action('音轨', Icons.graphic_eq_rounded, enabled: false, reason: '切换能力待 B3'),
  _Action('清晰度', Icons.hd_rounded, enabled: false, reason: '切换能力待 B3'),
  _Action('HDR', Icons.hdr_on_rounded, enabled: false, reason: 'HDR 检测待 B3'),
  _Action('画面比例', Icons.aspect_ratio_rounded),
];

String _clock(Duration d) =>
    '${d.inMinutes.toString().padLeft(2, '0')}:'
    '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

// ── 预览外壳 ────────────────────────────────────────────────────────────────

class StudioApp extends StatefulWidget {
  const StudioApp({super.key});

  @override
  State<StudioApp> createState() => _StudioAppState();
}

class _StudioAppState extends State<StudioApp> {
  StudioTheme _theme = StudioTheme.cinemaGlass;
  StudioState _state = StudioState.playing;
  bool _chromeVisible = true;
  bool _locked = false;
  bool _moreOpen = false;

  void _selectTheme(StudioTheme t) => setState(() {
        _theme = t;
        _state = StudioState.playing;
        _chromeVisible = true;
        _locked = false;
        _moreOpen = false;
      });

  void _selectState(StudioState s) => setState(() {
        _state = s;
        _chromeVisible = s != StudioState.chromeHidden;
        _locked = s == StudioState.locked;
        _moreOpen = s == StudioState.more;
      });

  @override
  Widget build(BuildContext context) {
    final List<_Action> actions = _state == StudioState.disabled ? _actionsDisabled : _actionsReady;
    final _Stage stage = _Stage(
      theme: _theme,
      title: _title,
      subtitle: _subtitle,
      position: _position,
      duration: _duration,
      buffered: _buffered,
      actions: actions,
      chromeVisible: _chromeVisible,
      locked: _locked,
      moreOpen: _moreOpen,
      onToggleChrome: () => setState(() => _chromeVisible = !_chromeVisible),
      onToggleLock: () => setState(() {
        _locked = !_locked;
        _chromeVisible = !_locked;
      }),
      onToggleMore: () => setState(() => _moreOpen = !_moreOpen),
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'NotoSansSC',
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFE4C97A),
          surface: Color(0xFF0D0C0A),
        ),
      ),
      home: Scaffold(
        backgroundColor: const Color(0xFF0A0908),
        body: SafeArea(
          child: Row(
            children: <Widget>[
              Expanded(child: Center(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: stage))),
              _StudioPanel(
                theme: _theme,
                state: _state,
                onTheme: _selectTheme,
                onState: _selectState,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 右侧预览控制条（只属于预览工程，正式播放器没有它）。
class _StudioPanel extends StatelessWidget {
  const _StudioPanel({
    required this.theme,
    required this.state,
    required this.onTheme,
    required this.onState,
  });

  final StudioTheme theme;
  final StudioState state;
  final ValueChanged<StudioTheme> onTheme;
  final ValueChanged<StudioState> onState;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 168,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      color: const Color(0xFF14120F),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text('MAZHA STUDIO', style: TextStyle(color: Color(0xFF8C8375), fontSize: 10, letterSpacing: 1.6)),
          const SizedBox(height: 14),
          for (final StudioTheme t in StudioTheme.values)
            _PanelButton(
              label: t.label,
              selected: t == theme,
              onTap: () => onTheme(t),
            ),
          const SizedBox(height: 18),
          const Text('状态', style: TextStyle(color: Color(0xFF8C8375), fontSize: 10, letterSpacing: 1.6)),
          const SizedBox(height: 10),
          for (final StudioState s in StudioState.values)
            _PanelButton(
              label: s.label,
              selected: s == state,
              onTap: () => onState(s),
            ),
        ],
      ),
    );
  }
}

class _PanelButton extends StatelessWidget {
  const _PanelButton({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0x33E4C97A) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? const Color(0x66E4C97A) : const Color(0x1AFFFFFF)),
          ),
          child: Text(
            label,
            style: TextStyle(color: selected ? const Color(0xFFF3E6C4) : const Color(0xFF9A9184), fontSize: 11),
          ),
        ),
      ),
    );
  }
}

// ── 舞台：16:9 画面 + 三种控制层 ────────────────────────────────────────────

class _Stage extends StatelessWidget {
  const _Stage({
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.actions,
    required this.chromeVisible,
    required this.locked,
    required this.moreOpen,
    required this.onToggleChrome,
    required this.onToggleLock,
    required this.onToggleMore,
  });

  final StudioTheme theme;
  final String title;
  final String subtitle;
  final Duration position;
  final Duration duration;
  final double buffered;
  final List<_Action> actions;
  final bool chromeVisible;
  final bool locked;
  final bool moreOpen;
  final VoidCallback onToggleChrome;
  final VoidCallback onToggleLock;
  final VoidCallback onToggleMore;

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.of(context).size.height * 0.82;
    return SizedBox(
      width: width,
      height: width * 9 / 16,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _FilmStill(theme: theme),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: locked ? null : onToggleChrome,
          ),
          if (!chromeVisible && !locked)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 18,
              child: Center(
                child: Text('轻触画面显示控制', style: TextStyle(color: Color(0x66FFFFFF), fontSize: 11, letterSpacing: 2)),
              ),
            ),
          if (chromeVisible && !locked)
            switch (theme) {
              StudioTheme.cinemaGlass => CinemaGlassChrome(
                  title: title,
                  subtitle: subtitle,
                  position: position,
                  duration: duration,
                  buffered: buffered,
                  actions: actions,
                  moreOpen: moreOpen,
                  onMore: onToggleMore,
                  onLock: onToggleLock,
                ),
              StudioTheme.liquidExpressive => LiquidExpressiveChrome(
                  title: title,
                  subtitle: subtitle,
                  position: position,
                  duration: duration,
                  buffered: buffered,
                  actions: actions,
                  moreOpen: moreOpen,
                  onMore: onToggleMore,
                  onLock: onToggleLock,
                ),
              StudioTheme.precisionCinema => PrecisionCinemaChrome(
                  title: title,
                  subtitle: subtitle,
                  position: position,
                  duration: duration,
                  buffered: buffered,
                  actions: actions,
                  moreOpen: moreOpen,
                  onMore: onToggleMore,
                  onLock: onToggleLock,
                ),
            },
          if (locked)
            Positioned(
              right: 16,
              bottom: 16,
              child: _LockChip(onTap: onToggleLock, theme: theme),
            ),
        ],
      ),
    );
  }
}

/// 假装是电影画面：暖色火光 + 颗粒 + 暗角，避免用色块冒充。
class _FilmStill extends StatelessWidget {
  const _FilmStill({required this.theme});

  final StudioTheme theme;

  @override
  Widget build(BuildContext context) {
    final List<Color> bg = switch (theme) {
      StudioTheme.cinemaGlass => const <Color>[Color(0xFF2A1206), Color(0xFF1A0C05), Color(0xFF090605)],
      StudioTheme.liquidExpressive => const <Color>[Color(0xFF3A1030), Color(0xFF1B0A22), Color(0xFF07040A)],
      StudioTheme.precisionCinema => const <Color>[Color(0xFF101418), Color(0xFF0A0D10), Color(0xFF05070A)],
    };
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: bg),
          ),
        ),
        CustomPaint(painter: _StillPainter(accent: bg.first)),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(colors: <Color>[Color(0x00000000), Color(0xAA000000)], stops: <double>[0.45, 1]),
          ),
        ),
      ],
    );
  }
}

class _StillPainter extends CustomPainter {
  _StillPainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random rnd = math.Random(7);
    final Paint glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 48);
    for (int i = 0; i < 5; i++) {
      glow.color = accent.withValues(alpha: 0.35);
      canvas.drawCircle(
        Offset(size.width * (0.2 + rnd.nextDouble() * 0.6), size.height * (0.3 + rnd.nextDouble() * 0.5)),
        size.shortestSide * (0.12 + rnd.nextDouble() * 0.18),
        glow,
      );
    }
    final Paint grain = Paint()..color = const Color(0x12FFFFFF);
    for (int i = 0; i < 900; i++) {
      canvas.drawCircle(
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
        0.6,
        grain,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StillPainter oldDelegate) => oldDelegate.accent != accent;
}

class _LockChip extends StatelessWidget {
  const _LockChip({required this.onTap, required this.theme});

  final VoidCallback onTap;
  final StudioTheme theme;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0x66000000),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lock_rounded, size: 16, color: Color(0xCCFFFFFF)),
            SizedBox(width: 8),
            Text('已锁定 · 点击解锁', style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

// ── A · Cinema Glass ───────────────────────────────────────────────────────

class CinemaGlassChrome extends StatelessWidget {
  const CinemaGlassChrome({
    super.key,
    required this.title,
    required this.subtitle,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.actions,
    required this.moreOpen,
    required this.onMore,
    required this.onLock,
  });

  final String title;
  final String subtitle;
  final Duration position;
  final Duration duration;
  final double buffered;
  final List<_Action> actions;
  final bool moreOpen;
  final VoidCallback onMore;
  final VoidCallback onLock;

  static const Color _ink = Color(0xFFF6EFE3);
  static const Color _dim = Color(0xFFB9AE9B);
  static const Color _gold = Color(0xFFE4C97A);

  @override
  Widget build(BuildContext context) {
    final double p = position.inMilliseconds / duration.inMilliseconds;
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 28),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xB3000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.arrow_back_rounded, size: 20, color: _ink),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: const TextStyle(color: _ink, fontSize: 15, letterSpacing: 0.4)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(color: _dim, fontSize: 10.5, letterSpacing: 1.2)),
                  ],
                ),
                const Spacer(),
                _GlassIcon(icon: Icons.lock_outline_rounded, onTap: onLock),
                const SizedBox(width: 8),
                _GlassIcon(icon: Icons.more_horiz_rounded, onTap: onMore),
                const SizedBox(width: 8),
                _GlassIcon(icon: Icons.fullscreen_rounded, onTap: () {}),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ClipRect(
            child: BackdropFilter(
              filter: const ColorFilter.mode(Color(0x00000000), BlendMode.dst),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 14),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Color(0x00000000), Color(0xCC000000)],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _GlassTimeline(p: p, buffered: buffered, position: position, duration: duration),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: <Widget>[
                                for (int i = 0; i < actions.length; i++) ...<Widget>[
                                  _GlassAction(action: actions[i]),
                                  if (i != actions.length - 1) const SizedBox(width: 2),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text('1.0x', style: TextStyle(color: _dim, fontSize: 11, letterSpacing: 0.6)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (moreOpen) const Positioned(left: 0, right: 0, bottom: 92, child: _GlassMorePanel()),
      ],
    );
  }
}

class _GlassIcon extends StatelessWidget {
  const _GlassIcon({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0x1FFFFFFF),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0x24FFFFFF)),
        ),
        child: Icon(icon, size: 18, color: const Color(0xFFF6EFE3)),
      ),
    );
  }
}

class _GlassTimeline extends StatelessWidget {
  const _GlassTimeline({required this.p, required this.buffered, required this.position, required this.duration});

  final double p;
  final double buffered;
  final Duration position;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(_clock(position), style: const TextStyle(color: Color(0xFFF6EFE3), fontSize: 11, letterSpacing: 0.8)),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) {
              return Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  Container(height: 3, decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(2))),
                  Container(height: 3, width: c.maxWidth * buffered, decoration: BoxDecoration(color: const Color(0x4DFFFFFF), borderRadius: BorderRadius.circular(2))),
                  Container(height: 3, width: c.maxWidth * p, decoration: BoxDecoration(color: const Color(0xFFE4C97A), borderRadius: BorderRadius.circular(2), boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x66E4C97A), blurRadius: 8)])),
                  Positioned(
                    left: math.max(0, c.maxWidth * p - 5),
                    child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFFFFF6DC), shape: BoxShape.circle)),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 12),
        Text(_clock(duration), style: const TextStyle(color: Color(0xFFB9AE9B), fontSize: 11, letterSpacing: 0.8)),
      ],
    );
  }
}

class _GlassAction extends StatelessWidget {
  const _GlassAction({required this.action});

  final _Action action;

  @override
  Widget build(BuildContext context) {
    final bool on = action.enabled;
    final Color color = on ? const Color(0xFFF6EFE3) : const Color(0x66F6EFE3);
    return Tooltip(
      message: on ? action.label : '${action.label} · ${action.reason ?? '不可用'}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(action.icon, size: 19, color: color),
            const SizedBox(height: 4),
            Text(action.label, style: TextStyle(color: color, fontSize: 9.5, letterSpacing: 0.6)),
          ],
        ),
      ),
    );
  }
}

class _GlassMorePanel extends StatelessWidget {
  const _GlassMorePanel();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 320,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xE615120E),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x2EFFFFFF)),
          boxShadow: const <BoxShadow>[BoxShadow(color: Color(0xAA000000), blurRadius: 28, offset: Offset(0, 12))],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: const <Widget>[
            _GlassMoreItem(icon: Icons.speed_rounded, label: '倍速'),
            _GlassMoreItem(icon: Icons.subtitles_rounded, label: '字幕'),
            _GlassMoreItem(icon: Icons.forum_rounded, label: '弹幕'),
            _GlassMoreItem(icon: Icons.tune_rounded, label: '更多设置'),
          ],
        ),
      ),
    );
  }
}

class _GlassMoreItem extends StatelessWidget {
  const _GlassMoreItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 20, color: const Color(0xFFF6EFE3)),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(color: Color(0xFFB9AE9B), fontSize: 10)),
        ],
      ),
    );
  }
}

// ── B · Liquid Expressive ──────────────────────────────────────────────────

class LiquidExpressiveChrome extends StatelessWidget {
  const LiquidExpressiveChrome({
    super.key,
    required this.title,
    required this.subtitle,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.actions,
    required this.moreOpen,
    required this.onMore,
    required this.onLock,
  });

  final String title;
  final String subtitle;
  final Duration position;
  final Duration duration;
  final double buffered;
  final List<_Action> actions;
  final bool moreOpen;
  final VoidCallback onMore;
  final VoidCallback onLock;

  static const Color _ink = Color(0xFFFDF4FA);
  static const Color _violet = Color(0xFFB48CFF);
  static const Color _mint = Color(0xFF7FE7C4);

  @override
  Widget build(BuildContext context) {
    final double p = position.inMilliseconds / duration.inMilliseconds;
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 0),
            child: Row(
              children: <Widget>[
                const Icon(Icons.arrow_back_rounded, size: 20, color: _ink),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: const TextStyle(color: _ink, fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(subtitle, style: const TextStyle(color: Color(0x99FDF4FA), fontSize: 10.5)),
                  ],
                ),
                const Spacer(),
                _LiquidPill(icon: Icons.lock_outline_rounded, onTap: onLock, tint: _mint),
                const SizedBox(width: 8),
                _LiquidPill(icon: Icons.more_horiz_rounded, onTap: onMore, tint: _violet),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0x33B48CFF), Color(0x22000000), Color(0x337FE7C4)],
              ),
              border: Border.all(color: const Color(0x33FFFFFF)),
              boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 10))],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _LiquidTimeline(p: p, buffered: buffered, position: position, duration: duration),
                const SizedBox(height: 12),
                SizedBox(
                  height: 54,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: actions.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int i) => _LiquidAction(action: actions[i]),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (moreOpen)
          Positioned(
            left: 24,
            right: 24,
            bottom: 108,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                color: const Color(0xEE1A1024),
                border: Border.all(color: const Color(0x33B48CFF)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: const <Widget>[
                  _LiquidMore(icon: Icons.speed_rounded, label: '倍速', tint: _mint),
                  _LiquidMore(icon: Icons.subtitles_rounded, label: '字幕', tint: _violet),
                  _LiquidMore(icon: Icons.forum_rounded, label: '弹幕', tint: _mint),
                  _LiquidMore(icon: Icons.tune_rounded, label: '设置', tint: _violet),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _LiquidPill extends StatelessWidget {
  const _LiquidPill({required this.icon, required this.onTap, required this.tint});

  final IconData icon;
  final VoidCallback onTap;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: LinearGradient(colors: <Color>[tint.withValues(alpha: 0.35), tint.withValues(alpha: 0.12)]),
          border: Border.all(color: tint.withValues(alpha: 0.45)),
        ),
        child: Icon(icon, size: 17, color: const Color(0xFFFDF4FA)),
      ),
    );
  }
}

class _LiquidTimeline extends StatelessWidget {
  const _LiquidTimeline({required this.p, required this.buffered, required this.position, required this.duration});

  final double p;
  final double buffered;
  final Duration position;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(_clock(position), style: const TextStyle(color: Color(0xFFFDF4FA), fontSize: 11, fontWeight: FontWeight.w600)),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) => Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                Container(height: 6, decoration: BoxDecoration(color: const Color(0x22FFFFFF), borderRadius: BorderRadius.circular(999))),
                Container(height: 6, width: c.maxWidth * buffered, decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(999))),
                Container(
                  height: 6,
                  width: c.maxWidth * p,
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(999)),
                    gradient: LinearGradient(colors: <Color>[Color(0xFF7FE7C4), Color(0xFFB48CFF)]),
                  ),
                ),
                Positioned(
                  left: math.max(0, c.maxWidth * p - 8),
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFFDF4FA),
                      boxShadow: <BoxShadow>[BoxShadow(color: const Color(0xFFB48CFF).withValues(alpha: 0.6), blurRadius: 14)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(_clock(duration), style: const TextStyle(color: Color(0x99FDF4FA), fontSize: 11)),
      ],
    );
  }
}

class _LiquidAction extends StatelessWidget {
  const _LiquidAction({required this.action});

  final _Action action;

  @override
  Widget build(BuildContext context) {
    final bool on = action.enabled;
    final Color c = on ? const Color(0xFFFDF4FA) : const Color(0x66FDF4FA);
    return Tooltip(
      message: on ? action.label : '${action.label} · ${action.reason ?? '不可用'}',
      child: Container(
        width: 66,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: on ? const Color(0x1FFFFFFF) : const Color(0x0DFFFFFF),
          border: Border.all(color: on ? const Color(0x33FFFFFF) : const Color(0x14FFFFFF)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(action.icon, size: 18, color: c),
            const SizedBox(height: 4),
            Text(action.label, style: TextStyle(color: c, fontSize: 9.5)),
          ],
        ),
      ),
    );
  }
}

class _LiquidMore extends StatelessWidget {
  const _LiquidMore({required this.icon, required this.label, required this.tint});

  final IconData icon;
  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: <Color>[tint.withValues(alpha: 0.45), tint.withValues(alpha: 0.15)]),
          ),
          child: Icon(icon, size: 18, color: const Color(0xFFFDF4FA)),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Color(0xCCFDF4FA), fontSize: 10)),
      ],
    );
  }
}

// ── C · Precision Cinema ───────────────────────────────────────────────────

class PrecisionCinemaChrome extends StatelessWidget {
  const PrecisionCinemaChrome({
    super.key,
    required this.title,
    required this.subtitle,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.actions,
    required this.moreOpen,
    required this.onMore,
    required this.onLock,
  });

  final String title;
  final String subtitle;
  final Duration position;
  final Duration duration;
  final double buffered;
  final List<_Action> actions;
  final bool moreOpen;
  final VoidCallback onMore;
  final VoidCallback onLock;

  static const Color _ink = Color(0xFFE8EDF2);
  static const Color _dim = Color(0xFF7E8A96);
  static const Color _amber = Color(0xFFE8B33C);

  @override
  Widget build(BuildContext context) {
    final double p = position.inMilliseconds / duration.inMilliseconds;
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 22),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xCC000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.chevron_left_rounded, size: 22, color: _ink),
                const SizedBox(width: 12),
                Container(width: 2, height: 26, color: _amber),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: const TextStyle(color: _ink, fontSize: 14, letterSpacing: 1.4, fontWeight: FontWeight.w500)),
                    Text(subtitle.toUpperCase(), style: const TextStyle(color: _dim, fontSize: 9, letterSpacing: 2.2)),
                  ],
                ),
                const Spacer(),
                _PrecisionGlyph(icon: Icons.lock_outline_rounded, onTap: onLock),
                const SizedBox(width: 6),
                _PrecisionGlyph(icon: Icons.more_horiz_rounded, onTap: onMore),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0x00000000), Color(0xE6000000)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _PrecisionTimeline(p: p, buffered: buffered, position: position, duration: duration),
                const SizedBox(height: 14),
                Container(
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0x1FFFFFFF)), bottom: BorderSide(color: Color(0x1FFFFFFF))),
                  ),
                  child: Row(
                    children: <Widget>[
                      for (int i = 0; i < actions.length; i++)
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              border: i == actions.length - 1
                                  ? null
                                  : const Border(right: BorderSide(color: Color(0x14FFFFFF))),
                            ),
                            child: _PrecisionAction(action: actions[i]),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (moreOpen)
          Positioned(
            right: 18,
            bottom: 96,
            child: Container(
              width: 216,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xF20A0D10),
                border: Border(top: BorderSide(color: _amber, width: 1.4)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const <Widget>[
                  _PrecisionMore(label: '倍速 1.0x'),
                  _PrecisionMore(label: '字幕 · 关闭'),
                  _PrecisionMore(label: '弹幕 · 关闭'),
                  _PrecisionMore(label: '输出 · 兼容调色'),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PrecisionGlyph extends StatelessWidget {
  const _PrecisionGlyph({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x24FFFFFF)),
          color: const Color(0x0DFFFFFF),
        ),
        child: Icon(icon, size: 16, color: const Color(0xFFE8EDF2)),
      ),
    );
  }
}

class _PrecisionTimeline extends StatelessWidget {
  const _PrecisionTimeline({required this.p, required this.buffered, required this.position, required this.duration});

  final double p;
  final double buffered;
  final Duration position;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          _clock(position),
          style: const TextStyle(color: Color(0xFFE8EDF2), fontSize: 12, letterSpacing: 1.2, fontFeatures: <FontFeature>[FontFeature.tabularFigures()]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) => Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                Container(height: 2, color: const Color(0x33FFFFFF)),
                Container(height: 2, width: c.maxWidth * buffered, color: const Color(0x55FFFFFF)),
                Container(height: 2, width: c.maxWidth * p, color: const Color(0xFFE8B33C)),
                for (int i = 1; i < 10; i++)
                  Positioned(
                    left: c.maxWidth * i / 10,
                    child: Container(width: 1, height: i % 5 == 0 ? 8 : 4, color: const Color(0x33FFFFFF)),
                  ),
                Positioned(
                  left: math.max(0, c.maxWidth * p - 1),
                  child: Container(width: 2, height: 12, color: const Color(0xFFE8B33C)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          _clock(duration),
          style: const TextStyle(color: Color(0xFF7E8A96), fontSize: 12, letterSpacing: 1.2, fontFeatures: <FontFeature>[FontFeature.tabularFigures()]),
        ),
      ],
    );
  }
}

class _PrecisionAction extends StatelessWidget {
  const _PrecisionAction({required this.action});

  final _Action action;

  @override
  Widget build(BuildContext context) {
    final bool on = action.enabled;
    final Color c = on ? const Color(0xFFE8EDF2) : const Color(0x55E8EDF2);
    return Tooltip(
      message: on ? action.label : '${action.label} · ${action.reason ?? '不可用'}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(action.icon, size: 17, color: c),
            const SizedBox(height: 5),
            Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(color: c, fontSize: 9, letterSpacing: 0.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrecisionMore extends StatelessWidget {
  const _PrecisionMore({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: <Widget>[
          Container(width: 4, height: 4, color: const Color(0xFFE8B33C)),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(color: Color(0xFFCFD8E0), fontSize: 11, letterSpacing: 0.8)),
        ],
      ),
    );
  }
}
