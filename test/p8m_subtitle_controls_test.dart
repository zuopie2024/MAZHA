import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:m3_catvod/ui/player/controller/player_facade.dart';
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// P8m：字幕字号/延迟在播放页就能调，不必退出去翻设置。
///
/// 面板只显示真实值、只回传增量；累加、钳制、落盘都在播放页，
/// 所以这里既验证面板显示，也验证播放页会用到的两个钳制函数的行为。
PlayerMorePanel _panel({double fontScale = 1, int delayMs = 0}) {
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
    tracks: const PlayerTracks(),
    volume: 1,
    hasPrevious: false,
    hasNext: false,
    episodesKnown: true,
    autoNext: true,
    loopCurrent: false,
    subtitleCount: 720,
    subtitleFontScale: fontScale,
    subtitleDelayMs: delayMs,
    onVolumeChanged: (double _) {},
  );
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    220,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 40,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('默认值：字号 1.0×、延迟同步', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: _panel())));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('字号'));

    expect(find.text('字号'), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);
    expect(find.text('延迟'), findsOneWidget);
    expect(find.text('同步'), findsOneWidget);
  });

  testWidgets('非默认值照实显示：1.8× / 延后 0.5s', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: _panel(fontScale: 1.8, delayMs: 500))),
    );
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('字号'));

    expect(find.text('1.8×'), findsOneWidget);
    expect(find.text('延后 0.5s'), findsOneWidget);
  });

  testWidgets('负延迟显示为提前', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: _panel(delayMs: -1500))),
    );
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('字号'));

    expect(find.text('提前 1.5s'), findsOneWidget);
  });

  testWidgets('点 + 会关闭面板并回传动作（不是空点）', (WidgetTester tester) async {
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

    await _scrollTo(tester, find.text('字号'));
    await tester.tap(find.bySemanticsLabel('字号 +'));
    await tester.pumpAndSettle();

    expect(find.text('打开'), findsOneWidget, reason: '面板应该已经关掉');
    expect(result, isNotNull, reason: '点 + 必须回传字号增量');
  });

  group('播放页累加时用的钳制', () {
    test('上界：1.75+0.1 收到 1.8', () {
      expect(clampSubtitleFontScale(1.75 + 0.1), 1.8);
    });

    test('下界：0.75-0.1 收到 0.7', () {
      expect(clampSubtitleFontScale(0.75 - 0.1), 0.7);
    });

    test('延迟：+500 越过 30s 上限被截断', () {
      expect(clampSubtitleDelay(29800 + 500), 30000);
    });

    test('延迟：-500 越过下界被截断', () {
      expect(clampSubtitleDelay(-29800 - 500), -30000);
    });
  });
}
