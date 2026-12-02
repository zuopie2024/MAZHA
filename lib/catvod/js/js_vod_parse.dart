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
      ),
    );
  }
  return out;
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
