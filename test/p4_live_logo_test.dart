import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/ui/live/live_view.dart';

/// 直播台标（`tvg-logo`）：有图出图，没图/取不到退回首字方块。
LiveLoad _load() {
  const String text = '''
#EXTM3U
#EXTINF:-1 tvg-logo="http://logo.local/cctv1.png" group-title="央视",CCTV1
http://live.local/1.m3u8
#EXTINF:-1 group-title="央视",凤凰中文
http://live.local/fh.m3u8
''';
  return LiveLoad(
    playlist: parseLivePlaylist(text),
    bytes: text.length,
    format: 'm3u',
  );
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: LiveView(loader: () async => _load()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('带 tvg-logo 的频道会请求台标图', (WidgetTester tester) async {
    await _pump(tester);

    final Finder logo = find.byType(Image);
    expect(logo, findsOneWidget);
    final Image image = tester.widget<Image>(logo);
    final ImageProvider provider = image.image;
    expect(provider, isA<NetworkImage>());
    expect(
      (provider as NetworkImage).url,
      'http://logo.local/cctv1.png',
    );
  });

  testWidgets('没有 tvg-logo 的频道退回首字方块', (WidgetTester tester) async {
    await _pump(tester);

    // 只有一条带 logo 的频道会出 Image，另一条走首字方块。
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('凤'), findsOneWidget);
  });

  testWidgets('台标加载失败也不影响频道名与副标题', (WidgetTester tester) async {
    await _pump(tester);

    // 测试环境里网络图片必然失败，errorBuilder 落到首字方块。
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('CCTV1'), findsOneWidget);
    expect(find.text('CCTV1'.substring(0, 1)), findsOneWidget);
    expect(find.text('凤凰中文'), findsOneWidget);
    expect(find.text('单路地址'), findsNWidgets(2));
  });
}
