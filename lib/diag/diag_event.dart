import 'dart:math';

/// SOURCE-P2-08B1：播放诊断事件的**模型与白名单**。
///
/// 设计依据：`docs/SOURCE_P2_08_PLAYBACK_OBSERVABILITY_PLAN.md` §5/§6。
///
/// 三条硬约束（本文件是唯一入口，别处不许自造字段）：
/// 1. **白名单**：每条事件只允许公共字段 + 本事件专属字段，序列化时逐键过滤；
/// 2. **不先记录再脱敏**：URL 一律先换算成 `scheme/host_domain/port/ext/len/qkeys`；
/// 3. **状态不可伪造**：`success/failed/not_applicable/not_tested/unobserved`
///    五态互斥，没采集到只能是 `unobserved`，不能写成 `success`。

/// 13 类诊断事件（名称即落盘字符串，改名字等于改契约）。
enum DiagEvent {
  sourceSelected('source_selected'),
  detailStarted('detail_started'),
  detailCompleted('detail_completed'),
  playerStarted('player_started'),
  playerUrlReturned('player_url_returned'),
  playerUrlEmpty('player_url_empty'),
  mediaTypeDetected('media_type_detected'),
  hlsMasterReceived('hls_master_received'),
  hlsVariantReceived('hls_variant_received'),
  hlsSegmentReceived('hls_segment_received'),
  playerInitialized('player_initialized'),
  playbackError('playback_error'),
  playbackReleased('playback_released');

  const DiagEvent(this.wire);

  /// 落盘用的稳定名称。
  final String wire;

  static DiagEvent? fromWire(String value) {
    for (final DiagEvent event in DiagEvent.values) {
      if (event.wire == value) {
        return event;
      }
    }
    return null;
  }
}

/// 五态结果。`unobserved` 专指「本链路没采集到」，不得等同于「没发生」。
enum DiagOutcome {
  success('success'),
  failed('failed'),
  notApplicable('not_applicable'),
  notTested('not_tested'),
  unobserved('unobserved');

  const DiagOutcome(this.wire);

  final String wire;
}

/// 阶段（用于把事件排成一条链）。
enum DiagStage {
  select('select'),
  detail('detail'),
  resolve('resolve'),
  init('init'),
  playback('playback'),
  release('release'),
  proxy('proxy');

  const DiagStage(this.wire);

  final String wire;
}

/// 媒体类型（只描述形态，不含地址）。
enum MediaKind {
  mp4('mp4'),
  hls('hls'),
  dash('dash'),
  ts('ts'),
  other('other'),
  unknown('unknown');

  const MediaKind(this.wire);

  final String wire;
}

/// 公共字段（每条事件都带），顺序即序列化顺序。
const List<String> kDiagCommonKeys = <String>[
  'ts',
  'sid',
  'ep',
  'evt',
  'stage',
  'outcome',
  'site',
  'flag',
  'app',
  'cfg',
];

/// 每个事件的**专属字段白名单**（不含公共字段）。
const Map<String, List<String>> kDiagEventKeys = <String, List<String>>{
  'source_selected': <String>['id_kind', 'id_len'],
  'detail_started': <String>['id_kind', 'id_len', 'ms'],
  'detail_completed': <String>['ms', 'ep_count', 'flag_count', 'error_cls'],
  'player_started': <String>['ep_len', 'resume', 'ms'],
  'player_url_returned': <String>[
    'kind',
    'scheme',
    'host_domain',
    'port',
    'ext',
    'qkey_count',
    'len',
    'parse',
    'ms',
  ],
  'player_url_empty': <String>['parse', 'jx', 'ms', 'error_cls'],
  'media_type_detected': <String>['kind', 'by', 'hint'],
  'hls_master_received': <String>['host_domain', 'bytes', 'variant_count', 'ms', 'corr'],
  'hls_variant_received': <String>[
    'host_domain',
    'bytes',
    'segments',
    'has_map',
    'has_key',
    'byterange',
    'ms',
    'corr',
  ],
  'hls_segment_received': <String>[
    'host_domain',
    'status',
    'bytes',
    'has_range',
    'ct_class',
    'ms',
    'corr',
  ],
  'player_initialized': <String>['ms', 'dur_ms', 'width', 'height'],
  'playback_error': <String>['cls', 'code', 'msg_digest', 'stage_name'],
  'playback_released': <String>['reason', 'streams_open', 'ms'],
};

/// 永不落盘的键（即使调用方误传也会被丢弃并计入违规计数）。
const Set<String> kDiagForbiddenKeys = <String>{
  'url',
  'uri',
  'path',
  'query',
  'fragment',
  'headers',
  'header',
  'cookie',
  'authorization',
  'proxy-authorization',
  'pwd',
  'pwdid',
  'passcode',
  'fid',
  'token',
  'share',
  'shareid',
  'sign',
  'signature',
  'hash',
  'expires',
  'secret',
  'key',
  'qrcode',
  'raw',
  'body',
};

