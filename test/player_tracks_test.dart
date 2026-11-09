import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:video_player/video_player.dart';

void main() {
  group('轨道显示名', () {
    test('音轨优先用内核 label，其次语言码，最后序号', () {
      expect(
        audioTrackLabel(
          const VideoAudioTrack(id: 'a1', label: '国语', language: 'zh', isSelected: true),
          1,
        ),
        '国语',
      );
      expect(
        audioTrackLabel(
          const VideoAudioTrack(id: 'a2', label: null, language: 'ja', isSelected: false),
          2,
        ),
        '音轨 2（ja）',
      );
      expect(
        audioTrackLabel(
          const VideoAudioTrack(id: 'a3', label: null, language: 'und', isSelected: false),
          3,
        ),
        '音轨 3',
      );
    });

    test('音轨次要信息按有才拼，不造假字段', () {
      expect(
        audioTrackDetail(
          const VideoAudioTrack(
            id: 'a1',
            label: 'x',
            language: 'zh',
            isSelected: true,
            channelCount: 2,
            bitrate: 128000,
            codec: 'aac',
          ),
        ),
        'zh · 立体声 · 128 kbps · aac',
      );
      expect(
        audioTrackDetail(
          const VideoAudioTrack(id: 'a2', label: null, language: null, isSelected: false),
        ),
        '',
      );
    });

    test('视频轨用分辨率命名，缺分辨率才退回 label / 序号', () {
      expect(
        videoTrackLabel(
          const VideoTrack(id: '0_1', isSelected: true, width: 1920, height: 1080, label: 'high'),
          1,
        ),
        '1080p（1920×1080）',
      );
      expect(
        videoTrackLabel(const VideoTrack(id: '0_2', isSelected: false, label: '720p'), 2),
        '720p',
      );
      expect(
        videoTrackLabel(const VideoTrack(id: '0_3', isSelected: false), 3),
        '视频轨 3',
      );
    });
  });

  group('PlayerTracks 摘要与可切换判定', () {
    const PlayerTracks unsupported = PlayerTracks();
    const PlayerTracks empty = PlayerTracks(audioSupported: true, videoSupported: true);
    const PlayerTracks single = PlayerTracks(
      audioSupported: true,
      videoSupported: true,
      audio: <PlayerTrackOption>[
        PlayerTrackOption(id: 'a1', label: '国语', selected: true),
      ],
      video: <PlayerTrackOption>[
        PlayerTrackOption(id: 'v1', label: '1080p', selected: true),
      ],
    );
    const PlayerTracks dual = PlayerTracks(
      audioSupported: true,
      videoSupported: true,
      audio: <PlayerTrackOption>[
        PlayerTrackOption(id: 'a1', label: '国语', selected: false),
        PlayerTrackOption(id: 'a2', label: '粤语', selected: true),
      ],
    );

    test('不支持 / 无轨道 / 有选中项三种摘要互不相同', () {
      expect(unsupported.audioSummary, '不支持读取');
      expect(empty.audioSummary, '无可用轨道');
      expect(single.audioSummary, '国语');
      expect(dual.audioSummary, '粤语');
      expect(unsupported.audioSummary, isNot(equals(empty.audioSummary)));
    });

    test('读取失败要显性化，不冒充空列表', () {
      const PlayerTracks failed =
          PlayerTracks(audioSupported: true, audioError: 'PlatformException');
      expect(failed.audioSummary, '读取失败');
    });

    test('只有多于一条时才认为「可切换」', () {
      expect(unsupported.canSwitchAudio, isFalse);
      expect(empty.canSwitchAudio, isFalse);
      expect(single.canSwitchAudio, isFalse);
      expect(dual.canSwitchAudio, isTrue);
      expect(dual.canSwitchVideo, isFalse);
    });

    test('当前选中项缺失时不猜第一条', () {
      const PlayerTracks noSelected = PlayerTracks(
        audioSupported: true,
        audio: <PlayerTrackOption>[
          PlayerTrackOption(id: 'a1', label: '国语', selected: false),
          PlayerTrackOption(id: 'a2', label: '粤语', selected: false),
        ],
      );
      expect(noSelected.currentAudio, isNull);
      expect(noSelected.audioSummary, '2 条');
    });
  });
}
