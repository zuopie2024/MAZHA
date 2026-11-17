// 安全键值存储抽象。
//
// 目标：refresh_token 一类的凭据必须落在系统支持的安全存储里（Android 上是
// Keystore 包裹的密钥 + EncryptedSharedPreferences），而不是普通
// SharedPreferences、明文文件或 Base64 混淆。
//
// 之所以抽出接口，是为了两件事：
//   1. 正式实现只有一条路径（[KeystoreSecureStore]），不给调用方留下"顺手退回
//      混淆"的口子；
//   2. 单元测试可以注入内存实现来验证读写/轮换/清除的**逻辑**，而平台级加密
//      能力由真机验收负责——两者不可互相替代，也不允许用 Base64 冒充。
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 最小键值接口：只需要读、写、删。
abstract class SecureKeyValueStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);

  /// 是否真的由系统安全存储承载（Keystore）。用于 UI 如实提示。
  bool get isHardwareBacked;
}

/// Android：`flutter_secure_storage` → Keystore(RSA-OAEP 包裹 AES-GCM) 加密落盘。
///
/// 说明（v11 的语义，和旧版不同，别照抄旧文档）：
///   · 默认 `AndroidOptions()` 就是 AES-GCM + RSA-OAEP 密钥包裹，密钥由
///     Android Keystore 托管，不再需要 `encryptedSharedPreferences: true`；
///   · `resetOnError: false` 表示读失败时不要静默清空——由调用方降级为
///     "需要重新授权"，而不是悄悄丢令牌后继续用旧状态；
///   · 任何异常都在这里收敛成 [SecureStoreException]，绝不把值带进消息里。
class KeystoreSecureStore implements SecureKeyValueStore {
  KeystoreSecureStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          );

  final FlutterSecureStorage _storage;

  @override
  bool get isHardwareBacked => true;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on Object catch (error) {
      throw SecureStoreException('read failed', error.runtimeType.toString());
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on Object catch (error) {
      throw SecureStoreException('write failed', error.runtimeType.toString());
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on Object catch (error) {
      throw SecureStoreException('delete failed', error.runtimeType.toString());
    }
  }
}

/// 安全存储不可用/读失败时抛这个。
///
/// [detail] 只放异常**类型名**，不放消息原文——插件消息里可能带 key 名甚至值。
class SecureStoreException implements Exception {
  const SecureStoreException(this.reason, this.detail);

  final String reason;
  final String detail;

  @override
  String toString() => 'SecureStoreException($reason, $detail)';
}
