/// 纯 Dart 字幕解析：SRT / WebVTT / ASS(SSA) → 统一 cue 列表。
///
/// 语义对齐上游 MisaTV `lib/services/subtitle/subtitle_text.dart`（GPL-3.0，与 MAZHA 同协议）：
/// 时间码解析、块级容错、按扩展名分派 + 内容嗅探兜底、整体时间偏移、SRT 回写。
/// 差异：不引入 `charset` 依赖时 GBK 解码降级为「尽力而为」，由调用方按
/// [SubtitleDecode.usedFallback] 判断是否需要提示用户。
library;

import 'dart:convert';

/// 一条字幕。
class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  /// 起始秒。
  final double start;

  /// 结束秒。
  final double end;

  final String text;

  /// 该时刻是否落在本条字幕内（左闭右开，避免首尾相接的两条同时命中）。
  bool contains(double seconds) => seconds >= start && seconds < end;

  @override
  String toString() => 'SubtitleCue($start-$end: $text)';
}

final RegExp _kHms = RegExp(r'(\d+):(\d{1,2}):(\d{1,2})[,.](\d{1,3})');
final RegExp _kMs = RegExp(r'(\d{1,2}):(\d{1,2})[,.](\d{1,3})');

/// 时间码 → 秒；认不出返回 null（不是 0，避免把坏行当成「从 0 秒开始」）。
double? parseSubtitleTimecode(String raw) {
  final String v = raw.trim();
  final RegExpMatch? hms = _kHms.firstMatch(v);
  if (hms != null) {
    final int ms = int.parse(hms.group(4)!.padRight(3, '0').substring(0, 3));
    return int.parse(hms.group(1)!) * 3600 +
        int.parse(hms.group(2)!) * 60 +
        int.parse(hms.group(3)!) +
        ms / 1000;
  }
  final RegExpMatch? ms2 = _kMs.firstMatch(v);
  if (ms2 != null) {
    final int millis = int.parse(
      ms2.group(3)!.padRight(3, '0').substring(0, 3),
    );
    return int.parse(ms2.group(1)!) * 60 +
        int.parse(ms2.group(2)!) +
        millis / 1000;
  }
  return null;
}

