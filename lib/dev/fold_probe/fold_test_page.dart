import 'dart:async';

import 'package:flutter/material.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_bridge.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_hub.dart';
import 'package:m3_catvod/dev/fold_probe/fold_probe_models.dart';
import 'package:m3_catvod/dev/fold_probe/fold_test_session.dart';
import 'package:m3_catvod/ui/player/player_window.dart' show PlayerPhysicalPosture;

/// UI-2C-4 补充：折叠屏人工协同测试页（Debug / 内部测试专用）。
///
/// 只读真实系统窗口信息与真实播放器状态；人工确认与系统识别**分开记录**，
/// 系统没给折叠特征时一律显示 `foldingFeature=unavailable`。
class FoldTestPage extends StatefulWidget {
  const FoldTestPage({super.key, this.session});

  final FoldTestSession? session;

  static Route<void> route({FoldTestSession? session}) {
    return PageRouteBuilder<void>(
      opaque: false,
      barrierColor: const Color(0xCC000000),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (BuildContext _, Animation<double> _, Animation<double> _) =>
          FoldTestPage(session: session),
      transitionsBuilder: (
        BuildContext _,
        Animation<double> a,
        Animation<double> _,
        Widget child,
      ) =>
          FadeTransition(opacity: a, child: child),
    );
  }

  @override
  State<FoldTestPage> createState() => _FoldTestPageState();
}

class _FoldTestPageState extends State<FoldTestPage> {
  late final FoldTestSession _session;
  bool _ownsSession = false;
  Timer? _ticker;
  FoldSnapshot? _live;
  PlayerProbeSnapshot? _player;

  @override
  void initState() {
    super.initState();
    _session = widget.session ?? FoldTestSession();
    _ownsSession = widget.session == null;
    _session.addListener(_onSession);
    unawaited(_session.start());
    unawaited(_refresh());
    _ticker = Timer.periodic(const Duration(milliseconds: 900), (_) {
      unawaited(_refresh());
    });
  }

  Future<void> _refresh() async {
    final FoldSnapshot? sys = await FoldProbeBridge.instance.snapshot();
    final PlayerProbeSnapshot? player = FoldProbeHub.instance.read();
    if (!mounted) {
      return;
    }
    setState(() {
      _live = sys;
      _player = player;
    });
  }

