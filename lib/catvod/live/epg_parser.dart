import 'dart:convert';
import 'dart:io';

/// P4：XMLTV 节目单（`x-tvg-url` 指向的那种 `epg.xml.gz`）。
///
/// 上游 FongMi 的 `LiveParser` 只负责把频道清单读出来，节目单由 EPG 模块单独解析。
/// 真机订阅里的节目单是 2.5 MB 的 XMLTV（520 个频道 / 1.8 万条节目），
/// 用正则按行拆比建整棵 DOM 快得多，也不需要额外依赖。
class EpgProgramme {
  const EpgProgramme({
    required this.channelId,
    required this.title,
    required this.start,
    required this.stop,
  });

  final String channelId;
  final String title;
  final DateTime start;
  final DateTime stop;

  bool get isValid => !stop.isBefore(start);

  /// 当前是否在播（左闭右开，和字幕 cue 的口径一致）。
  bool contains(DateTime at) => !at.isBefore(start) && at.isBefore(stop);

  @override
  String toString() =>
      'EpgProgramme($channelId, $title, ${start.toIso8601String()} → ${stop.toIso8601String()})';
}

/// 一份节目单。频道 id 用 XMLTV 里的 `channel` 属性（多数源等于 `tvg-id`）。
class EpgTable {
  EpgTable({required this.displayNames, required this.byChannel});

  /// channel id → display-name，用来做 id 对不上时按台名兜底匹配。
  final Map<String, String> displayNames;

  /// channel id → 按开始时间升序的节目列表。
  final Map<String, List<EpgProgramme>> byChannel;

  int get channelCount => byChannel.length;

  int get programmeCount =>
      byChannel.values.fold(0, (sum, list) => sum + list.length);

  bool get isEmpty => byChannel.isEmpty;

  /// 当前在播的节目；没有就返回 null（不编造「正在播出」）。
  EpgProgramme? programmeAt(String channelId, DateTime at) {
    final List<EpgProgramme>? list = byChannel[channelId];
    if (list == null) {
      return null;
    }
    for (final EpgProgramme each in list) {
      if (each.contains(at)) {
        return each;
      }
      if (each.start.isAfter(at)) {
        // 已按开始时间排序，后面的只会更晚。
        return null;
      }
    }
    return null;
  }

  /// 下一个节目（用来在副标题里补「接档」），没有就 null。
  EpgProgramme? nextAfter(String channelId, DateTime at) {
    final List<EpgProgramme>? list = byChannel[channelId];
    if (list == null) {
      return null;
    }
    for (final EpgProgramme each in list) {
      if (each.start.isAfter(at)) {
        return each;
      }
    }
    return null;
  }

  /// 按节目单里的 display-name 反查 channel id（`tvg-id` 与节目单不一致时兜底）。
  String? channelIdByName(String name) {
    if (name.isEmpty) {
      return null;
    }
    for (final MapEntry<String, String> each in displayNames.entries) {
      if (each.value == name) {
        return each.key;
      }
    }
    return null;
  }
}

/// 空表，供「没有节目单」的调用方直接返回，避免到处判 null。
final EpgTable emptyEpg = EpgTable(
  displayNames: const <String, String>{},
  byChannel: const <String, List<EpgProgramme>>{},
);

final RegExp _channelRe = RegExp(
  r'<channel\s+id="([^"]*)"\s*>([\s\S]*?)</channel>',
);
final RegExp _displayNameRe = RegExp(
  r'<display-name[^>]*>([\s\S]*?)</display-name>',
);
final RegExp _programmeRe = RegExp(
  r'<programme\s+([^>]*)>([\s\S]*?)</programme>',
);
final RegExp _attrRe = RegExp(r'([a-zA-Z][\w:-]*)\s*=\s*"([^"]*)"');
final RegExp _titleRe = RegExp(r'<title[^>]*>([\s\S]*?)</title>');
final RegExp _timeRe = RegExp(
  r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?\s*([+-]\d{4})?$',
);

