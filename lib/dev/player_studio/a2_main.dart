// MAZHA Player Studio · A2 Cinema Glass × M3 Expressive（隔离预览，不进入正式播放器）
//
// 运行：flutter run -t lib/dev/player_studio/a2_main.dart
//
// A2 在 A 的基础上只补齐三件事：
//   1. 时间轴重设计（T1 Cinematic Energy / T2 Expressive Shape / T3 Dynamic Timeline）
//   2. 八项按钮的形态与状态语言（M1 形态变化 / M2 层级 / M3 精细玻璃）
//   3. 状态语义：可用 / 按下 / 选中 / 执行中 / 完成 / 禁用（含原因）
//
// 硬约束：八项仍在原倍速区、一屏全见（不横向滚动）、进度条独立一行、
// 右侧保留方向控制、不新增第九行、倍速留在更多面板。
import 'dart:math' as math;

import 'package:flutter/material.dart';

void main() => runApp(const A2App());

// ── 主题令牌（A2 局部，正式实现时映射到 MAZHA 主题语义）──────────────────────

class A2 {
  static const Color bg = Color(0xFF0A0908);
  static const Color ink = Color(0xFFF6EFE3);
  static const Color dim = Color(0xFFB9AE9B);
  static const Color gold = Color(0xFFE4C97A);
  static const Color goldDeep = Color(0xFFC79A3E);
  static const Color glass = Color(0x1FFFFFFF);
  static const Color hairline = Color(0x24FFFFFF);
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration mid = Duration(milliseconds: 260);
}

enum TimelineStyle { t1Energy, t2Shape, t3Dynamic }

enum ButtonStyle { m1Morph, m2Hierarchy, m3Glass }

enum PlayState { playing, buffering, dragging, released, paused }

enum ActionState { ready, pressed, running, done, disabled }

class StudioSelection extends ChangeNotifier {
  TimelineStyle timeline = TimelineStyle.t3Dynamic;
  ButtonStyle buttons = ButtonStyle.m2Hierarchy;
  PlayState play = PlayState.playing;
  bool locked = false;
  bool moreOpen = false;
  double dragValue = 0.62;
  double position = 0.62;

  void setTimeline(TimelineStyle v) { timeline = v; notifyListeners(); }
  void setButtons(ButtonStyle v) { buttons = v; notifyListeners(); }
  void setPlay(PlayState v) { play = v; notifyListeners(); }
  void toggleLock() { locked = !locked; notifyListeners(); }
  void toggleMore() { moreOpen = !moreOpen; notifyListeners(); }
  void onDrag(double v) { dragValue = v.clamp(0, 1); play = PlayState.dragging; notifyListeners(); }
  void onRelease() { position = dragValue; play = PlayState.released; notifyListeners(); }
}

class A2App extends StatefulWidget {
  const A2App({super.key});

  @override
  State<A2App> createState() => _A2AppState();
}

class _A2AppState extends State<A2App> {
  final StudioSelection sel = StudioSelection();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, brightness: Brightness.dark, scaffoldBackgroundColor: A2.bg),
      home: Scaffold(
        backgroundColor: A2.bg,
        body: SafeArea(
          child: AnimatedBuilder(
            animation: sel,
            builder: (BuildContext context, _) => Row(
              children: <Widget>[
                Expanded(child: Center(child: _Stage(sel: sel))),
                _Panel(sel: sel),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.sel});

  final StudioSelection sel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 176,
      color: const Color(0xFF14120F),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const _Cap('时间轴'),
            _B('T1 · Cinematic Energy', sel.timeline == TimelineStyle.t1Energy, () => sel.setTimeline(TimelineStyle.t1Energy)),
            _B('T2 · Expressive Shape', sel.timeline == TimelineStyle.t2Shape, () => sel.setTimeline(TimelineStyle.t2Shape)),
            _B('T3 · Dynamic Timeline', sel.timeline == TimelineStyle.t3Dynamic, () => sel.setTimeline(TimelineStyle.t3Dynamic)),
            const SizedBox(height: 14),
            const _Cap('八项按钮'),
            _B('M1 · 形态变化', sel.buttons == ButtonStyle.m1Morph, () => sel.setButtons(ButtonStyle.m1Morph)),
            _B('M2 · 层级', sel.buttons == ButtonStyle.m2Hierarchy, () => sel.setButtons(ButtonStyle.m2Hierarchy)),
            _B('M3 · 精细玻璃', sel.buttons == ButtonStyle.m3Glass, () => sel.setButtons(ButtonStyle.m3Glass)),
            const SizedBox(height: 14),
            const _Cap('播放状态'),
            _B('正常播放', sel.play == PlayState.playing, () => sel.setPlay(PlayState.playing)),
            _B('缓冲中', sel.play == PlayState.buffering, () => sel.setPlay(PlayState.buffering)),
            _B('手指拖动', sel.play == PlayState.dragging, () => sel.onDrag(0.78)),
            _B('松手后', sel.play == PlayState.released, () => sel.onRelease()),
            _B('暂停', sel.play == PlayState.paused, () => sel.setPlay(PlayState.paused)),
            const SizedBox(height: 10),
            _B(sel.locked ? '解锁' : '锁定', sel.locked, sel.toggleLock),
            _B('更多面板', sel.moreOpen, sel.toggleMore),
          ],
        ),
      ),
    );
  }
}

