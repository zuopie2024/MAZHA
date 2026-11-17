import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aliyun_auth.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/secure_store.dart';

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

  group('AliyunTokenStore / 系统安全存储', () {
    late _MemorySecureStore vault;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      vault = _MemorySecureStore();
    });

    test('首次写入即可读回，且不落 access_token', () async {
      final AliyunTokenStore store = AliyunTokenStore(store: vault);
      await store.saveSession(
        AliyunSession(
          accessToken: 'access-should-not-persist',
          refreshToken: 'refresh-secret-value',
          expiresAt: DateTime(2026, 11, 17, 20),
        ),
        nickName: 'tester',
      );

      final String raw = vault.data[AliyunTokenStore.kSessionKey] ?? '';
      expect(raw, isNotEmpty);
      expect(raw.contains('access-should-not-persist'), isFalse);
      expect(store.isHardwareBacked, isTrue);

      final AliyunSession loaded = await store.loadSession();
      expect(loaded.refreshToken, 'refresh-secret-value');
      expect(loaded.accessToken, isEmpty);
      expect(loaded.expiresAt, DateTime(2026, 11, 17, 20));
      expect(await store.loadNickName(), 'tester');
    });

    test('重启后（新实例、同一存储）仍能读到会话', () async {
      await AliyunTokenStore(store: vault).saveSession(
        const AliyunSession(accessToken: 'a', refreshToken: 'r1', expiresAt: null),
      );
      final AliyunTokenStore reopened = AliyunTokenStore(store: vault);
      expect((await reopened.loadSession()).refreshToken, 'r1');
      expect(await reopened.hasSession(), isTrue);
    });

    test('令牌轮换后原子覆盖：只保留新 refresh_token', () async {
      final AliyunTokenStore store = AliyunTokenStore(store: vault);
      await store.saveSession(
        const AliyunSession(accessToken: 'a1', refreshToken: 'old-refresh', expiresAt: null),
      );
      await store.saveSession(
        const AliyunSession(accessToken: 'a2', refreshToken: 'new-refresh', expiresAt: null),
      );

      expect(vault.data.keys.where((String k) => k == AliyunTokenStore.kSessionKey).length, 1);
      final String raw = vault.data[AliyunTokenStore.kSessionKey]!;
      expect(raw.contains('new-refresh'), isTrue);
      expect(raw.contains('old-refresh'), isFalse);
      expect((await store.loadSession()).refreshToken, 'new-refresh');
    });

    test('退出登录删除会话与昵称键，并清掉旧版残留键', () async {
      final AliyunTokenStore store = AliyunTokenStore(store: vault);
      await store.saveSession(
        const AliyunSession(accessToken: 'a', refreshToken: 'r', expiresAt: null),
        nickName: 'tester',
      );
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('aliyun_refresh_token', 'legacy');

      await store.clear();
      expect(vault.data.containsKey(AliyunTokenStore.kSessionKey), isFalse);
      expect(vault.data.containsKey(AliyunTokenStore.kNickKey), isFalse);
      expect(await store.hasSession(), isFalse);
      expect(prefs.getString('aliyun_refresh_token'), isNull);
    });

    test('空令牌不写入（避免把空串当会话）', () async {
      final AliyunTokenStore store = AliyunTokenStore(store: vault);
      await store.saveSession(const AliyunSession(accessToken: 'a', refreshToken: '   '));
      expect(vault.data.containsKey(AliyunTokenStore.kSessionKey), isFalse);
      expect(await store.hasSession(), isFalse);
    });

    test('存储内容损坏时按未登录处理，不抛异常', () async {
      vault.data[AliyunTokenStore.kSessionKey] = 'not-json!!';
      final AliyunSession session = await AliyunTokenStore(store: vault).loadSession();
      expect(session.hasRefreshToken, isFalse);
    });

    test('Keystore 读失败时安全降级：不崩溃、标记失败、会话为空', () async {
      final AliyunTokenStore store = AliyunTokenStore(store: _BrokenSecureStore());
      final AliyunSession session = await store.loadSession();
      expect(session.hasRefreshToken, isFalse);
      expect(store.lastFailureWasSecureStore, isTrue);
      expect(await store.loadNickName(), isEmpty);
    });

    test('写失败抛出安全存储异常，且消息里不含令牌', () async {
      final AliyunTokenStore store = AliyunTokenStore(store: _BrokenWriteStore());
      Object? caught;
      try {
        await store.saveSession(
          const AliyunSession(accessToken: 'a', refreshToken: 'very-secret-refresh'),
        );
      } on Object catch (error) {
        caught = error;
      }
      expect(caught, isA<SecureStoreException>());
      expect(caught.toString().contains('very-secret-refresh'), isFalse);
      expect(caught.toString().contains('write failed'), isTrue);
    });

    test('旧版混淆令牌一次性迁移到安全存储，并删除旧键', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'aliyun_refresh_token': base64Url.encode(utf8.encode('legacy-refresh')),
        'aliyun_token_expires_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
        'aliyun_nick_name': 'legacy-user',
      });
      final AliyunTokenStore store = AliyunTokenStore(store: vault);
      expect(await store.migrateLegacy(), isTrue);

      final AliyunSession session = await store.loadSession();
      expect(session.refreshToken, 'legacy-refresh');
      expect(await store.loadNickName(), 'legacy-user');

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('aliyun_refresh_token'), isNull);
      expect(prefs.getInt('aliyun_token_expires_at'), isNull);
      // 幂等：再跑一次不应重复迁移
      expect(await store.migrateLegacy(), isFalse);
    });
  });
}

/// 内存版安全存储：只用于验证读写/轮换/清除逻辑，平台级加密由真机验收负责。
class _MemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> data = <String, String>{};

  @override
  bool get isHardwareBacked => true;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

class _BrokenSecureStore implements SecureKeyValueStore {
  @override
  bool get isHardwareBacked => false;

  @override
  Future<String?> read(String key) async =>
      throw const SecureStoreException('read failed', 'PlatformException');

  @override
  Future<void> write(String key, String value) async =>
      throw const SecureStoreException('write failed', 'PlatformException');

  @override
  Future<void> delete(String key) async =>
      throw const SecureStoreException('delete failed', 'PlatformException');
}

class _BrokenWriteStore extends _MemorySecureStore {
  @override
  Future<void> write(String key, String value) async =>
      throw const SecureStoreException('write failed', 'PlatformException');
}
