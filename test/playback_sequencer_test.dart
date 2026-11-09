import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/ui/player/controller/playback_sequencer.dart';

EpisodeGroup _group(String flag, List<String> urls, {String? label}) {
  return EpisodeGroup(
    flag: flag,
    label: label,
    episodes: <Episode>[
      for (int i = 0; i < urls.length; i++)
        Episode(name: '第${i + 1}集', url: urls[i]),
    ],
  );
}

void main() {
  final List<EpisodeGroup> groups = <EpisodeGroup>[
    _group('线路1', <String>['a1', 'a2', 'a3']),
    _group('线路2', <String>['b1', 'b2']),
  ];

  group('结束行为优先级', () {
    test('单集循环开启时优先循环，即使还有下一集', () {
      expect(
        PlaybackSequencer.resolveEnd(
          loopCurrent: true,
          autoNext: true,
          hasNext: true,
        ),
        PlayerEndBehavior.replayCurrent,
      );
    });

    test('循环关闭且自动下一集开启时播下一集', () {
      expect(
        PlaybackSequencer.resolveEnd(
          loopCurrent: false,
          autoNext: true,
          hasNext: true,
        ),
        PlayerEndBehavior.playNext,
      );
    });

    test('最后一集不会再往下一集走', () {
      expect(
        PlaybackSequencer.resolveEnd(
          loopCurrent: false,
          autoNext: true,
          hasNext: false,
        ),
        PlayerEndBehavior.stayAtEnd,
      );
    });

    test('两个开关都关时停留在结束态', () {
      expect(
        PlaybackSequencer.resolveEnd(
          loopCurrent: false,
          autoNext: false,
          hasNext: true,
        ),
        PlayerEndBehavior.stayAtEnd,
      );
    });
  });

  group('选集定位', () {
    test('按当前线路取回真实选集顺序', () {
      final List<Episode> list = PlaybackSequencer.episodesOf(groups, '线路2');
      expect(list.map((Episode e) => e.url), <String>['b1', 'b2']);
    });

    test('线路不存在时返回空列表，不跨线路兜底', () {
      expect(PlaybackSequencer.episodesOf(groups, '线路9'), isEmpty);
    });

    test('跨线路的 episodeId 定位失败', () {
      expect(PlaybackSequencer.indexOf(groups, '线路1', 'b1'), -1);
    });

    test('同线路内正确定位', () {
      expect(PlaybackSequencer.indexOf(groups, '线路1', 'a2'), 1);
    });
  });

  group('上一集 / 下一集边界', () {
    test('中间集能取到上一集与下一集', () {
      expect(PlaybackSequencer.previousEpisode(groups, '线路1', 'a2')?.url, 'a1');
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'a2')?.url, 'a3');
    });

    test('第一集没有上一集', () {
      expect(PlaybackSequencer.previousEpisode(groups, '线路1', 'a1'), isNull);
      expect(PlaybackSequencer.hasPrevious(groups, '线路1', 'a1'), isFalse);
    });

    test('最后一集没有下一集', () {
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'a3'), isNull);
      expect(PlaybackSequencer.hasNext(groups, '线路1', 'a3'), isFalse);
    });

    test('定位不到当前集时既不上一集也不下一集，避免拼 URL 越界', () {
      expect(PlaybackSequencer.previousEpisode(groups, '线路1', 'zzz'), isNull);
      expect(PlaybackSequencer.nextEpisode(groups, '线路1', 'zzz'), isNull);
    });

    test('下一集不会跨到另一条线路', () {
      final Episode? next = PlaybackSequencer.nextEpisode(groups, '线路2', 'b2');
      expect(next, isNull);
    });
  });

  group('播放设置向后兼容', () {
    test('老数据没有新键时用默认值：自动下一集开、单集循环关', () {
      final PlaybackSettings settings = PlaybackSettings.fromRaw(
        '{"autoPlay":true,"rememberPosition":true,"gestureSeek":true,"hardwareDecode":true}',
      );
      expect(settings.autoNext, isTrue);
      expect(settings.loopCurrent, isFalse);
    });

    test('读得出关闭自动下一集与开启循环', () {
      final PlaybackSettings settings = PlaybackSettings.fromRaw(
        '{"autoNext":false,"loopCurrent":true}',
      );
      expect(settings.autoNext, isFalse);
      expect(settings.loopCurrent, isTrue);
    });

    test('toJson 往返一致', () {
      const PlaybackSettings original = PlaybackSettings(
        autoNext: false,
        loopCurrent: true,
      );
      final PlaybackSettings restored = PlaybackSettings.fromRaw(
        jsonEncode(original.toJson()),
      );
      expect(restored.autoNext, isFalse);
      expect(restored.loopCurrent, isTrue);
    });
  });
}
