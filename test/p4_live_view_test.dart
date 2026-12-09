import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/live/live_view.dart';

LiveLoad _load() {
  const String text = '''
#EXTM3U x-tvg-url="http://epg.local/e.xml"
#EXTINF:-1 group-title="央视",CCTV-1
http://live.local/1.m3u8
#EXTINF:-1 group-title="央视",CCTV-2
http://live.local/2.m3u8
#EXTINF:-1 group-title="卫视",湖南卫视
http://live.local/hunan.m3u8
#EXTINF:-1 group-title="卫视",浙江卫视
http://live.local/zj.m3u8
''';
  return LiveLoad(
    playlist: parseLivePlaylist(text),
    bytes: text.length,
    format: 'm3u',
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required Future<LiveLoad?> Function() loader,
  void Function(BuildContext, LiveGroup, LiveChannel)? onPlay,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: LiveView(loader: loader, onPlay: onPlay),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('分组与频道都渲染出来，切组换内容', (WidgetTester tester) async {
    await _pump(tester, loader: () async => _load());

    // P4-3：分组名与频道数从「拼在 label 里」拆成 label + count，两段都必须在
    expect(find.text('央视'), findsOneWidget);
    expect(find.text('卫视'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ExpressiveChip),
        matching: find.text('2'),
      ),
      findsNWidgets(2),
    );
    expect(find.text('CCTV-1'), findsOneWidget);
    expect(find.text('湖南卫视'), findsNothing);

    await tester.tap(find.text('卫视'));
    await tester.pumpAndSettle();
    expect(find.text('湖南卫视'), findsOneWidget);
    expect(find.text('CCTV-1'), findsNothing);
  });

  testWidgets('过滤框按频道名筛选，清空后恢复', (WidgetTester tester) async {
    await _pump(tester, loader: () async => _load());

    await tester.enterText(find.byType(TextField), 'CCTV-2');
    await tester.pumpAndSettle();
    // 过滤框里也有同样的字面量，只在频道网格里找。
    final Finder grid = find.byType(GridView);
    expect(
      find.descendant(of: grid, matching: find.text('CCTV-2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: grid, matching: find.text('CCTV-1')),
      findsNothing,
    );

    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的频道'), findsOneWidget);
  });

  testWidgets('点频道把分组与频道交给播放回调', (WidgetTester tester) async {
    LiveChannel? picked;
    LiveGroup? pickedGroup;
    await _pump(
      tester,
      loader: () async => _load(),
      onPlay: (BuildContext _, LiveGroup group, LiveChannel channel) {
        pickedGroup = group;
        picked = channel;
      },
    );

    await tester.tap(find.text('CCTV-2'));
    await tester.pumpAndSettle();
    expect(pickedGroup?.name, '央视');
    expect(picked?.name, 'CCTV-2');
    expect(picked?.urls.first, 'http://live.local/2.m3u8');
  });

  testWidgets('订阅里没有直播源时给出可操作提示', (WidgetTester tester) async {
    await _pump(tester, loader: () async => null);
    expect(find.text('还没有直播源'), findsOneWidget);
    expect(find.textContaining('lives'), findsOneWidget);
  });

  testWidgets('格式不对时不谎称有频道，说明字节数与形态', (WidgetTester tester) async {
    await _pump(
      tester,
      loader: () async => const LiveLoad(
        playlist: LivePlaylist(epg: '', groups: <LiveGroup>[]),
        bytes: 2191,
        format: 'unknown',
      ),
    );
    expect(find.text('这份直播源解析不出频道'), findsOneWidget);
    expect(find.textContaining('2191'), findsOneWidget);
    expect(find.textContaining('unknown'), findsOneWidget);
  });
}
