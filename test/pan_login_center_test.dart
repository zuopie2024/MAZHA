import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/ui/pan/pan_login_center.dart';

void main() {
  group('panLoginKindOf', () {
    test('原生引擎的夸克 / UC 映射到夸克登录体', () {
      expect(panLoginKindOf('quark', PanQrEngine.native), PanLoginKind.quark);
      expect(panLoginKindOf('uc', PanQrEngine.native), PanLoginKind.none);
    });

    test('WebView 引擎的阿里映射到阿里登录体', () {
      expect(
        panLoginKindOf('aliyun', PanQrEngine.webView),
        PanLoginKind.aliyun,
      );
    });

    test('WebView 引擎的百度映射到百度登录体（P9 新增）', () {
      expect(panLoginKindOf('baidu', PanQrEngine.webView), PanLoginKind.baidu);
    });

    test('WebView 引擎的 UC 映射到 UC 登录体（P9 第二片）', () {
      expect(panLoginKindOf('uc', PanQrEngine.webView), PanLoginKind.uc);
    });

    test('没有引擎的一律不出现（避免假入口）', () {
      expect(panLoginKindOf('baidu', PanQrEngine.none), PanLoginKind.none);
      expect(panLoginKindOf('pan115', PanQrEngine.none), PanLoginKind.none);
      expect(panLoginKindOf('tianyi', PanQrEngine.none), PanLoginKind.none);
    });

    test('引擎与盘不匹配时不生成登录体（不猜测协议）', () {
      expect(panLoginKindOf('baidu', PanQrEngine.native), PanLoginKind.none);
      expect(panLoginKindOf('quark', PanQrEngine.webView), PanLoginKind.none);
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
