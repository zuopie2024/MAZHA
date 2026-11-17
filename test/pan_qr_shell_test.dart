import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/l10n/ui_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';

/// 1×1 透明 PNG，仅用于让 `Image.memory` 有合法字节。
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

Widget _host(Widget child, {Size size = const Size(1080, 2340)}) {
  return MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppStrings.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppStrings.delegate,
      M3UiLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: MediaQuery(
      data: MediaQueryData(size: size, devicePixelRatio: 2.625),
      child: child,
    ),
  );
}

void main() {
  testWidgets('外壳：标题/状态/刷新按钮来自同一套组件', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        PanQrLoginShell(
          title: '夸克网盘登录',
          status: '请用夸克 App 扫码',
          refreshLabel: '刷新二维码',
          onRefresh: () {},
          onClose: () {},
          qr: _png,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('夸克网盘登录'), findsOneWidget);
    expect(find.text('请用夸克 App 扫码'), findsOneWidget);
    // 顶部与正文各一个「刷新二维码」，与夸克页一致。
    expect(find.text('刷新二维码'), findsNWidgets(2));
  });

  testWidgets('外壳：自定义码区内容（官方 WebView 视口）能渲染', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        PanQrLoginShell(
          title: '扫码登录',
          status: '请用阿里云盘 App 扫描官方二维码',
          qrChild: const ColoredBox(key: Key('qr-child'), color: Color(0xFF112233)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(PanQrStage), findsOneWidget);
    expect(find.byKey(const Key('qr-child')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('外壳：窄屏（合盖外屏 320dp）不溢出', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        PanQrLoginShell(
          title: '扫码登录',
          status: '请用阿里云盘 App 扫描官方二维码',
          qrChild: const ColoredBox(color: Color(0xFF112233)),
          qrSize: 240,
        ),
        size: const Size(320, 740),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
  });

  test('阿里云扫码页仍走官方页面与 Cookie 名判定，没有被改成假二维码', () {
    final String src = File('lib/ui/pan/aliyun_qr_login_view.dart')
        .readAsStringSync();
    expect(src.contains('AliyunWebLoginProbe.loginUrl'), isTrue);
    expect(src.contains('looksAuthorized'), isTrue);
    expect(src.contains('PanQrLoginShell'), isTrue);
    // 不允许出现自绘二维码/伪造成功
    expect(src.contains('QrPainter'), isFalse);
    expect(src.contains('authorized = true'), isFalse);
  });
}
