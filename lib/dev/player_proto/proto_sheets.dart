import 'package:flutter/widgets.dart';
import 'package:m3_catvod/dev/player_proto/proto_model.dart';
import 'package:m3_catvod/dev/player_proto/proto_tokens.dart';
import 'package:m3_catvod/dev/player_proto/proto_widgets.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 面板宿主：紧凑窗口从底部弹出，展开窗口从右侧滑入（任务书 §三.2 的面板方向）。
Future<T?> showProtoPanel<T>({
  required BuildContext context,
  required ProtoWindow window,
  required WidgetBuilder builder,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'panel',
    barrierColor: PlayerTokens.alpha(const Color(0xFF000000), 0.56),
    transitionDuration: PlayerTokens.dSheetIn,
    pageBuilder: (context, _, __) {
      final Widget panel = builder(context);
      if (window.sheetFromSide) {
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: window.sheetWidth,
            height: double.infinity,
            child: Material(
              color: PlayerTokens.titaniumDark,
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(PlayerTokens.radiusPanel)),
              clipBehavior: Clip.antiAlias,
              child: panel,
            ),
          ),
        );
      }
      return Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: window.size.width, maxHeight: window.size.height * 0.86),
          child: Material(
            color: PlayerTokens.titaniumDark,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(PlayerTokens.radiusPanel)),
            clipBehavior: Clip.antiAlias,
            child: panel,
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final CurvedAnimation curved = CurvedAnimation(
        parent: animation,
        curve: PlayerTokens.cSheet,
        reverseCurve: PlayerTokens.cExit,
      );
      final Offset begin = window.sheetFromSide ? const Offset(1, 0) : const Offset(0, 0.12);
      return SlideTransition(
        position: Tween<Offset>(begin: begin, end: Offset.zero).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
  );
}

/// 面板通用外壳：把手 + 标题 + 关闭。
class _PanelFrame extends StatelessWidget {
  const _PanelFrame({
    required this.title,
    required this.child,
    this.subtitle,
    this.onBack,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: PlayerTokens.alpha(PlayerTokens.silver, 0.28),
                  borderRadius: AppRadius.all(PlayerTokens.radiusChip),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 12),
            child: Row(
              children: <Widget>[
                if (onBack != null)
                  _RoundIcon(icon: Icons.arrow_back_rounded, onTap: onBack!, tooltip: '返回')
                else
                  const SizedBox(width: 4),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(title, style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
                      if (subtitle != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: PlayerTokens.hairline),
          Flexible(child: child),
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: PlayerTokens.cardFill,
            shape: BoxShape.circle,
            border: Border.all(color: PlayerTokens.hairline),
          ),
          child: Icon(icon, size: 22, color: PlayerTokens.textPrimary),
        ),
      ),
    );
  }
}

/// ── 设置面板（一级 / 二级） ────────────────────────────────────────────────
class ProtoSettingsPanel extends StatefulWidget {
  const ProtoSettingsPanel({super.key, required this.playback});
  final ProtoPlayback playback;

  @override
  State<ProtoSettingsPanel> createState() => _ProtoSettingsPanelState();
}

