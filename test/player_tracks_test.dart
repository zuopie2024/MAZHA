import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/panels/track_text.dart';
import 'package:video_player/video_player.dart';

/// 轨道文案在 i18n 迁移后从 model 层搬到了 `track_text.dart`（`*Of(…, AppStrings)`），
/// 本文件跟着改：模型层只留数据，拼字符串由文案层负责，这样七种语言才能一起走。
void main() {
  final AppStrings s = AppStrings(AppLanguage.zhHans);

  group('轨道显示名', () {
    test('音轨优先用内核 label，其次语言码，最后序号', () {
      expect(
        audioTrackLabelOf(
          const VideoAudioTrack(id: 'a1', label: '国语', language: 'zh', isSelected: true),
          1,
          s,
        ),
        '国语',
      );
      expect(
        audioTrackLabelOf(
          const VideoAudioTrack(id: 'a2', label: null, language: 'ja', isSelected: false),
          2,
          s,
        ),
        '音轨 2（ja）',
      );
      expect(
        audioTrackLabelOf(
          const VideoAudioTrack(id: 'a3', label: null, language: 'und', isSelected: false),
          3,
          s,
        ),
        '音轨 3',
      );
    });

    test('音轨次要信息按有才拼，不造假字段', () {
      expect(
        audioTrackDetailOf(
          const VideoAudioTrack(
            id: 'a1',
            label: 'x',
            language: 'zh',
            isSelected: true,
            channelCount: 2,
            bitrate: 128000,
            codec: 'aac',
          ),
          s,
        ),
        'zh · 立体声 · 128 kbps · aac',
      );
      expect(
        audioTrackDetailOf(
          const VideoAudioTrack(id: 'a2', label: null, language: null, isSelected: false),
          s,
        ),
        '',
      );
    });

    test('视频轨用分辨率命名，缺分辨率才退回 label / 序号', () {
      expect(
        videoTrackLabelOf(
          const VideoTrack(id: '0_1', isSelected: true, width: 1920, height: 1080, label: 'high'),
          1,
          s,
        ),
        '1080p（1920×1080）',
      );
      expect(
        videoTrackLabelOf(const VideoTrack(id: '0_2', isSelected: false, label: '720p'), 2, s),
        '720p',
      );
      expect(
        videoTrackLabelOf(const VideoTrack(id: '0_3', isSelected: false), 3, s),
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
      expect(audioSummaryOf(unsupported, s), '不支持读取');
      expect(audioSummaryOf(empty, s), '无可用轨道');
      expect(audioSummaryOf(single, s), '国语');
      expect(audioSummaryOf(dual, s), '粤语');
      expect(audioSummaryOf(unsupported, s), isNot(equals(audioSummaryOf(empty, s))));
    });

    test('读取失败要显性化，不冒充空列表', () {
      const PlayerTracks failed =
          PlayerTracks(audioSupported: true, audioError: 'PlatformException');
      expect(audioSummaryOf(failed, s), '读取失败');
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
      expect(audioSummaryOf(noSelected, s), '2 条');
    });
  });
}