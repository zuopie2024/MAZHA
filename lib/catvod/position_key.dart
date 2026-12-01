import 'package:m3_catvod/catvod/pan_identity.dart';

/// 播放进度的存储键（**唯一实现**）。
///
/// 之前这段逻辑只写在 `lib/ui/player/player_view.dart` 里，
/// 详情页想读「这部作品上次看到第几集」就必须把同样的字符串再拼一次——
/// 拼错一个分隔符就会永远读不到进度，而且不会有任何报错。
/// 所以抽成纯函数，播放器与详情页共用。
///
/// 规则（与播放器既有行为一致，不能改，改了历史进度全失效）：
/// - 网盘直链：`quark|<canonical id>`（夸克/UC 同族，靠 `panCanonicalId` 归一）
/// - 普通站源：`<siteKey>|<flag>|<episodeUrl>`
String playbackPositionKey({
  required String siteKey,
  required String flag,
  required String episodeUrl,
}) {
  final String? panKey = panCanonicalId(episodeUrl);
  if (panKey != null) {
    return 'quark|$panKey';
  }
  return legacyPlaybackPositionKey(
    siteKey: siteKey,
    flag: flag,
    episodeUrl: episodeUrl,
  );
}

/// 老键（不区分网盘）：用于兼容旧版本写下的进度记录。
String legacyPlaybackPositionKey({
  required String siteKey,
  required String flag,
  required String episodeUrl,
}) => '$siteKey|$flag|$episodeUrl';
