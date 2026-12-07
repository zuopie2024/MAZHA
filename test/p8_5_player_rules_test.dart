import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/player_attitude.dart';
import 'package:m3_catvod/ui/player/player_layout_decision.dart';
import 'package:m3_catvod/ui/player/player_window.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_progress.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_player_stage.dart';
import 'package:m3_catvod/ui/player/player_logo_title.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';
import 'package:m3_catvod/ui/player/controller/player_snapshot.dart';

/// P8.5 §2：倒影只属于「半折叠 + 横向使用」这一种组合。
void main() {

group('作品名归一（TMDB 查询用）', () {
  test('剥掉季号与年份后缀', () {
    expect(logoTitleOf('镀金时代 第四季'), '镀金时代');
    expect(logoTitleOf('The Gilded Age Season 2'), 'The Gilded Age');
    expect(logoTitleOf('权力的游戏 S1'), '权力的游戏');
    expect(logoTitleOf('深渊之上（2025）'), '深渊之上');
    expect(logoTitleOf('深渊之上'), '深渊之上');
  });
});

  PlayerLayoutDecision decide({
    required PlayerPhysicalPosture posture,
    required Size window,
    required DeviceAttitude attitude,
    String line = 'UNAVAILABLE',
    bool sensor = true,
  }) {
    return PlayerLayoutDecision.resolvePosture(
      PlayerPostureInput(
        physicalPosture: posture,
        windowSize: window,
        attitude: attitude,
        foldingState: posture == PlayerPhysicalPosture.halfOpen
            ? 'HALF_OPENED'
            : 'FLAT',
        foldingLineOrientation: line,
        sensorAvailable: sensor,
      ),
    );
  }

  test('半折叠 + 横屏：上半视频 + 下半倒影 + 分区控件', () {
    final PlayerLayoutDecision d = decide(
      posture: PlayerPhysicalPosture.halfOpen,
      window: const Size(822.9, 707.0),
      attitude: DeviceAttitude.landscape,
      line: 'HORIZONTAL',
    );
    expect(d.form, PlayerForm.halfFoldHorizontal);
    expect(d.controls, PlayerControlLayout.splitBottom);
    expect(d.showMirror, isTrue);
    expect(d.mirrorAxis, Axis.horizontal);
  });

  test('半折叠 + 竖屏：不显示倒影，按正常竖屏播放器呈现', () {
    final PlayerLayoutDecision d = decide(
      posture: PlayerPhysicalPosture.halfOpen,
      window: const Size(707.0, 822.9),
      attitude: DeviceAttitude.portrait,
      line: 'HORIZONTAL',
    );
    expect(d.showMirror, isFalse);
    expect(d.form, PlayerForm.expandedPortrait);
    expect(d.controls, PlayerControlLayout.portrait);
    expect(d.reason, contains('no mirror'));
  });

  test('半折叠 + 方向未知但画布是横的：仍按横向半折叠（画布说了算）', () {
    final PlayerLayoutDecision d = decide(
      posture: PlayerPhysicalPosture.halfOpen,
      window: const Size(822.9, 707.0),
      attitude: DeviceAttitude.unknown,
      line: 'HORIZONTAL',
      sensor: false,
    );
    expect(d.form, PlayerForm.halfFoldHorizontal);
    expect(d.showMirror, isTrue);
  });

  test('半折叠 + 纵向折线：左右分区，不做上下倒影', () {
    final PlayerLayoutDecision d = decide(
      posture: PlayerPhysicalPosture.halfOpen,
      window: const Size(707.0, 822.9),
      attitude: DeviceAttitude.portrait,
      line: 'VERTICAL',
    );
    expect(d.form, PlayerForm.halfFoldVertical);
    expect(d.controls, PlayerControlLayout.splitSide);
    expect(d.showMirror, isFalse);
    expect(d.mirrorAxis, Axis.vertical);
  });

  test('完全展开：横竖两种都不出倒影', () {
    final PlayerLayoutDecision landscape = decide(
      posture: PlayerPhysicalPosture.flat,
      window: const Size(822.9, 707.0),
      attitude: DeviceAttitude.landscape,
    );
    expect(landscape.form, PlayerForm.expandedLandscape);
    expect(landscape.showMirror, isFalse);
    expect(landscape.controls, PlayerControlLayout.landscape);

    final PlayerLayoutDecision portrait = decide(
      posture: PlayerPhysicalPosture.flat,
      window: const Size(707.0, 822.9),
      attitude: DeviceAttitude.portrait,
    );
    expect(portrait.form, PlayerForm.expandedPortrait);
    expect(portrait.showMirror, isFalse);
  });

  testWidgets('进度条拖动会上报开始与结束（用于暂停自动隐藏）', (WidgetTester tester) async {
    final List<bool> events = <bool>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 300,
            child: RefProgressBar(
              position: const Duration(seconds: 30),
              duration: const Duration(minutes: 10),
              palette: PlayerPalette.fallback,
              onSeek: (Duration _) {},
              onDraggingChanged: events.add,
            ),
          ),
        ),
      ),
    );
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(RefProgressBar)),
    );
    await gesture.moveBy(const Offset(40, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(events, <bool>[true, false]);
  });

  testWidgets('锁定状态下触摸画面仍然能唤醒控件', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 300,
          child: RefPlayerStage(
            mode: RefStageMode.full,
            video: const ColoredBox(color: Color(0xFF000000)),
            mirror: const ColoredBox(color: Color(0xFF000000)),
            snapshot: ValueNotifier<PlayerSnapshot>(const PlayerSnapshot(isInitialized: true, duration: Duration(minutes: 10))),
            palette: ValueNotifier<PlayerPalette>(PlayerPalette.fallback),
            controlsVisible: false,
            locked: true,
            title: '测试片',
            episodeLabel: '第1集',
            onBack: () {},
            onPlayPause: () {},
            onSeekBy: (int _) {},
            onSeek: (Duration _) {},
            onToggleLock: () {},
            onSubtitle: () {},
            onAudio: () {},
            onSettings: () {},
            onDisplayMode: () {},
            onTapSurface: () => taps++,
          ),
        ),
      ),
    );
    await tester.tapAt(tester.getCenter(find.byType(RefPlayerStage)));
    await tester.pump();
    expect(taps, 1);
  });
}
