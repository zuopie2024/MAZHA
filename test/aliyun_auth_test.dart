import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aliyun_auth.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';

/// 记录请求并返回预设 JSON，全程离线。
class _Fake implements HttpClientAdapter {
  _Fake(this.responses);

  final List<Map<String, Object?>> responses;
  final List<String> urls = <String>[];
  final List<Object?> bodies = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri.toString());
    bodies.add(options.data);
    final int index = (urls.length - 1).clamp(0, responses.length - 1);
    return ResponseBody.fromString(
      jsonEncode(responses[index]),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_Fake adapter) => Dio(
      BaseOptions(
        validateStatus: (_) => true,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    )..httpClientAdapter = adapter;

void main() {
  group('AliyunAuth 会话交换', () {
    test('用 refresh_token 换到 access_token，并保留服务端轮换的新 refresh_token', () async {
      final _Fake adapter = _Fake(<Map<String, Object?>>[
        <String, Object?>{
          'access_token': 'access-1',
          'refresh_token': 'refresh-rotated',
          'expires_in': 7200,
          'token_type': 'Bearer',
        },
      ]);
      final AliyunSession session =
          await AliyunAuth(dio: _dio(adapter)).loginWithRefreshToken('refresh-old');

      expect(session.accessToken, 'access-1');
      expect(session.refreshToken, 'refresh-rotated');
      expect(session.expiresAt, isNotNull);
      expect(adapter.urls.single, contains('auth.alipan.com/v2/account/token'));
      // 请求体必须只有这两个字段——多带 client_id/secret 就不是消费端接口了。
      expect(jsonDecode('${adapter.bodies.single}'), <String, Object?>{
        'refresh_token': 'refresh-old',
        'grant_type': 'refresh_token',
      });
    });

    test('主域名失败时回落到备用域名', () async {
      final _Fake adapter = _Fake(<Map<String, Object?>>[
        <String, Object?>{'code': 'Http502'},
        <String, Object?>{'access_token': 'access-2', 'refresh_token': 'r2', 'expires_in': 3600},
      ]);
      final AliyunSession session =
          await AliyunAuth(dio: _dio(adapter)).loginWithRefreshToken('refresh-old');

      expect(session.accessToken, 'access-2');
      expect(adapter.urls.length, 2);
      expect(adapter.urls.last, contains('auth.aliyundrive.com'));
    });

    test('refresh_token 被拒绝时抛可识别的授权异常', () async {
      final _Fake adapter = _Fake(<Map<String, Object?>>[
        <String, Object?>{'code': 'RefreshTokenInvalid', 'message': 'refresh token invalid'},
      ]);
      await expectLater(
        AliyunAuth(dio: _dio(adapter)).loginWithRefreshToken('bad'),
        throwsA(isA<AliyunAuthException>()
            .having((AliyunAuthException e) => e.code, 'code', 'RefreshTokenInvalid')
            .having((AliyunAuthException e) => e.needsReimport, 'needsReimport', isTrue)),
      );
    });

    test('空 refresh_token 不发请求', () async {
      final _Fake adapter = _Fake(<Map<String, Object?>>[<String, Object?>{}]);
      await expectLater(
        AliyunAuth(dio: _dio(adapter)).loginWithRefreshToken('   '),
        throwsA(isA<AliyunAuthException>()),
      );
      expect(adapter.urls, isEmpty);
    });

    test('会话未过期不刷新，过期才刷新', () async {
      final _Fake adapter = _Fake(<Map<String, Object?>>[
        <String, Object?>{'access_token': 'access-fresh', 'refresh_token': 'r-fresh', 'expires_in': 7200},
      ]);
      final AliyunAuth auth = AliyunAuth(dio: _dio(adapter));
      final DateTime now = DateTime(2026, 11, 17, 12);
      final AliyunSession alive = AliyunSession(
        accessToken: 'access-old',
        refreshToken: 'r-old',
        expiresAt: now.add(const Duration(hours: 1)),
      );

      final AliyunSession same = await auth.ensureFresh(alive, now: now);
      expect(identical(same, alive), isTrue);
      expect(adapter.urls, isEmpty);

      final AliyunSession dead = AliyunSession(
        accessToken: 'access-old',
        refreshToken: 'r-old',
        expiresAt: now.subtract(const Duration(minutes: 1)),
      );
      final AliyunSession renewed = await auth.ensureFresh(dead, now: now);
      expect(renewed.accessToken, 'access-fresh');
      expect(adapter.urls.length, 1);
    });
  });

  group('AliyunTokenStore', () {
    setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

    test('保存后不出现明文 refresh_token，且能读回', () async {
      final AliyunTokenStore store = AliyunTokenStore();
      await store.saveSession(
        AliyunSession(
          accessToken: 'ignored',
          refreshToken: 'refresh-secret-value',
          expiresAt: DateTime(2026, 11, 17, 20),
        ),
        nickName: 'tester',
      );

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String raw = prefs.getString('aliyun_refresh_token') ?? '';
      expect(raw, isNotEmpty);
      expect(raw.contains('refresh-secret-value'), isFalse);

      final AliyunSession loaded = await store.loadSession();
      expect(loaded.refreshToken, 'refresh-secret-value');
      expect(loaded.accessToken, isEmpty); // 不落盘 access_token
      expect(await store.loadNickName(), 'tester');
      expect(store.isObfuscatedOnly, isTrue);
    });

    test('退出登录清空全部字段', () async {
      final AliyunTokenStore store = AliyunTokenStore();
      await store.saveSession(
        const AliyunSession(accessToken: 'a', refreshToken: 'r', expiresAt: null),
        nickName: 'tester',
      );
      expect(await store.hasSession(), isTrue);

      await store.clear();
      expect(await store.hasSession(), isFalse);
      expect(await store.loadNickName(), isEmpty);
    });

    test('落盘内容被破坏时按未登录处理，不抛异常', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'aliyun_refresh_token': 'not-base64!!',
      });
      final AliyunSession session = await AliyunTokenStore().loadSession();
      expect(session.hasRefreshToken, isFalse);
    });
  });
}
