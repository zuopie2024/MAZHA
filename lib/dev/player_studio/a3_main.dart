import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// MAZHA Player Studio · A3 — 品牌级八项控制按钮重设计
///
/// 隔离预览入口，不参与正式播放器：
///   flutter run -t lib/dev/player_studio/a3_main.dart
void main() => runApp(const A3App());

class A3 {
  static const bg = Color(0xFF08070A);
  static const panel = Color(0xFF0E0D11);
  static const ink = Color(0xFFF3EEE3);
  static const dim = Color(0xFFA9A190);
  static const gold = Color(0xFFE7CE8B);
  static const goldDeep = Color(0xFFC79A3E);
  static const hairline = Color(0x26FFFFFF);
  static const fast = Duration(milliseconds: 120);
  static const mid = Duration(milliseconds: 260);
}

enum StudioSystem { console, signature, liquid }

enum StudioItemState { normal, disabled, executing, pressed }

const List<String> kLabels = <String>[
  '刷新播放',
  '上一集',
  '下一集',
  '重新解析',
  '音轨',
  '清晰度',
  'HDR',
  '画面比例',
];

// 演示用：4/5/6 为待 B3 能力，7 为当前可用
const List<int> kDisabled = <int>[4, 5, 6];
const int kExecuting = 3;

class A3App extends StatelessWidget {
  const A3App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: const StudioPage(),
    );
  }
}

class StudioPage extends StatefulWidget {
  const StudioPage({super.key});

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  StudioSystem _system = StudioSystem.console;
  bool _locked = false;
  bool _showMore = false;
  bool _panelOn = true;
  int? _pressed;

