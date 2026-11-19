import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/data/native_quark_qr_backend.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

/// D-REPAIR-3 / B4：原生夸克后端适配层的通道级测试。
///
/// 用 `TestDefaultBinaryMessengerBinding` 把 `m3catvod/quark` 换成假实现，
/// 断言「调了哪个方法、传了什么参数、状态映射对不对」——
/// 不联网、不碰设备、不改现有登录流程。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(NativeQuarkQrBackend.channelName);
  final List<MethodCall> seen = <MethodCall>[];

  /// 一个 1×1 的合法 PNG（只用于魔数校验）。
  final String pngBase64 = base64Encode(<int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  ]);

  void mock(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) {
          seen.add(call);
          return handler(call);
        });
  }

  setUp(() {
    seen.clear();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('B1 取码（startAuth）', () {
    test('映射原生 startAuth：token 取 queryToken，二维码解成 PNG 字节', () async {
      mock((MethodCall call) async {
        expect(call.method, 'startAuth');
        return <String, Object?>{
          'qrBase64': pngBase64,
          'queryToken': 'qt-123',
          'expiresInSec': 160,
          'deviceId': 'dev-1',
        };
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();

      final QuarkScanSession session = await backend.newSession();

      expect(session.token, 'qt-123');
      expect(session.qrData, pngBase64);
      final Uint8List? bytes = backend.qrPng('qt-123');
      expect(bytes, isNotNull);
      expect(bytes!.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
      expect(backend.calls, <String>['startAuth']);
    });

    test('JPEG 位图也接受（上游换图格式时不误判成脏数据）', () {
    final Uint8List jpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46]);
    final String b64 = base64Encode(jpeg);
    expect(NativeQuarkQrBackend.decodeQrBase64(b64), jpeg);
  });

test('qrBase64 带 data: 前缀也能解码', () {
      final Uint8List bytes = NativeQuarkQrBackend.decodeQrBase64(
        'data:image/png;base64,$pngBase64',
      );
      expect(bytes.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
    });

    test('非法 base64 / 非位图一律 badPayload，不当成成功（PNG 与 JPEG 都放行）', () {
      expect(
        () => NativeQuarkQrBackend.decodeQrBase64('%%%not-base64%%%'),
        throwsA(
          isA<NativeQuarkQrException>().having(
            (NativeQuarkQrException e) => e.kind,
            'kind',
            NativeQuarkErrorKind.badPayload,
          ),
        ),
      );
      expect(
        () => NativeQuarkQrBackend.decodeQrBase64(base64Encode('hello world'.codeUnits)),
        throwsA(
          isA<NativeQuarkQrException>().having(
            (NativeQuarkQrException e) => e.kind,
            'kind',
            NativeQuarkErrorKind.badPayload,
          ),
        ),
      );
    });

    test('重复 newSession 不产生第二个授权任务', () async {
      mock((MethodCall call) async => <String, Object?>{
        'qrBase64': pngBase64,
        'queryToken': 'qt-1',
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();

      final QuarkScanSession a = await backend.newSession();
      final QuarkScanSession b = await backend.newSession();

      expect(a.token, b.token);
      expect(seen.length, 1, reason: '同一会话只允许一次 startAuth');
    });

    test('原生报错 → native 错误，且不是超时', () async {
      mock((MethodCall call) async {
        throw PlatformException(code: 'quark_error', message: 'authorize failed');
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();

      await expectLater(
        backend.newSession(),
        throwsA(
          isA<NativeQuarkQrException>()
              .having(
                (NativeQuarkQrException e) => e.kind,
                'kind',
                NativeQuarkErrorKind.native,
              )
              .having((NativeQuarkQrException e) => e.code, 'code', 'quark_error'),
        ),
      );
    });
  });

  group('B1 轮询（poll）状态映射', () {
    test('waiting / expired / error / scanned 各自映射', () async {
      String next = 'waiting';
      mock((MethodCall call) async {
        expect(call.method, 'poll');
        expect(call.arguments['queryToken'], 'qt-1');
        return <String, Object?>{'state': next};
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();

      expect(await backend.poll('qt-1'), QuarkScanState.waiting);
      next = 'expired';
      expect(await backend.poll('qt-1'), QuarkScanState.expired);
      next = 'scanned';
      expect(await backend.poll('qt-1'), QuarkScanState.scanned);
      next = 'error';
      expect(await backend.poll('qt-1'), QuarkScanState.failed);
      next = 'something-new';
      expect(await backend.poll('qt-1'), QuarkScanState.failed);
    });

    test('confirmed 但没带 code → failed（不假成功）', () async {
      mock((MethodCall call) async => <String, Object?>{'state': 'confirmed'});
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      expect(await backend.poll('qt-1'), QuarkScanState.failed);
    });

    test('confirmed 记住 code，供 exchange 使用', () async {
      mock((MethodCall call) async => <String, Object?>{
        'state': 'confirmed',
        'code': 'code-abc',
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      expect(await backend.poll('qt-1'), QuarkScanState.confirmed);

      mock((MethodCall call) async {
        expect(call.method, 'exchange');
        expect(call.arguments['code'], 'code-abc');
        return <String, Object?>{'ok': true, 'nickname': 'n'};
      });
      final String credential = await backend.exchangeTicket('qt-1');
      expect(credential, NativeQuarkQrBackend.nativeCredentialMarker);
    });
  });

  group('B1 换票（exchange）', () {
    test('ok=false → native 错误并带上原生 message', () async {
      mock((MethodCall call) async => <String, Object?>{
        'state': 'confirmed',
        'code': 'c1',
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      await backend.poll('qt-1');

      mock((MethodCall call) async => <String, Object?>{
        'ok': false,
        'message': 'code expired',
      });
      await expectLater(
        backend.exchangeTicket('qt-1'),
        throwsA(
          isA<NativeQuarkQrException>().having(
            (NativeQuarkQrException e) => e.message,
            'message',
            'code expired',
          ),
        ),
      );
    });

    test('还没 confirmed 就换票 → 本地拒绝，零通道调用', () async {
      mock((MethodCall call) async => <String, Object?>{});
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      await expectLater(
        backend.exchangeTicket('qt-none'),
        throwsA(isA<NativeQuarkQrException>()),
      );
      expect(seen, isEmpty);
    });
  });

  group('B1 取消 / 释放', () {
    test('release 后 poll 立刻终止且不再发请求', () async {
      mock((MethodCall call) async => <String, Object?>{'state': 'waiting'});
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      await backend.poll('qt-1');
      expect(seen.length, 1);

      backend.release('qt-1');

      expect(await backend.poll('qt-1'), QuarkScanState.failed);
      expect(seen.length, 1, reason: '释放后必须零额外网络请求');
      expect(backend.qrPng('qt-1'), isNull);
    });

    test('release 后 exchange 也不发请求', () async {
      mock((MethodCall call) async => <String, Object?>{
        'state': 'confirmed',
        'code': 'c1',
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      await backend.poll('qt-1');
      final int before = seen.length;
      backend.release('qt-1');

      await expectLater(
        backend.exchangeTicket('qt-1'),
        throwsA(isA<NativeQuarkQrException>()),
      );
      expect(seen.length, before);
    });

    test('release 后可以重新取码（新会话，不复用旧 token）', () async {
      int n = 0;
      mock((MethodCall call) async {
        n++;
        return <String, Object?>{'qrBase64': pngBase64, 'queryToken': 'qt-$n'};
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
      final QuarkScanSession first = await backend.newSession();
      backend.release(first.token);
      final QuarkScanSession second = await backend.newSession();

      expect(second.token, isNot(first.token));
      expect(seen.where((MethodCall c) => c.method == 'startAuth').length, 2);
    });
  });

  group('B1 超时', () {
    test('原生迟迟不回 → timeout（可重试），不与 native 错误混淆', () async {
      mock((MethodCall call) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return <String, Object?>{'qrBase64': pngBase64, 'queryToken': 'qt'};
      });
      final NativeQuarkQrBackend backend = NativeQuarkQrBackend(
        timeout: const Duration(milliseconds: 50),
      );

      await expectLater(
        backend.newSession(),
        throwsA(
          isA<NativeQuarkQrException>()
              .having(
                (NativeQuarkQrException e) => e.kind,
                'kind',
                NativeQuarkErrorKind.timeout,
              )
              .having((NativeQuarkQrException e) => e.retryable, 'retryable', isTrue),
        ),
      );
    });
  });

  group('B1 与既有 Provider 契约兼容', () {
    test('把原生后端塞进 QuarkQrProvider：confirmed → authorized，凭据来自 exchange', () async {
      mock((MethodCall call) async {
        switch (call.method) {
          case 'startAuth':
            return <String, Object?>{
              'qrBase64': pngBase64,
              'queryToken': 'qt-9',
            };
          case 'poll':
            return <String, Object?>{'state': 'confirmed', 'code': 'c9'};
          case 'exchange':
            return <String, Object?>{'ok': true, 'nickname': '用户'};
        }
        return null;
      });
      String? saved;
      final QuarkQrProvider provider = QuarkQrProvider(
        backend: NativeQuarkQrBackend(),
        saveCredential: (String value) async => saved = value,
      );

      final PanQrChallenge challenge = await provider.request();
      expect(challenge.payload, pngBase64);

      final PanQrUpdate update = await provider.poll(challenge);
      expect(update.state, PanQrState.authorized);
      expect(update.done, isTrue);
      expect(saved, NativeQuarkQrBackend.nativeCredentialMarker);
      // 能力标记仍然真实
      expect(provider.capability, PanQrCapability.nativeQr);
      expect(provider.engine, PanQrEngine.native);
    });
  });
}
