import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// MAZHA Player Studio · A4
/// Apple TV App 播放控制（母版）× tvOS 焦点 × Material 3 Expressive
///
/// 独立入口：flutter run -t lib/dev/player_studio/a4_main.dart
/// 不修改正式播放器 lib/ui/player/**。
void main() => runApp(const A4App());

const List<String> kA4Labels = <String>[
  '刷新播放',
  '上一集',
  '下一集',
  '重新解析',
  '音轨',
  '清晰度',
  'HDR',
  '画面比例',
];

const List<int> kA4Disabled = <int>[4, 5, 6];

enum A4Seed { gold, teal, violet }

class A4App extends StatelessWidget {
  const A4App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE7CE8B),
          brightness: Brightness.dark,
        ),
      ),
      home: const A4Page(),
    );
  }
}

class A4Page extends StatefulWidget {
  const A4Page({super.key});

  @override
  State<A4Page> createState() => _A4PageState();
}

class _A4PageState extends State<A4Page> {
  A4Seed _seed = A4Seed.gold;
  double _stageWidth = 707; // 真机外屏实测 707dp
  bool _chrome = true;
  bool _more = false;
  bool _locked = false;
  bool _panelOn = false;
  bool _playing = true;
  int _focus = 0;
  final FocusNode _deckFocus = FocusNode(debugLabel: 'a4-deck');

  Color get _accent {
    switch (_seed) {
      case A4Seed.gold:
        return const Color(0xFFE7CE8B);
      case A4Seed.teal:
        return const Color(0xFF7FE7C4);
      case A4Seed.violet:
        return const Color(0xFFB48CFF);
    }
  }

