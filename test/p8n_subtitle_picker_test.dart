import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/ui/player/widgets/subtitle_picker.dart';
import 'package:material_ui/material_ui.dart';

/// 只覆盖 `search`：面板只负责列候选，下载与加载在播放页做。
class _FakeService extends SubtitleService {
  _FakeService({
    this.offers = const <SubtitleOffer>[],
    this.error,
    this.onSearch,
  }) : super(
         fetcher: (String url) async =>
             const SubtitleResponse(status: 200, body: ''),
       );

  final List<SubtitleOffer> offers;
  final SubtitleException? error;
  final void Function(String keyword)? onSearch;
  final List<String> searched = <String>[];

  @override
  Future<List<SubtitleOffer>> search(String keyword) async {
    searched.add(keyword);
    onSearch?.call(keyword);
    if (error != null) {
      throw error!;
    }
    return offers;
  }
}

const SubtitleOffer _offer = SubtitleOffer(
  title: 'Inception (2010) 简中',
  language: '简中',
  url: 'https://example.com/a.srt',
  size: '68KB',
  downloads: 4210,
);

Future<SubtitleOffer?> _run(
  WidgetTester tester, {
  required _FakeService service,
  String initialQuery = 'Inception',
}) async {
  SubtitleOffer? picked;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<SubtitleOffer>(
                  MaterialPageRoute<SubtitleOffer>(
                    builder: (_) => SubtitlePicker(
                      service: service,
                      initialQuery: initialQuery,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return picked;
}

void main() {
  testWidgets('打开即用初始检索词搜一次，并显示候选的语言/下载量/大小', (WidgetTester tester) async {
    final _FakeService service = _FakeService(offers: <SubtitleOffer>[_offer]);
    await _run(tester, service: service);

    expect(service.searched, <String>['Inception']);
    expect(find.text('字幕来源'), findsOneWidget);
    expect(find.text('简中 · 下载 4210 · 68KB'), findsOneWidget);
  });

  testWidgets('点候选返回那一条 offer（播放页据此下载生效）', (WidgetTester tester) async {
    final _FakeService service = _FakeService(offers: <SubtitleOffer>[_offer]);
    SubtitleOffer? picked;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<SubtitleOffer>(
                  MaterialPageRoute<SubtitleOffer>(
                    builder: (_) => SubtitlePicker(
                      service: service,
                      initialQuery: 'Inception',
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inception (2010) 简中'));
    await tester.pumpAndSettle();

    expect(picked?.url, 'https://example.com/a.srt');
    expect(find.text('字幕来源'), findsNothing);
  });

  testWidgets('空检索词不发请求，提示先检索', (WidgetTester tester) async {
    final _FakeService service = _FakeService(offers: <SubtitleOffer>[_offer]);
    await _run(tester, service: service, initialQuery: '  ');

    expect(service.searched, isEmpty);
    expect(find.text('还没有检索'), findsOneWidget);
  });

  testWidgets('搜不到时如实说没匹配，不编造候选', (WidgetTester tester) async {
    final _FakeService service = _FakeService();
    await _run(tester, service: service);

    expect(find.text('没有匹配的字幕'), findsOneWidget);
  });

  testWidgets('字幕站报错时把错误码与原因显示出来', (WidgetTester tester) async {
    final _FakeService service = _FakeService(
      error: const SubtitleException(SubtitleErrorCode.httpStatus, '503'),
    );
    await _run(tester, service: service);

    expect(find.text('搜不到字幕'), findsOneWidget);
    expect(find.text('subtitle-http-status：503'), findsOneWidget);
  });

  testWidgets('改检索词再搜：用新词重新请求', (WidgetTester tester) async {
    final _FakeService service = _FakeService(offers: <SubtitleOffer>[_offer]);
    await _run(tester, service: service);

    // 页面现在有两个输入框（检索词 + 字幕直链），这里只改检索词那个。
    await tester.enterText(find.byType(TextField).first, 'FBI');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(service.searched, <String>['Inception', 'FBI']);
  });
}
