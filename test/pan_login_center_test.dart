import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/ui/pan/pan_login_center.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';

void main() {
  group('panLoginKindOf', () {
    test('原生引擎的五家网盘都映射到统一原生二维码登录体', () {
      for (final String id in <String>[
        'quark',
        'aliyun',
        'baidu',
        'uc',
        'pan115',
      ]) {
        expect(
          panLoginKindOf(id, PanQrEngine.native),
          PanLoginKind.native,
          reason: '$id 已有官方原生二维码协议',
        );
      }
    });

    test('旧 WebView 引擎仅作阿里 / 百度 / UC 兼容回退', () {
      expect(panLoginKindOf('aliyun', PanQrEngine.webView), PanLoginKind.web);
      expect(panLoginKindOf('baidu', PanQrEngine.webView), PanLoginKind.web);
      expect(panLoginKindOf('uc', PanQrEngine.webView), PanLoginKind.web);
      expect(panLoginKindOf('quark', PanQrEngine.webView), PanLoginKind.none);
      expect(panLoginKindOf('pan115', PanQrEngine.webView), PanLoginKind.none);
    });

    test('没有引擎的一律不出现（避免假入口）', () {
      expect(panLoginKindOf('baidu', PanQrEngine.none), PanLoginKind.none);
      expect(panLoginKindOf('pan115', PanQrEngine.none), PanLoginKind.none);
      expect(panLoginKindOf('tianyi', PanQrEngine.none), PanLoginKind.none);
    });

    test('原生引擎只认已登记的原生协议，不猜测未知盘', () {
      expect(panLoginKindOf('tianyi', PanQrEngine.native), PanLoginKind.none);
      expect(panLoginKindOf('pan123', PanQrEngine.native), PanLoginKind.none);
    });
  });

  group('PanQrRegistry.usable 与展示层一致', () {
    test('默认注册表里夸克 / 阿里 / 百度都可用（P9 起百度有协议）', () {
      final PanQrRegistry registry = PanQrRegistry();
      final List<String> ids = registry.usable
          .map((PanQrProvider provider) => provider.id)
          .toList();
      expect(ids.contains('quark'), isTrue);
      expect(ids.contains('aliyun'), isTrue);
      expect(ids.contains('baidu'), isTrue);
      expect(ids.contains('uc'), isTrue);
      expect(ids.length, 4);
    });

    test('不可用能力不进 usable（不出现点不动的入口）', () {
      final PanQrRegistry registry = PanQrRegistry(<PanQrProvider>[
        _FakeProvider('baidu', PanQrCapability.unsupported),
        _FakeProvider('quark', PanQrCapability.nativeQr),
      ]);
      final List<String> ids = registry.usable
          .map((PanQrProvider provider) => provider.id)
          .toList();
      expect(ids, <String>['quark']);
    });
  });

  group('线路即 provider（阶段 C）', () {
    PanLoginEntry entry(String id) => PanLoginEntry(
      id: id,
      label: id,
      glyph: AppGlyphs.cloudSync,
      body: const SizedBox.shrink(),
    );

    test('panLoginProviderId：自有盘与分享盘共用夸克那一套授权', () {
      expect(panLoginProviderId(PanProvider.quark), 'quark');
      expect(panLoginProviderId(PanProvider.quarkTv), 'quark');
      expect(panLoginProviderId(PanProvider.baidu), 'baidu');
      expect(panLoginProviderId(PanProvider.uc), 'uc');
      expect(panLoginProviderId(PanProvider.aliyun), 'aliyun');
      expect(panLoginProviderId(PanProvider.pan115), 'pan115');
    });

    test('panLoginProviderId：认不出是哪家时返回 null，不猜', () {
      expect(panLoginProviderId(PanProvider.unknown), isNull);
    });

    test('filterPanLoginEntries：指定 provider 后只剩它（选择器不再出现）', () {
      final List<PanLoginEntry> all = <PanLoginEntry>[
        entry('quark'),
        entry('aliyun'),
        entry('baidu'),
        entry('uc'),
      ];
      final List<PanLoginEntry> only = filterPanLoginEntries(
        all,
        onlyProviderId: 'quark',
      );
      expect(only.length, 1);
      expect(only.single.id, 'quark');
    });

    test('filterPanLoginEntries：不指定时四家都在（管理入口保持原样）', () {
      final List<PanLoginEntry> all = <PanLoginEntry>[
        entry('quark'),
        entry('aliyun'),
        entry('baidu'),
        entry('uc'),
      ];
      expect(filterPanLoginEntries(all).length, 4);
    });

    test('filterPanLoginEntries：指定的盘没有登录协议时回退到全部', () {
      final List<PanLoginEntry> all = <PanLoginEntry>[entry('quark')];
      final List<PanLoginEntry> shown = filterPanLoginEntries(
        all,
        onlyProviderId: 'tianyi',
      );
      expect(shown.single.id, 'quark');
    });
  });
}

class _FakeProvider implements PanQrProvider {
  _FakeProvider(this.id, this.capability);

  @override
  final String id;

  @override
  final PanQrCapability capability;

  @override
  String get label => id;

  @override
  PanQrEngine get engine => PanQrEngine.none;

  @override
  Future<PanQrChallenge> request() => throw UnimplementedError();

  @override
  Future<PanQrUpdate> poll(PanQrChallenge challenge) =>
      throw UnimplementedError();

  @override
  Future<void> cancel(PanQrChallenge challenge) async {}

  @override
  Future<bool> hasCredential() async => false;

  @override
  Future<void> signOut() async {}
}
