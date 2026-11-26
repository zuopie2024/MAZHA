import 'package:flutter/material.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';
import 'package:m3_catvod/adaptive/layout_decision.dart';

import 'simulated_viewport_host.dart';
import 'viewport_preset.dart';

/// 开发实验页：在任意模拟视口里跑 `decideLayout()`，并与真实窗口对照。
///
/// 只用于观察约束如何决定布局，**不承载任何业务页面**。
class ViewportLabPage extends StatefulWidget {
  const ViewportLabPage({super.key});

  @override
  State<ViewportLabPage> createState() => _ViewportLabPageState();
}

class _ViewportLabPageState extends State<ViewportLabPage> {
  int _presetIndex = 0;
  bool _simulate = true;
  LayoutRequirement _requirement = LayoutRequirement.listDetail;

  ViewportPreset get _preset => ViewportPreset.samples[_presetIndex];

  @override
  Widget build(BuildContext context) {
    final ViewportPreset? active = _simulate ? _preset : null;
    return Scaffold(
      backgroundColor: const Color(0xFF101114),
      appBar: AppBar(
        backgroundColor: const Color(0xFF171A1F),
        title: const Text('Viewport Lab · P0'),
      ),
      body: Column(
        children: <Widget>[
          _controls(),
          Expanded(
            child: ColoredBox(
              color: const Color(0xFF0B0C0F),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  return SimulatedViewportHost(
                    preset: active,
                    child: _LabCanvas(requirement: _requirement),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls() {
    return Container(
      color: const Color(0xFF171A1F),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Switch(
                value: _simulate,
                onChanged: (bool value) => setState(() => _simulate = value),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _simulate
                      ? '模拟：${_preset.label}'
                      : '真实窗口（preset == null，直通）',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              for (int i = 0; i < ViewportPreset.samples.length; i++)
                ChoiceChip(
                  label: Text(
                    ViewportPreset.samples[i].label,
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: _presetIndex == i,
                  onSelected: (bool selected) {
                    if (!selected) return;
                    setState(() {
                      _presetIndex = i;
                      _simulate = true;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final LayoutRequirement req in <LayoutRequirement>[
                LayoutRequirement.single,
                LayoutRequirement.listDetail,
                LayoutRequirement.threePane,
                LayoutRequirement.immersive,
              ])
                ChoiceChip(
                  label: Text(req.label, style: const TextStyle(fontSize: 11)),
                  selected: _requirement.label == req.label,
                  onSelected: (bool selected) {
                    if (!selected) return;
                    setState(() => _requirement = req);
                  },
                ),
            ],
          ),
          if (!viewportLabAllowed())
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Release 构建：模拟入口不可用（预设被忽略）',
                style: TextStyle(color: Color(0xFFFF8A80), fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}

class _LabCanvas extends StatelessWidget {
  const _LabCanvas({required this.requirement});

  final LayoutRequirement requirement;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final FoldEnvironment fold = FoldEnvironment.resolve(
      displayFeatures: mq.displayFeatures,
    );
    final LayoutDecision decision = decideLayout(
      windowSize: mq.size,
      insets: mq.padding,
      requirement: requirement,
      fold: fold,
    );

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _Report(decision: decision),
          const SizedBox(height: 8),
          Expanded(child: _PanePreview(decision: decision)),
        ],
      ),
    );
  }
}

String _rectText(Rect? rect) {
  if (rect == null) return '-';
  return '${rect.left.toStringAsFixed(1)},${rect.top.toStringAsFixed(1)},'
      '${rect.right.toStringAsFixed(1)},${rect.bottom.toStringAsFixed(1)}';
}

class _Report extends StatelessWidget {
  const _Report({required this.decision});

  final LayoutDecision decision;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF1C2027),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            decision.debugLabel,
            style: const TextStyle(
              color: Color(0xFF9EF0C0),
              fontSize: 12,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          Text(
            'fold=${decision.fold.posture.name} '
            'available=${decision.fold.available} '
            'hinge=${_rectText(decision.hingeRegion)} '
            'axis=${decision.hingeAxis?.name ?? '-'}',
            style: const TextStyle(color: Color(0xFFB9C4D0), fontSize: 11),
          ),
          for (final String reason in decision.reasons)
            Text(
              '· $reason',
              style: const TextStyle(color: Color(0xFF8C97A3), fontSize: 10),
            ),
        ],
      ),
    );
  }
}

/// 用彩色分栏演示 paneCount / gutter / 铰链避让，与任何业务页面无关。
class _PanePreview extends StatelessWidget {
  const _PanePreview({required this.decision});

  final LayoutDecision decision;

  @override
  Widget build(BuildContext context) {
    final int panes = decision.paneCount;
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < panes; i++) {
      if (i > 0) {
        final bool hingeGap = decision.hingeAvoidance &&
            decision.hingeAxis == HingeAxis.vertical;
        children.add(SizedBox(
          width: hingeGap ? decision.gutter : decision.gutter,
          child: hingeGap
              ? const ColoredBox(color: Color(0x33FFC46B))
              : const SizedBox.shrink(),
        ));
      }
      children.add(Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF23303C),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0x559EF0C0)),
          ),
          child: Center(
            child: Text(
              'pane ${i + 1}\n${decision.paneWidth.toStringAsFixed(0)}dp',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFCFE9FF), fontSize: 11),
            ),
          ),
        ),
      ));
    }
    return Row(children: children);
  }
}