class _Cap extends StatelessWidget {
  const _Cap(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 2),
        child: Text(text, style: const TextStyle(color: Color(0xFF8C8375), fontSize: 10, letterSpacing: 1.6)),
      );
}

class _B extends StatelessWidget {
  const _B(this.label, this.on, this.tap);

  final String label;
  final bool on;
  final VoidCallback tap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: on ? const Color(0x33E4C97A) : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: on ? const Color(0x66E4C97A) : const Color(0x1AFFFFFF)),
            ),
            child: Text(label, style: TextStyle(color: on ? A2.ink : const Color(0xFF9A9184), fontSize: 11)),
          ),
        ),
      );
}

// ── 舞台 ───────────────────────────────────────────────────────────────────

class _Stage extends StatelessWidget {
  const _Stage({required this.sel});

  final StudioSelection sel;

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.height * 0.84;
    return SizedBox(
      width: w,
      height: w * 9 / 16,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const _Still(),
          if (!sel.locked && !sel.moreOpen)
            _Chrome(sel: sel)
          else if (sel.moreOpen)
            _Chrome(sel: sel),
          if (sel.locked)
            Positioned(
              right: 16,
              bottom: 16,
              child: _LockPill(onTap: sel.toggleLock),
            ),
        ],
      ),
    );
  }
}

class _Still extends StatelessWidget {
  const _Still();

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFF2A1206), Color(0xFF180B05), Color(0xFF080504)],
              ),
            ),
          ),
          CustomPaint(painter: _StillPainter()),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(colors: <Color>[Color(0x00000000), Color(0xBB000000)], stops: <double>[0.42, 1]),
            ),
          ),
        ],
      );
}

class _StillPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final math.Random r = math.Random(21);
    final Paint glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 54);
    for (int i = 0; i < 4; i++) {
      glow.color = const Color(0xFFE8894A).withValues(alpha: 0.30);
      canvas.drawCircle(Offset(size.width * (0.25 + r.nextDouble() * 0.5), size.height * (0.35 + r.nextDouble() * 0.45)), size.shortestSide * (0.14 + r.nextDouble() * 0.16), glow);
    }
    final Paint grain = Paint()..color = const Color(0x14FFFFFF);
    for (int i = 0; i < 800; i++) {
      canvas.drawCircle(Offset(r.nextDouble() * size.width, r.nextDouble() * size.height), 0.6, grain);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LockPill extends StatelessWidget {
  const _LockPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0x66000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: A2.hairline),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.lock_rounded, size: 15, color: Color(0xCCF6EFE3)),
              SizedBox(width: 8),
              Text('已锁定 · 点击解锁', style: TextStyle(color: Color(0xCCF6EFE3), fontSize: 11, letterSpacing: 0.4)),
            ],
          ),
        ),
      );
}

class _Chrome extends StatelessWidget {
  const _Chrome({required this.sel});

  final StudioSelection sel;

