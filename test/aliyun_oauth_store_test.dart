import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aliyun_oauth.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/secure_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory stand-in for the Android Keystore wrapper.
class _Memory implements SecureKeyValueStore {
  _Memory([Map<String, String>? seed]) : values = seed ?? <String, String>{};

  final Map<String, String> values;

  @override
  bool get isHardwareBacked => true;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

AliyunTokenStore _store(_Memory memory) =>
    AliyunTokenStore(store: memory, prefs: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('saveSession records the OAuth kind and only the refresh token', () async {
    final _Memory memory = _Memory();
    await _store(memory).saveSession(
      const AliyunSession(accessToken: 'should-not-persist', refreshToken: 'r-1'),
      kind: 'oauth',
    );

    expect(await _store(memory).loadKind(), 'oauth');
    final String raw = memory.values[AliyunTokenStore.kSessionKey]!;
    final Map<String, Object?> payload =
        jsonDecode(raw) as Map<String, Object?>;
    expect(payload['refresh_token'], 'r-1');
    expect(raw, isNot(contains('should-not-persist')));
    expect(memory.values.values.join(), isNot(contains('should-not-persist')));
  });

  test('kind defaults to consumer for legacy sessions', () async {
    final _Memory memory = _Memory();
    await _store(memory).saveSession(
      const AliyunSession(accessToken: '', refreshToken: 'r-2'),
    );
    expect(await _store(memory).loadKind(), 'consumer');
  });

  test('OAuth app round-trips through secure storage', () async {
    final _Memory memory = _Memory();
    const AliyunOAuthApp app = AliyunOAuthApp(
      clientId: 'cid',
      clientSecret: 'csecret',
      redirectUri: 'https://example.invalid/cb',
    );
    await _store(memory).saveOAuthApp(app);

    final AliyunOAuthApp? loaded = await _store(memory).loadOAuthApp();
    expect(loaded, isNotNull);
    expect(loaded!.clientId, 'cid');
    expect(loaded.clientSecret, 'csecret');
    expect(loaded.redirectUri, 'https://example.invalid/cb');
    expect(loaded.scope, AliyunOAuthApp.defaultScope);
  });

  test('incomplete app is not written', () async {
    final _Memory memory = _Memory();
    await _store(memory).saveOAuthApp(
      const AliyunOAuthApp(clientId: 'cid', clientSecret: '', redirectUri: 'r'),
    );
    expect(memory.values.containsKey(AliyunTokenStore.kOAuthKey), isFalse);
  });

  test('corrupt OAuth payload degrades to null instead of throwing', () async {
    final _Memory memory = _Memory(<String, String>{
      AliyunTokenStore.kOAuthKey: '{not json',
    });
    expect(await _store(memory).loadOAuthApp(), isNull);
  });

  test('logout clears session, kind and the app secret by default', () async {
    final _Memory memory = _Memory();
    final AliyunTokenStore store = _store(memory);
    await store.saveSession(
      const AliyunSession(accessToken: '', refreshToken: 'r-3'),
      kind: 'oauth',
      nickName: 'me',
    );
    await store.saveOAuthApp(
      const AliyunOAuthApp(
        clientId: 'cid',
        clientSecret: 'csecret',
        redirectUri: 'https://example.invalid/cb',
      ),
    );

    await store.clear();

    expect(memory.values, isEmpty);
    expect((await store.loadSession()).hasRefreshToken, isFalse);
    expect(await store.loadKind(), 'consumer');
    expect(await store.loadOAuthApp(), isNull);
  });

  test('keepOAuthApp preserves only the registered application', () async {
    final _Memory memory = _Memory();
    final AliyunTokenStore store = _store(memory);
    await store.saveSession(
      const AliyunSession(accessToken: '', refreshToken: 'r-4'),
      kind: 'oauth',
    );
    await store.saveOAuthApp(
      const AliyunOAuthApp(
        clientId: 'cid',
        clientSecret: 'csecret',
        redirectUri: 'https://example.invalid/cb',
      ),
    );

    await store.clear(keepOAuthApp: true);

    expect((await store.loadSession()).hasRefreshToken, isFalse);
    expect(await store.loadOAuthApp(), isNotNull);
  });
}
