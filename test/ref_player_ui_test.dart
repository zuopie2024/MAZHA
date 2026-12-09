import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/player_snapshot.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_glyph.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_mirror.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_player_stage.dart';

/// P-REF：新播放器组件的可验证契约。
///
/// 只验证「真的画了、真的响应了、真的按规则算色、倒影真的翻转」，
/// 视觉像不像由真机并排对比负责。
void main() {
  group('RefGlyphIcon', () {
    testWidgets('每个图标都真的挂了画笔且占位不塌陷', (WidgetTester tester) async {
      for (final RefGlyph glyph in RefGlyph.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(child: RefGlyphIcon(glyph, size: 32)),
          ),
        );
        expect(find.byType(RefGlyphIcon), findsOneWidget, reason: glyph.name);
        final Size size = tester.getSize(find.byType(RefGlyphIcon));
        expect(size.width, 32, reason: glyph.name);
        expect(size.height, 32, reason: glyph.name);
        final CustomPaint paint = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(RefGlyphIcon),
            matching: find.byType(CustomPaint),
          ),
        );
        // 自绘：必须带 painter（不是空占位、不是图片资源）。
        expect(paint.painter, isNotNull, reason: glyph.name);
      }
    });

    test('图标集合覆盖参考图里的全部控件', () {
      // 参考视频 + 任务书 §5/§7 要求的可见控件。
      expect(RefGlyph.values, containsAll(<RefGlyph>[
        RefGlyph.close,
        RefGlyph.displayMode,
        RefGlyph.settings,
        RefGlyph.replay10,
        RefGlyph.play,
        RefGlyph.pause,
        RefGlyph.forward10,
        RefGlyph.lock,
        RefGlyph.unlock,
        RefGlyph.subtitle,
        RefGlyph.audio,
      ]));
    });
  });

  group('PlayerPalette', () {
    test('回退色板有稳定的角色色', () {
      const PlayerPalette p = PlayerPalette.fallback;
      expect(p.source, 'fallback');
      expect(p.primary, isNot(p.tertiary));
      expect(p.onPrimary.computeLuminance(), lessThan(0.4));
    });

    test('过亮/发灰的种子会被校正到可读区间', () {
      final PlayerPalette light = PlayerPalette.fromSeed(
        const Color(0xFFF2F2F2),
        source: 'logo',
      );
      final HSVColor hsv = HSVColor.fromColor(light.primary);
      expect(hsv.value, lessThanOrEqualTo(0.92));
      expect(hsv.saturation, greaterThanOrEqualTo(0.4));
    });

    test('透明区域不会被当成品牌色', () {
      const int w = 10;
      const int h = 10;
      final Uint8List rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int i = (y * w + x) * 4;
          if (x >= 6) {
            rgba[i] = 0x21;
            rgba[i + 1] = 0x6B;
            rgba[i + 2] = 0xFF;
            rgba[i + 3] = 0xFF;
          }
        }
      }
      final Color? seed = dominantColorOfRgba(rgba, width: w, height: h);
      expect(seed, isNotNull);
      expect(seed!.b, greaterThan(seed.r));
    });

    test('整幅近黑或近白时给 null（交给回退色）', () {
      const int w = 4;
      const int h = 4;
      for (final int v in <int>[0, 250]) {
        final Uint8List rgba = Uint8List(w * h * 4);
        for (int i = 0; i < rgba.length; i += 4) {
          rgba[i] = v;
          rgba[i + 1] = v;
          rgba[i + 2] = v;
          rgba[i + 3] = 0xFF;
        }
        expect(dominantColorOfRgba(rgba, width: w, height: h), isNull);
      }
    });

    test('缓存按键命中并可清空', () {
      PlayerPaletteCache.clear();
      const PlayerPalette p = PlayerPalette(
        seed: Color(0xFF216BFF),
        primary: Color(0xFF3D7BFF),
        onPrimary: Color(0xFF04121F),
        tertiary: Color(0xFFFFB26B),
        source: 'logo',
      );
      PlayerPaletteCache.put('https://example.com/logo.png', p);
      expect(
        PlayerPaletteCache.peek('https://example.com/logo.png')?.primary,
        p.primary,
      );
      PlayerPaletteCache.clear();
      expect(PlayerPaletteCache.peek('https://example.com/logo.png'), isNull);
    });
  });

  group('RefMirror', () {
    testWidgets('对 child 做垂直翻转（flipY，不是纯色渐变冒充）', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: SizedBox(
              width: 200,
              height: 200,
              child: RefMirror(child: ColoredBox(color: Color(0xFF336699))),
            ),
          ),
        ),
      );
      final Transform flip = tester.widget<Transform>(
        find.byType(Transform).first,
      );
      expect(flip.transform.entry(1, 1), -1);
      expect(flip.transform.entry(0, 0), 1);
      expect(find.byType(ImageFiltered), findsWidgets);
    });
  });

  group('RefPlayerStage', () {
    PlayerSnapshot snap({bool playing = true}) {
      return PlayerSnapshot(
        isInitialized: true,
        isPlaying: playing,
        position: const Duration(seconds: 38),
        duration: const Duration(minutes: 92, seconds: 28),
        aspectRatio: 16 / 9,
        size: const Size(1920, 1080),
      );
    }

    Widget host({
      required ValueNotifier<PlayerSnapshot> snapshot,
      required List<String> taps,
      bool controlsVisible = true,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: RefPlayerStage(
            mode: RefStageMode.split,
            video: const ColoredBox(color: Color(0xFF102030)),
            mirror: const ColoredBox(color: Color(0xFF405060)),
            snapshot: snapshot,
            palette: ValueNotifier<PlayerPalette>(PlayerPalette.fallback),
            controlsVisible: controlsVisible,
            locked: false,
            title: '测试片',
            episodeLabel: '第 1 集',
            logo: const SizedBox(width: 92, height: 20),
            onBack: () => taps.add('back'),
            onPlayPause: () => taps.add('play'),
            onSeekBy: (int s) => taps.add('seek$s'),
            onSeek: (Duration _) => taps.add('seekset'),
            onToggleLock: () => taps.add('lock'),
            onSubtitle: () => taps.add('sub'),
            onAudio: () => taps.add('audio'),
            onSettings: () => taps.add('settings'),
            onDisplayMode: () => taps.add('mode'),
            onTapSurface: () => taps.add('surface'),
          ),
        ),
      );
    }

    testWidgets('中央三键顺序是 后退 / 播放暂停 / 前进 且同一水平线', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(snapshot: ValueNotifier<PlayerSnapshot>(snap()), taps: <String>[]),
      );
      final Finder icons = find.byType(RefGlyphIcon);
      final Offset back = tester.getCenter(icons.at(3));
      final Offset play = tester.getCenter(icons.at(4));
      final Offset fwd = tester.getCenter(icons.at(5));
      expect(back.dx, lessThan(play.dx));
      expect(play.dx, lessThan(fwd.dx));
      expect((back.dy - play.dy).abs(), lessThan(2));
      expect((fwd.dy - play.dy).abs(), lessThan(2));
    });

    testWidgets('点三键分别触发 10 秒与播放暂停', (WidgetTester tester) async {
      final List<String> taps = <String>[];
      await tester.pumpWidget(
        host(snapshot: ValueNotifier<PlayerSnapshot>(snap()), taps: taps),
      );
      final Finder icons = find.byType(RefGlyphIcon);
      await tester.tap(icons.at(3));
      await tester.tap(icons.at(4));
      await tester.tap(icons.at(5));
      await tester.pump();
      expect(taps, <String>['seek-10', 'play', 'seek10']);
    });

    testWidgets('暂停态显示播放图标，播放态显示暂停图标', (WidgetTester tester) async {
      final ValueNotifier<PlayerSnapshot> n =
          ValueNotifier<PlayerSnapshot>(snap(playing: true));
      await tester.pumpWidget(host(snapshot: n, taps: <String>[]));
      RefGlyphIcon iconAt(int i) =>
          tester.widget<RefGlyphIcon>(find.byType(RefGlyphIcon).at(i));
      expect(iconAt(4).glyph, RefGlyph.pause);
      n.value = snap(playing: false);
      // AnimatedSwitcher 做 150ms 交叉淡出，等动画收敛后只剩一个新图标。
      await tester.pumpAndSettle();
      expect(iconAt(4).glyph, RefGlyph.play);
    });

    testWidgets('控件隐藏时不接受按钮点击', (WidgetTester tester) async {
      final List<String> taps = <String>[];
      await tester.pumpWidget(
        host(
          snapshot: ValueNotifier<PlayerSnapshot>(snap()),
          taps: taps,
          controlsVisible: false,
        ),
      );
      await tester.tap(find.byType(RefGlyphIcon).first, warnIfMissed: false);
      await tester.pump();
      expect(taps, isEmpty);
    });

    testWidgets('下半屏是镜像而不是纯色面板', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(snapshot: ValueNotifier<PlayerSnapshot>(snap()), taps: <String>[]),
      );
      expect(find.byType(RefMirror), findsOneWidget);
      final Size screen = tester.getSize(find.byType(RefPlayerStage));
      final Rect mirror = tester.getRect(find.byType(RefMirror));
      expect(mirror.height, closeTo(screen.height * 0.5, 2));
    });
  });
}
