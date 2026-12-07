import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/l10n/ui_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';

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
    // 抽屉内容用统一的 QR 内容区，不再是整页外壳。
    expect(src.contains('PanQrLoginBody'), isTrue);
    expect(src.contains('PanQrLoginShell'), isFalse);
    // 不允许出现自绘二维码/伪造成功
    expect(src.contains('QrPainter'), isFalse);
    expect(src.contains('authorized = true'), isFalse);
  });


  test('夸克与阿里云盘共用同一个抽屉容器', () async {
    final String quark =
        await File('lib/ui/pan/quark_tv_login_view.dart').readAsString();
    final String aliyun =
        await File('lib/ui/pan/aliyun_qr_login_view.dart').readAsString();
    final String drawer =
        await File('lib/ui/pan/pan_qr_login_drawer.dart').readAsString();

    // 抽屉只有一份实现，且两种网盘都调用它。
    expect(drawer.contains('showPanQrLoginDrawer'), isTrue);
    expect(drawer.contains('PanQrDrawerSheet'), isTrue);
    expect(quark.contains('PanQrDrawerSheet'), isTrue);
    expect(quark.contains('PanQrDrawerCard'), isTrue);
    expect(aliyun.contains('showPanQrLoginDrawer'), isTrue);

    // 阿里云盘不得再自己开整页：没有 Navigator.push、没有 PanQrLoginShell。
    expect(aliyun.contains('MaterialPageRoute'), isFalse);
    expect(aliyun.contains('PanQrLoginShell'), isFalse);
    expect(aliyun.contains('AliyunQrLoginView'), isFalse);
  });

  test('阿里云盘只读提取官方二维码，WebView 全程不可见', () async {
    final String aliyun =
        await File('lib/ui/pan/aliyun_qr_login_view.dart').readAsString();
    final String drawer =
        await File('lib/ui/pan/pan_qr_login_drawer.dart').readAsString();

    // 只读提取真实二维码数据（canvas dataURL / img src）。
    expect(aliyun.contains('toDataURL'), isTrue);
    expect(aliyun.contains('runJavaScriptReturningResult'), isTrue);
    // 不得再用"裁切官方页"的方式展示：没有固定画布、没有位移变换、没有裁切容器。
    expect(aliyun.contains('Transform.translate'), isFalse);
    expect(aliyun.contains('OverflowBox'), isFalse);
    expect(aliyun.contains('ClipRect'), isFalse);
    expect(aliyun.contains('_rawViewport'), isFalse);
    expect(aliyun.contains('getBoundingClientRect'), isFalse);
    // 官方页从第一帧起就挂在这个 1×1 的不可见槽里。
    expect(aliyun.contains('width: 1'), isTrue);
    expect(aliyun.contains('height: 1'), isTrue);
    expect(aliyun.contains('Opacity('), isTrue);
    // 后台失败时给原生错误，不退回网页。
    expect(aliyun.contains('pan.qrExtractFailed'), isTrue);
    // 只读：不得出现改 DOM / 改样式 / 改授权结果的脚本。
    for (final String banned in <String>[
      '.style',
      'innerHTML',
      'document.cookie =',
      'localStorage.setItem',
    ]) {
      expect(aliyun.contains(banned), isFalse, reason: 'JS 不得写入: $banned');
    }
    // 抽屉尺寸规则与夸克一致（520 / 0.92 / 28）。
    expect(drawer.contains('520'), isTrue);
    expect(drawer.contains('0.92'), isTrue);
    // 圆角从字面量 28 改成 token：规格没变，只是唯一来源换成 ExpressiveTokens.cornerSheet。
    expect(drawer.contains('ExpressiveTokens.cornerSheet'), isTrue);
    expect(ExpressiveTokens.cornerSheet, 28);
  });
}
