import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/player/controller/player_facade.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// P8l：视频轨入口必须真的存在，并且真的能被点开。
///
/// HUD 只有六项固定顺序（`player_hud_actions.dart` 写死不允许多加），
/// 音轨已经占了第三项，视频轨只能从「更多」面板进；面板自己读内核轨道，
/// 读不到就说「无可用轨道」，不显示假开关。
PlayerMorePanel _panel({List<PlayerTrackOption> video = const []}) {
  return PlayerMorePanel(
    aspectMode: PlayerAspectMode.auto,
    speed: 1,
    host: 'example.test',
    duration: const Duration(minutes: 5),
    mediaAspect: 2.39,
    buffered: 0.05,
    orientationLabel: '自动跟随',
    folded: false,
    locked: false,
    tracks: PlayerTracks(video: video),
    volume: 1,
    hasPrevious: false,
    hasNext: false,
    episodesKnown: true,
    autoNext: true,
    loopCurrent: false,
    onVolumeChanged: (double _) {},
  );
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    220,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 30,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('没有视频轨时：行在、值说无可用轨道', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: _panel())));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('视频轨'));

    expect(find.text('视频轨'), findsOneWidget);
    expect(find.text('无可用轨道'), findsOneWidget);
  });

  testWidgets('有视频轨时：报真实条数', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _panel(
            video: const <PlayerTrackOption>[
              PlayerTrackOption(id: 'v1', label: '1080p', selected: true),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('视频轨'));

    expect(find.text('视频轨'), findsOneWidget);
    expect(find.text('1 条'), findsOneWidget);
    expect(find.text('无可用轨道'), findsNothing);
  });

  testWidgets('点视频轨：面板关闭并回传动作（不是空点）', (WidgetTester tester) async {
    Object? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) {
              return TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<Object?>(
                    MaterialPageRoute<Object?>(builder: (_) => _panel()),
                  );
                },
                child: const Text('打开'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('视频轨'));
    await tester.tap(find.text('视频轨'));
    await tester.pumpAndSettle();

    expect(find.text('打开'), findsOneWidget, reason: '面板应该已经关掉');
    expect(result, isNotNull, reason: '点视频轨必须回传打开视频轨面板的动作');
  });
}
