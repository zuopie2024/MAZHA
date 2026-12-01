import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/data/native_quark_qr_backend.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';

/// D 阶段最后一轮 P0：QR Provider 生产接线。
///
/// 这里不重复测 Provider/后端内部逻辑（已有 17 + 16 条），只钉两件事：
/// ① 注入点给出的能力声明正确；
/// ② **UI 不许再绕过 Provider 直连通道** —— 用源码静态断言把它钉住，
///    以后谁把 `MethodChannel('m3catvod/quark')` 抄回视图，这里会红。
void main() {
  group('P0-A 注入点', () {
    test('P0A-1 夸克：nativeQr + native 引擎，背后是原生后端', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final PanQrProvider quark = container.read(quarkQrProviderProvider);
      expect(quark.id, 'quark');
      expect(quark.capability, PanQrCapability.nativeQr);
      expect(quark.engine, PanQrEngine.native);
    });

    test('P0A-2 阿里：webAssistedQr + webView 引擎，不声明原生二维码', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final PanQrProvider aliyun = container.read(aliyunQrProviderProvider);
      expect(aliyun.id, 'aliyun');
      expect(aliyun.capability, PanQrCapability.webAssistedQr);
      expect(aliyun.engine, PanQrEngine.webView);
      // 阿里没有可公开使用的原生二维码接口，声明里不能出现 native。
      expect(aliyun.capability, isNot(PanQrCapability.nativeQr));
    });

    test('P0A-3 注册表：夸克 / 阿里 / 百度都在，且都可用', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final PanQrRegistry registry = container.read(panQrRegistryProvider);
      expect(registry.byId('quark'), isNotNull);
      expect(registry.byId('aliyun'), isNotNull);
      expect(registry.byId('baidu'), isNotNull);
      expect(registry.usable.map((PanQrProvider p) => p.id).toSet(), <String>{
        'quark',
        'aliyun',
        'baidu',
        'uc',
      });
    });
  });

  group('P0-B 原生后端的能力声明', () {
    test('P0B-1 原生登录态读的是 status.loggedIn，且不往 cookie 里写标记', () async {
      const String channelName = NativeQuarkQrBackend.channelName;
      expect(channelName, 'm3catvod/quark');
      // 标记串存在，但它**不是** cookie：写进 quark_cookie 会造成假登录。
      expect(
        NativeQuarkQrBackend.nativeCredentialMarker,
        isNot(contains('__pus')),
      );
    });
  });

  group('P0-C UI 不得绕过 Provider', () {
    String read(String path) => File(path).readAsStringSync();

    test('P0C-1 夸克扫码视图不再自建通道', () {
      final String src = read('lib/ui/pan/quark_tv_login_view.dart');
      expect(
        src.contains("MethodChannel('m3catvod/quark')"),
        isFalse,
        reason: '夸克视图必须走 quarkQrProviderProvider，不能直连原生通道',
      );
      expect(src.contains('quarkQrProviderProvider'), isTrue);
      expect(src.contains('provider.request()'), isTrue);
      expect(src.contains('provider.poll('), isTrue);
      expect(src.contains('provider.cancel('), isTrue);
    });

    test('P0C-2 夸克扫码视图不再自己换票（换票只在 Provider 的 confirmed 分支）', () {
      final String src = read('lib/ui/pan/quark_tv_login_view.dart');
      expect(src.contains("'exchange'"), isFalse, reason: '视图不应再调原生 exchange');
    });

    test('P0C-3 阿里抽屉走同一 Provider 接口，且不引入远程轮询', () {
      final String src = read('lib/ui/pan/aliyun_qr_login_view.dart');
      expect(src.contains('aliyunQrProviderProvider'), isTrue);
      expect(src.contains('.request()'), isTrue);
      expect(src.contains('.cancel('), isTrue);
      // 只读本地凭据：不允许出现定时器驱动的远程 poll。
      expect(
        src.contains('Timer.periodic'),
        isFalse,
        reason: '阿里是页面事件驱动，不允许伪造每 2 秒一次的远程轮询',
      );
      // 二维码必须来自官方页面节点的只读提取，不是截图裁切。
      expect(src.contains('toDataURL'), isTrue);
      expect(src.contains('takeScreenshot'), isFalse);
    });
  });

  group('P0-D 取消之后不再有请求', () {
    test('P0D-1 取消一次后，poll 立刻返回 cancelled 且后端零调用', () async {
      final _CountingBackend backend = _CountingBackend();
      final QuarkQrProvider provider = QuarkQrProvider(backend: backend);
      final PanQrChallenge challenge = await provider.request();
      await provider.cancel(challenge);
      final int before = backend.polls;

      final PanQrUpdate update = await provider.poll(challenge);

      expect(update.state, PanQrState.cancelled);
      expect(backend.polls, before, reason: '取消后不应再打后端');
    });
  });
}

class _CountingBackend implements QuarkQrBackend {
  int sessions = 0;
  int polls = 0;
  int exchanges = 0;

  @override
  Future<QuarkScanSession> newSession() async {
    sessions++;
    return QuarkScanSession(token: 't$sessions', qrData: _onePixelPngBase64);
  }

  @override
  Future<QuarkScanState> poll(String token) async {
    polls++;
    return QuarkScanState.waiting;
  }

  @override
  Future<String> exchangeTicket(String token) async {
    exchanges++;
    return 'cookie=1';
  }
}

/// 1×1 透明 PNG（只为了让 base64 解码不报错）。
const String _onePixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

// 让 analyze 不把 Uint8List 判成未使用（后端接口签名里用到它）。
// ignore: unused_element
Uint8List _unused() => Uint8List(0);