List<SubtitleCue> _cuesFromBlocks(
  String content, {
  required bool skipSectionHeaders,
}) {
  final List<SubtitleCue> out = <SubtitleCue>[];
  for (final String block in content.split(RegExp(r'\r?\n\s*\r?\n'))) {
    final List<String> lines = block
        .split(RegExp(r'\r?\n'))
        .map((String l) => l.trim())
        .where((String l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      continue;
    }
    if (skipSectionHeaders) {
      final String head = lines.first.toUpperCase();
      if (head == 'NOTE' ||
          head == 'STYLE' ||
          head == 'REGION' ||
          head.startsWith('NOTE ')) {
        continue;
      }
    }
    final int timeIndex = lines.indexWhere((String l) => l.contains('-->'));
    if (timeIndex < 0) {
      continue;
    }
    final List<String> parts = lines[timeIndex].split('-->');
    // WebVTT 可能带 cue 设置（align:start 等），只取第一段。
    final String endRaw = parts.length > 1
        ? parts[1].trim().split(RegExp(r'\s+')).first
        : '';
    final double? start = parseSubtitleTimecode(
      parts.first.replaceFirst(RegExp(r'^\d+\s+'), ''),
    );
    final double? end = parseSubtitleTimecode(endRaw);
    if (start == null || end == null || start >= end) {
      continue;
    }
    final String body = lines.skip(timeIndex + 1).join('\n').trim();
    if (body.isEmpty) {
      continue;
    }
    out.add(SubtitleCue(start: start, end: end, text: body));
  }
  return out;
}

/// SRT：`序号 \n 起 --> 止 \n 文本 \n (空行)`。
List<SubtitleCue> parseSrt(String text) =>
    _cuesFromBlocks(text, skipSectionHeaders: false);

/// WebVTT：头部 `WEBVTT` 可带标题；`NOTE/STYLE/REGION` 整块跳过。
List<SubtitleCue> parseVtt(String text) {
  final String content = text.replaceFirst(
    RegExp(r'^\uFEFF?WEBVTT[^\n]*(?:\n|$)'),
    '',
  );
  return _cuesFromBlocks(content, skipSectionHeaders: true);
}

/// ASS/SSA：取 `Dialogue:` 行，字段 2/3 是起止，末段是文本。
List<SubtitleCue> parseAss(String text) {
  final RegExp re = RegExp(
    r'^Dialogue:\s*([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),(.*)$',
  );
  final List<SubtitleCue> out = <SubtitleCue>[];
  for (final String line in text.split(RegExp(r'\r?\n'))) {
    final RegExpMatch? m = re.firstMatch(line);
    if (m == null) {
      continue;
    }
    final double? start = parseSubtitleTimecode(m.group(2) ?? '');
    final double? end = parseSubtitleTimecode(m.group(3) ?? '');
    if (start == null || end == null || start >= end) {
      continue;
    }
    final String body = (m.group(10) ?? '')
        .replaceAll(RegExp(r'\\N', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'\{[^}]*\}'), '')
        .trim();
    if (body.isEmpty) {
      continue;
    }
    out.add(SubtitleCue(start: start, end: end, text: body));
  }
  return out;
}

/// 扩展名优先、内容嗅探兜底；扩展名说是 SRT 但解析出 0 条时也要再嗅一次。
List<SubtitleCue> parseSubtitleFile(String fileName, String text) {
  final int dot = fileName.lastIndexOf('.');
  final String ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : '';
  if (ext == 'srt' || ext == 'vtt' || ext == 'ass' || ext == 'ssa') {
    final List<SubtitleCue> byExt = ext == 'srt'
        ? parseSrt(text)
        : ext == 'vtt'
        ? parseVtt(text)
        : parseAss(text);
    if (byExt.isNotEmpty) {
      return byExt;
    }
  }
  final String head = text.length > 3000 ? text.substring(0, 3000) : text;
  if (RegExp(
    r'\[Script Info\]|(^|\r?\n)\s*Dialogue:',
    caseSensitive: false,
  ).hasMatch(head)) {
    final List<SubtitleCue> ass = parseAss(text);
    if (ass.isNotEmpty) {
      return ass;
    }
  }
  final String prologue = text.length > 200 ? text.substring(0, 200) : text;
  if (RegExp(r'WEBVTT', caseSensitive: false).hasMatch(prologue)) {
    final List<SubtitleCue> vtt = parseVtt(text);
    if (vtt.isNotEmpty) {
      return vtt;
    }
  }
  return parseSrt(text);
}

/// 整体平移（±秒）。完全落到 0 点之前的条目丢弃，跨零的钳到 0。
List<SubtitleCue> shiftCues(List<SubtitleCue> cues, double offsetSeconds) {
  if (offsetSeconds == 0) {
    return cues;
  }
  final List<SubtitleCue> out = <SubtitleCue>[];
  for (final SubtitleCue c in cues) {
    final double start = c.start + offsetSeconds;
    final double end = c.end + offsetSeconds;
    if (end <= 0) {
      continue;
    }
    final double s = start < 0 ? 0 : start;
    out.add(SubtitleCue(start: s, end: end < s ? s : end, text: c.text));
  }
  return out;
}

String _srtTime(double seconds) {
  final double s = seconds.isFinite && seconds > 0 ? seconds : 0;
  final int ms = ((s % 1) * 1000).round();
  final int total = s.floor();
  String two(int n) => n.toString().padLeft(2, '0');
  final int hh = total ~/ 3600;
  final int mm = (total % 3600) ~/ 60;
  final int ss = total % 60;
  return '${two(hh)}:${two(mm)}:${two(ss)},'
      '${(ms > 999 ? 999 : ms).toString().padLeft(3, '0')}';
}

/// cue 列表 → SRT 文本（给只收 SRT 的播放内核/导出用）。
String cuesToSrt(List<SubtitleCue> cues) {
  final List<String> out = <String>[];
  for (int i = 0; i < cues.length; i++) {
    final SubtitleCue c = cues[i];
    out.add('${i + 1}');
    out.add('${_srtTime(c.start)} --> ${_srtTime(c.end)}');
    out.add(c.text);
    out.add('');
  }
  return out.join('\r\n');
}

/// 某一时刻应显示的字幕（多条重叠时用换行拼接，顺序保持文件顺序）。
String cueTextAt(List<SubtitleCue> cues, double seconds) {
  final List<String> hits = <String>[];
  for (final SubtitleCue c in cues) {
    if (c.contains(seconds)) {
      hits.add(c.text);
    }
  }
  return hits.join('\n');
}

/// 解码结果：文本 + 是否走了降级路径（降到非 UTF-8 猜测时，UI 可以提示「编码可能不准」）。
class SubtitleDecode {
  const SubtitleDecode({required this.text, required this.usedFallback});

  final String text;
  final bool usedFallback;
}

/// 字幕字节解码：BOM 优先 → 严格 UTF-8 → 降级（Latin-1 逐字节映射）。
///
/// 说明：仓库当前没有 GBK 解码依赖，所以中文老字幕（GBK）会被降级成乱码而不是崩掉；
/// [SubtitleDecode.usedFallback] 为 true 表示「这段文本不是可信 UTF-8」。
SubtitleDecode decodeSubtitleBytes(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    return SubtitleDecode(
      text: utf8.decode(bytes.sublist(3), allowMalformed: true),
      usedFallback: false,
    );
  }
  if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
    return SubtitleDecode(
      text: _utf16le(bytes.sublist(2)),
      usedFallback: false,
    );
  }
  try {
    return SubtitleDecode(text: utf8.decode(bytes), usedFallback: false);
  } on FormatException {
    // 严格 UTF-8 失败：按单字节映射兜底，保证不抛异常、行结构仍然可用。
    return SubtitleDecode(
      text: latin1.decode(bytes, allowInvalid: true),
      usedFallback: true,
    );
  }
}

String _utf16le(List<int> bytes) {
  final List<int> units = <int>[];
  for (int i = 0; i + 1 < bytes.length; i += 2) {
    units.add(bytes[i] | (bytes[i + 1] << 8));
  }
  return String.fromCharCodes(units);
}
