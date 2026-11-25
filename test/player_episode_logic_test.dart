import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/player/player_episode_logic.dart';

EpisodeGroup group(List<String> urls) => EpisodeGroup(
      flag: '线路K+',
      label: '线路K+',
      episodes: <Episode>[
        for (var i = 0; i < urls.length; i++)
          Episode(name: '第${i + 1}集', url: urls[i]),
      ],
    );

void main() {
  final g = group(<String>['u1', 'u2', 'u3']);

  test('下一集按 id 下标前进，不按列表位置猜', () {
    expect(neighborEpisode(g, 'u1', forward: true)?.url, 'u2');
    expect(neighborEpisode(g, 'u2', forward: true)?.url, 'u3');
  });

  test('上一集按 id 下标后退', () {
    expect(neighborEpisode(g, 'u3', forward: false)?.url, 'u2');
    expect(neighborEpisode(g, 'u2', forward: false)?.url, 'u1');
  });

  test('边界返回 null（由 UI 禁用并给原因），不 clamp 成首/末集', () {
    expect(neighborEpisode(g, 'u1', forward: false), isNull);
    expect(neighborEpisode(g, 'u3', forward: true), isNull);
  });

  test('当前集不在本线路（换线后旧 id）返回 null，不误跳', () {
    expect(neighborEpisode(g, 'other', forward: true), isNull);
    expect(neighborEpisode(g, 'other', forward: false), isNull);
    expect(neighborEpisode(null, 'u1', forward: true), isNull);
  });

  test('单集线路两个方向都返回 null', () {
    final one = group(<String>['solo']);
    expect(neighborEpisode(one, 'solo', forward: true), isNull);
    expect(neighborEpisode(one, 'solo', forward: false), isNull);
  });

  test('空 id 不命中', () {
    expect(neighborEpisode(g, '', forward: true), isNull);
  });
}