  @override
  Widget build(BuildContext context) {
    // 控制面板浮在右上角，不占用播放器宽度，测量值即真实播放器宽度
    final double stageWidth = MediaQuery.sizeOf(context).width;

    return Scaffold(
      backgroundColor: A3.bg,
      body: Stack(
        children: <Widget>[
          Positioned.fill(child: _stage(stageWidth)),
          if (_panelOn)
          Positioned(
            right: 12,
            top: 12,
            bottom: 12,
            width: 244,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xF2101014),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: A3.hairline),
              ),
              child: _panel(),
            ),
          ),
          Positioned(
            right: 14,
            bottom: 14,
            child: GestureDetector(
              onTap: () => setState(() => _panelOn = !_panelOn),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xE60E0D11),
                  border: Border.all(color: A3.hairline),
                ),
                child: Icon(
                  _panelOn ? Icons.visibility_off_rounded : Icons.tune_rounded,
                  size: 18,
                  color: A3.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stage(double stageWidth) {
    return Column(
      children: <Widget>[
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.1, -0.2),
                      radius: 0.9,
                      colors: <Color>[Color(0xFF3A2A16), Color(0xFF0A0908)],
                    ),
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        left: 16,
                        top: 12,
                        right: 16,
                        child: _topBar(),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 14,
                        child: _controlDeck(stageWidth - 32),
                      ),
                      if (_locked)
                        const Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: Icon(
                              Icons.lock_outline_rounded,
                              size: 26,
                              color: Color(0x88F3EEE3),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'stage ${stageWidth.toStringAsFixed(0)}dp · 每项 '
          '${((stageWidth - 32 - 56) / 8).toStringAsFixed(1)}dp',
          style: const TextStyle(color: A3.dim, fontSize: 11),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _topBar() {
    return Row(
      children: <Widget>[
        const Icon(Icons.arrow_back_rounded, size: 20, color: A3.ink),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '两京十五日',
                style: TextStyle(color: A3.ink, fontSize: 15, height: 1.1),
              ),
              SizedBox(height: 2),
              Text(
                '第12集 · 线路K+',
                style: TextStyle(color: A3.dim, fontSize: 10),
              ),
            ],
          ),
        ),
        _round(Icons.lock_outline_rounded, active: _locked, onTap: () {
          setState(() => _locked = !_locked);
        }),
        const SizedBox(width: 8),
        _round(Icons.more_horiz_rounded, onTap: () {
          setState(() => _showMore = !_showMore);
        }),
        const SizedBox(width: 8),
        _round(Icons.fullscreen_rounded, onTap: () {}),
      ],
    );
  }

  Widget _round(IconData icon, {bool active = false, VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? A3.gold.withValues(alpha: 0.18) : const Color(0x1AFFFFFF),
          border: Border.all(color: active ? A3.gold : A3.hairline, width: 1),
        ),
        child: Icon(icon, size: 18, color: active ? A3.gold : A3.ink),
      ),
    );
  }

  Widget _controlDeck(double width) {
    final double perItem = (width - 56) / 8;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_showMore) _morePanel(),
        // 时间轴沿用 A2-T3 的语言（本轮不重做）
        Row(
          children: <Widget>[
            const Text('02:11', style: TextStyle(color: A3.ink, fontSize: 11)),
            const SizedBox(width: 10),
            Expanded(
              child: Stack(
                children: <Widget>[
                  Container(height: 3, color: const Color(0x33FFFFFF)),
                  FractionallySizedBox(
                    widthFactor: 0.62,
                    child: Container(
                      height: 3,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[A3.goldDeep, A3.gold],
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: const Alignment(-1 + 1.24, 0),
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: const BoxDecoration(
                        color: A3.gold,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Text('03:32', style: TextStyle(color: A3.dim, fontSize: 11)),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 56,
          child: Row(
            children: <Widget>[
              Expanded(child: _deck(perItem)),
              const SizedBox(width: 8),
              _orientation(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _deck(double perItem) {
    switch (_system) {
      case StudioSystem.console:
        return _ConsoleDeck(perItem: perItem, stateOf: _stateOf, onTap: _tap);
      case StudioSystem.signature:
        return _SignatureDeck(perItem: perItem, stateOf: _stateOf, onTap: _tap);
      case StudioSystem.liquid:
        return _LiquidDeck(perItem: perItem, stateOf: _stateOf, onTap: _tap);
    }
  }

  StudioItemState _stateOf(int i) {
    if (_pressed == i) return StudioItemState.pressed;
    if (kDisabled.contains(i)) return StudioItemState.disabled;
    if (i == kExecuting) return StudioItemState.executing;
    return StudioItemState.normal;
  }

  void _tap(int i) {
    if (kDisabled.contains(i)) return;
    HapticFeedback.selectionClick();
    setState(() => _pressed = _pressed == i ? null : i);
  }

  Widget _orientation() {
    return Container(
      width: 48,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: const Color(0x1AFFFFFF),
        border: Border.all(color: A3.hairline),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(Icons.stay_current_portrait_rounded, size: 17, color: A3.ink),
          SizedBox(height: 2),
          Text('竖屏', style: TextStyle(color: A3.ink, fontSize: 9)),
        ],
      ),
    );
  }

  Widget _morePanel() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xE60E0D11),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: A3.hairline),
      ),
      child: const Row(
        children: <Widget>[
          Text('倍速', style: TextStyle(color: A3.dim, fontSize: 10)),
          SizedBox(width: 10),
          Text('1.0x', style: TextStyle(color: A3.ink, fontSize: 11)),
          SizedBox(width: 18),
          Text('字幕', style: TextStyle(color: A3.dim, fontSize: 10)),
          SizedBox(width: 10),
          Text('关', style: TextStyle(color: A3.ink, fontSize: 11)),
          SizedBox(width: 18),
          Text('弹幕', style: TextStyle(color: A3.dim, fontSize: 10)),
          SizedBox(width: 10),
          Text('开', style: TextStyle(color: A3.ink, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _panel() {
    return Container(
      color: const Color(0xFF101014),
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'MAZHA STUDIO · A3',
            style: TextStyle(
              color: A3.dim,
              fontSize: 10,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 14),
          _pick('A3-1 · Flagship Console', StudioSystem.console),
          _pick('A3-2 · Signature Icons', StudioSystem.signature),
          _pick('A3-3 · Liquid Precision', StudioSystem.liquid),
          const SizedBox(height: 18),
          const Text('状态', style: TextStyle(color: A3.dim, fontSize: 10)),
          const SizedBox(height: 8),
          _toggle('更多面板', _showMore, (v) => setState(() => _showMore = v)),
          _toggle('锁定', _locked, (v) => setState(() => _locked = v)),
          const SizedBox(height: 16),
          const Text(
            '按下 / 执行中 / 禁用 已在八项中并存：\n'
            '第 1 项＝按下态，第 4 项＝执行中，\n第 5–7 项＝禁用（待 B3）',
            style: TextStyle(color: A3.dim, fontSize: 9.5, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _pick(String label, StudioSystem sys) {
    final bool on = _system == sys;
    return GestureDetector(
      onTap: () => setState(() => _system = sys),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: on ? const Color(0x33E7CE8B) : const Color(0x0FFFFFFF),
          border: Border.all(color: on ? A3.gold : A3.hairline),
        ),
        child: Text(
          label,
          style: TextStyle(color: on ? A3.ink : A3.dim, fontSize: 11.5),
        ),
      ),
    );
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(label, style: const TextStyle(color: A3.dim, fontSize: 11)),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: A3.gold,
        ),
      ],
    );
  }
}

// ───────────────────────────── A3-1 Flagship Console ─────────────────────────

class _ConsoleDeck extends StatelessWidget {
  const _ConsoleDeck({
    required this.perItem,
    required this.stateOf,
    required this.onTap,
  });

  final double perItem;
  final StudioItemState Function(int) stateOf;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x14FFFFFF), Color(0x06FFFFFF)],
        ),
        border: Border.all(color: A3.hairline),
      ),
      child: Row(
        children: List<Widget>.generate(8, (int i) {
          final StudioItemState s = stateOf(i);
          final bool on = s != StudioItemState.disabled;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(i),
              child: Semantics(
                button: true,
                enabled: on,
                label: kLabels[i],
                child: AnimatedContainer(
                  duration: A3.fast,
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: i == 7 ? Colors.transparent : A3.hairline,
                      ),
                      bottom: BorderSide(
                        width: 2,
                        color: s == StudioItemState.normal && i == 7
                            ? A3.gold
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: 34,
                        height: 34,
                        child: Center(
                          child: CustomPaint(
                            size: const Size(26, 26),
                            painter: SigIcon(
                              i: i,
                              color: on ? A3.ink : const Color(0x59F3EEE3),
                              stroke: 1.9,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        kLabels[i],
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 9.2,
                          height: 1.1,
                          letterSpacing: 0.1,
                          color: on ? A3.ink : const Color(0x66F3EEE3),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ───────────────────────────── A3-2 Signature Icons ──────────────────────────

class _SignatureDeck extends StatelessWidget {
  const _SignatureDeck({
    required this.perItem,
    required this.stateOf,
    required this.onTap,
  });

  final double perItem;
  final StudioItemState Function(int) stateOf;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List<Widget>.generate(8, (int i) {
        final StudioItemState s = stateOf(i);
        final bool on = s != StudioItemState.disabled;
        final bool pressed = s == StudioItemState.pressed;
        return Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(i),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                AnimatedScale(
                  duration: A3.fast,
                  scale: pressed ? 1.12 : 1.0,
                  child: SizedBox(
                    width: 27,
                    height: 27,
                    child: CustomPaint(
                      painter: SigIcon(
                        i: i,
                        color: on ? (pressed ? A3.gold : A3.ink) : const Color(0x4DF3EEE3),
                        stroke: pressed ? 2.3 : 1.9,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  kLabels[i],
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.1,
                    color: on ? A3.ink : const Color(0x59F3EEE3),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

// ───────────────────────────── A3-3 Liquid Precision ─────────────────────────

class _LiquidDeck extends StatelessWidget {
  const _LiquidDeck({
    required this.perItem,
    required this.stateOf,
    required this.onTap,
  });

  final double perItem;
  final StudioItemState Function(int) stateOf;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0x1FFFFFFF), Color(0x0AFFFFFF), Color(0x18FFFFFF)],
          stops: <double>[0, 0.5, 1],
        ),
        border: Border.all(color: const Color(0x40FFFFFF)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: List<Widget>.generate(8, (int i) {
          final StudioItemState s = stateOf(i);
          final bool on = s != StudioItemState.disabled;
          final bool pressed = s == StudioItemState.pressed;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(i),
              child: AnimatedContainer(
                duration: A3.fast,
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: i == 0 ? Colors.transparent : const Color(0x1AFFFFFF),
                    ),
                  ),
                  gradient: pressed
                      ? const RadialGradient(
                          colors: <Color>[Color(0x40E7CE8B), Color(0x00E7CE8B)],
                        )
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    AnimatedScale(
                      duration: A3.mid,
                      curve: Curves.easeOutBack,
                      scale: pressed ? 1.10 : 1.0,
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CustomPaint(
                          painter: SigIcon(
                            i: i,
                            color: on ? A3.ink : const Color(0x3DF3EEE3),
                            stroke: 1.8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      kLabels[i],
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.1,
                        color: on ? A3.ink : const Color(0x4DF3EEE3),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ───────────────────────────── Eight signature glyphs ────────────────────────
//
// 统一 24×24 网格：绘图区 3–21dp（留白 3dp），笔画 1.8–1.9dp，圆头圆角，
// 视觉重心落在 12dp×12dp 中心块内；八个图形共享同一「外接方 / 内接圆」构造。

class SigIcon extends CustomPainter {
  const SigIcon({required this.i, required this.color, this.stroke = 1.8});

  final int i;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width / 24.0;
    canvas.save();
    canvas.scale(k, k);
    final Paint p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Paint fill = Paint()..color = color;

    switch (i) {
      case 0: // 刷新播放：环形箭头，缺口在右上
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 7.4),
          -math.pi * 0.35,
          math.pi * 1.62,
          false,
          p,
        );
        canvas.drawPath(
          Path()
            ..moveTo(17.6, 4.6)
            ..lineTo(18.6, 8.4)
            ..lineTo(14.8, 9.2),
          p,
        );
        break;
      case 1: // 上一集：竖线 + 左向三角
        canvas.drawLine(const Offset(5.6, 6.4), const Offset(5.6, 17.6), p);
        canvas.drawPath(
          Path()
            ..moveTo(18.4, 6.6)
            ..lineTo(9.4, 12)
            ..lineTo(18.4, 17.4)
            ..close(),
          p,
        );
        break;
      case 2: // 下一集：镜像
        canvas.drawLine(const Offset(18.4, 6.4), const Offset(18.4, 17.6), p);
        canvas.drawPath(
          Path()
            ..moveTo(5.6, 6.6)
            ..lineTo(14.6, 12)
            ..lineTo(5.6, 17.4)
            ..close(),
          p,
        );
        break;
      case 3: // 重新解析：双弧 + 中心核
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 7.2),
          math.pi * 0.15,
          math.pi * 0.72,
          false,
          p,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 7.2),
          math.pi * 1.15,
          math.pi * 0.72,
          false,
          p,
        );
        canvas.drawCircle(const Offset(12, 12), 2.2, fill);
        break;
      case 4: // 音轨：四根等高距竖条
        for (int n = 0; n < 4; n++) {
          final double x = 5.4 + n * 4.4;
          final double h = n == 1 || n == 2 ? 11.0 : 7.4;
          canvas.drawLine(Offset(x, 12 - h / 2), Offset(x, 12 + h / 2), p);
        }
        break;
      case 5: // 清晰度：外框 + 两段刻度
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.6, 6.6, 20.4, 17.4),
            const Radius.circular(3),
          ),
          p,
        );
        canvas.drawLine(const Offset(7.2, 12), const Offset(11.6, 12), p);
        canvas.drawLine(const Offset(13.4, 12), const Offset(16.8, 12), p);
        break;
      case 6: // HDR：外框 + 三段递增亮度柱
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.6, 6.6, 20.4, 17.4),
            const Radius.circular(3),
          ),
          p,
        );
        canvas.drawLine(const Offset(7.4, 14.6), const Offset(7.4, 11.4), p);
        canvas.drawLine(const Offset(10.6, 14.6), const Offset(10.6, 9.8), p);
        canvas.drawLine(const Offset(13.8, 14.6), const Offset(13.8, 8.2), p);
        break;
      case 7: // 画面比例：外框 + 四角内折
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.4, 6.2, 20.6, 17.8),
            const Radius.circular(3),
          ),
          p,
        );
        canvas.drawLine(const Offset(6.2, 9.0), const Offset(9.0, 9.0), p);
        canvas.drawLine(const Offset(15.0, 15.0), const Offset(17.8, 15.0), p);
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SigIcon old) =>
      old.i != i || old.color != color || old.stroke != stroke;
}
