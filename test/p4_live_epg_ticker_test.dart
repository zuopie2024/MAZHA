import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/live/epg_parser.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/ui/live/live_view.dart';

/// 页面常开时「当前节目」必须跟着时间走。
///
/// 现场：打开直播页停在 10:30，10:59 之后界面仍写着上一个节目 ——
/// 因为 `build` 里取 `DateTime.now()` 却没有任何东西触发重建。
void main() {
  LiveChannel channel() => const LiveChannel(
    name: 'CCTV1',
    number: '',
    logo: '',
    tvgId: 'cctv1',
    tvgName: 'CCTV1',
    userAgent: '',
    urls: <String>['http://stream.local/cctv1.m3u8'],
    headers: <String, String>{},
  );

  LiveLoad load() => LiveLoad(
    playlist: const LivePlaylist(
      epg: 'http://epg.local/x.xml',
      groups: <LiveGroup>[LiveGroup(name: '央视频道', channels: <LiveChannel>[])],
    ),
    bytes: 1024,
    format: 'm3u',
    preview: '#EXTM3U',
  );

  EpgTable table() => EpgTable(
    displayNames: const <String, String>{'cctv1': 'CCTV1'},
    byChannel: <String, List<EpgProgramme>>{
      'cctv1': <EpgProgramme>[
        EpgProgramme(
          channelId: 'cctv1',
          title: 'A 节目',
          start: DateTime(2026, 12, 2, 10),
          stop: DateTime(2026, 12, 2, 11),
        ),
        EpgProgramme(
          channelId: 'cctv1',
          title: 'B 节目',
          start: DateTime(2026, 12, 2, 11),
          stop: DateTime(2026, 12, 2, 12),
        ),
      ],
    },
  );

  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
    home: child,
  );

  testWidgets('跨过节目边界后副标题自动换成下一个节目', (WidgetTester tester) async {
    DateTime fakeNow = DateTime(2026, 12, 2, 10, 30);
    await tester.pumpWidget(
      app(
        LiveView(
          loader: () async => LiveLoad(
            playlist: LivePlaylist(
              epg: 'http://epg.local/x.xml',
              groups: <LiveGroup>[
                LiveGroup(name: '央视频道', channels: <LiveChannel>[channel()]),
              ],
            ),
            bytes: 1024,
            format: 'm3u',
            preview: '#EXTM3U',
          ),
          epgLoader: (String url) async => table(),
          clock: () => fakeNow,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A 节目'), findsOneWidget);
    expect(find.text('B 节目'), findsNothing);

    // 时间走过 11:00，但在这之前没有任何交互。
    fakeNow = DateTime(2026, 12, 2, 11, 5);
    await tester.pump(LiveView.tickInterval);
    await tester.pumpAndSettle();

    expect(find.text('B 节目'), findsOneWidget);
    expect(find.text('A 节目'), findsNothing);
  });

  testWidgets('离开页面后时钟停掉，不留下 pending timer', (WidgetTester tester) async {
    await tester.pumpWidget(
      app(
        LiveView(
          loader: () async => LiveLoad(
            playlist: LivePlaylist(
              epg: '',
              groups: <LiveGroup>[
                LiveGroup(name: '央视频道', channels: <LiveChannel>[channel()]),
              ],
            ),
            bytes: 1024,
            format: 'm3u',
            preview: '#EXTM3U',
          ),
          clock: () => DateTime(2026, 12, 2, 10, 30),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await tester.pump();
    // 测试框架在用例结束时会因未取消的 periodic timer 报错，走到这里即已通过。
    expect(find.byType(LiveView), findsNothing);
  });

  test('空表与 load 结构本身不依赖时钟', () {
    expect(load().playlist.groups.single.channels, isEmpty);
    expect(
      table().programmeAt('cctv1', DateTime(2026, 12, 2, 10, 30))?.title,
      'A 节目',
    );
  });
}
