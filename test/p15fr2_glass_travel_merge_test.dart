import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/goo.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/material_glass_components.dart';
import 'package:m3_catvod/ui/material_glass_motion.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_hud_buttons.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_hud_surface.dart';
import 'package:material_ui/material_ui.dart';

Widget _host({required Widget child, bool disableAnimations = false}) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    builder: (BuildContext context, Widget? app) {
      final MediaQueryData data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(disableAnimations: disableAnimations),
        child: app ?? const SizedBox.shrink(),
      );
    },
    home: LiquidGlassScope(
      enabled: false,
      quality: LiquidGlassQuality.standard,
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('travel bell peaks at the midpoint and clears at both ends', () {
    expect(MaterialGlassMotion.travelBell(0), 0);
    expect(MaterialGlassMotion.travelBell(0.5), 1);
    expect(MaterialGlassMotion.travelBell(1), 0);
    expect(
      MaterialGlassMotion.travelMergeRadius *
          MaterialGlassMotion.travelBell(0.25),
      45,
    );
  });

  testWidgets('Media controls merge only while side buttons travel', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    bool playing = false;
    await tester.pumpWidget(
      _host(
        child: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return MaterialGlassMediaControls(
              playing: playing,
              onPlayingChanged: (bool value) {
                setState(() => playing = value);
              },
              onReplay: () {},
              onForward: () {},
            );
          },
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(MaterialGlassMediaControls)).width,
      MaterialGlassMediaControls.playWidth,
    );
    expect(tester.widget<GooSurface>(find.byType(GooSurface)).blend, 0);
    expect(find.bySemanticsLabel('前进 10 秒'), findsNothing);

    await tester.tap(find.bySemanticsLabel('播放'));
    await tester.pump();
    double peak = 0;
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final GooSurface surface = tester.widget<GooSurface>(
        find.descendant(
          of: find.byType(MaterialGlassMediaControls),
          matching: find.byType(GooSurface),
        ),
      );
      final double blend = surface.blend ?? 0;
      if (blend > peak) {
        peak = blend;
      }
    }
    await tester.pumpAndSettle();
    expect(peak, greaterThan(0));
    expect(peak, lessThanOrEqualTo(MaterialGlassMotion.travelMergeRadius));
    expect(tester.widget<GooSurface>(find.byType(GooSurface)).blend, 0);
    expect(
      tester.getSize(find.byType(MaterialGlassMediaControls)).width,
      MaterialGlassMediaControls.playWidth +
          (MaterialGlassMediaControls.sideWidth +
                  MaterialGlassMediaControls.spacing) *
              2,
    );
    expect(find.bySemanticsLabel('前进 10 秒'), findsOneWidget);
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('暂停'));
    await tester.pump();
    double collapsePeak = 0;
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final GooSurface surface = tester.widget<GooSurface>(
        find.descendant(
          of: find.byType(MaterialGlassMediaControls),
          matching: find.byType(GooSurface),
        ),
      );
      final double blend = surface.blend ?? 0;
      if (blend > collapsePeak) {
        collapsePeak = blend;
      }
    }
    await tester.pumpAndSettle();
    expect(collapsePeak, greaterThan(0));
    expect(
      tester.getSize(find.byType(MaterialGlassMediaControls)).width,
      MaterialGlassMediaControls.playWidth,
    );
    expect(find.bySemanticsLabel('播放'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'formal player playback group uses SDF controls when glass is on',
    (WidgetTester tester) async {
      final List<String> events = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: LiquidGlassScope(
            enabled: true,
            quality: LiquidGlassQuality.standard,
            child: Scaffold(
              body: Center(
                child: PlayerPlaybackGroup(
                  playing: true,
                  buffering: false,
                  onPlayPause: () => events.add('playPause'),
                  onSeekBy: (int seconds) => events.add('seek $seconds'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(MaterialGlassMediaControls), findsOneWidget);
      expect(find.byType(PlayerHudSurface), findsNothing);
      expect(find.byType(GooSurface), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('后退 10 秒'));
      await tester.tap(find.bySemanticsLabel('暂停'));
      await tester.tap(find.bySemanticsLabel('前进 10 秒'));
      await tester.pump();
      expect(events, <String>['seek -10', 'playPause', 'seek 10']);
    },
  );
}