/// 单条事件记录：构造后不可变，`toJson()` 是唯一序列化出口。
class DiagRecord {
  DiagRecord({
    required this.evt,
    required this.sid,
    required this.ep,
    required this.stage,
    required this.outcome,
    required this.ts,
    this.site = '',
    this.flag = '',
    this.app = '',
    this.cfg = '',
    Map<String, Object?> payload = const <String, Object?>{},
  })  : _payload = _filterPayload(evt, payload),
        droppedKeys = _lastDropped;

  final DiagEvent evt;
  final String sid;
  final int ep;
  final DiagStage stage;
  final DiagOutcome outcome;
  final DateTime ts;
  final String site;
  final String flag;
  final String app;
  final String cfg;
  final Map<String, Object?> _payload;

  /// 本次构造被白名单丢弃的键数（用于测试与违规计数）。
  final int droppedKeys;

  static int _lastDropped = 0;

  Map<String, Object?> get payload => Map<String, Object?>.unmodifiable(_payload);

  /// 公共 + 专属字段，白名单顺序。
  Map<String, Object?> toJson() => <String, Object?>{
        'ts': ts.toUtc().toIso8601String(),
        'sid': sid,
        'ep': ep,
        'evt': evt.wire,
        'stage': stage.wire,
        'outcome': outcome.wire,
        'site': site,
        'flag': flag,
        'app': app,
        'cfg': cfg,
        ..._payload,
      };

  /// 该记录实际出现的全部键（测试用来断言「集合等于白名单」）。
  Set<String> get keys => toJson().keys.toSet();

  static Map<String, Object?> _filterPayload(
    DiagEvent evt,
    Map<String, Object?> input,
  ) {
    final List<String> allowed = kDiagEventKeys[evt.wire] ?? const <String>[];
    final Map<String, Object?> out = <String, Object?>{};
    int dropped = 0;
    input.forEach((String key, Object? value) {
      final String lower = key.toLowerCase();
      final bool forbidden = kDiagForbiddenKeys.contains(lower) ||
          lower.contains('url') && lower != 'url_len';
      if (forbidden || !allowed.contains(key)) {
        dropped++;
        return;
      }
      final Object? safe = _sanitizeValue(value);
      if (safe == null) {
        dropped++;
        return;
      }
      out[key] = safe;
    });
    _lastDropped = dropped;
    return out;
  }

  /// 值层面再兜一层：字符串里出现协议或凭据键名一律拒收（白名单之外的保护）。
  static Object? _sanitizeValue(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is num || value is bool) {
      return value;
    }
    if (value is String) {
      final String v = value;
      if (v.length > 64) {
        return v.substring(0, 64);
      }
      final String lower = v.toLowerCase();
      if (lower.contains('://') ||
          lower.contains('cookie') ||
          lower.contains('authorization') ||
          lower.contains('pwd=') ||
          lower.contains('fid=') ||
          lower.contains('token=') ||
          lower.contains('sign=') ||
          lower.contains('hash=')) {
        return null;
      }
      return v;
    }
    return null;
  }
}

/// SOURCE-P2-08B2-2：把**已落盘**的一行记录重新过一遍白名单。
///
/// 落盘内容本来就来自 [DiagRecord.toJson]，这里做二次收敛：设置页「最近记录」
/// 与「导出」都只吃这个函数的输出，即使历史版本/人工写入的脏行也不会带出
/// 完整 URL、查询值或凭据。未知事件返回空表（调用方跳过）。
Map<String, Object?> sanitizeStoredRecord(Map<String, Object?> raw) {
  final Object? evtRaw = raw['evt'];
  if (evtRaw is! String) {
    return <String, Object?>{};
  }
  final String evt = evtRaw;
  final List<String> allowed = kDiagEventKeys[evt] ?? const <String>[];
  final Map<String, Object?> out = <String, Object?>{};
  for (final String key in kDiagCommonKeys) {
    final Object? safe = DiagRecord._sanitizeValue(raw[key]);
    if (safe != null) {
      out[key] = safe;
    }
  }
  for (final String key in allowed) {
    if (kDiagCommonKeys.contains(key)) {
      continue;
    }
    final String lower = key.toLowerCase();
    if (kDiagForbiddenKeys.contains(lower) ||
        (lower.contains('url') && lower != 'url_len')) {
      continue;
    }
    final Object? safe = DiagRecord._sanitizeValue(raw[key]);
    if (safe != null) {
      out[key] = safe;
    }
  }
  return out;
}

/// URL → 白名单摘要。绝不返回 path / query 值 / fragment。
class DiagUrlSummary {
  const DiagUrlSummary({
    required this.scheme,
    required this.hostDomain,
    required this.port,
    required this.ext,
    required this.length,
    required this.qkeys,
  });

  final String scheme;
  final String hostDomain;
  final int port;
  final String ext;
  final int length;
  final List<String> qkeys;

  static const DiagUrlSummary empty = DiagUrlSummary(
    scheme: '-',
    hostDomain: '-',
    port: 0,
    ext: '-',
    length: 0,
    qkeys: <String>[],
  );

  Map<String, Object?> get payload => <String, Object?>{
        'scheme': scheme,
        'host_domain': hostDomain,
        'port': port,
        'ext': ext,
        'qkey_count': qkeys.length,
        'len': length,
      };

