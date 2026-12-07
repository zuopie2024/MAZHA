import 'dart:async';
import 'dart:convert';

import 'package:m3_catvod/diag/diag_export.dart';
import 'package:m3_catvod/diag/diag_records.dart';
import 'package:m3_catvod/diag/diag_settings.dart';
import 'package:m3_catvod/diag/playback_diag.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';

/// SOURCE-P2-08B2-2：播放诊断管理页（开关 / 最近记录 / 导出 / 清空）。
///
/// 刻意保持「设置页」的克制：没有图表、没有筛选、没有统计面板，
/// 只把白名单里的事实按时间倒序列出来，方便用户自查一次播放走到了哪一步。
class DiagView extends StatefulWidget {
  const DiagView({super.key, this.diag});

  /// 测试可注入的实例；生产用 [PlaybackDiag.instance]。
  final PlaybackDiag? diag;

  @override
  State<DiagView> createState() => _DiagViewState();
}

class _DiagViewState extends State<DiagView> {
  PlaybackDiag get _diag => widget.diag ?? PlaybackDiag.instance;

  bool _enabled = true;
  bool _loading = true;
  bool _busy = false;
  List<DiagEntry> _entries = const <DiagEntry>[];

  @override
  void initState() {
    super.initState();
    _enabled = _diag.enabled;
    unawaited(_reload());
  }

  Future<void> _reload() async {
    List<String> lines = const <String>[];
    try {
      lines = await _diag.store.readRecords();
    } catch (_) {
      lines = const <String>[];
    }
    List<DiagEntry> entries = parseDiagRecords(lines, limit: 200);
    if (entries.isEmpty) {
      // 文件还没落盘（刚开的会话）时退回内存副本，顺序同样是新 → 旧。
      final List<String> mem = _diag.recent
          .map((Map<String, Object?> e) => jsonEncode(e))
          .toList(growable: false)
          .reversed
          .toList(growable: false);
      entries = parseDiagRecords(mem, limit: 200);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _entries = entries;
      _loading = false;
      _enabled = _diag.enabled;
    });
  }

  Future<void> _toggle(bool value) async {
    await DiagSettings.setEnabled(value, diag: _diag);
    if (!mounted) {
      return;
    }
    setState(() => _enabled = value);
    if (value) {
      await _reload();
    }
    if (!mounted) {
      return;
    }
    _toast(value ? '诊断已开启' : '诊断已关闭，不再写入新记录');
  }

  Future<void> _export() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final DiagExportResult result = await DiagExport.export(diag: _diag);
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    _toast(result.ok ? '已导出 ${result.count} 条，请在系统面板中选择保存位置' : (result.error ?? '导出失败'));
  }

  Future<void> _clear() async {
    if (_busy) {
      return;
    }
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('清空诊断记录'),
        content: const Text('将删除本机全部播放诊断记录，不影响观看历史、账号与站源配置。'),
        actions: <Widget>[
          ExpressiveButton(onPressed: () => Navigator.of(ctx).pop(false), variant: ExpressiveButtonVariant.text, size: ExpressiveButtonSize.small, label: '取消'),
          ExpressiveButton(onPressed: () => Navigator.of(ctx).pop(true), variant: ExpressiveButtonVariant.filled, size: ExpressiveButtonSize.small, label: '清空'),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    setState(() => _busy = true);
    await _diag.store.clear();
    _diag.clearMemory();
    if (!mounted) {
      return;
    }
    setState(() {
      _entries = const <DiagEntry>[];
      _busy = false;
    });
    _toast('已清空诊断记录');
  }

  void _toast(String text) {
    ExpressiveFeedback.info(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _header(context),
            Expanded(
              child: _loading
                  ? const Center(child: ExpressiveLoadingIndicator(size: 36))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                      children: <Widget>[
                        _switchCard(context),
                        const SizedBox(height: 12),
                        _actionRow(context),
                        const SizedBox(height: 16),
                        if (_entries.isEmpty)
                          _emptyState(context)
                        else
                          ..._entries.map((DiagEntry e) => _entryCard(context, e)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: <Widget>[
          GlassIconButton(
            glyph: AppGlyphs.arrowBack,
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Text('播放诊断', style: AppTextStyle.headline.of(context, emphasized: true)),
        ],
      ),
    );
  }

  Widget _switchCard(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.all(18),
      child: SwitchListTile(
        value: _enabled,
        onChanged: _busy ? null : (bool v) => unawaited(_toggle(v)),
        title: const Text('记录播放诊断'),
        subtitle: const Text('关闭后不再写入新记录（含代理事件），已有记录保留'),
      ),
    );
  }

  Widget _actionRow(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => unawaited(_export()),
            icon: const GlyphIcon(AppGlyphs.export, size: 18),
            label: const Text('导出 JSONL'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => unawaited(_clear()),
            icon: const GlyphIcon(AppGlyphs.remove, size: 18),
            label: const Text('清空记录'),
          ),
        ),
      ],
    );
  }

  Widget _emptyState(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: <Widget>[
          GlyphIcon(
            AppGlyphs.info,
            size: 28,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            _enabled ? '还没有诊断记录' : '诊断已关闭',
            style: AppTextStyle.title3.of(context),
          ),
          const SizedBox(height: 6),
          Text(
            _enabled ? '播放一部影片后，这里会出现本次会话的事件' : '打开上面的开关后会重新开始记录',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _entryCard(BuildContext context, DiagEntry e) {
    final ColorScheme colorScheme = context.colorScheme;
    final String detail = e.detailLine;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: SurfaceLevel.card.colorOf(colorScheme),
        borderRadius: AppRadius.all(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    e.evtLabel,
                    style: AppTextStyle.headline.of(context, emphasized: true),
                  ),
                  const SizedBox(width: 8),
                  _pill(context, e.outcomeLine, _outcomeColor(colorScheme, e.outcome)),
                  const Spacer(),
                  Text(
                    _stamp(e.ts),
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                <String>[
                  if (e.sourceLabel.isNotEmpty) e.sourceLabel,
                  if (e.unassociated) '未关联会话' else 'sid ${e.shortSid}',
                  if (e.stageLabelText.isNotEmpty) e.stageLabelText,
                ].join(' · '),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
              if (detail.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(detail, style: AppTextStyle.caption1.of(context)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.all(8),
      ),
      child: Text(
        text,
        style: AppTextStyle.caption1.of(context).copyWith(color: color),
      ),
    );
  }

  Color _outcomeColor(ColorScheme scheme, String outcome) {
    switch (outcome) {
      case 'success':
        return scheme.primary;
      case 'failed':
        return scheme.error;
      case 'not_applicable':
      case 'not_tested':
      case 'unobserved':
      default:
        return scheme.onSurfaceVariant;
    }
  }

  String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }
}