  @override
  Widget build(BuildContext context) {
    final double p = sel.play == PlayState.dragging ? sel.dragValue : sel.position;
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 13, 14, 26),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xB3000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.arrow_back_rounded, size: 19, color: A2.ink),
                const SizedBox(width: 12),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('两京十五日', style: TextStyle(color: A2.ink, fontSize: 15, letterSpacing: 0.4)),
                    SizedBox(height: 2),
                    Text('第12集 · 线路K+', style: TextStyle(color: A2.dim, fontSize: 10.5, letterSpacing: 1.1)),
                  ],
                ),
                const Spacer(),
                _Round(icon: Icons.lock_outline_rounded, onTap: sel.toggleLock),
                const SizedBox(width: 8),
                _Round(icon: Icons.more_horiz_rounded, onTap: sel.toggleMore),
                const SizedBox(width: 8),
                _Round(icon: Icons.fullscreen_rounded, onTap: () {}),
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
                colors: <Color>[Color(0x00000000), Color(0xD9000000)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                switch (sel.timeline) {
                  TimelineStyle.t1Energy => _T1Energy(value: p, play: sel.play, onDrag: sel.onDrag, onRelease: sel.onRelease),
                  TimelineStyle.t2Shape => _T2Shape(value: p, play: sel.play, onDrag: sel.onDrag, onRelease: sel.onRelease),
                  TimelineStyle.t3Dynamic => _T3Dynamic(value: p, play: sel.play, onDrag: sel.onDrag, onRelease: sel.onRelease),
                },
                const SizedBox(height: 14),
                _Actions(sel: sel),
              ],
            ),
          ),
        ),
        if (sel.moreOpen)
          Positioned(
            right: 18,
            bottom: 96,
            child: Container(
              width: 250,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xE815120E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: A2.hairline),
                boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x99000000), blurRadius: 26, offset: Offset(0, 12))],
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _MoreRow(label: '倍速', value: '1.0x'),
                  _MoreRow(label: '字幕', value: '关闭'),
                  _MoreRow(label: '线路', value: '线路K+'),
                  _MoreRow(label: '更多设置', value: ''),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: <Widget>[
            Text(label, style: const TextStyle(color: A2.ink, fontSize: 12)),
            const Spacer(),
            Text(value, style: const TextStyle(color: A2.dim, fontSize: 11)),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, size: 14, color: A2.dim),
          ],
        ),
      );
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: A2.glass, shape: BoxShape.circle, border: Border.all(color: A2.hairline)),
          child: Icon(icon, size: 17, color: A2.ink),
        ),
      );
}

// ── 时间轴 T1：Cinematic Energy ────────────────────────────────────────────
// 已播放段用「能量」表达：一条窄轨上叠加沿进度渐亮的暖金，越接近播放头越亮；
// 播放头是一枚小核，静止时不呼吸、不炫光。
class _T1Energy extends StatelessWidget {
  const _T1Energy({required this.value, required this.play, required this.onDrag, required this.onRelease});

