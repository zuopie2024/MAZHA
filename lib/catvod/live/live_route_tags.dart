import 'package:m3_catvod/catvod/live/live_parser.dart';

/// 同名频道在一份播放列表里出现多次时，给每一条一个可区分的标签。
///
/// 为什么需要：真机上「央视频道」里 CCTV1 会连着出现两次 —— 不是解析重复，而是
/// 播放列表本身就给了两条**不同 URL** 的入口（备用流）。两条都保留是对的（一条
/// 挂了还能换另一条），但如果界面上两行的名字和副标题完全一样，用户既分不清、
/// 也会以为是渲染 bug。这里只做标注，不合并、不删除任何一条。
///
/// 返回与 [channels] 等长的列表：只有一个同名频道时为 `null`，否则
/// `源 1/2`、`源 2/2` 这样的序号标签（瓦片只有 168×56dp，标签要短）。
List<String?> liveRouteTags(List<LiveChannel> channels) {
  final Map<String, int> totals = <String, int>{};
  for (final LiveChannel channel in channels) {
    final String key = channel.name.trim();
    totals[key] = (totals[key] ?? 0) + 1;
  }
  final Map<String, int> seen = <String, int>{};
  return <String?>[
    for (final LiveChannel channel in channels)
      if ((totals[channel.name.trim()] ?? 0) <= 1)
        null
      else
        () {
          final String key = channel.name.trim();
          final int index = (seen[key] ?? 0) + 1;
          seen[key] = index;
          return '源 $index/${totals[key]}';
        }(),
  ];
}