class _ProtoSettingsPanelState extends State<ProtoSettingsPanel> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    return _PanelFrame(
      title: _page == 0 ? '播放设置' : '播放速度',
      subtitle: _page == 0 ? '标记为「假」「待」的项目本阶段不提供真实能力' : '真实生效 · 立即改变播放速率',
      onBack: _page == 0 ? () => Navigator.of(context).maybePop() : () => setState(() => _page = 0),
      child: _page == 0 ? _root(context) : _speedPage(context),
    );
  }

  Widget _root(BuildContext context) {
    final ProtoPlayback p = widget.playback;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      shrinkWrap: true,
      children: <Widget>[
        _row(
          context,
          title: '播放速度',
          capability: ProtoCapability.real,
          detail: '真实生效：video_player.setPlaybackSpeed',
          value: '${p.speed}×',
          onTap: () => setState(() => _page = 1),
        ),
        _row(
          context,
          title: '画面比例',
          capability: ProtoCapability.real,
          detail: '真实生效：自适应 / 16:9 / 4:3 / 充满',
          value: p.aspectLabel,
          onTap: () {
            p.cycleAspect();
            setState(() {});
          },
        ),
        _row(
          context,
          title: '播放记忆',
          capability: ProtoCapability.real,
          detail: '真实生效：每 5 秒落库，进入时 seek 到历史位置',
          value: '开',
          onTap: null,
        ),
        _row(
          context,
          title: '播放控制锁定',
          capability: ProtoCapability.real,
          detail: '真实生效：锁定后隐藏全部控制与手势',
          value: p.locked ? '开' : '关',
          onTap: () {
            p.toggleLock();
            Navigator.of(context).maybePop();
          },
        ),
        _row(
          context,
          title: '手势控制',
          capability: ProtoCapability.uiOnly,
          detail: '设置项只存不读（UI-0 §3：gestureSeek 未被任何代码读取）',
          value: p.gestureEnabled ? '开' : '关',
          onTap: null,
        ),
        _row(
          context,
          title: '硬件解码',
          capability: ProtoCapability.uiOnly,
          detail: '设置项只存不读；插件层无解码档位 API',
          value: '开',
          onTap: null,
        ),
        _row(
          context,
          title: '自动连播',
          capability: ProtoCapability.planned,
          detail: '尚未实现：需在播放结束时接下一集（UI-2 之后）',
          value: p.autoNext ? '开' : '关',
          onTap: null,
        ),
        _row(
          context,
          title: '跳过片头 / 片尾',
          capability: ProtoCapability.planned,
          detail: '尚未实现：缺少片头片尾时间点来源',
          value: p.skipIntro ? '开' : '关',
          onTap: null,
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: PlayerTokens.cardFill,
            borderRadius: AppRadius.all(PlayerTokens.radiusCard),
            border: Border.all(color: PlayerTokens.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('底层能力边界', style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary)),
              const SizedBox(height: 6),
              Text(
                '字幕 / 音轨 / 弹幕 / 解码档位：video_player 2.10 未暴露 API，本阶段只做禁用态与说明。',
                style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _speedPage(BuildContext context) {
    const List<double> speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      shrinkWrap: true,
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: speeds.map((double s) {
            final bool current = widget.playback.speed == s;
            return GestureDetector(
              onTap: () {
                widget.playback.setSpeed(s);
                setState(() {});
              },
              child: AnimatedContainer(
                duration: PlayerTokens.dSpeed,
                curve: PlayerTokens.cEnter,
                height: 48,
                width: 92,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: current ? PlayerTokens.alpha(Theme.of(context).colorScheme.primary, 0.9) : PlayerTokens.cardFill,
                  borderRadius: AppRadius.all(PlayerTokens.radiusChip),
                  border: Border.all(color: current ? const Color(0x00000000) : PlayerTokens.hairline),
                ),
                child: Text(
                  s == 1.0 ? '1.0× 标准' : '${s}×',
                  style: AppTextStyle.subheadline.of(context, emphasized: current).copyWith(
                    color: current ? PlayerTokens.graphite : PlayerTokens.textPrimary,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        Text(
          '说明：倍速只改变播放速率，不改变音调处理策略；音轨语义不在本阶段范围。',
          style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.45),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required String title,
    required ProtoCapability capability,
    required String detail,
    required String? value,
    required VoidCallback? onTap,
  }) {
    final bool enabled = capability == ProtoCapability.real && onTap != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: enabled ? PlayerTokens.cardFill : PlayerTokens.alpha(PlayerTokens.silver, 0.04),
            borderRadius: AppRadius.all(PlayerTokens.radiusCard),
            border: Border.all(color: PlayerTokens.hairline),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          title,
                          style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(
                            color: enabled ? PlayerTokens.textPrimary : PlayerTokens.alpha(PlayerTokens.textPrimary, 0.7),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ProtoCapBadge(capability, compact: true),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(detail, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.4)),
                  ],
                ),
              ),
              if (value != null) ...<Widget>[
                const SizedBox(width: 10),
                Text(value, style: AppTextStyle.footnote.of(context).copyWith(color: PlayerTokens.textSecondary)),
              ],
              if (enabled) ...<Widget>[
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, size: 20, color: PlayerTokens.textSecondary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// ── 线路面板 ──────────────────────────────────────────────────────────────
class ProtoLinesPanel extends StatefulWidget {
  const ProtoLinesPanel({super.key, required this.playback});
  final ProtoPlayback playback;

  @override
  State<ProtoLinesPanel> createState() => _ProtoLinesPanelState();
}

class _ProtoLinesPanelState extends State<ProtoLinesPanel> {
  int? _switching;
  String? _failure;

  @override
  Widget build(BuildContext context) {
    final ProtoPlayback p = widget.playback;
    return _PanelFrame(
      title: '播放线路',
      subtitle: '${p.vod.title} · ${p.episodeName} · 共 ${p.vod.lines.length} 条',
      onBack: () => Navigator.of(context).maybePop(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        shrinkWrap: true,
        itemCount: p.vod.lines.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final ProtoLine line = p.vod.lines[i];
          final bool current = i == p.lineIndex;
          final bool switching = _switching == i;
          return GestureDetector(
            onTap: current || _switching != null
                ? null
                : () async {
                    setState(() {
                      _switching = i;
                      _failure = null;
                    });
                    await Future<void>.delayed(PlayerTokens.dLine + const Duration(milliseconds: 620));
                    if (!mounted) return;
                    // 第 5 条线路演示真实失败态：不静默切换，不伪造成功。
                    if (i == 5) {
                      setState(() {
                        _switching = null;
                        _failure = '线路 LZ线路 返回 0 条剧集（源站 403），未切换。';
                      });
                      return;
                    }
                    p.switchLine(i);
                    setState(() => _switching = null);
                    Navigator.of(context).maybePop();
                  },
            child: AnimatedContainer(
              duration: PlayerTokens.dLine,
              curve: PlayerTokens.cEnter,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: current ? PlayerTokens.alpha(PlayerTokens.silver, 0.14) : PlayerTokens.cardFill,
                borderRadius: AppRadius.all(PlayerTokens.radiusCard),
                border: Border.all(
                  color: current ? PlayerTokens.alpha(PlayerTokens.silver, 0.5) : PlayerTokens.hairline,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                line.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(
                                  color: PlayerTokens.textPrimary,
                                ),
                              ),
                            ),
                            if (current) ...<Widget>[
                              const SizedBox(width: 8),
                              _CurrentPill(),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          line.note.isEmpty ? '来源信息未知' : line.note,
                          style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary),
                        ),
                        if (_failure != null && _switching == null && i == 5) ...<Widget>[
                          const SizedBox(height: 8),
                          Text(
                            _failure!,
                            style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.capUnsupported, height: 1.4),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (switching)
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: PlayerTokens.silver))
                  else if (current)
                    const Icon(Icons.check_rounded, size: 20, color: PlayerTokens.textSecondary)
                  else
                    const Icon(Icons.chevron_right_rounded, size: 20, color: PlayerTokens.textSecondary),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CurrentPill extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: PlayerTokens.alpha(PlayerTokens.silver, 0.16),
        borderRadius: AppRadius.all(PlayerTokens.radiusChip),
      ),
      child: Text('当前', style: AppTextStyle.caption2.of(context).copyWith(color: PlayerTokens.silver)),
    );
  }
}

/// ── 剧集面板 ──────────────────────────────────────────────────────────────
class ProtoEpisodesPanel extends StatelessWidget {
  const ProtoEpisodesPanel({super.key, required this.playback});
  final ProtoPlayback playback;

  @override
  Widget build(BuildContext context) {
    final ProtoPlayback p = playback;
    final List<ProtoEpisode> episodes = p.line.episodes;
    final int columns = MediaQuery.sizeOf(context).width >= 900 ? 8 : 5;
    return _PanelFrame(
      title: '选集',
      subtitle: '${p.vod.title} · ${p.line.name} · 共 ${episodes.length} 集',
      onBack: () => Navigator.of(context).maybePop(),
      trailing: Row(
        children: <Widget>[
          Text('当前 ${p.episodeName}', style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary)),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        shrinkWrap: true,
        children: <Widget>[
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: p.vod.lines.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final bool current = i == p.lineIndex;
                return GestureDetector(
                  onTap: () {
                    if (i == p.lineIndex) return;
                    p.switchLine(i);
                    Navigator.of(context).maybePop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: current ? PlayerTokens.alpha(PlayerTokens.silver, 0.18) : PlayerTokens.cardFill,
                      borderRadius: AppRadius.all(PlayerTokens.radiusChip),
                      border: Border.all(color: current ? PlayerTokens.alpha(PlayerTokens.silver, 0.5) : PlayerTokens.hairline),
                    ),
                    child: Text(
                      p.vod.lines[i].name,
                      style: AppTextStyle.caption1.of(context).copyWith(
                        color: current ? PlayerTokens.textPrimary : PlayerTokens.textSecondary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: episodes.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 46,
            ),
            itemBuilder: (context, i) {
              final ProtoEpisode e = episodes[i];
              final bool current = i == p.episodeIndex;
              final bool watched = e.watched;
              return GestureDetector(
                onTap: () {
                  p.switchEpisode(i);
                  Navigator.of(context).maybePop();
                },
                child: AnimatedContainer(
                  duration: PlayerTokens.dEpisode,
                  curve: PlayerTokens.cEnter,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: current
                        ? PlayerTokens.alpha(Theme.of(context).colorScheme.primary, 0.9)
                        : (watched ? PlayerTokens.alpha(PlayerTokens.silver, 0.12) : PlayerTokens.cardFill),
                    borderRadius: AppRadius.all(PlayerTokens.radiusControl),
                    border: Border.all(
                      color: current
                          ? const Color(0x00000000)
                          : (watched ? PlayerTokens.alpha(PlayerTokens.silver, 0.28) : PlayerTokens.hairline),
                    ),
                  ),
                  child: Text(
                    e.name,
                    style: AppTextStyle.caption1.of(context, emphasized: current).copyWith(
                      color: current ? PlayerTokens.graphite : PlayerTokens.textPrimary,
                      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              );
            },
          ),
          if (episodes.length > 12) ...<Widget>[
            const SizedBox(height: 16),
            Text(
              '长剧集：顶部线路 chips 固定，网格可独立滚动；展开窗口改为右侧栏常驻。',
              style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

/// ── 能力边界清单面板 ──────────────────────────────────────────────────────
class ProtoBoundaryPanel extends StatelessWidget {
  const ProtoBoundaryPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return _PanelFrame(
      title: '能力边界',
      subtitle: '每一项都标注真实状态，避免"能点但没效果"',
      onBack: () => Navigator.of(context).maybePop(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        shrinkWrap: true,
        itemCount: protoBoundary.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final ProtoSettingItem item = protoBoundary[i];
          return Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: PlayerTokens.cardFill,
              borderRadius: AppRadius.all(PlayerTokens.radiusCard),
              border: Border.all(color: PlayerTokens.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        item.title,
                        style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(color: PlayerTokens.textPrimary),
                      ),
                    ),
                    ProtoCapBadge(item.capability),
                  ],
                ),
                const SizedBox(height: 5),
                Text(item.detail, style: AppTextStyle.caption1.of(context).copyWith(color: PlayerTokens.textSecondary, height: 1.4)),
              ],
            ),
          );
        },
      ),
    );
  }
}
