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

/// 轨道显示文案的格式化回调。
///
/// model 层不依赖 `BuildContext`、`AppStrings` 或任何 UI 类型；需要本地化时，
/// 由 UI 层把 `playerString/playerStringf` 包成这里的四个函数传进来。
class PlayerTrackFormat {
  const PlayerTrackFormat({
    required this.audioLabel,
    required this.audioDetail,
    required this.videoLabel,
    required this.videoDetail,
  });

  final String Function(VideoAudioTrack track, int index) audioLabel;
  final String Function(VideoAudioTrack track) audioDetail;
  final String Function(VideoTrack track, int index) videoLabel;
  final String Function(VideoTrack track) videoDetail;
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

  /// 读取失败时的**真实原因**（空串表示读取成功）。
  ///
  /// 内核未就绪 / 轨道失效这类自身状态用稳定错误码
  /// [playerTrackNotReady] / [playerTrackExpired] 表示，展示前由 UI 映射文案；
  /// 其它情况直接是内核异常的 `toString()`，UI 原样显示。
  final String audioError;
  final String videoError;

  bool get hasAudio => audio.isNotEmpty;
  bool get hasVideo => video.isNotEmpty;

  /// 当前选中的音轨；内核没有 selected 时返回 null（不默认第一条）。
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

  bool get canSwitchAudio => audioSupported && audio.length > 1;
  bool get canSwitchVideo => videoSupported && video.length > 1;
}

/// 兜底格式化：不产生任何自然语言，只回退到内核原始 label 与中性缩写。
///
/// UI 场景一律传 [PlayerTrackFormat]；这个兜底只用于非 UI 调用（测试、日志）。
final PlayerTrackFormat neutralTrackFormat = PlayerTrackFormat(
  audioLabel: (VideoAudioTrack track, int index) {
    final String? label = track.label?.trim();
    if (label != null && label.isNotEmpty) {
      return label;
    }
    final String? lang = track.language?.trim();
    if (lang != null && lang.isNotEmpty && lang != 'und') {
      return '#$index ($lang)';
    }
    return '#$index';
  },
  audioDetail: _neutralAudioDetail,
  videoLabel: (VideoTrack track, int index) {
    final int? w = track.width;
    final int? h = track.height;
    if (w != null && h != null && w > 0 && h > 0) {
      return '${h}p ($w×$h)';
    }
    final String? label = track.label?.trim();
    if (label != null && label.isNotEmpty) {
      return label;
    }
    return '#$index';
  },
  videoDetail: _neutralVideoDetail,
);

String _neutralAudioDetail(VideoAudioTrack track) {
  final List<String> parts = <String>[];
  final String? lang = track.language?.trim();
  if (lang != null && lang.isNotEmpty) {
    parts.add(lang);
  }
  final int? channels = track.channelCount;
  if (channels != null && channels > 0) {
    parts.add('${channels}ch');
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

String _neutralVideoDetail(VideoTrack track) {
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

/// 读一次轨道与能力；任何异常都收敛成 `*Error` 文本，不抛出。
///
/// 传入 [PlayerTrackFormat] 时由它负责显示文案；不传则用 [neutralTrackFormat]。
Future<PlayerTracks> readPlayerTracks(
  VideoPlayerController? controller, {
  PlayerTrackFormat? format,
}) async {
  final PlayerTrackFormat fmt = format ?? neutralTrackFormat;
  if (controller == null) {
    return const PlayerTracks(
      audioError: playerTrackNotReady,
      videoError: playerTrackNotReady,
    );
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
            label: fmt.audioLabel(raw[i], i + 1),
            detail: fmt.audioDetail(raw[i]),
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
            label: fmt.videoLabel(raw[i], i + 1),
            detail: fmt.videoDetail(raw[i]),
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

/// 轨道切换：按 id 交给内核，成功后返回刷新过的轨道快照。
///
/// 失败时把异常原样收敛进 `*Error`，由 UI 直接展示真实原因。
Future<PlayerTracks> selectAudioTrackById(
  VideoPlayerController? controller,
  String id, {
  PlayerTrackFormat? format,
}) async {
  if (controller == null) {
    return const PlayerTracks(audioError: playerTrackNotReady);
  }
  try {
    await controller.selectAudioTrack(id);
  } catch (error) {
    return PlayerTracks(audioSupported: true, audioError: '$error');
  }
  return readPlayerTracks(controller, format: format);
}

/// 视频轨切换：内核要求按轨迹对象选择，先按 id 映射回对象再调用。
Future<PlayerTracks> selectVideoTrackById(
  VideoPlayerController? controller,
  String id, {
  PlayerTrackFormat? format,
}) async {
  if (controller == null) {
    return const PlayerTracks(videoError: playerTrackNotReady);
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
      return const PlayerTracks(
        videoSupported: true,
        videoError: playerTrackExpired,
      );
    }
    await controller.selectVideoTrack(target);
  } catch (error) {
    return PlayerTracks(videoSupported: true, videoError: '$error');
  }
  return readPlayerTracks(controller, format: format);
}

/// 内核尚未就绪的稳定错误码（展示前映射 `player.p67`）。
const String playerTrackNotReady = 'player_not_ready';

/// 轨道已失效的稳定错误码（展示前映射 `player.p68`）。
const String playerTrackExpired = 'track_expired';
