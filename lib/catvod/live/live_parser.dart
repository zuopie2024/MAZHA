import 'dart:convert';

/// 直播源解析（P4）。
///
/// 上游对应实现：`C:\pt\up\FongMi\app\src\main\java\com\fongmi\android\tv\api\parser\LiveParser.java`
/// （GPL-3.0，与 MAZHA 同协议）。这里只移植**解析**这一段：
///
/// - `LiveParser.text()`（L76）：文本里出现 `#EXTM3U` 且不含 `#genre#` → 按 M3U 解析，
///   否则按 TXT 解析；
/// - `LiveParser.m3u()`（L98）：`#EXTINF:` 起一个频道，`group-title` 决定分组，
///   `tvg-name/tvg-logo/tvg-chno/tvg-id/http-user-agent` 是频道属性，
///   非 `#` 且含 `://` 的行是该频道的播放地址（`地址|请求头` 形式时 `|` 后是头）；
/// - `LiveParser.txt()`（L136）：`分组名,#genre#` 起一个分组，
///   `频道名,地址1#地址2` 是频道与多地址；分组出现之前先建一个空分组。
///
/// 未移植的部分（如实记录）：DRM、catchup（回看）、`parse/click/format` 这类
/// 需要播放器配合的 Setting 字段 —— 它们只影响播放行为，不影响频道清单。
class LiveChannel {
  const LiveChannel({
    required this.name,
    this.number = '',
    this.logo = '',
    this.tvgId = '',
    this.tvgName = '',
    this.userAgent = '',
    this.urls = const <String>[],
    this.headers = const <String, String>{},
  });

  /// 频道名（M3U 取 `#EXTINF` 最后一个逗号后的文本，TXT 取逗号前）。
  final String name;

  /// `tvg-chno`：源里给的频道号，空表示没有（不自己编号）。
  final String number;

  final String logo;
  final String tvgId;
  final String tvgName;

  /// `http-user-agent=` / `#EXTVLCOPT:http-user-agent=` 解析出来的 UA。
  final String userAgent;

  /// 该频道的播放地址（一个频道可能有多条备用地址）。
  final List<String> urls;

  /// `地址|User-Agent=…&Referer=…` 里的请求头。
  final Map<String, String> headers;

  bool get hasUrl => urls.isNotEmpty;

  LiveChannel copyWith({
    String? name,
    String? number,
    String? logo,
    String? tvgId,
    String? tvgName,
    String? userAgent,
    List<String>? urls,
    Map<String, String>? headers,
  }) {
    return LiveChannel(
      name: name ?? this.name,
      number: number ?? this.number,
      logo: logo ?? this.logo,
      tvgId: tvgId ?? this.tvgId,
      tvgName: tvgName ?? this.tvgName,
      userAgent: userAgent ?? this.userAgent,
      urls: urls ?? this.urls,
      headers: headers ?? this.headers,
    );
  }
}

class LiveGroup {
  const LiveGroup({required this.name, this.channels = const <LiveChannel>[]});

  final String name;
  final List<LiveChannel> channels;

  LiveGroup copyWith({String? name, List<LiveChannel>? channels}) =>
      LiveGroup(name: name ?? this.name, channels: channels ?? this.channels);
}

class LivePlaylist {
  const LivePlaylist({this.epg = '', this.groups = const <LiveGroup>[]});

  /// `#EXTM3U` 上的 `url-tvg` / `tvg-url`（节目单地址）。
  final String epg;

  final List<LiveGroup> groups;

  int get channelCount =>
      groups.fold(0, (sum, group) => sum + group.channels.length);

  Iterable<LiveChannel> get channels => groups.expand((g) => g.channels);

  bool get isEmpty => channelCount == 0;
}