  static DiagUrlSummary of(String? raw) {
    final String url = (raw ?? '').trim();
    if (url.isEmpty) {
      return empty;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || uri.scheme.isEmpty) {
      return empty.copyWith(length: url.length);
    }
    final String scheme = uri.scheme.toLowerCase();
    final bool web = scheme == 'http' || scheme == 'https';
    final List<String> qkeys = uri.queryParameters.keys.toList()..sort();
    return DiagUrlSummary(
      scheme: scheme,
      hostDomain: web ? registrableDomain(uri.host) : '-',
      port: web ? uri.port : 0,
      ext: uri.pathSegments.isEmpty ? '-' : extensionOf(uri.pathSegments.last),
      length: url.length,
      qkeys: qkeys.length > 6 ? qkeys.sublist(0, 6) : qkeys,
    );
  }

  DiagUrlSummary copyWith({int? length}) => DiagUrlSummary(
        scheme: scheme,
        hostDomain: hostDomain,
        port: port,
        ext: ext,
        length: length ?? this.length,
        qkeys: qkeys,
      );

  /// 末段扩展名：1–6 位字母数字，其余记 `-`。
  static String extensionOf(String segment) {
    final int dot = segment.lastIndexOf('.');
    if (dot < 0 || dot == segment.length - 1) {
      return '-';
    }
    final String ext = segment.substring(dot + 1).toLowerCase();
    if (ext.length > 6 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) {
      return '-';
    }
    return ext;
  }
}

/// 常见多段公共后缀（够用即可；未命中按「最后两段」算）。
const Set<String> _kMultiPartSuffixes = <String>{
  'com.cn',
  'net.cn',
  'org.cn',
  'gov.cn',
  'edu.cn',
  'com.hk',
  'com.tw',
  'com.sg',
  'co.jp',
  'co.uk',
  'co.kr',
  'com.au',
  'com.br',
};

/// eTLD+1：`v14.wsyzym3u8.com` → `wsyzym3u8.com`；IP 原样返回。
String registrableDomain(String host) {
  final String h = host.trim().toLowerCase();
  if (h.isEmpty) {
    return '-';
  }
  if (h.contains(':') || RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(h)) {
    return h; // IPv6 / IPv4 不折叠
  }
  final List<String> labels = h.split('.');
  if (labels.length <= 2) {
    return h;
  }
  final String lastTwo = labels.sublist(labels.length - 2).join('.');
  if (_kMultiPartSuffixes.contains(lastTwo) && labels.length >= 3) {
    return labels.sublist(labels.length - 3).join('.');
  }
  return lastTwo;
}

/// 错误摘要：只留「类别 + 可选错误码 + 清洗后的短语」。
class DiagErrorSummary {
  const DiagErrorSummary(this.cls, this.code, this.digest);

  final String cls;
  final String code;
  final String digest;

  static DiagErrorSummary of(Object? error) {
    if (error == null) {
      return const DiagErrorSummary('unknown', '', '');
    }
    final String text = error.toString();
    final String lower = text.toLowerCase();
    String cls = 'unknown';
    if (lower.contains('timeout') || lower.contains('timed out')) {
      cls = 'timeout';
    } else if (lower.contains('platformexception') ||
        lower.contains('videoerror') ||
        lower.contains('source error')) {
      cls = 'platform';
    } else if (lower.contains('http') || RegExp(r'\b(4\d\d|5\d\d)\b').hasMatch(text)) {
      cls = 'http';
    } else if (lower.contains('decode') || lower.contains('codec')) {
      cls = 'decode';
    }
    final RegExpMatch? code = RegExp(r'\b([a-z]{2,8})[_\-]?error\b').firstMatch(lower);
    return DiagErrorSummary(cls, code?.group(1) ?? '', redactText(text));
  }
}

/// 文本脱敏：去 URL、去 32+ hex、去凭据键值。用于异常文本 / msg_digest。
String redactText(String? raw) {
  if (raw == null || raw.isEmpty) {
    return '';
  }
  String out = raw.replaceAll(RegExp(r'https?://\S+'), '<url>');
  out = out.replaceAll(RegExp(r'\b[0-9a-fA-F]{32,}\b'), '<hex>');
  out = out.replaceAll(
    RegExp(r'\b(pwd|pwdid|passcode|fid|token|sign|hash|expires|key)=[^&\s,;]+',
        caseSensitive: false),
    r'$1=<redacted>',
  );
  out = out.replaceAll(RegExp(r'\b(cookie|authorization)\s*[:=]\s*\S+', caseSensitive: false),
      r'$1=<redacted>');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  return out.length > 120 ? out.substring(0, 120) : out;
}

/// 8 位十六进制会话 id（不含任何身份信息）。
String newSessionId(Random random) {
  // 用 32 位随机数截前 8 个 hex：连续 8 次 nextInt(16) 会因低 4 位周期
  // 在两次会话之间撞出同一个 sid。
  final int bits = random.nextInt(1 << 32);
  return bits.toRadixString(16).padLeft(8, '0').substring(0, 8);
}
