import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/live/epg_parser.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/live/live_view.dart';

LiveChannel _channel(String name, {String tvgId = '', String tvgName = ''}) {
  return LiveChannel(
    name: name,
    number: '',
    logo: '',
    tvgId: tvgId,
    tvgName: tvgName,
    userAgent: '',
    urls: <String>['http://stream.local/$name.m3u8'],
    headers: const <String, String>{},
  );
}

LiveLoad _load({required List<LiveChannel> channels, required String epg}) {
  return LiveLoad(
    playlist: LivePlaylist(
      epg: epg,
      groups: <LiveGroup>[LiveGroup(name: '央视频道', channels: channels)],
    ),
    bytes: 1024,
    format: 'm3u',
    preview: '#EXTM3U',
  );
}

/// 覆盖「现在」的节目单：每台一条 2 小时的节目。
EpgTable _tableNow(Map<String, String> titles) {
  final DateTime now = DateTime.now();
  final Map<String, List<EpgProgramme>> byChannel =
      <String, List<EpgProgramme>>{};
  titles.forEach((String id, String title) {
    byChannel[id] = <EpgProgramme>[
      EpgProgramme(
        channelId: id,
        title: title,
        start: now.subtract(const Duration(hours: 1)),
        stop: now.add(const Duration(hours: 1)),
      ),
    ];
  });
  return EpgTable(
    displayNames: <String, String>{for (final String id in titles.keys) id: id},
    byChannel: byChannel,
  );
}

Widget _app(Widget child) {
  return MaterialApp(
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
    home: child,
  );
}

void main() {
  testWidgets('有节目单时副标题显示当前节目名', (WidgetTester tester) async {
    final LiveLoad load = _load(
      channels: <LiveChannel>[_channel('CCTV1', tvgId: 'CCTV1')],
      epg: 'https://epg.local/112114.xml.gz',
    );
    final EpgTable table = _tableNow(<String, String>{'CCTV1': '新闻联播'});

    await tester.pumpWidget(
      _app(
        LiveView(
          loader: () async => load,
          epgLoader: (String url) async => table,
          onPlay: (_, _, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('新闻联播'), findsOneWidget);
    // 有节目单时不再显示地址形态
    expect(find.text('单路地址'), findsNothing);
  });

  testWidgets('节目单对不上时老实显示地址形态，不编节目名', (WidgetTester tester) async {
    final LiveLoad load = _load(
      channels: <LiveChannel>[_channel('某地方台', tvgId: 'LOCAL-1')],
      epg: 'https://epg.local/112114.xml.gz',
    );
    final EpgTable table = _tableNow(<String, String>{'CCTV1': '新闻联播'});

    await tester.pumpWidget(
      _app(
        LiveView(
          loader: () async => load,
          epgLoader: (String url) async => table,
          onPlay: (_, _, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('单路地址'), findsOneWidget);
    expect(find.text('新闻联播'), findsNothing);
  });

  testWidgets('没有 x-tvg-url 时不请求节目单', (WidgetTester tester) async {
    int calls = 0;
    final LiveLoad load = _load(
      channels: <LiveChannel>[_channel('CCTV1', tvgId: 'CCTV1')],
      epg: '',
    );

    await tester.pumpWidget(
      _app(
        LiveView(
          loader: () async => load,
          epgLoader: (String url) async {
            calls++;
            return emptyEpg;
          },
          onPlay: (_, _, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(find.text('单路地址'), findsOneWidget);
  });

  testWidgets('tvg-id 对不上时按台名兜底匹配', (WidgetTester tester) async {
    final LiveLoad load = _load(
      channels: <LiveChannel>[_channel('CCTV1 综合', tvgId: 'unknown-id')],
      epg: 'https://epg.local/112114.xml.gz',
    );
    final EpgTable table = EpgTable(
      displayNames: const <String, String>{'CCTV1': 'CCTV1 综合'},
      byChannel: <String, List<EpgProgramme>>{
        'CCTV1': <EpgProgramme>[
          EpgProgramme(
            channelId: 'CCTV1',
            title: '焦点访谈',
            start: DateTime.now().subtract(const Duration(minutes: 10)),
            stop: DateTime.now().add(const Duration(minutes: 20)),
          ),
        ],
      },
    );

    await tester.pumpWidget(
      _app(
        LiveView(
          loader: () async => load,
          epgLoader: (String url) async => table,
          onPlay: (_, _, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('焦点访谈'), findsOneWidget);
  });
}
