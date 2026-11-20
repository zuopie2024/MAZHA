/// CatVod 数据模型：字段名与内核返回的 JSON 一一对应（snake_case 原样保留），
/// 不做任何猜测性改名，方便对着 TVBox 的接口文档排查。
library;

import 'dart:convert';

import 'package:m3_catvod/catvod/media_plan.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';

/// 线路的取址方式（E-W1：三轴分离 —— 取址方式 / 网盘提供商 / 槽位）。
///
/// 站源给的线路名同时混了三件事：**怎么取址**（转存/分享/代理/直链）、
/// **哪个网盘**（见 `PanProvider`）、**第几个槽位**（`#01`）。
/// 过去把三者压成一个显示名（`轉存原畫` → `夸父原`、`代理普畫` → `嘟嘟无限`），
/// 结果同一条线在详情页与播放页显示不同名字，还把代理线路伪装成百度网盘。
/// 现在只解析、不改名。
enum EpisodeLineMode {
  /// 转存到自己盘再播。
  transfer,

  /// 直接播分享链。
  share,

  /// 走代理取址。
  proxy,

  /// 直链。
  direct,

  /// 认不出来的名字。
  unknown,
}

/// 从线路名里解析「怎么取址」。
EpisodeLineMode episodeLineModeOf(String name) {
  final String text = name.toLowerCase();
  if (text.contains('轉存') || text.contains('转存') || text.contains('save')) {
    return EpisodeLineMode.transfer;
  }
  if (text.contains('分享') || text.contains('share')) {
    return EpisodeLineMode.share;
  }
  if (text.contains('代理') || text.contains('proxy')) {
    return EpisodeLineMode.proxy;
  }
  if (text.contains('直链') || text.contains('direct') || text.contains('m3u8')) {
    return EpisodeLineMode.direct;
  }
  return EpisodeLineMode.unknown;
}


class Vod {
  const Vod({
    required this.vodId,
    required this.vodName,
    this.vodPic = '',
    this.vodRemarks = '',
    this.vodYear = '',
    this.vodArea = '',
    this.typeName = '',
    this.vodContent = '',
    this.vodActor = '',
    this.vodDirector = '',
    this.vodPlayFrom = '',
    this.vodPlayUrl = '',
    this.vodTag = '',
  });

  final String vodId;
  final String vodName;
  final String vodPic;
  final String vodRemarks;
  final String vodYear;
  final String vodArea;
  final String typeName;
  final String vodContent;
  final String vodActor;
  final String vodDirector;
  final String vodPlayFrom;
  final String vodPlayUrl;
  final String vodTag;

  factory Vod.fromJson(Map<String, dynamic> json) => Vod(
    vodId: _str(json['vod_id']),
    vodName: _str(json['vod_name']),
    vodPic: _str(json['vod_pic']),
    vodRemarks: _str(json['vod_remarks']),
    vodYear: _str(json['vod_year']),
    vodArea: _str(json['vod_area']),
    typeName: _str(json['type_name']),
    vodContent: _str(json['vod_content']),
    vodActor: _str(json['vod_actor']),
    vodDirector: _str(json['vod_director']),
    vodPlayFrom: _str(json['vod_play_from']),
    vodPlayUrl: _str(json['vod_play_url']),
    vodTag: _str(json['vod_tag']),
  );

