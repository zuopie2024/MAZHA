import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/ui/player/widgets/subtitle_picker.dart';
import 'package:material_ui/material_ui.dart';

/// 字幕站搜不到时的出路：手填直链。这里只验「地址怎么变成 offer」，
/// 下载与解析在 `SubtitleService.load()`（已有 p8f 覆盖）。
class _FakeService extends SubtitleService {
  _FakeService()
    : super(
        fetcher: (String url) async =>
            const SubtitleResponse(status: 200, body: ''),
      );

  @override
  Future<List<SubtitleOffer>> search(String keyword) async =>
      const <SubtitleOffer>[];
}

/// 最近一次页面 pop 出来的结果（`null` = 没返回 offer / 根本没返回）。
SubtitleOffer? _picked;

Future<void> _openPicker(WidgetTester tester) async {
  _picked = null;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                _picked = await Navigator.of(context).push<SubtitleOffer>(
                  MaterialPageRoute<SubtitleOffer>(
                    builder: (_) => SubtitlePicker(
                      service: _FakeService(),
                      initialQuery: '',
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
}

void main() {
  testWidgets('手填直链后点「加载」会带着该地址返回，语言标为外挂', (WidgetTester tester) async {
    await _openPicker(tester);

    await tester.enterText(
      find.byType(TextField).last,
      'http://127.0.0.1:8899/sub/demo.srt',
    );
    await tester.tap(find.widgetWithText(FilledButton, '加载'));
    await tester.pumpAndSettle();

    expect(find.byType(SubtitlePicker), findsNothing, reason: '应当已返回上一页');
    final SubtitleOffer? offer = _picked;
    expect(offer, isNotNull);
    expect(offer!.url, 'http://127.0.0.1:8899/sub/demo.srt');
    expect(offer.language, '外挂');
    expect(offer.title, 'demo.srt');
  });

  testWidgets('非 http(s) 地址不发请求、也不离开页面，只把错误写在输入框下', (WidgetTester tester) async {
    await _openPicker(tester);

    await tester.enterText(find.byType(TextField).last, 'ftp://example.com/a.srt');
    await tester.tap(find.widgetWithText(FilledButton, '加载'));
    await tester.pumpAndSettle();

    expect(find.byType(SubtitlePicker), findsOneWidget, reason: '仍在字幕页');
    expect(find.text('请填 http(s) 开头的字幕直链'), findsOneWidget);
    expect(_picked, isNull);
  });

  testWidgets('空地址同样只报错、不返回', (WidgetTester tester) async {
    await _openPicker(tester);

    await tester.tap(find.widgetWithText(FilledButton, '加载'));
    await tester.pumpAndSettle();

    expect(find.byType(SubtitlePicker), findsOneWidget);
    expect(find.text('请填 http(s) 开头的字幕直链'), findsOneWidget);
    expect(_picked, isNull);
  });
}
