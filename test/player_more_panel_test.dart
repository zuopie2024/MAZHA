import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/player/controller/player_facade.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

const PlayerTracks _tracks = PlayerTracks(
  audioSupported: true,
  videoSupported: true,
  audio: <PlayerTrackOption>[
    PlayerTrackOption(id: 'a0', label: '音轨 1', selected: true, detail: '立体声 · mp4a.40.2'),
  ],
  video: <PlayerTrackOption>[
    PlayerTrackOption(id: 'v0', label: '804p（1920×804）', selected: true, detail: 'avc1.6400'),
  ],
);

Widget _host({
  double volume = 1,
  ValueChanged<double>? onVolumeChanged,
  PlayerTracks tracks = _tracks,
}) {
  return MaterialApp(
    home: Scaffold(
      body: PlayerMorePanel(
        aspectMode: PlayerAspectMode.auto,
        speed: 1,
        host: 'example.test',
        duration: const Duration(minutes: 5),
        mediaAspect: 2.39,
        buffered: 0.05,
        orientationLabel: '自动跟随',
        folded: false,
        locked: false,
        tracks: tracks,
        volume: volume,
        hasPrevious: true,
        hasNext: true,
        episodesKnown: true,
        autoNext: true,
        loopCurrent: false,
        onVolumeChanged: onVolumeChanged ?? (double _) {},
      ),
    ),
  );
}

void main() {
  testWidgets('轨道摘要已移出面板：底部胶囊承接，面板不再重复', (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    // 2026-11 收口：音轨/清晰度由底部胶囊显示真实状态并在能力未就绪时置灰，
    // 「更多」不再重复同一信息，也不再提供假的切换入口。
    expect(find.text('音轨'), findsNothing);
    expect(find.text('清晰度'), findsNothing);
    expect(find.text('音轨 1'), findsNothing);
    expect(find.text('804p（1920×804）'), findsNothing);
  });

  testWidgets('面板只保留独有项：倍速 / 单集循环 / 自动下一集 / 音量 / 播放信息', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    expect(find.text('1.0x'), findsOneWidget);
    expect(find.text('单集循环'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('自动下一集'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('自动下一集'), findsOneWidget);

    // 已由专属位置承接的入口不得在面板里重复出现。
    expect(find.text('上一集'), findsNothing);
    expect(find.text('下一集'), findsNothing);
    expect(find.text('重新解析'), findsNothing);
    expect(find.text('全屏'), findsNothing);
    expect(find.text('锁定控制层'), findsNothing);
    expect(find.text('刷新播放'), findsNothing);
  });

  testWidgets('静音键把音量降到 0，再按一次恢复到原值', (WidgetTester tester) async {
    final List<double> values = <double>[];
    await tester.pumpWidget(_host(onVolumeChanged: values.add));
    await tester.pumpAndSettle();

    final Finder mute = find.byKey(const ValueKey<String>('player-volume-mute'));
    await tester.scrollUntilVisible(
      mute,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(mute);
    await tester.pumpAndSettle();
    expect(values.last, 0.0);

    await tester.tap(mute);
    await tester.pumpAndSettle();
    expect(values.last, 1.0);
  });

  testWidgets('拖动滑块得到中间值（0–1 之间）', (WidgetTester tester) async {
    final List<double> values = <double>[];
    await tester.pumpWidget(_host(onVolumeChanged: values.add));
    await tester.pumpAndSettle();

    final Finder slider = find.byKey(const ValueKey<String>('player-volume-slider'));
    await tester.scrollUntilVisible(
      slider,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(slider, const Offset(-80, 0));
    await tester.pumpAndSettle();

    expect(values, isNotEmpty);
    expect(values.last, lessThan(1.0));
    expect(values.last, greaterThanOrEqualTo(0.0));
  });
}
