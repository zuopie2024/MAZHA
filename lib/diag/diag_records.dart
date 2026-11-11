import 'dart:convert';

import 'diag_event.dart';

/// SOURCE-P2-08B2-2：设置页「最近记录」用的只读视图模型。
///
/// 数据来源只有两个：`DiagFileStore.readRecords()` 读出的 JSONL 行，
/// 以及 [PlaybackDiag.recent] 的内存副本。两者都先过
/// [sanitizeStoredRecord]，所以这里看到的字段集合恒等于白名单。
class DiagEntry {
  DiagEntry({
    required this.ts,
    required this.evt,
    required this.stage,
    required this.outcome,
    required this.sid,
    required this.ep,
    required this.site,
    required this.flag,
    required this.payload,
  });

  final DateTime ts;
  final String evt;
  final String stage;
  final String outcome;
  final String sid;
  final int ep;
  final String site;
  final String flag;
  final Map<String, Object?> payload;

  /// 代理事件在 ±3 s 窗口内没有命中会话时 sid 为 `-`，页面需明确标注「未关联」。
  bool get unassociated => sid.isEmpty || sid == '-';

  /// 展示用短 sid（前 8 位；`-` 原样）。
  String get shortSid => unassociated ? '—' : sid;

  String get evtLabel => diagEventLabel(evt);

  String get stageLabelText => diagStageLabel(stage);

  String get outcomeLabelText => diagOutcomeLabel(outcome);

  /// 站源/影视一栏：`视界 · FF有广`，缺项时退化为单侧或空串。
  String get sourceLabel {
    if (site.isEmpty) {
      return flag;
    }
    if (flag.isEmpty) {
      return site;
    }
    return '$site · $flag';
  }

  /// 一行业务摘要：资源、码率层级、体积、错误类别等，全部来自白名单字段。
  String get detailLine {
    final List<String> parts = <String>[];
    void add(String key, String label) {
      final Object? v = payload[key];
      if (v == null) {
        return;
      }
      parts.add('$label=$v');
    }

    add('host_domain', '主机');
    add('kind', '类型');
    add('by', '判据');
    add('status', '状态');
    add('bytes', '字节');
    add('segments', '分片');
    add('variant_count', '码率');
    add('ct_class', '容器');
    add('dur_ms', '时长');
    add('err_cls', '错误');
    add('err_code', '代码');
    add('reason', '原因');
    return parts.join(' · ');
  }

  /// 结果文案：五态保持原始含义，不折叠成「成功/失败」两态。
  String get outcomeLine => outcomeLabelText;
}

const Map<String, String> _kEventLabels = <String, String>{
  'source_selected': '选择片源',
  'detail_started': '进入详情',
  'detail_completed': '详情完成',
  'player_started': '请求播放',
  'player_url_returned': '取得播放地址',
  'player_url_empty': '播放地址为空',
  'media_type_detected': '媒体类型',
  'hls_master_received': '主清单',
  'hls_variant_received': '子清单',
  'hls_segment_received': '媒体分片',
  'player_initialized': '解码初始化',
  'playback_error': '播放错误',
  'playback_released': '会话释放',
};

const Map<String, String> _kStageLabels = <String, String>{
  'select': '选择',
  'detail': '详情',
  'playback': '播放',
  'proxy': '代理',
  'release': '释放',
};

const Map<String, String> _kOutcomeLabels = <String, String>{
  'success': '成功',
  'failed': '失败',
  'not_applicable': '不适用',
  'not_tested': '未测试',
  'unobserved': '未观测',
};

String diagEventLabel(String wire) => _kEventLabels[wire] ?? wire;

String diagStageLabel(String wire) => _kStageLabels[wire] ?? wire;

String diagOutcomeLabel(String wire) => _kOutcomeLabels[wire] ?? wire;

/// 单行 JSONL → [DiagEntry]；解析失败或事件未知返回 null（跳过，不抛）。
DiagEntry? parseDiagLine(String line) {
  Object? decoded;
  try {
    decoded = jsonDecode(line);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) {
    return null;
  }
  final Map<String, Object?> raw = <String, Object?>{
    for (final MapEntry<dynamic, dynamic> e in decoded.entries)
      if (e.key is String) e.key as String: e.value,
  };
  final Map<String, Object?> safe = sanitizeStoredRecord(raw);
  final Object? evt = safe['evt'];
  if (evt is! String || !_kEventLabels.containsKey(evt)) {
    return null;
  }
  final DateTime ts =
      DateTime.tryParse('${safe['ts'] ?? ''}')?.toLocal() ?? DateTime.now();
  return DiagEntry(
    ts: ts,
    evt: evt,
    stage: '${safe['stage'] ?? ''}',
    outcome: '${safe['outcome'] ?? ''}',
    sid: '${safe['sid'] ?? '-'}',
    ep: safe['ep'] is int ? safe['ep']! as int : 0,
    site: '${safe['site'] ?? ''}',
    flag: '${safe['flag'] ?? ''}',
    payload: <String, Object?>{
      for (final MapEntry<String, Object?> e in safe.entries)
        if (e.key != 'ts' &&
            e.key != 'evt' &&
            e.key != 'stage' &&
            e.key != 'outcome' &&
            e.key != 'sid' &&
            e.key != 'ep' &&
            e.key != 'site' &&
            e.key != 'flag' &&
            e.key != 'app' &&
            e.key != 'cfg')
          e.key: e.value,
    },
  );
}

/// 批量解析（输入已按新 → 旧排序），最多取 [limit] 条。
List<DiagEntry> parseDiagRecords(List<String> lines, {int limit = 200}) {
  final List<DiagEntry> out = <DiagEntry>[];
  for (final String line in lines) {
    if (out.length >= limit) {
      break;
    }
    final DiagEntry? entry = parseDiagLine(line);
    if (entry != null) {
      out.add(entry);
    }
  }
  return out;
}
