import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/ui/live/live_view.dart';

/// 直播瓦片尺寸必须跟着系统字号走。
///
/// 现场（APK 2308，`font_scale 2.0`）：瓦片写死 168×56，
/// 副标题被裁掉半行，只剩 `CCTV1` + 半个 `源 1/2`。
void main() {
  LiveChannel channel(String name) => LiveChannel(
    name: name,
    number: '',
    logo: '',
    tvgId: '',
    tvgName: '',
    userAgent: '',
    urls: <String>['http://stream.local/$name.m3u8'],
    headers: const <String, String>{},
  );

  LiveLoad load() => LiveLoad(
    playlist: LivePlaylist(
      epg: '',
      groups: <LiveGroup>[
        LiveGroup(
          name: '央视频道',
          channels: <LiveChannel>[channel('CCTV1'), channel('CCTV2')],
        ),
      ],
    ),
    bytes: 1024,
    format: 'm3u',
    preview: '#EXTM3U',
  );

  Future<SliverGridDelegateWithMaxCrossAxisExtent> pumpAt(
    WidgetTester tester,
    double scale,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: LiveView(loader: () async => load()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final GridView grid = tester.widget<GridView>(find.byType(GridView));
    return grid.gridDelegate as SliverGridDelegateWithMaxCrossAxisExtent;
  }

  testWidgets('1.0 倍字号下仍是 168×56，且不溢出', (WidgetTester tester) async {
    final SliverGridDelegateWithMaxCrossAxisExtent delegate = await pumpAt(
      tester,
      1,
    );
    expect(delegate.mainAxisExtent, 56);
    expect(delegate.maxCrossAxisExtent, 168);
    expect(tester.takeException(), isNull);
  });

  testWidgets('2.0 倍字号下瓦片长高到 86，副标题不被裁掉', (WidgetTester tester) async {
    final SliverGridDelegateWithMaxCrossAxisExtent delegate = await pumpAt(
      tester,
      2,
    );
    expect(delegate.mainAxisExtent, 86);
    expect(delegate.maxCrossAxisExtent, 208);
    expect(tester.takeException(), isNull);
    // 两条频道都还在（尺寸变化不该把内容挤掉）。
    expect(find.text('CCTV1'), findsOneWidget);
    expect(find.text('CCTV2'), findsOneWidget);
  });

  testWidgets('更大的字号继续长高，瓦片不裁字', (WidgetTester tester) async {
    final SliverGridDelegateWithMaxCrossAxisExtent delegate = await pumpAt(
      tester,
      3,
    );
    expect(delegate.mainAxisExtent, 116);
    expect(delegate.maxCrossAxisExtent, 248);
    expect(tester.takeException(), isNull);
  });
}
