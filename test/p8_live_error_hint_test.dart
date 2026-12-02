import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/player/controller/playback_error_text.dart';
import 'package:m3_catvod/ui/player/controller/player_state_mapper.dart';
import 'package:m3_catvod/ui/player/player_view.dart';

/// 直播失败文案：没有线路可换，就不该让用户去「换一条线路」。
///
/// 现场（APK 2315）：一个打不开的直播频道，失败卡写着「源站没能提供可播放的
/// 视频流，**换一条线路试试**」，而直播既没有线路、也没有换源入口 —— 文案在骗人。
void main() {
  test('点播：仍然是换一条线路', () {
    final PlaybackErrorText info = describePlaybackError('Source error');
    expect(info.summary, contains('换一条线路试试'));
    expect(info.summary, isNot(contains('换个频道')));
  });

  test('直播：换成换个频道或稍后再试', () {
    final PlaybackErrorText info = describePlaybackError(
      'Source error',
      live: true,
    );
    expect(info.summary, contains('换个频道或稍后再试'));
    expect(info.summary, isNot(contains('换一条线路')));
  });

  test('直播：404 这类带建议的分支也一起改写', () {
    final PlaybackErrorText info = describePlaybackError(
      'HTTP 404 Not Found',
      live: true,
    );
    expect(info.summary, contains('404'));
    expect(info.summary, contains('换个频道'));
    expect(info.summary, isNot(contains('换一条线路')));
  });

  testWidgets('状态层直播失败卡显示直播口径的文案', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: Scaffold(
          body: PlayerStatusOverlay(
            phase: PlayerPhase.failed,
            errorText: 'Video player had error iy: Source error',
            title: '晴彩广场舞',
            onReplay: () {},
            onBack: () {},
            onRetry: () {},
            onReparse: () {},
            isLive: true,
          ),
        ),
      ),
    );

    expect(find.textContaining('换个频道'), findsOneWidget);
    expect(find.textContaining('换一条线路'), findsNothing);
    // 诊断原文保留，不伪造原因。
    expect(find.textContaining('Source error'), findsWidgets);
  });
}
