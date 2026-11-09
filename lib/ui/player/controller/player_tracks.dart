import 'package:video_player/video_player.dart';

/// 一条可切换轨道（音轨 / 视频轨）的只读描述。
///
/// 只承载「内核真实返回」的信息，字段缺就是缺，不补默认值、不猜语言。
class PlayerTrackOption {
  const PlayerTrackOption({
    required this.id,
    required this.label,
    required this.selected,
    this.detail = '',
  });

  final String id;
  final String label;
  final bool selected;

  /// 次要信息（语言 / 声道 / 码率 / 分辨率），可为空串。
  final String detail;
}

/// 一次读取的轨道快照。
class PlayerTracks {
  const PlayerTracks({
    this.audio = const <PlayerTrackOption>[],
    this.video = const <PlayerTrackOption>[],
    this.audioSupported = false,
    this.videoSupported = false,
    this.audioError = '',
    this.videoError = '',
  });

  final List<PlayerTrackOption> audio;
  final List<PlayerTrackOption> video;
  final bool audioSupported;
  final bool videoSupported;

  /// 读取失败时的真实原因（空串表示读取成功）。
  final String audioError;
  final String videoError;

  bool get hasAudio => audio.isNotEmpty;
  bool get hasVideo => video.isNotEmpty;

  /// 当前选中的音轨；内核没标 selected 时返回 null（不猜第一条）。
  PlayerTrackOption? get currentAudio {
    for (final PlayerTrackOption t in audio) {
      if (t.selected) {
        return t;
      }
    }
    return null;
  }

  PlayerTrackOption? get currentVideo {
    for (final PlayerTrackOption t in video) {
      if (t.selected) {
        return t;
      }
    }
    return null;
  }

  /// 面板/胶囊上的一句话摘要（真实计数，不美化）。
  String get audioSummary {
    if (!audioSupported) {
      return '不支持读取';
    }
    if (audioError.isNotEmpty) {
      return '读取失败';
    }
    if (audio.isEmpty) {
      return '无可用轨道';
    }
    final PlayerTrackOption? cur = currentAudio;
    return cur == null ? '${audio.length} 条' : cur.label;
  }

  String get videoSummary {
    if (!videoSupported) {
      return '不支持读取';
    }
    if (videoError.isNotEmpty) {
      return '读取失败';
    }
    if (video.isEmpty) {
      return '无可用轨道';
    }
    final PlayerTrackOption? cur = currentVideo;
    return cur == null ? '${video.length} 条' : cur.label;
  }

  bool get canSwitchAudio => audioSupported && audio.length > 1;
  bool get canSwitchVideo => videoSupported && video.length > 1;
}

/// 音轨显示名：优先内核给的 label，其次语言码，最后回落到 id 尾部。
String audioTrackLabel(VideoAudioTrack track, int index) {
  final String? label = track.label?.trim();
  if (label != null && label.isNotEmpty) {
    return label;
  }
  final String? lang = track.language?.trim();
  if (lang != null && lang.isNotEmpty && lang != 'und') {
    return '音轨 $index（$lang）';
  }
  return '音轨 $index';
}

/// 音轨次要信息：语言 / 声道 / 码率 / 编解码，逐项有才拼。
String audioTrackDetail(VideoAudioTrack track) {
  final List<String> parts = <String>[];
  final String? lang = track.language?.trim();
  if (lang != null && lang.isNotEmpty) {
    parts.add(lang);
  }
  final int? channels = track.channelCount;
  if (channels != null && channels > 0) {
    parts.add(channels == 1 ? '单声道' : (channels == 2 ? '立体声' : '$channels 声道'));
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

/// 视频轨显示名：分辨率优先（这是用户真正关心的），其次 label，最后序号。
String videoTrackLabel(VideoTrack track, int index) {
  final int? w = track.width;
  final int? h = track.height;
  if (w != null && h != null && w > 0 && h > 0) {
    return '${h}p（$w×$h）';
  }
  final String? label = track.label?.trim();
  if (label != null && label.isNotEmpty) {
    return label;
  }
  return '视频轨 $index';
}

String videoTrackDetail(VideoTrack track) {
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

/// 读一次轨道。任何异常都收敛成 `*Error` 文本，不向上抛——
/// 轨道是「附加信息」，读不到不能让正在播放的画面崩掉。
Future<PlayerTracks> readPlayerTracks(VideoPlayerController? controller) async {
  if (controller == null) {
    return const PlayerTracks(audioError: '播放器尚未就绪', videoError: '播放器尚未就绪');
  }
  bool audioSupported = false;
  bool videoSupported = false;
  try {
    audioSupported = controller.isAudioTrackSupportAvailable();
  } catch (_) {
    audioSupported = false;
  }
  try {
    videoSupported = controller.isVideoTrackSupportAvailable();
  } catch (_) {
    videoSupported = false;
  }

  List<PlayerTrackOption> audio = const <PlayerTrackOption>[];
  String audioError = '';
  if (audioSupported) {
    try {
      final List<VideoAudioTrack> raw = await controller.getAudioTracks();
      audio = <PlayerTrackOption>[
        for (int i = 0; i < raw.length; i++)
          PlayerTrackOption(
            id: raw[i].id,
            label: audioTrackLabel(raw[i], i + 1),
            detail: audioTrackDetail(raw[i]),
            selected: raw[i].isSelected,
          ),
      ];
    } catch (error) {
      audioError = '$error';
    }
  }

  List<PlayerTrackOption> video = const <PlayerTrackOption>[];
  String videoError = '';
  if (videoSupported) {
    try {
      final List<VideoTrack> raw = await controller.getVideoTracks();
      video = <PlayerTrackOption>[
        for (int i = 0; i < raw.length; i++)
          PlayerTrackOption(
            id: raw[i].id,
            label: videoTrackLabel(raw[i], i + 1),
            detail: videoTrackDetail(raw[i]),
            selected: raw[i].isSelected,
          ),
      ];
    } catch (error) {
      videoError = '$error';
    }
  }

  return PlayerTracks(
    audio: audio,
    video: video,
    audioSupported: audioSupported,
    videoSupported: videoSupported,
    audioError: audioError,
    videoError: videoError,
  );
}

/// 切换音轨：按 id 走内核，成功后返回刷新过的轨道快照。
///
/// 失败时不吞异常语义——返回的 `audioError` 里有真实原因，UI 直接显示。
Future<PlayerTracks> selectAudioTrackById(
  VideoPlayerController? controller,
  String id,
) async {
  if (controller == null) {
    return const PlayerTracks(audioError: '播放器尚未就绪');
  }
  try {
    await controller.selectAudioTrack(id);
  } catch (error) {
    return PlayerTracks(audioSupported: true, audioError: '$error');
  }
  return readPlayerTracks(controller);
}

/// 切换视频轨：内核要的是轨迹对象，先把 id 映射回对象再调用。
Future<PlayerTracks> selectVideoTrackById(
  VideoPlayerController? controller,
  String id,
) async {
  if (controller == null) {
    return const PlayerTracks(videoError: '播放器尚未就绪');
  }
  try {
    final List<VideoTrack> raw = await controller.getVideoTracks();
    VideoTrack? target;
    for (final VideoTrack t in raw) {
      if (t.id == id) {
        target = t;
        break;
      }
    }
    if (target == null) {
      return const PlayerTracks(videoSupported: true, videoError: '轨道已失效，请重新打开面板');
    }
    await controller.selectVideoTrack(target);
  } catch (error) {
    return PlayerTracks(videoSupported: true, videoError: '$error');
  }
  return readPlayerTracks(controller);
}
