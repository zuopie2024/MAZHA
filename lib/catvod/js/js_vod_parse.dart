import 'dart:convert';

import 'package:m3_catvod/catvod/catvod_models.dart';

/// 把蜘蛛返回的 JSON 解析成 [Vod] 列表（P4：与 [JsSiteClient] 分开成独立文件，
/// 探针也要用它数条数，避免 probe ↔ client 互相 import 成环）。
List<Vod> parseVodList(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return const <Vod>[];
  }
  final Object? decoded = _tryDecode(text);
  if (decoded == null) {
    return const <Vod>[];
  }
  final Object? list = _listOf(decoded);
  if (list is! List) {
    return const <Vod>[];
  }
  final List<Vod> out = <Vod>[];
  for (final Object? item in list) {
    if (item is! Map) {
      continue;
    }
    final Map<String, dynamic> map = item.cast<String, dynamic>();
    final String id = _firstText(map, <String>['vod_id', 'id']);
    final String name = _firstText(map, <String>['vod_name', 'name', 'title']);
    if (id.isEmpty || name.isEmpty) {
      continue;
    }
    out.add(
      Vod(
        vodId: id,
        vodName: name,
        vodPic: _firstText(map, <String>['vod_pic', 'pic', 'img']),
        // 年份与类型桶要带出来：聚合搜索靠「片名+年份+类型」判断跨源同一个作品，
        // 丢了年份就只剩「同源内合并」，同一部片的两个 JS 源永远无法换源。
        vodYear: _firstText(map, <String>['vod_year', 'year']),
        typeName: _firstText(map, <String>['type_name', 'typeName']),
        vodRemarks: _firstText(map, <String>['vod_remarks', 'remarks', 'note']),
      ),
    );
  }
  return out;
}

/// 解析详情：`detailContent` 返回的条目带 `vod_play_from` / `vod_play_url`，
/// 这两个字段是后面「选线路、选集」的依据，缺了就等于详情页没有可播内容。
///
/// 认 `{"list":[one]}`、`{"data":{"list":[one]}}` 与裸对象/裸数组；
/// 取第一条（蜘蛛的详情接口本来就只回一条），认不出就返回 null —— 不造空壳。
Vod? parseVodDetail(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) {
    return null;
  }
  final Object? decoded = _tryDecode(text);
  if (decoded == null) {
    return null;
  }
  Object? first;
  final Object? list = _listOf(decoded);
  if (list is List) {
    first = list.isEmpty ? null : list.first;
  } else if (decoded is Map) {
    first = decoded;
  }
  if (first is! Map) {
    return null;
  }
  final Map<String, dynamic> map = first.cast<String, dynamic>();
  final String id = _firstText(map, <String>['vod_id', 'id']);
  final String name = _firstText(map, <String>['vod_name', 'name', 'title']);
  if (id.isEmpty || name.isEmpty) {
    return null;
  }
  return Vod(
    vodId: id,
    vodName: name,
    vodPic: _firstText(map, <String>['vod_pic', 'pic', 'img']),
    vodRemarks: _firstText(map, <String>['vod_remarks', 'remarks', 'note']),
    vodYear: _firstText(map, <String>['vod_year', 'year']),
    vodArea: _firstText(map, <String>['vod_area', 'area']),
    typeName: _firstText(map, <String>['type_name', 'typeName']),
    vodContent: _firstText(map, <String>['vod_content', 'content', 'desc']),
    vodActor: _firstText(map, <String>['vod_actor', 'actor']),
    vodDirector: _firstText(map, <String>['vod_director', 'director']),
    vodPlayFrom: _firstText(map, <String>['vod_play_from', 'play_from']),
    vodPlayUrl: _firstText(map, <String>['vod_play_url', 'play_url']),
    vodTag: _firstText(map, <String>['vod_tag', 'tag']),
  );
}

Object? _tryDecode(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

Object? _listOf(Object decoded) {
  if (decoded is List) {
    return decoded;
  }
  if (decoded is Map) {
    final Object? direct = decoded['list'];
    if (direct is List) {
      return direct;
    }
    final Object? data = decoded['data'];
    if (data is Map) {
      final Object? nested = data['list'];
      if (nested is List) {
        return nested;
      }
    }
  }
  return null;
}

String _firstText(Map<String, dynamic> map, List<String> keys) {
  for (final String key in keys) {
    final Object? value = map[key];
    if (value == null) {
      continue;
    }
    final String text = value.toString().trim();
    if (text.isNotEmpty && text != 'null') {
      return text;
    }
  }
  return '';
}