  /// `vod_play_from` = `flag1$$$flag2`，`vod_play_url` = `名$地址#名$地址`。
  /// 有的源用 `#` 结尾或空段，解析时全部过滤掉。
  List<EpisodeGroup> get episodeGroups {
    final froms = vodPlayFrom.split(r'$$$');
    final urls = vodPlayUrl.split(r'$$$');
    final groups = <EpisodeGroup>[];
    for (var i = 0; i < urls.length; i++) {
      final rawFlag = i < froms.length && froms[i].trim().isNotEmpty
          ? froms[i].trim()
          : '线路${i + 1}';
      // 云盘类源的 flag 常带槽位后缀（轉存原畫#01 / 分享原畫#02），#01 是槽位而不是集名：
      // 线路名只留主名，槽位并进选集名。
      final rawSlot = RegExp(r'#(\d+)$').firstMatch(rawFlag)?.group(1) ?? '';
      final slot = rawSlot.isEmpty ? '' : (int.tryParse(rawSlot) ?? 0).toString();
      // E-W1：线路名保持站源原样（只剥槽位后缀），不再映射成 FongMi 别名。
      final flag = rawFlag.replaceAll(RegExp(r'#\d+$'), '').trim();
      final episodes = <Episode>[];
      for (final raw in urls[i].split('#')) {
        if (raw.trim().isEmpty) {
          continue;
        }
        final at = raw.indexOf(r'$');
        if (at == -1) {
          episodes.add(
            Episode(
              name: slot.isEmpty ? raw.trim() : '$flag $slot',
              url: raw.trim(),
            ),
          );
        } else {
          final name = raw.substring(0, at).trim();
          episodes.add(
            Episode(
              name: name.isEmpty && slot.isNotEmpty ? slot : name,
              url: raw.substring(at + 1).trim(),
            ),
          );
        }
      }
      if (episodes.isNotEmpty) {
        groups.add(EpisodeGroup(
          flag: rawFlag,
          label: slot.isEmpty ? flag : '$flag $slot',
          episodes: episodes,
          lineName: flag,
          slot: slot,
          mode: episodeLineModeOf(flag),
          sampleUrl: episodes.first.url,
        ));
      }
    }
    return groups;
  }
  /// 用新的选集组替换（云盘源把占位集换成真实文件时用）。
  Vod withEpisodes(List<EpisodeGroup> groups) {
    final String from = groups.map((EpisodeGroup g) => g.flag).join(r'$$$');
    final String urls = groups
        .map((EpisodeGroup g) =>
            g.episodes.map((Episode e) => '${e.name}\$${e.url}').join('#'))
        .join(r'$$$');
    return Vod(
      vodId: vodId,
      vodName: vodName,
      vodPic: vodPic,
      vodRemarks: vodRemarks,
      vodYear: vodYear,
      vodArea: vodArea,
      typeName: typeName,
      vodContent: vodContent,
      vodActor: vodActor,
      vodDirector: vodDirector,
      vodPlayFrom: from,
      vodPlayUrl: urls,
      vodTag: vodTag,
    );
  }
}

class Episode {
  const Episode({required this.name, required this.url});

  final String name;
  final String url;
}

class EpisodeGroup {
  const EpisodeGroup({
    required this.flag,
    required this.episodes,
    String? label,
    String? lineName,
    this.slot = '',
    this.mode = EpisodeLineMode.unknown,
    this.sampleUrl = '',
  })  : label = label ?? flag,
        lineName = lineName ?? flag;

  /// 传给 spider 的原始 flag（例：`轉存原畫#01`），不能改。
  final String flag;

  /// 只用于 UI 显示（例：`轉存原畫 1`）。
  ///
  /// E-W1 起不再是伪造的网盘别名，与 [flag] 去槽位后一致，详情页/播放页同源。
  final String label;

  /// 去掉槽位后缀的线路主名（例：`轉存原畫`），provider 识别与日志用。
  final String lineName;

  /// 槽位（`#01` → `1`），空串表示站源没给槽位。
  final String slot;

  /// 取址方式（转存/分享/代理/直链）。
  final EpisodeLineMode mode;

  /// 首集的取址目标，用于 provider 识别（可能是 `quark://…` 或分享链接）。
  final String sampleUrl;

  /// 这条线路的网盘提供商识别结果。
  PanDetection get pan =>
      detectPanProvider(id: sampleUrl, lineName: lineName);

  final List<Episode> episodes;
}

class VodCategory {
  const VodCategory({required this.typeId, required this.typeName});

  final String typeId;
  final String typeName;

  factory VodCategory.fromJson(Map<String, dynamic> json) => VodCategory(
    typeId: _str(json['type_id']),
    typeName: _str(json['type_name']),
  );
}

class FilterGroup {
  const FilterGroup({required this.key, required this.name, required this.values});

  final String key;
  final String name;
  final List<FilterValue> values;

  factory FilterGroup.fromJson(Map<String, dynamic> json) => FilterGroup(
    key: _str(json['key']),
    name: _str(json['name']),
    values: [
      for (final value in _list(json['value']))
        FilterValue(
          name: _str(value['n']),
          value: _str(value['v']),
        ),
    ],
  );
}

class FilterValue {
  const FilterValue({required this.name, required this.value});

  final String name;
  final String value;
}

/// `homeContent` 的完整返回（分类 + 推荐 + 该源的筛选器）。
class HomeContent {
  const HomeContent({
    this.categories = const [],
    this.list = const [],
    this.filters = const {},
  });

  final List<VodCategory> categories;
  final List<Vod> list;
  final Map<String, List<FilterGroup>> filters;

  factory HomeContent.fromJson(Map<String, dynamic> json) {
    // 各源形态差别很大：class/list/filters 可能在顶层、在 data/result 里，
    // 也可能被字符串化（"class":"[{...}]"）。这里统一挖出来。
    final rawClass = _dig(json, const ['class', 'classes', 'type']);
    final rawList = _dig(json, const ['list', 'videos', 'vodList']);
    final rawFilters = _digRaw(json, const ['filters', 'filter']);
    return HomeContent(
      categories: [
        for (final item in _list(rawClass)) VodCategory.fromJson(item),
      ],
      list: [
        for (final item in _list(rawList)) Vod.fromJson(item),
      ],
      filters: rawFilters is Map
          ? {
              for (final entry in rawFilters.entries)
                entry.key.toString(): [
                  for (final group in _list(entry.value))
                    FilterGroup.fromJson(group),
                ],
            }
          : const {},
    );
  }
}