/// 与上游 `LiveParser.text()` 一致的格式判定：含 `#EXTM3U` 且不含 `#genre#` 当 M3U。
/// 直播源正文解码（P4）。
///
/// **不能**走订阅信封解码：`decodeSubscriptionBytes` 会做 JSON 注释清洗，
/// 把 `http://host/path` 里的 `//host/path` 当注释吃掉，整份 M3U 只剩一串
/// `http:`（真机实测 42.9 KB 的 M3U 被解成 2.1 KB 的 `http: http: …`）。
/// 这里只做「BOM / UTF-8 / Latin-1」三种干净路径。
String decodeLiveText(List<int> bytes) {
  if (bytes.isEmpty) {
    return '';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return String.fromCharCodes(<int>[
      for (int i = 2; i + 1 < bytes.length; i += 2)
        bytes[i] | (bytes[i + 1] << 8),
    ]);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return String.fromCharCodes(<int>[
      for (int i = 2; i + 1 < bytes.length; i += 2)
        (bytes[i] << 8) | bytes[i + 1],
    ]);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // 老一点的中文直播源是 GBK：UTF-8 严格解码会抛，退回 Latin-1 至少保住 ASCII
    // 的地址与分组标记（地址是本功能的主目标，名字乱码好过整份读不出）。
    return latin1.decode(bytes, allowInvalid: true);
  }
}

bool looksLikeM3u(String text) {
  if (!text.contains('#EXTM3U')) {
    return false;
  }
  return !text.contains('#genre#');
}

/// 解析 M3U / TXT 直播源文本。空文本或认不出任何频道时返回空清单（不抛异常）。
LivePlaylist parseLivePlaylist(String text) {
  final String normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '');
  if (normalized.trim().isEmpty) {
    return const LivePlaylist();
  }
  return looksLikeM3u(normalized)
      ? _parseM3u(normalized)
      : _parseTxt(normalized);
}

// ---------------------------------------------------------------------------
// M3U
// ---------------------------------------------------------------------------

final RegExp _attrPattern = RegExp(r'([\w-]+)="([^"]*)"');

String _attr(String line, String name) {
  for (final match in _attrPattern.allMatches(line)) {
    if (match.group(1)!.toLowerCase() == name.toLowerCase()) {
      return match.group(2)!.trim();
    }
  }
  return '';
}

String _extinfName(String line) {
  final int comma = line.lastIndexOf(',');
  if (comma < 0 || comma == line.length - 1) {
    return '';
  }
  return line.substring(comma + 1).trim();
}

LivePlaylist _parseM3u(String text) {
  String epg = '';
  final List<LiveGroup> groups = <LiveGroup>[];
  // 当前正在填的频道；地址行到来时收进当前分组。
  LiveChannel? pending;
  String pendingGroup = '';
  String pendingUa = '';

  void flush() {
    final LiveChannel? channel = pending;
    if (channel == null) {
      return;
    }
    if (!channel.hasUrl) {
      // 上游也是「地址行才落库」：只有 #EXTINF 没有地址的条目不算频道。
      pending = null;
      return;
    }
    final String groupName = pendingGroup.isEmpty ? '未分组' : pendingGroup;
    int index = groups.indexWhere((g) => g.name == groupName);
    if (index < 0) {
      groups.add(LiveGroup(name: groupName, channels: <LiveChannel>[channel]));
      index = groups.length - 1;
    } else {
      groups[index] = groups[index].copyWith(
        channels: <LiveChannel>[...groups[index].channels, channel],
      );
    }
    pending = null;
  }

  for (final String rawLine in text.split('\n')) {
    final String line = rawLine.trim();
    if (line.isEmpty) {
      continue;
    }
    if (line.startsWith('#EXTM3U')) {
      if (epg.isEmpty) {
        epg = _attr(line, 'url-tvg');
      }
      if (epg.isEmpty) {
        epg = _attr(line, 'tvg-url');
      }
      // 真机样本（tv/iptv.php）用的是 `x-tvg-url=`，上游 LiveParser 也读这个键。
      if (epg.isEmpty) {
        epg = _attr(line, 'x-tvg-url');
      }
      continue;
    }
    if (line.startsWith('#EXTINF:')) {
      flush();
      pendingGroup = _attr(line, 'group-title');
      pendingUa = _attr(line, 'http-user-agent');
      pending = LiveChannel(
        name: _extinfName(line),
        number: _attr(line, 'tvg-chno'),
        logo: _attr(line, 'tvg-logo'),
        tvgId: _attr(line, 'tvg-id'),
        tvgName: _attr(line, 'tvg-name'),
        userAgent: pendingUa,
      );
      continue;
    }
    if (line.startsWith('#EXTVLCOPT:') || line.startsWith('#EXTHTTP:')) {
      final String rest = line.substring(line.indexOf(':') + 1);
      final int eq = rest.indexOf('=');
      final String key = (eq > 0 ? rest.substring(0, eq) : rest).trim();
      final String value = eq > 0 ? rest.substring(eq + 1).trim() : '';
      final LiveChannel? channel = pending;
      if (channel == null) {
        continue;
      }
      if (key.toLowerCase() == 'http-user-agent') {
        pending = channel.copyWith(userAgent: value);
      } else if (key.isNotEmpty && value.isNotEmpty) {
        pending = channel.copyWith(
          headers: <String, String>{...channel.headers, key: value},
        );
      }
      continue;
    }
    if (line.startsWith('#')) {
      continue;
    }
    if (!line.contains('://')) {
      continue;
    }
    final LiveChannel? channel = pending;
    if (channel == null) {
      continue;
    }
    final _SplitUrl split = _splitUrlAndHeaders(line);
    pending = channel.copyWith(
      urls: <String>[...channel.urls, split.url],
      headers: <String, String>{...channel.headers, ...split.headers},
    );
    flush();
  }
  flush();
  return LivePlaylist(epg: epg, groups: groups);
}

