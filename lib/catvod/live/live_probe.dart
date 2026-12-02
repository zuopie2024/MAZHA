import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 一次直播源加载的原始事实：正文多大、按哪种形态认的、解析出什么。
///
/// 单独带上 `format` 的理由：真实订阅里确实存在「取回 200 但既不是 M3U 也不是
/// TXT」的直播地址（JSON 列表、导航页、限流页）。只说「0 个频道」会把
/// 「格式不对」和「源是空的」混成一句，用户没法据此排查。
class LiveLoad {
  const LiveLoad({
    required this.playlist,
    required this.bytes,
    required this.format,
    this.preview = '',
  });

  final LivePlaylist playlist;

  /// 正文的 UTF-8 字节数（用于说明「确实取到了东西」）。
  final int bytes;

  /// `m3u` / `txt` / `unknown`。
  final String format;

  /// 正文开头的一小段（空白折叠、截断）。认不出格式时靠它判断对方到底给的是什么。
  final String preview;
}

/// 一条直播源的诊断结论。
///
/// 为什么单独建个小模型：诊断页要回答的是「这份订阅里的直播源到底有没有内容」，
/// 而不是「请求有没有 200」。只有解析出分组与频道数，才算真的能用。
class LiveProbeSummary {
  const LiveProbeSummary({
    required this.name,
    required this.url,
    this.groups = 0,
    this.channels = 0,
    this.epg = '',
    this.bytes = 0,
    this.format = 'unknown',
    this.preview = '',
    this.error,
  });

  /// 订阅里声明的名字（可能为空串，很多源不写 name）。
  final String name;
  final String url;
  final int groups;
  final int channels;

  /// M3U 里的 `url-tvg`，没有就是空串。
  final String epg;

  /// 取回的正文大小。
  final int bytes;

  /// `m3u` / `txt` / `unknown`。
  final String format;

  /// 正文开头的一小段，认不出格式时贴在结论后面。
  final String preview;

  /// 失败原因；成功时为 null。
  final String? error;

  bool get ok => error == null;

  String get _label => name.isEmpty ? url : name;

  String get _size {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return '$bytes B';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  /// 一行结论，日志与卡片共用。
  String get summaryLine {
    if (error != null) {
      return '$_label 解析失败：$error';
    }
    if (format == 'unknown') {
      final String head = preview.isEmpty ? '' : '，开头：$preview';
      return '$_label 取到 $_size，但不是 M3U/TXT 形态'
          '（既没有 #EXTM3U 也没有 #genre#），解析不了$head';
    }
    if (channels == 0) {
      return '$_label 取到 $_size，是 $format 但没有任何频道（分组 $groups）';
    }
    final String epgText = epg.isEmpty ? '无节目单' : '有节目单';
    return '$_label $groups 个分组 · $channels 个频道 · $epgText';
  }
}

/// 跑一条直播源：取文本 → 解析 → 归拢成结论。
///
/// [loader] 由调用方注入（真机是 `CatVodRepository.loadLive`），这样测试不必碰网络。
Future<LiveProbeSummary> probeLive(
  TvBoxLive live,
  Future<LiveLoad> Function(TvBoxLive live) loader,
) async {
  try {
    final LiveLoad load = await loader(live);
    return LiveProbeSummary(
      name: live.name,
      url: live.url,
      groups: load.playlist.groups.length,
      channels: load.playlist.channelCount,
      epg: load.playlist.epg,
      bytes: load.bytes,
      format: load.format,
      preview: load.preview,
    );
  } on Object catch (error) {
    return LiveProbeSummary(name: live.name, url: live.url, error: '$error');
  }
}