/// 在顶层 + data/result/body 两三层里找某个键，自动解字符串化的 JSON。
Object? _dig(Map<String, dynamic> json, List<String> keys) {
  dynamic probe = json;
  for (var depth = 0; depth < 4; depth++) {
    final value = _digRaw(probe, keys);
    if (value is List && value.isNotEmpty) {
      return value;
    }
    if (probe is! Map) {
      break;
    }
    final map = probe.cast<String, dynamic>();
    probe = _decodeMaybe(map['data'] ?? map['result'] ?? map['body']);
  }
  return null;
}

/// 只取原始值（不要求非空），用于 filters 这种对象。
Object? _digRaw(Object? source, List<String> keys) {
  var probe = _decodeMaybe(source);
  for (var depth = 0; depth < 4; depth++) {
    if (probe is! Map) {
      return null;
    }
    final map = probe.cast<String, dynamic>();
    for (final key in keys) {
      final value = _decodeMaybe(map[key]);
      if (value != null) {
        return value;
      }
    }
    probe = _decodeMaybe(map['data'] ?? map['result'] ?? map['body']);
  }
  return null;
}

/// 字符串形式的 JSON 先解一层；其它类型原样返回。
Object? _decodeMaybe(Object? value) {
  if (value is String) {
    final text = value.trim();
    if (text.startsWith('[') || text.startsWith('{')) {
      try {
        return jsonDecode(text);
      } on Object {
        return value;
      }
    }
  }
  return value;
}

class CategoryContent {
  const CategoryContent({
    required this.page,
    required this.pageCount,
    required this.limit,
    required this.total,
    required this.list,
  });

  final int page;
  final int pageCount;
  final int limit;
  final int total;
  final List<Vod> list;

  bool get hasMore => page < pageCount;

  factory CategoryContent.fromJson(Map<String, dynamic> json) =>
      CategoryContent(
        page: int.tryParse(_str(json['page'])) ?? 1,
        pageCount: int.tryParse(_str(json['pagecount'])) ?? 1,
        limit: int.tryParse(_str(json['limit'])) ?? 0,
        total: int.tryParse(_str(json['total'])) ?? 0,
        list: [
          for (final item in _list(json['list'])) Vod.fromJson(item),
        ],
      );
}

/// `playerContent` 返回：`parse=0` 直连，`parse=1` 需要嗅探/解析器。
class PlayerContent {
  const PlayerContent({
    required this.parse,
    required this.url,
    this.header = const {},
    this.playUrl = '',
    this.jx = '',
    this.transport,
  });

  final int parse;
  final String url;
  final Map<String, String> header;
  final String playUrl;
  final String jx;

  /// C3：这条地址的传输计划（是否需要代理、Range、有效期、刷新来源）。
  ///
  /// 由 `CatVodRepository.player` 填；解析/嗅探都算不出计划时为 null（老路径不变）。
  final MediaTransportPlan? transport;

  bool get isDirect => parse == 0;

  /// 嗅探到真实媒体流后，把它当作直连地址播放（parse 归零）。
  PlayerContent withResolvedUrl(String resolved) => PlayerContent(
    parse: 0,
    url: resolved,
    header: header,
    playUrl: playUrl,
    jx: jx,
    transport: transport,
  );

  /// C1：地址换成代理地址后更新计划与 url，其余字段原样。
  PlayerContent withProxiedUrl(String proxied) => PlayerContent(
    parse: parse,
    url: proxied,
    header: header,
    playUrl: playUrl,
    jx: jx,
    transport: transport?.withUrl(proxied),
  );

  PlayerContent withTransport(MediaTransportPlan plan) => PlayerContent(
    parse: parse,
    url: url,
    header: header,
    playUrl: playUrl,
    jx: jx,
    transport: plan,
  );

  factory PlayerContent.fromJson(Map<String, dynamic> json) {
    final header = json['header'];
    return PlayerContent(
      parse: int.tryParse(_str(json['parse'])) ?? 0,
      url: _str(json['url']),
      playUrl: _str(json['playUrl']),
      jx: _str(json['jx']),
      header: header is Map
          ? {
              for (final entry in header.entries)
                entry.key.toString(): entry.value.toString(),
            }
          : const {},
    );
  }
}

String _str(Object? value) => value?.toString() ?? '';

List<Map<String, dynamic>> _list(Object? value) {
  if (value is! List) {
    return const [];
  }
  return [
    for (final item in value)
      if (item is Map) item.cast<String, dynamic>(),
  ];
}