// ---------------------------------------------------------------------------
// TXT
// ---------------------------------------------------------------------------

class _SplitUrl {
  const _SplitUrl(this.url, this.headers);

  final String url;
  final Map<String, String> headers;
}

/// `http://x/a.m3u8|User-Agent=VLC&Referer=http://y` → 地址 + 头。
_SplitUrl _splitUrlAndHeaders(String value) {
  final int bar = value.indexOf('|');
  if (bar < 0) {
    return _SplitUrl(value.trim(), const <String, String>{});
  }
  final String url = value.substring(0, bar).trim();
  final String rest = value.substring(bar + 1).trim();
  final Map<String, String> headers = <String, String>{};
  if (rest.isEmpty) {
    return _SplitUrl(url, headers);
  }
  if (rest.startsWith('{')) {
    try {
      final Object? decoded = jsonDecode(rest);
      if (decoded is Map) {
        decoded.forEach((key, value) {
          if (key is String && value != null) {
            headers[key] = value.toString();
          }
        });
      }
    } on Object {
      // 头写坏了就当没有，地址本身仍然可用。
    }
    return _SplitUrl(url, headers);
  }
  for (final String pair in rest.split('&')) {
    final int eq = pair.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    headers[pair.substring(0, eq).trim()] = pair.substring(eq + 1).trim();
  }
  return _SplitUrl(url, headers);
}

LivePlaylist _parseTxt(String text) {
  final List<LiveGroup> groups = <LiveGroup>[];
  for (final String rawLine in text.split('\n')) {
    final String line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) {
      continue;
    }
    final List<String> split = line.split(',');
    final String name = split.first.trim();
    if (line.contains('#genre#')) {
      // `分组名,#genre#` —— 起一个新分组。
      groups.add(LiveGroup(name: name));
      continue;
    }
    if (split.length < 2) {
      continue;
    }
    final String body = split.sublist(1).join(',').trim();
    if (!body.contains('://')) {
      continue;
    }
    if (groups.isEmpty) {
      // 上游行为：没写分组就先建一个空分组。
      groups.add(const LiveGroup(name: ''));
    }
    final List<String> urls = <String>[];
    final Map<String, String> headers = <String, String>{};
    for (final String candidate in body.split('#')) {
      final String item = candidate.trim();
      if (!item.contains('://')) {
        continue;
      }
      final _SplitUrl splitUrl = _splitUrlAndHeaders(item);
      urls.add(splitUrl.url);
      headers.addAll(splitUrl.headers);
    }
    if (urls.isEmpty) {
      continue;
    }
    final LiveGroup last = groups.removeLast();
    groups.add(
      last.copyWith(
        channels: <LiveChannel>[
          ...last.channels,
          LiveChannel(name: name, urls: urls, headers: headers),
        ],
      ),
    );
  }
  return LivePlaylist(groups: groups);
}
