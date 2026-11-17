// 阿里云盘会话持久化。
//
// 安全边界（必须如实说明，不得含糊）：
//   · 期望形态是用 Android Keystore 包裹的密钥加密后再落盘；
//   · 但本项目 pubspec.yaml 属受保护范围（本轮禁止改动），当前依赖里没有
//     flutter_secure_storage / 同等能力，android/ 也不在可改范围内，
//     所以**无法在不动 pubspec 的前提下真正调用 Keystore**；
//   · 因此这里只做「不明文直存」的最低限处理：落盘前用 Base64 包裹，
//     并明确标注这是**混淆而非加密**。真要达到 Keystore 级别，
//     只需放开 pubspec.yaml 一处依赖，替换本文件的 [AliyunSecretBox] 实现即可。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// 落盘前的最后一层包装。默认实现是混淆，不是加密。
abstract class AliyunSecretBox {
  String seal(String plain);

  /// 解不开时返回空串（视为没有登录），不抛异常打断启动。
  String open(String sealed);
}

/// 默认实现：Base64 混淆。**不具备密码学保护**，仅避免肉眼可见的明文。
class ObfuscatedSecretBox implements AliyunSecretBox {
  const ObfuscatedSecretBox();

  @override
  String seal(String plain) => base64Url.encode(utf8.encode(plain));

  @override
  String open(String sealed) {
    try {
      return utf8.decode(base64Url.decode(sealed));
    } on FormatException {
      return '';
    }
  }
}

class AliyunTokenStore {
  AliyunTokenStore({
    SharedPreferences? prefs,
    this.box = const ObfuscatedSecretBox(),
  }) : _prefs = prefs;

  static const String _kRefresh = 'aliyun_refresh_token';
  static const String _kExpiresAt = 'aliyun_token_expires_at';
  static const String _kNineName = 'aliyun_nick_name';

  final AliyunSecretBox box;
  SharedPreferences? _prefs;

  /// 当前是否用的混淆实现；UI 需要据此给出如实提示。
  bool get isObfuscatedOnly => box is ObfuscatedSecretBox;

  Future<SharedPreferences> _store() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<void> saveSession(AliyunSession session, {String nickName = ''}) async {
    final SharedPreferences prefs = await _store();
    final String refresh = session.refreshToken.trim();
    if (refresh.isEmpty) return;
    await prefs.setString(_kRefresh, box.seal(refresh));
    final DateTime? at = session.expiresAt;
    if (at == null) {
      await prefs.remove(_kExpiresAt);
    } else {
      await prefs.setInt(_kExpiresAt, at.millisecondsSinceEpoch);
    }
    if (nickName.trim().isNotEmpty) {
      await prefs.setString(_kNineName, nickName.trim());
    }
  }

  /// 只回 refresh_token 与过期时间；access_token 每次启动重新换，避免陈旧。
  Future<AliyunSession> loadSession() async {
    final SharedPreferences prefs = await _store();
    final String sealed = prefs.getString(_kRefresh) ?? '';
    final String refresh = sealed.isEmpty ? '' : box.open(sealed).trim();
    if (refresh.isEmpty) return const AliyunSession(accessToken: '');
    final int? ms = prefs.getInt(_kExpiresAt);
    return AliyunSession(
      accessToken: '',
      refreshToken: refresh,
      expiresAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
    );
  }

  Future<String> loadNickName() async {
    final SharedPreferences prefs = await _store();
    return prefs.getString(_kNineName) ?? '';
  }

  /// 退出登录：令牌与昵称一并清掉。
  Future<void> clear() async {
    final SharedPreferences prefs = await _store();
    await prefs.remove(_kRefresh);
    await prefs.remove(_kExpiresAt);
    await prefs.remove(_kNineName);
  }

  Future<bool> hasSession() async => (await loadSession()).hasRefreshToken;
}
