import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';
import 'package:m3_catvod/ui/system_overlay.dart';

/// P9.1-E：列表尾巴只有一个出口 + 系统栏只有一个出口。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('E1 列表尾部', () {
    testWidgets('shellTailGap = 内容间隙 + 系统手势区（Dock 不参与）', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(707, 822.9),
            padding: EdgeInsets.only(bottom: 14.9),
            viewPadding: EdgeInsets.only(bottom: 14.9),
          ),
          child: Builder(
            builder: (BuildContext context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(shellBottomInset(captured), closeTo(14.9, 1e-6));
      expect(shellTailGap(captured, contentGap: 24), closeTo(38.9, 1e-6));
      expect(shellTailGap(captured), closeTo(14.9, 1e-6));
      // 0 / 负数内容间隙都被夹掉，不能反向吃掉安全区
      expect(shellTailGap(captured, contentGap: -20), closeTo(14.9, 1e-6));
    });

    testWidgets('没有系统手势区时不凭空留白', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(707, 822.9)),
          child: Builder(
            builder: (BuildContext context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(shellTailGap(captured, contentGap: 16), closeTo(16, 1e-6));
    });

    test('列表页的尾巴都走同一个出口，且不再自己拼 inset', () {
      // home/search 的尾巴与 F1/F2 改动同文件，随 F 阶段一起落地并在
      // `p9_1_badge_and_immersion_test.dart` 里继续守着。
      for (final String path in <String>[
        'lib/ui/mine/mine_view.dart',
        'lib/ui/discover/discover_view.dart',
        'lib/ui/site/site_view.dart',
        'lib/ui/live/live_view.dart',
        'lib/ui/settings/tmdb_source_view.dart',
      ]) {
        final String src = File(path).readAsStringSync();
        expect(
          src.contains('shellTailGap('),
          isTrue,
          reason: '$path 必须用 shellTailGap 算末尾留白',
        );
        expect(
          src.contains('+ context.bottomInset'),
          isFalse,
          reason: '$path 不该再自己拼 context.bottomInset（会出现重复占位）',
        );
      }
    });
  });

  group('E2 系统栏', () {
    test('深色背景用浅色图标，浅色背景用深色图标', () {
      expect(
        MazhaSystemOverlay.forBrightness(Brightness.dark)
            .statusBarIconBrightness,
        Brightness.light,
      );
      expect(
        MazhaSystemOverlay.forBrightness(Brightness.light)
            .statusBarIconBrightness,
        Brightness.dark,
      );
      // 两根系统栏都给同一个亮暗口径
      expect(
        MazhaSystemOverlay.forBrightness(Brightness.dark)
            .systemNavigationBarIconBrightness,
        Brightness.light,
      );
      // 都透明、对比度强制关闭（否则 Android 会给导航条垫一层灰）
      final SystemUiOverlayStyle dark = MazhaSystemOverlay.forBrightness(
        Brightness.dark,
      );
      expect(dark.statusBarColor, const Color(0x00000000));
      expect(dark.systemNavigationBarColor, const Color(0x00000000));
      expect(dark.systemNavigationBarContrastEnforced, isFalse);
    });

    test('按背景色算：纯黑海报用浅图标，白底用深图标', () {
      expect(
        MazhaSystemOverlay.forSurface(const Color(0xFF0B0B0F))
            .statusBarIconBrightness,
        Brightness.light,
      );
      expect(
        MazhaSystemOverlay.forSurface(const Color(0xFFFFFFFF))
            .statusBarIconBrightness,
        Brightness.dark,
      );
    });

    testWidgets('播放器那种暗底页面在浅色主题下也强制浅色图标', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MazhaSystemOverlayRegion(
            forceDark: true,
            child: const Scaffold(body: SizedBox.shrink()),
          ),
        ),
      );
      final AnnotatedRegion<SystemUiOverlayStyle> region = tester.widget(
        find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
      );
      expect(region.value.statusBarIconBrightness, Brightness.light);
    });

    testWidgets('普通页面跟随主题亮度', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MazhaSystemOverlayRegion(
            child: const Scaffold(body: SizedBox.shrink()),
          ),
        ),
      );
      final AnnotatedRegion<SystemUiOverlayStyle> region = tester.widget(
        find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
      );
      expect(region.value.statusBarIconBrightness, Brightness.light);
    });

    test('全局只有 AppFrame 决定普通页面的系统栏，页面不再自写', () {
      final String frame = File('lib/app_frame.dart').readAsStringSync();
      expect(frame.contains('MazhaSystemOverlay.forBrightness('), isTrue);
      expect(
        frame.contains('statusBarIconBrightness: Brightness.dark'),
        isFalse,
        reason: 'AppFrame 不能再写死深色图标（深色主题下会看不见）',
      );
    });
  });
}
