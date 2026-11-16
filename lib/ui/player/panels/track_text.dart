import 'package:video_player/video_player.dart';

import '../../../l10n/app_strings.dart';
import '../../../l10n/player_option_strings.dart';
import '../controller/player_orientation.dart';
import '../controller/player_tracks.dart';

/// 播放器「选项面板」的文案映射层。
///
/// 只做一件事：把 model 层的**原始数据**（label / language / 声道数 / 码率 /
/// 分辨率 / 轨道序号）与状态，按当前语言拼成用户可见文本。
/// 这里不持有任何播放状态，也不参与轨道切换逻辑。
String orientationLabelOf(PlayerOrientationPolicy policy, AppStrings s) {
  return switch (policy) {
    PlayerOrientationPolicy.follow => playerString(s, 'player.p53'),
    PlayerOrientationPolicy.freeze => playerString(s, 'player.p54'),
    PlayerOrientationPolicy.lockLandscape => playerString(s, 'player.p55'),
    PlayerOrientationPolicy.lockPortrait => playerString(s, 'player.p56'),
  };
}

/// 音轨摘要：不支持读取 / 读取失败 / 无可用轨道 / N 条 / 当前轨道名。
String audioSummaryOf(PlayerTracks tracks, AppStrings s) {
  if (!tracks.audioSupported) {
    return playerString(s, 'player.p57');
  }
  if (tracks.audioError.isNotEmpty) {
    return playerString(s, 'player.p58');
  }
  if (tracks.audio.isEmpty) {
    return playerString(s, 'player.p59');
  }
  final PlayerTrackOption? cur = tracks.currentAudio;
  if (cur == null) {
    return playerStringf(s, 'player.p60', <String, String>{
      'count': '${tracks.audio.length}',
    });
  }
  return cur.label;
}

String videoSummaryOf(PlayerTracks tracks, AppStrings s) {
  if (!tracks.videoSupported) {
    return playerString(s, 'player.p57');
  }
  if (tracks.videoError.isNotEmpty) {
    return playerString(s, 'player.p58');
  }
  if (tracks.video.isEmpty) {
    return playerString(s, 'player.p59');
  }
  final PlayerTrackOption? cur = tracks.currentVideo;
  if (cur == null) {
    return playerStringf(s, 'player.p60', <String, String>{
      'count': '${tracks.video.length}',
    });
  }
  return cur.label;
}

/// 音轨显示名：内核自带 label 优先，其次「音轨 N（lang）」，最后「音轨 N」。
String audioTrackLabelOf(VideoAudioTrack track, int index, AppStrings s) {
  final String? label = track.label?.trim();
  if (label != null && label.isNotEmpty) {
    return label;
  }
  final String? lang = track.language?.trim();
  if (lang != null && lang.isNotEmpty && lang != 'und') {
    return playerStringf(s, 'player.p61', <String, String>{
      'index': '$index',
      'lang': lang,
    });
  }
  return playerStringf(s, 'player.p62', <String, String>{'index': '$index'});
}

/// 音轨副标题：语言 · 声道 · 码率 · 编解码。
String audioTrackDetailOf(VideoAudioTrack track, AppStrings s) {
  final List<String> parts = <String>[];
  final String? lang = track.language?.trim();
  if (lang != null && lang.isNotEmpty) {
    parts.add(lang);
  }
  final int? channels = track.channelCount;
  if (channels != null && channels > 0) {
    if (channels == 1) {
      parts.add(playerString(s, 'player.p63'));
    } else if (channels == 2) {
      parts.add(playerString(s, 'player.p64'));
    } else {
      parts.add(playerStringf(s, 'player.p65', <String, String>{
        'count': '$channels',
      }));
    }
  }
  final int? bitrate = track.bitrate;
  if (bitrate != null && bitrate > 0) {
    parts.add('${(bitrate / 1000).round()} kbps');
  }
  final String? codec = track.codec?.trim();
  if (codec != null && codec.isNotEmpty) {
    parts.add(codec);
  }
  return parts.join(' · ');
}

/// 视频轨显示名：分辨率优先，其次内核 label，最后「视频轨 N」。
String videoTrackLabelOf(VideoTrack track, int index, AppStrings s) {
  final int? w = track.width;
  final int? h = track.height;
  if (w != null && h != null && w > 0 && h > 0) {
    return '${h}p（$w×$h）';
  }
  final String? label = track.label?.trim();
  if (label != null && label.isNotEmpty) {
    return label;
  }
  return playerStringf(s, 'player.p66', <String, String>{'index': '$index'});
}

String videoTrackDetailOf(VideoTrack track, AppStrings s) {
  final List<String> parts = <String>[];
  final int? bitrate = track.bitrate;
  if (bitrate != null && bitrate > 0) {
    parts.add('${(bitrate / 1000).round()} kbps');
  }
  final double? fps = track.frameRate;
  if (fps != null && fps > 0) {
    parts.add('${fps.toStringAsFixed(fps == fps.roundToDouble() ? 0 : 2)} fps');
  }
  final String? codec = track.codec?.trim();
  if (codec != null && codec.isNotEmpty) {
    parts.add(codec);
  }
  return parts.join(' · ');
}

/// 交给 model 的格式化回调集合（model 不依赖 UI / 语言）。
PlayerTrackFormat playerTrackFormatOf(AppStrings s) {
  return PlayerTrackFormat(
    audioLabel: (VideoAudioTrack track, int index) =>
        audioTrackLabelOf(track, index, s),
    audioDetail: (VideoAudioTrack track) => audioTrackDetailOf(track, s),
    videoLabel: (VideoTrack track, int index) =>
        videoTrackLabelOf(track, index, s),
    videoDetail: (VideoTrack track) => videoTrackDetailOf(track, s),
  );
}
