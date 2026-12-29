import 'package:m3_catvod/catvod/catvod_models.dart';

final RegExp _tagSplit = RegExp(r'[,，/|、;；·]+');

/// 标签是否命中。空白与 null 都不做筛选。
bool lumoraVodMatchesMood(Vod vod, String? mood) {
  if (mood == null || mood.trim().isEmpty) {
    return true;
  }
  final String needle = mood.trim().toLowerCase();
  for (final String tag in _tagsOf(vod)) {
    if (tag.toLowerCase() == needle) {
      return true;
    }
  }
  return false;
}

/// 只从真实片名类型/标签中提取可选筛选词，不用示例文案凑数。
List<String> lumoraMoods(Iterable<Vod> vods, {int limit = 10}) {
  final Map<String, int> counts = <String, int>{};
  for (final Vod vod in vods) {
    for (final String tag in _tagsOf(vod)) {
      counts[tag] = (counts[tag] ?? 0) + 1;
    }
  }
  final List<String> ordered = counts.keys.toList()
    ..sort((String a, String b) {
      final int byCount = counts[b]!.compareTo(counts[a]!);
      return byCount == 0 ? a.compareTo(b) : byCount;
    });
  return ordered.where((String tag) => tag.length <= 16).take(limit).toList();
}

List<String> _tagsOf(Vod vod) {
  final Set<String> tags = <String>{};
  for (final String raw in <String>[vod.typeName, vod.vodTag]) {
    for (final String part in raw.split(_tagSplit)) {
      final String tag = part.trim();
      if (tag.isNotEmpty) {
        tags.add(tag);
      }
    }
  }
  return tags.toList(growable: false);
}

/// 元信息只拼接源实际返回的非空字段。
String lumoraVodMeta(Vod vod) {
  return <String>[
    vod.vodRemarks.trim(),
    vod.vodYear.trim(),
    vod.typeName.trim(),
    vod.vodArea.trim(),
  ].where((String value) => value.isNotEmpty).join(' · ');
}
