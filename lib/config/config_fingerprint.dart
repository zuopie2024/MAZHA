/// 订阅配置指纹（SOURCE-P2-06-1）。
///
/// 解决的问题：旧的 `TvBoxConfig.configVersion` 只哈希 `key|api|searchable`，
/// 于是 `ext`（网盘 cookie/线路参数）、`type`（源类型）、`quickSearch` 等
/// **真正影响搜索与回源**的字段变了，旧聚合结果仍被当成"当前有效"，
/// 点开会用旧 `siteKey` + 旧 `vodId` 去请求一个已经变了的站源。
///
/// 设计约束：
/// - 只纳入**影响运行行为**的字段：站点 `key/type/api/ext/searchable/quickSearch/
///   filterable/playerType`，以及共用段 `spider/hosts/parses`；
///   `name` 只用于展示（内核按 `key` 找站），不进指纹，避免改个显示名就把
///   所有结果判失效。
/// - 顺序无关：站点按 `key` 排序、`hosts` 排序、`ext` 里的 JSON 对象键递归
///   排序后再序列化。订阅里换个书写顺序不会造成版本抖动。
/// - `ext` 可能含凭据（网盘 token、cookie），所以**从不做明文拼接**，
///   逐段喂给哈希器，对外只暴露摘要；`describe()` 里也只有一个十六进制串。
/// - 双分量：`content` 覆盖全量站点（订阅内容），`enabled` 只覆盖启用站点。
///   两者都参与 `version`：内容改了、或用户禁用/启用了站点，旧结果都会失效；
///   但日志里能区分是哪一种变化。
/// - 不掺入 TMDB id、站源 key 之外的任何身份；`vodId` 不在配置层出现。
library;

import 'dart:convert';

import 'package:m3_catvod/config/tvbox_config.dart';

/// 一份配置的两段指纹。
class ConfigFingerprint {
  const ConfigFingerprint({
    required this.content,
    required this.enabled,
    required this.siteCount,
    required this.enabledCount,
  });

  /// 全量站点 + 共用段的摘要。
  final String content;

  /// 仅启用站点 + 共用段的摘要。
  final String enabled;

  final int siteCount;
  final int enabledCount;

  bool get hasDisabled => enabledCount != siteCount;

  /// 用于 stale 比较的版本串。
  ///
  /// 没有停用站点时退化成单个摘要（保持短小）；有停用时是 `content.enabled`，
  /// 两段都参与比较。
  String get version => hasDisabled ? '$content.$enabled' : content;

  /// 日志用：只有摘要与计数，没有任何配置原文（`ext` 里的凭据不会出现在这里）。
  String describe() =>
      'ver=$version content=$content enabled=$enabled '
      'sites=$siteCount enabled_sites=$enabledCount';

  /// 相对上一份指纹的变化类型：`initial` / `none` / `content` / `enabled` / `both`。
  ///
  /// 注意：`enabled` 段包含共用段，所以内容变化通常也会改变 `enabled`；
  /// 这里先判 `content`，把"只改了停用集合"识别成 `enabled`。
  String changeKindFrom(ConfigFingerprint? previous) {
    if (previous == null) {
      return 'initial';
    }
    final contentChanged = previous.content != content;
    final enabledChanged = previous.enabled != enabled;
    if (contentChanged && enabledChanged) {
      return 'both';
    }
    if (contentChanged) {
      return 'content';
    }
    if (enabledChanged) {
      return 'enabled';
    }
    return 'none';
  }
}

/// 计算一份配置的指纹。
///
/// [disabledSites] 是用户在本机停用的站点 key（不改订阅原文）。
ConfigFingerprint fingerprintOf(
  TvBoxConfig config, {
  Set<String> disabledSites = const <String>{},
}) {
  final shared = _Fnv1a32();
  _feedShared(shared, config);

  final sites = List<TvBoxSite>.of(config.sites)
    ..sort((a, b) => a.key.compareTo(b.key));

  final content = _Fnv1a32()..absorb(shared);
  final enabled = _Fnv1a32()..absorb(shared);

  var enabledCount = 0;
  for (final site in sites) {
    content.absorbBytes(_siteBytes(site));
    if (!disabledSites.contains(site.key)) {
      enabled.absorbBytes(_siteBytes(site));
      enabledCount++;
    }
  }

  return ConfigFingerprint(
    content: content.digest,
    enabled: enabled.digest,
    siteCount: sites.length,
    enabledCount: enabledCount,
  );
}