  @override
  void dispose() {
    _deckFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF08080A),
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Center(
              child: SizedBox(
                width: _stageWidth,
                child: _stage(),
              ),
            ),
          ),
          if (_panelOn)
            Positioned(
              left: 12,
              top: 12,
              bottom: 12,
              width: 232,
              child: _panel(),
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
                  border: Border.all(color: const Color(0x26FFFFFF)),
                ),
                child: Icon(
                  _panelOn ? Icons.visibility_off_rounded : Icons.tune_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── 舞台：视频 + 控制层 ────────────────────────────────────────────────────
  Widget _stage() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double w = c.maxWidth;
        final double perItem = (w - 32 - 12) / 8;
        return Column(
          children: <Widget>[
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _chrome = !_chrome),
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0.05, -0.35),
                          radius: 1.0,
                          colors: <Color>[Color(0xFF4A3418), Color(0xFF07070A)],
                        ),
                      ),
                    ),
                    AnimatedSlide(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      offset: _chrome ? Offset.zero : const Offset(0, -0.14),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        opacity: _chrome ? 1 : 0,
                        child: IgnorePointer(
                          ignoring: !_chrome,
                          child: _topBar(w),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: AnimatedSlide(
                        duration: const Duration(milliseconds: 340),
                        curve: Curves.easeOutCubic,
                        offset: _chrome ? Offset.zero : const Offset(0, 0.22),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 240),
                          opacity: _chrome ? 1 : 0,
                          child: IgnorePointer(
                            ignoring: !_chrome,
                            child: _deck(w, perItem),
                          ),
                        ),
                      ),
                    ),
                    if (_locked)
                      const Center(
                        child: Icon(
                          Icons.lock_outline_rounded,
                          size: 26,
                          color: Color(0x99FFFFFF),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              color: const Color(0xFF08080A),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'stage ${w.toStringAsFixed(0)}dp · 每项 ${perItem.toStringAsFixed(1)}dp'
                ' · 图标 22dp · 标签 10dp',
                style: const TextStyle(color: Color(0xFF9A948B), fontSize: 11),
              ),
            ),
          ],
        );
      },
    );
  }

  // ── 顶部操作区（Apple TV 式：左标题、右操作，单行、克制）────────────────────
  Widget _topBar(double w) {
    final EdgeInsets pad = EdgeInsets.fromLTRB(w < 500 ? 16 : 22, 14, w < 500 ? 16 : 22, 0);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: pad,
        child: Row(
          children: <Widget>[
            _barButton(Icons.arrow_back_rounded, () {}, size: w < 500 ? 34 : 36),
            SizedBox(width: w < 500 ? 10 : 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '两京十五日',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: w < 500 ? 15 : 17,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '第12集 · 线路K+',
                    style: TextStyle(
                      color: const Color(0xFFB9B2A7),
                      fontSize: w < 500 ? 10 : 11,
                    ),
                  ),
                ],
              ),
            ),
            _barButton(Icons.lock_outline_rounded, () {
              setState(() => _locked = !_locked);
            }, active: _locked, size: w < 500 ? 34 : 36),
            const SizedBox(width: 8),
            _barButton(Icons.more_horiz_rounded, () {
              setState(() => _more = !_more);
            }, size: w < 500 ? 34 : 36),
            const SizedBox(width: 8),
            _barButton(Icons.fullscreen_rounded, () {}, size: w < 500 ? 34 : 36),
          ],
        ),
      ),
    );
  }

  Widget _barButton(
    IconData icon,
    VoidCallback onTap, {
    bool active = false,
    double size = 36,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? _accent.withValues(alpha: 0.20) : const Color(0x1FFFFFFF),
        ),
        child: Icon(
          icon,
          size: 18,
          color: active ? _accent : Colors.white,
        ),
      ),
    );
  }

  // ── 控制层：时间轴（独立一行）→ 八项辅助 → 主运输键 ────────────────────────
  Widget _deck(double w, double perItem) {
    final EdgeInsets pad = EdgeInsets.fromLTRB(w < 500 ? 16 : 22, 0, w < 500 ? 16 : 22, 12);
    return Padding(
      padding: pad,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_more) _morePanel(),
          if (_more) const SizedBox(height: 10),
          _timeline(w),
          const SizedBox(height: 14),
          _auxRow(perItem, w < 480),
          const SizedBox(height: 12),
          _transport(),
        ],
      ),
    );
  }

  // 时间轴：独立一行，左右时间 + 轨道，滑块比例 12dp（Apple TV 式小滑块、长轨道）
  Widget _timeline(double w) {
    return Row(
      children: <Widget>[
        const Text('02:11', style: TextStyle(color: Color(0xFFEDE7DC), fontSize: 11)),
        const SizedBox(width: 12),
        Expanded(
          child: SizedBox(
            height: 22,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0x40FFFFFF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: 0.62,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE7DC),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Align(
                  alignment: const Alignment(-1 + 1.24, 0),
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: _accent.withValues(alpha: 0.35),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        const Text('03:32', style: TextStyle(color: Color(0xFFB9B2A7), fontSize: 11)),
      ],
    );
  }

  // 八项辅助：Apple TV 式「无容器」图标 + 标签，等宽分布；焦点/触摸/禁用三态
  Widget _auxRow(double perItem, bool compact) {
    return Focus(
      focusNode: _deckFocus,
      autofocus: true,
      onKeyEvent: (FocusNode node, KeyEvent e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          setState(() => _focus = (_focus + 1).clamp(0, 7));
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          setState(() => _focus = (_focus - 1).clamp(0, 7));
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: SizedBox(
        height: 62,
        child: Row(
          children: List<Widget>.generate(
            8,
            (int i) => Expanded(child: _auxItem(i, compact)),
          ),
        ),
      ),
    );
  }

  Widget _auxItem(int i, bool compact) {
    final bool disabled = kA4Disabled.contains(i);
    final bool focused = _focus == i;
    return Focus(
      onFocusChange: (bool has) {
        if (has) setState(() => _focus = i);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: disabled ? null : () => setState(() => _focus = i),
        child: MouseRegion(
          cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: focused
                  ? _accent.withValues(alpha: 0.16)
                  : Colors.transparent,
              boxShadow: focused
                  ? <BoxShadow>[
                      BoxShadow(
                        color: _accent.withValues(alpha: 0.28),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                AnimatedScale(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutBack,
                  scale: focused ? 1.10 : 1.0,
                  child: Icon(
                    _iconOf(i),
                    size: 22,
                    color: disabled
                        ? const Color(0x45FFFFFF)
                        : (focused ? _accent : Colors.white),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  compact ? _shortOf(i) : kA4Labels[i],
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.1,
                    color: disabled
                        ? const Color(0x55FFFFFF)
                        : (focused ? _accent : const Color(0xFFEDE7DC)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 窄屏（<480dp）用两字标签，避免截断成「刷新播」「重新解」
  String _shortOf(int i) {
    switch (i) {
      case 0:
        return '刷新';
      case 1:
        return '上集';
      case 2:
        return '下集';
      case 3:
        return '解析';
      case 4:
        return '音轨';
      case 5:
        return '清晰';
      case 6:
        return 'HDR';
      case 7:
        return '比例';
    }
    return '';
  }

  IconData _iconOf(int i) {
    switch (i) {
      case 0:
        return Icons.refresh_rounded; // 刷新播放：整段重来
      case 1:
        return Icons.skip_previous_rounded;
      case 2:
        return Icons.skip_next_rounded;
      case 3:
        return Icons.autorenew_rounded; // 重新解析：再解析一次（与刷新区分：环形箭头带回钩）
      case 4:
        return Icons.graphic_eq_rounded;
      case 5:
        return Icons.hd_outlined;
      case 6:
        return Icons.hdr_on_outlined;
      case 7:
        return Icons.aspect_ratio_rounded;
    }
    return Icons.circle;
  }

  // 主运输键：Apple TV 式居中三键，播放键 56dp；M3 弹性按下
  Widget _transport() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _transportButton(Icons.replay_10_rounded, 34),
        const SizedBox(width: 28),
        GestureDetector(
          onTap: () => setState(() => _playing = !_playing),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutBack,
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0x26FFFFFF),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 28,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 28),
        _transportButton(Icons.forward_10_rounded, 34),
      ],
    );
  }

  Widget _transportButton(IconData icon, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0x14FFFFFF),
      ),
      child: Icon(icon, size: 20, color: Colors.white),
    );
  }

  Widget _morePanel() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xE60E0D11),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x1FFFFFFF)),
      ),
      child: const Row(
        children: <Widget>[
          Text('倍速', style: TextStyle(color: Color(0xFFB9B2A7), fontSize: 10)),
          SizedBox(width: 10),
          Text('1.0x', style: TextStyle(color: Colors.white, fontSize: 12)),
          SizedBox(width: 20),
          Text('字幕', style: TextStyle(color: Color(0xFFB9B2A7), fontSize: 10)),
          SizedBox(width: 10),
          Text('关', style: TextStyle(color: Colors.white, fontSize: 12)),
          SizedBox(width: 20),
          Text('弹幕', style: TextStyle(color: Color(0xFFB9B2A7), fontSize: 10)),
          SizedBox(width: 10),
          Text('开', style: TextStyle(color: Colors.white, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _panel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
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
              'A4 · APPLE TV × M3E',
              style: TextStyle(
                color: Color(0xFF9A948B),
                fontSize: 9.5,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            const Text('宽度（真机外屏 707dp）',
                style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5)),
            Slider(
              value: _stageWidth,
              min: 340,
              max: 720,
              activeColor: _accent,
              onChanged: (double v) => setState(() => _stageWidth = v),
            ),
            Text(
              '${_stageWidth.toStringAsFixed(0)}dp',
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
            const SizedBox(height: 10),
            const Text('动态主题色', style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5)),
            const SizedBox(height: 6),
            Row(
              children: A4Seed.values.map((A4Seed s) {
                final Color c = switch (s) {
                  A4Seed.gold => const Color(0xFFE7CE8B),
                  A4Seed.teal => const Color(0xFF7FE7C4),
                  A4Seed.violet => const Color(0xFFB48CFF),
                };
                return GestureDetector(
                  onTap: () => setState(() => _seed = s),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _seed == s ? Colors.white : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            const Text('状态', style: TextStyle(color: Color(0xFF9A948B), fontSize: 9.5)),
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
              title: const Text('更多面板', style: TextStyle(fontSize: 11)),
              value: _more,
              activeThumbColor: _accent,
              onChanged: (bool v) => setState(() => _more = v),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('锁定', style: TextStyle(fontSize: 11)),
              value: _locked,
              activeThumbColor: _accent,
              onChanged: (bool v) => setState(() => _locked = v),
            ),
            const SizedBox(height: 8),
            const Text(
              '焦点：接键盘/遥控器方向键移动，\n第 5–7 项为真实禁用（待 B3）。',
              style: TextStyle(color: Color(0xFF9A948B), fontSize: 9, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}
