import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/player/controller/player_facade.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// P8k：「更多」面板里的字幕一行必须说真话。
///
/// 外挂字幕（P8d–P8i）已经接入，原来的「内核无字幕轨接口 · 未接入」是过期的；
/// 现在要么报真实条数，要么明确说未开启并指向设置入口。
Widget _host({int subtitleCount = 0}) {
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
        tracks: const PlayerTracks(),
        volume: 1,
        hasPrevious: false,
        hasNext: false,
        episodesKnown: true,
        autoNext: true,
        loopCurrent: false,
        subtitleCount: subtitleCount,
        onVolumeChanged: (double _) {},
      ),
    ),
  );
}

/// 字幕行在面板底部的能力信息里，需要滚到可见才会被构建。
Future<void> _scrollToSubtitle(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    220,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 30,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('没取到字幕时：明确说未开启，并指向设置入口', (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    await _scrollToSubtitle(
      tester,
      find.text('未开启（设置 → 播放设置 → 自动取字幕）'),
    );

    expect(find.text('字幕'), findsOneWidget);
    expect(find.text('未开启（设置 → 播放设置 → 自动取字幕）'), findsOneWidget);
    // 过期说法必须消失：内核没有字幕轨接口 ≠ 播放器没有字幕。
    expect(find.textContaining('未接入'), findsNothing);
    expect(find.textContaining('内核无字幕轨接口'), findsNothing);
  });

  testWidgets('取到字幕后：报真实条数，不再显示未开启', (WidgetTester tester) async {
    await tester.pumpWidget(_host(subtitleCount: 1668));
    await tester.pumpAndSettle();

    await _scrollToSubtitle(tester, find.text('已取到 1668 条（外挂字幕）'));

    expect(find.text('字幕'), findsOneWidget);
    expect(find.text('已取到 1668 条（外挂字幕）'), findsOneWidget);
    expect(find.text('未开启（设置 → 播放设置 → 自动取字幕）'), findsNothing);
  });
}