void _feedShared(_Fnv1a32 hash, TvBoxConfig config) {
  hash.addField('spider', config.spider ?? '');
  final hosts = List<String>.of(config.hosts)..sort();
  hash.addField('hosts', hosts.join('\u0001'));
  final parses = StringBuffer();
  for (final parse in config.parses) {
    parses
      ..write(parse.name)
      ..write('|')
      ..write(parse.type)
      ..write('|')
      ..write(parse.url)
      ..write(';');
  }
  hash.addField('parses', parses.toString());
}

/// 单个站点的规范化字节序列。
///
/// 字段名带前缀，避免"某字段挪到别的字段位"造成假一致；`ext` 放最后，
/// 只作为摘要输入，不进入任何日志字符串。
String _siteBytes(TvBoxSite site) {
  final buffer = StringBuffer()
    ..write('k=')
    ..write(site.key)
    ..write('\u0000t=')
    ..write(site.type)
    ..write('\u0000a=')
    ..write(site.api ?? '')
    ..write('\u0000s=')
    ..write(site.searchable)
    ..write('\u0000q=')
    ..write(site.quickSearch)
    ..write('\u0000f=')
    ..write(site.filterable)
    ..write('\u0000p=')
    ..write(site.playerType)
    ..write('\u0000e=')
    ..write(canonicalExt(site.ext));
  return buffer.toString();
}

/// `ext` 的规范化：JSON 文本按 **键排序后重新序列化**，非 JSON 原样（去首尾空白）。
///
/// 订阅里 `{"a":1,"b":2}` 与 `{"b":2,"a":1}` 是同一份配置，不该产生两个版本。
String canonicalExt(String? ext) {
  final text = (ext ?? '').trim();
  if (text.isEmpty) {
    return '';
  }
  if (!text.startsWith('{') && !text.startsWith('[')) {
    return text;
  }
  try {
    return canonicalJson(jsonDecode(text));
  } on FormatException {
    return text;
  }
}

/// 递归键排序的紧凑 JSON（只用于指纹，不用于回传给内核）。
String canonicalJson(Object? value) {
  if (value == null) {
    return 'null';
  }
  if (value is String) {
    return jsonEncode(value);
  }
  if (value is num || value is bool) {
    return value.toString();
  }
  if (value is Map) {
    final keys = [for (final key in value.keys) key.toString()]..sort();
    final buffer = StringBuffer('{');
    var first = true;
    for (final key in keys) {
      if (!first) {
        buffer.write(',');
      }
      first = false;
      buffer
        ..write(jsonEncode(key))
        ..write(':')
        ..write(canonicalJson(value[key]));
    }
    buffer.write('}');
    return buffer.toString();
  }
  if (value is List) {
    final buffer = StringBuffer('[');
    for (var index = 0; index < value.length; index++) {
      if (index > 0) {
        buffer.write(',');
      }
      buffer.write(canonicalJson(value[index]));
    }
    buffer.write(']');
    return buffer.toString();
  }
  return jsonEncode(value.toString());
}

/// FNV-1a 32，可增量吸收（避免把含 `ext` 的整串配置物化成一个长字符串）。
class _Fnv1a32 {
  static const int _offsetBasis = 0x811c9dc5;
  static const int _prime = 0x01000193;

  int _hash = _offsetBasis;

  void addField(String name, String value) {
    addText('$name=$value\u0001');
  }

  void addText(String value) {
    for (final unit in value.codeUnits) {
      _hash ^= unit;
      _hash = (_hash * _prime) & 0xffffffff;
    }
  }

  void absorbBytes(String bytes) => addText(bytes);

  void absorb(_Fnv1a32 other) => addText(other.digest);

  String get digest => _hash.toRadixString(16).padLeft(8, '0');
}