  void _onSession() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _session.removeListener(_onSession);
    if (_ownsSession) {
      _session.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final FoldTestStep? step = _session.current;
    return Material(
      color: const Color(0xF2000000),
      child: SafeArea(
        child: Column(
          children: <Widget>[
            _head(),
            const Divider(height: 1, color: Color(0x22FFFFFF)),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: <Widget>[
                  _progress(),
                  const SizedBox(height: 12),
                  if (step != null) _stepCard(step),
                  if (step == null) _resultCard(),
                  const SizedBox(height: 14),
                  _section('系统检测（WindowInfoTracker · 真实值）', _systemRows()),
                  const SizedBox(height: 14),
                  _section('播放器状态（PlayerFacade · 真实值）', _playerRows()),
                  const SizedBox(height: 14),
                  if (_session.allAnomalies.isNotEmpty)
                    _section('异常（${_session.allAnomalies.length}）', <Widget>[
                      for (final String a in _session.allAnomalies)
                        _row('· ', a, warn: true),
                    ]),
                  if (_session.records.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 14),
                    _section('已完成步骤', <Widget>[
                      for (final FoldStepRecord r in _session.records)
                        _row(
                          '${r.index}. ',
                          '${r.step.title} · 人工=${r.manualPose} · 系统=${r.systemPose} · '
                              'layout=${r.playerAfter?.layout ?? '-'} · '
                              '${r.ok ? 'PASS' : 'CHECK'}',
                          warn: !r.ok,
                        ),
                    ]),
                  ],
                  if (_session.exportPath != null) ...<Widget>[
                    const SizedBox(height: 14),
                    _section('记录文件', <Widget>[
                      SelectableText(
                        _session.exportPath!,
                        style: const TextStyle(
                          color: Color(0xFF9BE39B),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                      _row('行数 ', '${_session.lineCount}'),
                    ]),
                  ],
                ],
              ),
            ),
            _footer(step),
          ],
        ),
      ),
    );
  }

  Widget _head() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: <Widget>[
          const Expanded(
            child: Text(
              '折叠屏人工协同测试 · UI-2C-4',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close, color: Colors.white70),
            tooltip: '关闭（不影响播放）',
          ),
        ],
      ),
    );
  }

  Widget _progress() {
    final int done = _session.records.length;
    final int total = FoldTestStep.values.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '进度 $done / $total',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: done / total,
                  minHeight: 5,
                  backgroundColor: const Color(0x22FFFFFF),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFFD4AF37),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stepCard(FoldTestStep step) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '第 ${step.order} 步 · ${step.title}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            step.instruction,
            style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.5),
          ),
          const SizedBox(height: 8),
          Text(
            '期望布局档位：${step.expectedLayout}'
            '（由 UI-1 定稿的窗口规则推出，系统未识别时会如实记录）',
            style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _session.busy ? null : () => unawaited(_session.confirmStep()),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                _session.busy ? '采集中…（稳定观察 2 秒）' : step.confirmLabel,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultCard() {
    final bool ok = _session.allAnomalies.isEmpty;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '四步已完成',
            style: TextStyle(
              color: ok ? const Color(0xFF9BE39B) : const Color(0xFFFFC46B),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            ok ? '未发现连续性异常。' : '共有 ${_session.allAnomalies.length} 条待核项，见下方异常列表。',
            style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            color: Color(0xFFD4AF37),
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0x0FFFFFFF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows.isEmpty
                ? <Widget>[
                    const Text(
                      '暂无数据',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ]
                : rows,
          ),
        ),
      ],
    );
  }

  List<Widget> _systemRows() {
    final FoldSnapshot? s = _live;
    if (s == null) {
      return <Widget>[
        _row('foldingFeature ', 'unavailable（通道无返回或非 Android）', warn: true),
      ];
    }
    return <Widget>[
      _row('窗口像素 ', '${s.windowPx.width.round()}×${s.windowPx.height.round()}'),
      _row(
        '窗口 dp ',
        '${s.windowDp.width.toStringAsFixed(0)}×${s.windowDp.height.toStringAsFixed(0)}'
            ' @${s.density.toStringAsFixed(2)}',
      ),
      _row('方向 ', '${s.orientation} · rotation=${s.rotationDegrees}°'),
      _row(
        '物理姿态 ',
        s.posture.label,
        warn: s.posture == PlayerPhysicalPosture.unknown,
      ),
      _row('WindowLayoutInfo ', 'foldCount=${s.features.length}'),
      if (!s.hasFeature)
        _row('foldingFeature ', 'unavailable', warn: true)
      else
        for (final FoldFeature f in s.features) ...<Widget>[
          _row('type ', '${f.kind} / ${f.type}'),
          _row('state ', f.state),
          _row('orientation ', f.orientation),
          _row('bounds ', '[${f.left},${f.top},${f.right},${f.bottom}] '
              '(${f.widthPx}×${f.heightPx}px)'),
          _row('separating ', '${f.isSeparating} · occlusion=${f.occlusionType}'),
        ],
      _row('采集时间 ', '${s.ts}'),
    ];
  }

  List<Widget> _playerRows() {
    final PlayerProbeSnapshot? p = _player;
    if (p == null) {
      return <Widget>[
        _row('舞台 ', '未 attach（可能还在解析地址或已退出播放）', warn: true),
      ];
    }
    return <Widget>[
      _row('布局档位 ', '${p.layout} · ${p.windowDp.width.round()}×'
          '${p.windowDp.height.round()}dp · ${p.orientation}'),
      _row(
        '分类依据 ',
        '${p.layoutSource} · 姿态=${p.posture}（${p.postureSource}）',
        warn: p.layoutSource == 'window-fallback',
      ),
      _row('侧栏 / 折叠特征 ', 'rail=${p.railWidth.round()}dp · foldCount=${p.foldCount}'),
      _row('窗口指纹 ', p.windowTag),
      _row('线路 / 集 ', '${p.flag} · ${p.episodeName} (${p.episodeId})'),
      _row('相位 / 播放态 ', '${p.phase} · isPlaying=${p.isPlaying}'),
      _row(
        '位置 / 时长 ',
        '${(p.positionMs / 1000).toStringAsFixed(1)}s / '
            '${(p.durationMs / 1000).toStringAsFixed(1)}s',
      ),
      _row('倍速 / 音量 ', '${p.speed}× · ${p.volume}'),
      _row('观看状态 ', p.watchState),
      _row('身份 ', 'stage=${p.stageId} facade=${p.facadeId} '
          'controller=${p.controllerId} url=${p.urlHash}'),
    ];
  }

  Widget _row(String label, String value, {bool warn = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                color: warn ? const Color(0xFFFFC46B) : Colors.white,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer(FoldTestStep? step) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              _session.finished
                  ? '测试结束：记录已落盘，可回到播放器继续观察。'
                  : '请按提示完成真实物理开合；系统检测到窗口变化会自动刷新。',
              style: const TextStyle(color: Colors.white54, fontSize: 11.5, height: 1.4),
            ),
          ),
          if (_session.finished)
            TextButton(
              onPressed: () => unawaited(_session.export()),
              child: const Text('重新导出'),
            )
          else if (_session.records.isNotEmpty)
            TextButton(
              // 允许中途落盘：真机四步未必一次做完，已确认的部分也要能取证。
              onPressed: () => unawaited(_session.export()),
              child: const Text('导出当前记录'),
            ),
          if (step != null)
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('先不测了'),
            ),
        ],
      ),
    );
  }
}