  final double value;
  final PlayState play;
  final ValueChanged<double> onDrag;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) {
    final bool dragging = play == PlayState.dragging;
    return _DragSurface(
      value: value,
      onDrag: onDrag,
      onRelease: onRelease,
      builder: (double v) => Row(
        children: <Widget>[
          Text(_t(v), style: const TextStyle(color: A2.ink, fontSize: 11, letterSpacing: 0.7)),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) => SizedBox(
                height: 20,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: <Widget>[
                    Container(height: 2, decoration: BoxDecoration(color: const Color(0x29FFFFFF), borderRadius: BorderRadius.circular(2))),
                    Container(
                      height: 2,
                      width: c.maxWidth * 0.78,
                      decoration: BoxDecoration(color: const Color(0x3DFFFFFF), borderRadius: BorderRadius.circular(2)),
                    ),
                    // 能量段：主色压底 + 靠近播放头的亮化
                    Container(
                      height: 2.6,
                      width: c.maxWidth * v,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        gradient: LinearGradient(
                          colors: <Color>[A2.goldDeep.withValues(alpha: 0.55), A2.gold, const Color(0xFFFFEDBF)],
                          stops: const <double>[0, 0.82, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: math.max(0, c.maxWidth * v - 4),
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFFFF4D6),
                          boxShadow: <BoxShadow>[BoxShadow(color: A2.gold.withValues(alpha: dragging ? 0.75 : 0.35), blurRadius: dragging ? 16 : 9, spreadRadius: dragging ? 2 : 0)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Text('03:32', style: TextStyle(color: A2.dim, fontSize: 11, letterSpacing: 0.7)),
        ],
      ),
    );
  }
}

// ── 时间轴 T2：Expressive Shape ────────────────────────────────────────────
// 轨道本身有形状：静止是 3dp 胶囊；拖动时轨道变高、滑块由圆核拉成「药丸」，
// 松手回弹。滑块不放大到遮挡画面。
class _T2Shape extends StatefulWidget {
  const _T2Shape({required this.value, required this.play, required this.onDrag, required this.onRelease});

  final double value;
  final PlayState play;
  final ValueChanged<double> onDrag;
  final VoidCallback onRelease;

  @override
  State<_T2Shape> createState() => _T2ShapeState();
}

class _T2ShapeState extends State<_T2Shape> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bool dragging = widget.play == PlayState.dragging || _hover;
    return _DragSurface(
      value: widget.value,
      onDrag: widget.onDrag,
      onRelease: widget.onRelease,
      onHover: (bool v) => setState(() => _hover = v),
      builder: (double v) => Row(
        children: <Widget>[
          Text(_t(v), style: const TextStyle(color: A2.ink, fontSize: 11, letterSpacing: 0.7)),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) => SizedBox(
                height: 24,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: <Widget>[
                    AnimatedContainer(
                      duration: A2.mid,
                      height: dragging ? 8 : 3,
                      decoration: BoxDecoration(color: const Color(0x26FFFFFF), borderRadius: BorderRadius.circular(99)),
                    ),
                    AnimatedContainer(
                      duration: A2.mid,
                      height: dragging ? 8 : 3,
                      width: c.maxWidth * v,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: const LinearGradient(colors: <Color>[Color(0xFFC79A3E), Color(0xFFE4C97A)]),
                      ),
                    ),
                    Positioned(
                      left: math.max(0, c.maxWidth * v - (dragging ? 9 : 4)),
                      child: AnimatedContainer(
                        duration: A2.mid,
                        curve: Curves.easeOutBack,
                        width: dragging ? 18 : 8,
                        height: dragging ? 18 : 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: const Color(0xFFFFF6DC),
                          boxShadow: <BoxShadow>[BoxShadow(color: A2.gold.withValues(alpha: 0.4), blurRadius: dragging ? 18 : 8)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Text('03:32', style: TextStyle(color: A2.dim, fontSize: 11, letterSpacing: 0.7)),
        ],
      ),
    );
  }
}

// ── 时间轴 T3：Dynamic Timeline ────────────────────────────────────────────
// 三层语义：已播放（暖金）/ 缓冲（低对比白）/ 未播放（灰）；拖动时上方浮出
// 精确时间气泡；15% 一个淡刻度，不做复杂尺规。
class _T3Dynamic extends StatelessWidget {
  const _T3Dynamic({required this.value, required this.play, required this.onDrag, required this.onRelease});

  final double value;
  final PlayState play;
  final ValueChanged<double> onDrag;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) {
    final bool dragging = play == PlayState.dragging;
    final bool buffering = play == PlayState.buffering;
    return _DragSurface(
      value: value,
      onDrag: onDrag,
      onRelease: onRelease,
      builder: (double v) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 26,
            child: Row(
              children: <Widget>[
                Text(_t(v), style: TextStyle(color: dragging ? A2.gold : A2.ink, fontSize: 11, letterSpacing: 0.8)),
                const SizedBox(width: 10),
                if (buffering)
                  const Text('缓冲 72%', style: TextStyle(color: A2.dim, fontSize: 9.5, letterSpacing: 0.8)),
                const Spacer(),
                if (dragging)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xE6E4C97A), borderRadius: BorderRadius.circular(6)),
                    child: Text(_t(v), style: const TextStyle(color: Color(0xFF1A1409), fontSize: 10, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) => SizedBox(
              height: 18,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  Container(height: 3, decoration: BoxDecoration(color: const Color(0x22FFFFFF), borderRadius: BorderRadius.circular(3))),
                  Container(height: 3, width: c.maxWidth * 0.78, decoration: BoxDecoration(color: const Color(0x47FFFFFF), borderRadius: BorderRadius.circular(3))),
                  Container(
                    height: dragging ? 5 : 3,
                    width: c.maxWidth * v,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      gradient: const LinearGradient(colors: <Color>[Color(0xFFB98A34), Color(0xFFE4C97A), Color(0xFFFFE9B0)]),
                    ),
                  ),
                  for (int i = 1; i < 7; i++)
                    Positioned(
                      left: c.maxWidth * i / 7,
                      child: Container(width: 1, height: 5, color: const Color(0x22FFFFFF)),
                    ),
                  Positioned(
                    left: math.max(0, c.maxWidth * v - (dragging ? 7 : 4.5)),
                    child: AnimatedContainer(
                      duration: A2.fast,
                      width: dragging ? 14 : 9,
                      height: dragging ? 14 : 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFFFF6DC),
                        border: Border.all(color: A2.gold.withValues(alpha: 0.9), width: dragging ? 2 : 1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 真正的拖动交互：按下即进入 dragging，松手触发 released。
class _DragSurface extends StatelessWidget {
  const _DragSurface({
    required this.value,
    required this.onDrag,
    required this.onRelease,
    required this.builder,
    this.onHover,
  });

  final double value;
  final ValueChanged<double> onDrag;
  final VoidCallback onRelease;
  final ValueChanged<bool>? onHover;
  final Widget Function(double value) builder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        void update(Offset local) {
          final double total = c.maxWidth - 76; // 左右时间文字占位
          onDrag(((local.dx - 38) / total).clamp(0, 1));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails d) => update(d.localPosition),
          onTapUp: (_) => onRelease(),
          onHorizontalDragStart: (DragStartDetails d) => update(d.localPosition),
          onHorizontalDragUpdate: (DragUpdateDetails d) => update(d.localPosition),
          onHorizontalDragEnd: (_) => onRelease(),
          child: MouseRegion(
            onEnter: (_) => onHover?.call(true),
            onExit: (_) => onHover?.call(false),
            child: SizedBox(height: 44, child: Center(child: builder(value))),
          ),
        );
      },
    );
  }
}

String _t(double v) {
  const int total = 212; // 03:32
  final int s = (total * v).round();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

// ── 八项按钮 ───────────────────────────────────────────────────────────────

class _Actions extends StatelessWidget {
  const _Actions({required this.sel});

  final StudioSelection sel;

  static const List<(String, IconData)> items = <(String, IconData)>[
    ('刷新播放', Icons.refresh_rounded),
    ('上一集', Icons.skip_previous_rounded),
    ('下一集', Icons.skip_next_rounded),
    ('重新解析', Icons.auto_fix_high_rounded),
    ('音轨', Icons.graphic_eq_rounded),
    ('清晰度', Icons.hd_rounded),
    ('HDR', Icons.hdr_on_rounded),
    ('画面比例', Icons.aspect_ratio_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < items.length; i++)
            Expanded(
              child: switch (sel.buttons) {
                ButtonStyle.m1Morph => _M1(label: items[i].$1, icon: items[i].$2, index: i),
                ButtonStyle.m2Hierarchy => _M2(label: items[i].$1, icon: items[i].$2, index: i),
                ButtonStyle.m3Glass => _M3(label: items[i].$1, icon: items[i].$2, index: i),
              },
            ),
          SizedBox(
            width: 40,
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: A2.glass, shape: BoxShape.circle, border: Border.all(color: A2.hairline)),
                child: const Icon(Icons.screen_rotation_alt_rounded, size: 15, color: A2.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// M1：形态变化 —— 按下时容器由圆角矩形变成圆、图标轻微上移，禁用时只剩描边。
class _M1 extends StatefulWidget {
  const _M1({required this.label, required this.icon, required this.index});

  final String label;
  final IconData icon;
  final int index;

  @override
  State<_M1> createState() => _M1State();
}

class _M1State extends State<_M1> {
  bool _down = false;
  bool get _disabled => widget.index == 4 || widget.index == 5 || widget.index == 6;

  @override
  Widget build(BuildContext context) {
    final Color c = _disabled ? A2.ink.withValues(alpha: 0.34) : A2.ink;
    return GestureDetector(
      onTapDown: _disabled ? null : (_) => setState(() => _down = true),
      onTapCancel: _disabled ? null : () => setState(() => _down = false),
      onTapUp: _disabled ? null : (_) => setState(() => _down = false),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AnimatedContainer(
            duration: A2.fast,
            curve: Curves.easeOutBack,
            width: _down ? 30 : 26,
            height: _down ? 30 : 26,
            decoration: BoxDecoration(
              shape: _down ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: _down ? null : BorderRadius.circular(9),
              color: _disabled ? Colors.transparent : (_down ? const Color(0x33E4C97A) : A2.glass),
              border: Border.all(color: _disabled ? const Color(0x1FFFFFFF) : A2.hairline),
            ),
            child: Icon(widget.icon, size: 15, color: c),
          ),
          const SizedBox(height: 5),
          Text(widget.label, maxLines: 1, style: TextStyle(color: c, fontSize: 9, letterSpacing: 0.2)),
        ],
      ),
    );
  }
}

/// M2：层级 —— 主操作（刷新/上下集/重解析）图标更大、无容器；配置操作（音轨/清晰度/HDR/比例）
/// 用小字 + 更细的图标，形成「播放控制」与「画面设置」两簇但同一行、同一节奏。
class _M2 extends StatelessWidget {
  const _M2({required this.label, required this.icon, required this.index});

  final String label;
  final IconData icon;
  final int index;

  @override
  Widget build(BuildContext context) {
    final bool primary = index < 4;
    final bool disabled = index == 4 || index == 5 || index == 6;
    final Color c = disabled ? A2.ink.withValues(alpha: 0.32) : (primary ? A2.ink : A2.dim);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (primary && !disabled)
          Container(
            width: 30,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: index == 3 ? const Color(0x26E4C97A) : Colors.transparent),
            child: Icon(icon, size: 18, color: c),
          )
        else
          Icon(icon, size: 15, color: c),
        const SizedBox(height: 4),
        Text(label, maxLines: 1, style: TextStyle(color: c, fontSize: primary ? 9.5 : 8.5, letterSpacing: 0.3, fontWeight: primary ? FontWeight.w500 : FontWeight.w400)),
      ],
    );
  }
}

/// M3：精细玻璃 —— 每项都是极薄玻璃圆片，按下时玻璃「压实」（描边收紧、内填充加深），
/// 完成态出现一次 180ms 的暖金细线扫过。
class _M3 extends StatefulWidget {
  const _M3({required this.label, required this.icon, required this.index});

  final String label;
  final IconData icon;
  final int index;

  @override
  State<_M3> createState() => _M3State();
}

class _M3State extends State<_M3> {
  bool _down = false;
  bool get _disabled => widget.index == 4 || widget.index == 5 || widget.index == 6;

  @override
  Widget build(BuildContext context) {
    final Color c = _disabled ? A2.ink.withValues(alpha: 0.3) : A2.ink;
    return GestureDetector(
      onTapDown: _disabled ? null : (_) => setState(() => _down = true),
      onTapUp: _disabled ? null : (_) => setState(() => _down = false),
      onTapCancel: _disabled ? null : () => setState(() => _down = false),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AnimatedContainer(
            duration: A2.fast,
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _disabled ? const Color(0x08FFFFFF) : (_down ? const Color(0x2EFFFFFF) : A2.glass),
              border: Border.all(color: _disabled ? const Color(0x12FFFFFF) : (_down ? const Color(0x55FFFFFF) : A2.hairline)),
              boxShadow: _down ? const <BoxShadow>[BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2))] : null,
            ),
            child: Icon(widget.icon, size: 15, color: c),
          ),
          const SizedBox(height: 5),
          Text(widget.label, maxLines: 1, style: TextStyle(color: c, fontSize: 9, letterSpacing: 0.25)),
        ],
      ),
    );
  }
}