/// 解析 XMLTV。认不出的行直接跳过，不抛异常：节目单是锦上添花，不该让直播页失败。
EpgTable parseXmltv(String xml) {
  if (xml.isEmpty) {
    return emptyEpg;
  }
  final Map<String, String> names = <String, String>{};
  for (final RegExpMatch m in _channelRe.allMatches(xml)) {
    final String id = m.group(1) ?? '';
    if (id.isEmpty) {
      continue;
    }
    final RegExpMatch? dn = _displayNameRe.firstMatch(m.group(2) ?? '');
    names[id] = _unescape(dn?.group(1)?.trim() ?? id);
  }

  final Map<String, List<EpgProgramme>> byChannel =
      <String, List<EpgProgramme>>{};
  for (final RegExpMatch m in _programmeRe.allMatches(xml)) {
    final Map<String, String> attrs = _parseAttrs(m.group(1) ?? '');
    final String channel = attrs['channel'] ?? '';
    final DateTime? start = parseXmltvTime(attrs['start'] ?? '');
    final DateTime? stop = parseXmltvTime(attrs['stop'] ?? '');
    if (channel.isEmpty || start == null || stop == null) {
      continue;
    }
    final RegExpMatch? title = _titleRe.firstMatch(m.group(2) ?? '');
    final String name = _unescape(title?.group(1)?.trim() ?? '');
    if (name.isEmpty) {
      continue;
    }
    final EpgProgramme programme = EpgProgramme(
      channelId: channel,
      title: name,
      start: start,
      stop: stop,
    );
    if (!programme.isValid) {
      continue;
    }
    (byChannel[channel] ??= <EpgProgramme>[]).add(programme);
  }
  for (final List<EpgProgramme> list in byChannel.values) {
    list.sort((a, b) => a.start.compareTo(b.start));
  }
  return EpgTable(displayNames: names, byChannel: byChannel);
}

/// `20261201010000 +0800` → 本地时间（带偏移就换算）。
DateTime? parseXmltvTime(String raw) {
  final RegExpMatch? m = _timeRe.firstMatch(raw.trim());
  if (m == null) {
    return null;
  }
  final int year = int.parse(m.group(1)!);
  final int month = int.parse(m.group(2)!);
  final int day = int.parse(m.group(3)!);
  final int hour = int.parse(m.group(4)!);
  final int minute = int.parse(m.group(5)!);
  final int second = int.tryParse(m.group(6) ?? '') ?? 0;
  final DateTime local = DateTime(year, month, day, hour, minute, second);
  final String offset = m.group(7) ?? '';
  if (offset.isEmpty) {
    return local;
  }
  final int sign = offset.startsWith('-') ? -1 : 1;
  final int oh = int.parse(offset.substring(1, 3));
  final int om = int.parse(offset.substring(3, 5));
  final int minutes = sign * (oh * 60 + om);
  // 解析出的是「该时区墙上时间」，换算回本机时区：UTC = 墙上时间 − 偏移。
  return DateTime.utc(
    year,
    month,
    day,
    hour,
    minute,
    second,
  ).subtract(Duration(minutes: minutes)).toLocal();
}

/// 节目单常被 gzip 压一层（`epg.xml.gz`）。按魔数判断，不做扩展名猜测。
bool looksLikeGzip(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

/// gzip 就解压，否则按 UTF-8 解；解不开返回空表（直播页继续可用）。
EpgTable epgFromBytes(List<int> bytes) {
  if (bytes.isEmpty) {
    return emptyEpg;
  }
  try {
    final List<int> plain = looksLikeGzip(bytes) ? gzip.decode(bytes) : bytes;
    return parseXmltv(_decodeUtf8(plain));
  } on FormatException {
    return emptyEpg;
  }
}

String _decodeUtf8(List<int> bytes) {
  try {
    return const Utf8Decoder(allowMalformed: true).convert(bytes);
  } on FormatException {
    return '';
  }
}

Map<String, String> _parseAttrs(String raw) {
  final Map<String, String> out = <String, String>{};
  for (final RegExpMatch m in _attrRe.allMatches(raw)) {
    out[m.group(1)!] = m.group(2)!;
  }
  return out;
}

String _unescape(String raw) => raw
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
