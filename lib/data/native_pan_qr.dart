import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/catvod/pan_qr_http.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

const String panQrPcUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

String _newRequestId() {
  final Random random = Random.secure();
  final String randomPart = List<String>.generate(
    16,
    (int _) => random.nextInt(16).toRadixString(16),
  ).join();
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}'
      '$randomPart';
}

Map<String, dynamic> _objectOf(dynamic value) {
  if (value is Map) {
    return value.map(
      (dynamic key, dynamic v) => MapEntry<String, dynamic>(key.toString(), v),
    );
  }
  return const <String, dynamic>{};
}

int _intOf(dynamic value, {int fallback = -1}) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString().trim() ?? '') ?? fallback;
}

String _stringOf(dynamic value) => value?.toString().trim() ?? '';

Map<String, dynamic> _decodeJsonObject(String text) {
  final dynamic decoded = jsonDecode(text);
  final Map<String, dynamic> object = _objectOf(decoded);
  if (object.isEmpty) {
    throw const PanQrHttpException('认证接口返回空结果');
  }
  return object;
}

bool _hasCookie(Map<String, String> cookies, String name) =>
    (cookies[name] ?? '').isNotEmpty;

String _formatCookies(Map<String, String> cookies) {
  final List<String> parts = <String>[];
  cookies.forEach((String name, String value) {
    if (name.isNotEmpty && value.isNotEmpty) {
      parts.add('$name=$value');
    }
  });
  return parts.join('; ');
}

/// 原生 QR Provider 的公共实现：取消/终态缓存/凭据保存/过期检查。
abstract class _NativeQrProvider implements PanQrProvider {
  _NativeQrProvider({
    PanQrHttp? http,
    this.saveCredential,
    this.readCredential,
    this.clearCredential,
  }) : http = http ?? TvBoxPanQrHttp();

  @protected
  final PanQrHttp http;

  final Future<void> Function(String credential)? saveCredential;
  final Future<String?> Function()? readCredential;
  final Future<void> Function()? clearCredential;

  final Set<String> _cancelled = <String>{};
  final Map<String, PanQrUpdate> _terminal = <String, PanQrUpdate>{};

  @protected
  Future<PanQrUpdate> pollOnce(PanQrChallenge challenge);

  /// 辅助请求：失败不阻断主流程，Cookie 仍会被会话收集。
  @protected
  Future<void> _tryGet(Uri url, {required Map<String, String> headers}) async {
    try {
      await http.send(url, headers: headers);
    } catch (_) {}
  }

  @override
  PanQrCapability get capability => PanQrCapability.nativeQr;

  @override
  PanQrEngine get engine => PanQrEngine.native;

  @override
  Future<PanQrUpdate> poll(PanQrChallenge challenge) async {
    if (_cancelled.contains(challenge.token)) {
      return const PanQrUpdate(state: PanQrState.cancelled, message: '已取消');
    }
    final PanQrUpdate? previous = _terminal[challenge.token];
    if (previous != null) {
      return previous;
    }
    if (challenge.expiresAt > 0 &&
        DateTime.now().millisecondsSinceEpoch > challenge.expiresAt) {
      final PanQrUpdate expired = const PanQrUpdate(
        state: PanQrState.expired,
        message: '二维码已过期，请刷新',
      );
      _terminal[challenge.token] = expired;
      return expired;
    }
    PanQrUpdate update;
    try {
      update = await pollOnce(challenge);
    } on PanQrHttpException catch (error) {
      update = PanQrUpdate(state: PanQrState.failed, message: error.message);
    } on TimeoutException {
      update = const PanQrUpdate(
        state: PanQrState.failed,
        message: '授权请求超时，请重试',
      );
    } catch (_) {
      update = const PanQrUpdate(
        state: PanQrState.failed,
        message: '授权请求失败，请稍后重试',
      );
    }
    if (update.state == PanQrState.authorized) {
      if (update.credential.isEmpty) {
        update = const PanQrUpdate(
          state: PanQrState.failed,
          message: '未取得有效凭据',
        );
      } else {
        try {
          await saveCredential?.call(update.credential);
        } catch (_) {
          update = const PanQrUpdate(
            state: PanQrState.failed,
            message: '登录成功，但保存凭据失败，请重试',
          );
        }
      }
    }
    if (update.terminal) {
      _terminal[challenge.token] = update;
    }
    return update;
  }

  @override
  Future<void> cancel(PanQrChallenge challenge) async {
    _cancelled.add(challenge.token);
  }

  @override
  Future<bool> hasCredential() async {
    final String? existing = await readCredential?.call();
    return existing != null && existing.isNotEmpty;
  }

  @override
  Future<void> signOut() async {
    await clearCredential?.call();
  }
}

/// 夸克：官方 Web 扫码接口，换取包含 __pus/__puus 的 Cookie。
class QuarkNativeQrProvider extends _NativeQrProvider {
  QuarkNativeQrProvider({
    super.http,
    super.saveCredential,
    super.readCredential,
    super.clearCredential,
  });

  static const String _clientId = '532';

  @override
  String get id => 'quark';

  @override
  String get label => '夸克网盘';

  @override
  Future<PanQrChallenge> request() async {
    http.clearSession();
    final String requestId = _newRequestId();
    final Uri url = Uri.https(
      'uop.quark.cn',
      '/cas/ajax/getTokenForQrcodeLogin',
      <String, String>{
        'client_id': _clientId,
        'v': '1.2',
        'request_id': requestId,
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      headers: _quarkHeaders,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    if (_intOf(json['status']) != 2000000) {
      throw const PanQrHttpException('夸克二维码获取失败，请重试');
    }
    final Map<String, dynamic> members = _objectOf(
      _objectOf(json['data'])['members'],
    );
    final String token = _stringOf(members['token']);
    if (token.isEmpty) {
      throw const PanQrHttpException('夸克未返回二维码令牌');
    }
    final String payload =
        'https://su.quark.cn/4_eMHBJ?token=${Uri.encodeComponent(token)}'
        '&client_id=$_clientId&ssb=weblogin&uc_param_str='
        '&uc_biz_str=S%3Acustom%7COPT%3ASAREA%400%7COPT%3AIMMERSIVE'
        '%401%7COPT%3ABACK_BTN_STYLE%400';
    return PanQrChallenge(
      providerId: id,
      token: token,
      payload: payload,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
      data: <String, String>{'requestId': requestId},
    );
  }

  @override
  Future<PanQrUpdate> pollOnce(PanQrChallenge challenge) async {
    final String requestId = challenge.data['requestId'] ?? '';
    final Uri url = Uri.https(
      'uop.quark.cn',
      '/cas/ajax/getServiceTicketByQrcodeToken',
      <String, String>{
        'client_id': _clientId,
        'v': '1.2',
        'token': challenge.token,
        'request_id': requestId,
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      headers: _quarkHeaders,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    final int status = _intOf(json['status']);
    if (status == 50004001) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待夸克 App 扫码确认…',
      );
    }
    if (status == 50004002) {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '二维码已过期，请刷新',
      );
    }
    if (status != 2000000) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待夸克 App 确认…',
      );
    }
    final Map<String, dynamic> members = _objectOf(
      _objectOf(json['data'])['members'],
    );
    final String ticket = _stringOf(members['service_ticket']);
    if (ticket.isEmpty) {
      return const PanQrUpdate(state: PanQrState.pending, message: '正在等待夸克凭证…');
    }
    await http.send(
      Uri.https('pan.quark.cn', '/account/info', <String, String>{
        'st': ticket,
        'lw': 'scan',
      }),
      headers: _quarkHeaders,
    );
    if (!_hasCookie(http.cookies, '__puus')) {
      await _tryGet(
        Uri.https('drive-pc.quark.cn', '/1/clouddrive/config', <String, String>{
          'pr': 'ucpro',
          'fr': 'pc',
          'uc_param_str': '',
        }),
        headers: _quarkDriveHeaders,
      );
    }
    if (!_hasCookie(http.cookies, '__puus')) {
      await _tryGet(
        Uri.https(
          'drive-pc.quark.cn',
          '/1/clouddrive/file/sort',
          <String, String>{
            'pr': 'ucpro',
            'fr': 'pc',
            'uc_param_str': '',
            'pdir_fid': '0',
            '_page': '1',
            '_size': '50',
            '_fetch_total': '1',
            '_fetch_sub_dirs': '0',
            '_sort': 'file_type:asc,file_name:asc',
          },
        ),
        headers: _quarkDriveHeaders,
      );
    }
    final Map<String, String> cookies = http.cookies;
    if (!_hasCookie(cookies, '__pus') && !_hasCookie(cookies, '__puus')) {
      return const PanQrUpdate(
        state: PanQrState.failed,
        message: '夸克登录成功但未换取到有效 Cookie，请重试',
      );
    }
    return PanQrUpdate(
      state: PanQrState.authorized,
      credential: _formatCookies(cookies),
      message: '夸克网盘凭证已获取',
    );
  }

  static const Map<String, String> _quarkHeaders = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://pan.quark.cn/',
  };

  static const Map<String, String> _quarkDriveHeaders = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://pan.quark.cn/',
    'Origin': 'https://pan.quark.cn',
  };
}

/// UC：官方 Web 扫码接口，换取包含 __puus 的 Cookie。
class UcNativeQrProvider extends _NativeQrProvider {
  UcNativeQrProvider({
    super.http,
    super.saveCredential,
    super.readCredential,
    super.clearCredential,
  });

  static const String _clientId = '381';

  @override
  String get id => 'uc';

  @override
  String get label => 'UC网盘';

  @override
  Future<PanQrChallenge> request() async {
    http.clearSession();
    final String requestId = _newRequestId();
    final Uri url = Uri.https(
      'api.open.uc.cn',
      '/cas/ajax/getTokenForQrcodeLogin',
      <String, String>{
        'client_id': _clientId,
        'v': '1.2',
        'request_id': requestId,
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      headers: _ucHeaders,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    if (_intOf(json['status']) != 2000000) {
      throw const PanQrHttpException('UC 网盘二维码获取失败，请重试');
    }
    final Map<String, dynamic> members = _objectOf(
      _objectOf(json['data'])['members'],
    );
    final String token = _stringOf(members['token']);
    if (token.isEmpty) {
      throw const PanQrHttpException('UC 网盘未返回二维码令牌');
    }
    final String payload =
        'https://su.uc.cn/1_n0ZCv?uc_param_str='
        'dsdnfrpfbivesscpgimibtbmnijblauputogpintnwktprchmt'
        '&token=${Uri.encodeComponent(token)}&client_id=$_clientId'
        '&uc_biz_str=S%3Acustom%7CC%3Atitlebar_fix';
    return PanQrChallenge(
      providerId: id,
      token: token,
      payload: payload,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
      data: <String, String>{'requestId': requestId},
    );
  }

  @override
  Future<PanQrUpdate> pollOnce(PanQrChallenge challenge) async {
    final String requestId = challenge.data['requestId'] ?? '';
    final Uri url = Uri.https(
      'api.open.uc.cn',
      '/cas/ajax/getServiceTicketByQrcodeToken',
      <String, String>{
        'client_id': _clientId,
        'v': '1.2',
        'token': challenge.token,
        'request_id': requestId,
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      headers: _ucHeaders,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    final int status = _intOf(json['status']);
    if (status == 50004001) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待 UC 浏览器扫码确认…',
      );
    }
    if (status == 50004002) {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '二维码已过期，请刷新',
      );
    }
    if (status != 2000000) {
      return const PanQrUpdate(state: PanQrState.pending, message: '等待 UC 确认…');
    }
    final Map<String, dynamic> members = _objectOf(
      _objectOf(json['data'])['members'],
    );
    final String ticket = _stringOf(members['service_ticket']);
    if (ticket.isEmpty) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '正在等待 UC 凭证…',
      );
    }
    await http.send(
      Uri.https('drive.uc.cn', '/account/info', <String, String>{
        'st': ticket,
        'fr': 'pc',
        'platform': 'pc',
      }),
      headers: _ucHeaders,
    );
    if (!_hasCookie(http.cookies, '__puus')) {
      await _tryGet(
        Uri.https('pc-api.uc.cn', '/1/clouddrive/config', <String, String>{
          'pr': 'UCBrowser',
          'fr': 'pc',
        }),
        headers: _ucDriveHeaders,
      );
    }
    if (!_hasCookie(http.cookies, '__puus')) {
      await _tryGet(
        Uri.https('pc-api.uc.cn', '/1/clouddrive/file/sort', <String, String>{
          'pr': 'UCBrowser',
          'fr': 'pc',
          'pdir_fid': '0',
          '_page': '1',
          '_size': '50',
          '_fetch_total': '1',
          '_fetch_sub_dirs': '0',
        }),
        headers: _ucDriveHeaders,
      );
    }
    final Map<String, String> cookies = http.cookies;
    if (!_hasCookie(cookies, '__pus') && !_hasCookie(cookies, '__puus')) {
      return const PanQrUpdate(
        state: PanQrState.failed,
        message: 'UC 登录成功但未换取到有效 Cookie，请重试',
      );
    }
    return PanQrUpdate(
      state: PanQrState.authorized,
      credential: _formatCookies(cookies),
      message: 'UC 网盘凭证已获取',
    );
  }

  static const Map<String, String> _ucHeaders = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://drive.uc.cn/',
  };

  static const Map<String, String> _ucDriveHeaders = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://drive.uc.cn/',
    'Origin': 'https://drive.uc.cn',
  };
}

/// 阿里云盘：官方 passport 二维码，CONFIRMED 后解析 bizExt 里的 refreshToken。
///
/// 该 refresh_token 随后由 `AliyunTokenStore` / `AliyunAuth` 换取 access_token。
class AliyunNativeQrProvider extends _NativeQrProvider {
  AliyunNativeQrProvider({
    super.http,
    super.saveCredential,
    super.readCredential,
    super.clearCredential,
  });

  @override
  String get id => 'aliyun';

  @override
  String get label => '阿里云盘';

  @override
  Future<PanQrChallenge> request() async {
    http.clearSession();
    final Uri url = Uri.https(
      'passport.aliyundrive.com',
      '/newlogin/qrcode/generate.do',
      const <String, String>{
        'appName': 'aliyun_drive',
        'fromSite': '52',
        'appEntrance': 'web',
        'isMobile': 'false',
        'lang': 'zh_CN',
        'returnUrl': '',
        'bizParams': '',
        '_bx-v': '2.2.3',
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      headers: _aliHeaders,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    final Map<String, dynamic> content = _objectOf(json['content']);
    final Map<String, dynamic> data = _objectOf(content['data']);
    if (data.isEmpty || content['success'] != true) {
      throw const PanQrHttpException('阿里云盘二维码获取失败，请重试');
    }
    final String payload = _stringOf(data['codeContent']);
    final String ck = _stringOf(data['ck']);
    final String t = _stringOf(data['t']);
    if (payload.isEmpty || ck.isEmpty || t.isEmpty || t == '0') {
      throw const PanQrHttpException('阿里云盘返回二维码参数不完整');
    }
    return PanQrChallenge(
      providerId: id,
      token: t,
      payload: payload,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
      data: <String, String>{'t': t, 'ck': ck},
    );
  }

  @override
  Future<PanQrUpdate> pollOnce(PanQrChallenge challenge) async {
    final String t = challenge.data['t'] ?? challenge.token;
    final String ck = challenge.data['ck'] ?? '';
    final Uri url = Uri.https(
      'passport.aliyundrive.com',
      '/newlogin/qrcode/query.do',
      const <String, String>{
        'appName': 'aliyun_drive',
        'fromSite': '52',
        '_bx-v': '2.2.3',
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      method: 'POST',
      headers: _aliHeaders,
      body: Uri(
        queryParameters: <String, String>{
          't': t,
          'ck': ck,
          'appName': 'aliyun_drive',
          'appEntrance': 'web',
          'isMobile': 'false',
          'lang': 'zh_CN',
          'returnUrl': '',
          'fromSite': '52',
          'bizParams': '',
          'navlanguage': 'zh-CN',
          'navPlatform': 'MacIntel',
        },
      ).query,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    final Map<String, dynamic> data = _objectOf(
      _objectOf(json['content'])['data'],
    );
    if (data.isEmpty) {
      return const PanQrUpdate(state: PanQrState.pending, message: '等待阿里云盘扫码…');
    }
    final String status = _stringOf(data['qrCodeStatus']).toUpperCase();
    if (status == 'NEW') {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待阿里云盘 App 扫码确认…',
      );
    }
    if (status == 'SCANED' || status == 'SCANNED') {
      return const PanQrUpdate(
        state: PanQrState.scanned,
        message: '已扫码，请在阿里云盘 App 点「确认登录」',
      );
    }
    if (status == 'EXPIRED' || status == 'CANCELED' || status == 'CANCELLED') {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '二维码已过期或取消，请刷新',
      );
    }
    if (status != 'CONFIRMED') {
      return const PanQrUpdate(state: PanQrState.pending, message: '等待阿里云盘确认…');
    }
    final String token = extractAliyunRefreshToken(_stringOf(data['bizExt']));
    if (token.isEmpty) {
      return const PanQrUpdate(
        state: PanQrState.failed,
        message: '阿里云盘已确认登录，但未解析到 Refresh Token',
      );
    }
    return PanQrUpdate(
      state: PanQrState.authorized,
      credential: token,
      message: '阿里云盘 Refresh Token 已获取',
    );
  }

  static const Map<String, String> _aliHeaders = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://www.alipan.com/',
    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
  };
}

String extractAliyunRefreshToken(String bizExtBase64) {
  final String raw = bizExtBase64.trim();
  if (raw.isEmpty) {
    return '';
  }
  try {
    final List<int> bytes = base64Decode(raw);
    // 官方返回 UTF-8；部分历史包为 GBK。Refresh Token 本身是 ASCII，
    // allowMalformed 可保留所有 ASCII 字段并容忍非 ASCII 的昵称。
    final String text = utf8.decode(bytes, allowMalformed: true);
    final Map<String, dynamic> object = _objectOf(jsonDecode(text));
    final Map<String, dynamic> pds = _objectOf(object['pds_login_result']);
    final String nested = _stringOf(
      pds['refreshToken'] ?? pds['refresh_token'],
    );
    if (nested.length >= 16) {
      return nested;
    }
    final String direct = _stringOf(
      object['refreshToken'] ?? object['refresh_token'],
    );
    return direct.length >= 16 ? direct : '';
  } catch (_) {
    return '';
  }
}

/// 115：官方二维码 token/status/login，登录结果需包含 UID/CID/SEID。
class Pan115NativeQrProvider extends _NativeQrProvider {
  Pan115NativeQrProvider({
    super.http,
    super.saveCredential,
    super.readCredential,
    super.clearCredential,
  });

  @override
  String get id => 'pan115';

  @override
  String get label => '115网盘';

  @override
  Future<PanQrChallenge> request() async {
    http.clearSession();
    final PanQrHttpResponse response = await http.send(
      Uri.https('qrcodeapi.115.com', '/api/1.0/web/1.0/token/'),
      headers: _pan115Headers,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    final Map<String, dynamic> data = _objectOf(json['data']);
    if (_intOf(json['state']) != 1 || data.isEmpty) {
      throw const PanQrHttpException('115 网盘二维码获取失败，请重试');
    }
    final String uid = _stringOf(data['uid']);
    final String time = _stringOf(data['time']);
    final String sign = _stringOf(data['sign']);
    final String qrcode = _stringOf(data['qrcode']);
    if (uid.isEmpty || sign.isEmpty || qrcode.isEmpty) {
      throw const PanQrHttpException('115 网盘返回二维码参数不完整');
    }
    return PanQrChallenge(
      providerId: id,
      token: uid,
      payload: qrcode,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
      data: <String, String>{'uid': uid, 'time': time, 'sign': sign},
    );
  }

  @override
  Future<PanQrUpdate> pollOnce(PanQrChallenge challenge) async {
    final String uid = challenge.data['uid'] ?? challenge.token;
    final String time = challenge.data['time'] ?? '';
    final String sign = challenge.data['sign'] ?? '';
    final Uri statusUrl = Uri.https(
      'qrcodeapi.115.com',
      '/get/status/',
      <String, String>{
        'uid': uid,
        'time': time,
        'sign': sign,
        '_': DateTime.now().millisecondsSinceEpoch.toString(),
      },
    );
    PanQrHttpResponse response;
    try {
      response = await http.send(
        statusUrl,
        headers: _pan115Headers,
        timeout: const Duration(seconds: 28),
      );
    } on TimeoutException {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待 115 App 扫码确认…',
      );
    }
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    if (_intOf(json['state']) == 0) {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '115 二维码已过期，请刷新',
      );
    }
    final Map<String, dynamic> data = _objectOf(json['data']);
    final int status = _intOf(data['status'], fallback: 0);
    if (status == 0) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待 115 App 扫码确认…',
      );
    }
    if (status == 1) {
      return const PanQrUpdate(
        state: PanQrState.scanned,
        message: '已扫码，请在 115 App 点「确认登录」',
      );
    }
    if (status < 0) {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '115 二维码已过期或取消，请刷新',
      );
    }
    if (status != 2) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待 115 确认…',
      );
    }
    final PanQrHttpResponse login = await http.send(
      Uri.https('passportapi.115.com', '/app/1.0/web/1.0/login/qrcode/'),
      method: 'POST',
      headers: const <String, String>{
        'User-Agent': panQrPcUa,
        'Referer': 'https://115.com/',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      },
      body: Uri(queryParameters: <String, String>{'account': uid, 'app': 'web'})
          .query,
    );
    _expectOk(login);
    final Map<String, dynamic> loginJson = _decodeJsonObject(login.text);
    final Map<String, String> cookies = Map<String, String>.of(http.cookies);
    final Map<String, dynamic> cookieObject = _objectOf(
      _objectOf(loginJson['data'])['cookie'],
    );
    cookieObject.forEach((String name, dynamic value) {
      final String text = _stringOf(value);
      if (name.isNotEmpty && text.isNotEmpty) {
        cookies[name] = text;
      }
    });
    if (!_hasCookie(cookies, 'UID') ||
        !_hasCookie(cookies, 'CID') ||
        !_hasCookie(cookies, 'SEID')) {
      return const PanQrUpdate(
        state: PanQrState.failed,
        message: '115 已确认登录但未返回完整 Cookie，请重试',
      );
    }
    return PanQrUpdate(
      state: PanQrState.authorized,
      credential: _formatCookies(cookies),
      message: '115 网盘凭证已获取',
    );
  }

  static const Map<String, String> _pan115Headers = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://115.com/',
  };
}

/// 百度：官方 getqrcode（图片）+ unicast + qrbdusslogin，换取 BDUSS Cookie。
class BaiduNativeQrProvider extends _NativeQrProvider {
  BaiduNativeQrProvider({
    super.http,
    super.saveCredential,
    super.readCredential,
    super.clearCredential,
  });

  @override
  String get id => 'baidu';

  @override
  String get label => '百度网盘';

  @override
  Future<PanQrChallenge> request() async {
    http.clearSession();
    final String now = DateTime.now().millisecondsSinceEpoch.toString();
    final Uri url = Uri.https(
      'passport.baidu.com',
      '/v2/api/getqrcode',
      <String, String>{
        'lp': 'pc',
        'qrloginfrom': 'pc',
        'apiver': 'v3',
        'tt': now,
        'tpl': 'netdisk',
      },
    );
    final PanQrHttpResponse response = await http.send(
      url,
      headers: _baiduHeaders,
    );
    _expectOk(response);
    final Map<String, dynamic> json = _decodeJsonObject(response.text);
    if (_intOf(json['errno']) != 0) {
      throw const PanQrHttpException('百度网盘二维码获取失败，请重试');
    }
    final String sign = _stringOf(json['sign']);
    String imageUrl = _stringOf(json['imgurl']);
    if (sign.isEmpty || imageUrl.isEmpty) {
      throw const PanQrHttpException('百度网盘返回二维码参数不完整');
    }
    if (imageUrl.startsWith('http://')) {
      imageUrl = 'https://${imageUrl.substring('http://'.length)}';
    } else if (!imageUrl.startsWith('https://')) {
      imageUrl = 'https://$imageUrl';
    }
    final PanQrHttpResponse image = await http.send(
      Uri.parse(imageUrl),
      headers: _baiduHeaders,
    );
    _expectOk(image);
    if (image.bytes.length < 64) {
      throw const PanQrHttpException('百度网盘二维码图片下载失败');
    }
    return PanQrChallenge(
      providerId: id,
      token: sign,
      payload: '',
      qrImageBytes: Uint8List.fromList(image.bytes),
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
      data: <String, String>{'sign': sign},
    );
  }

  @override
  Future<PanQrUpdate> pollOnce(PanQrChallenge challenge) async {
    final String sign = challenge.data['sign'] ?? challenge.token;
    final String now = DateTime.now().millisecondsSinceEpoch.toString();
    final Uri url = Uri.https(
      'passport.baidu.com',
      '/channel/unicast',
      <String, String>{
        'channel_id': sign,
        'tpl': 'netdisk',
        'apiver': 'v3',
        'tt': now,
        '_': now,
      },
    );
    PanQrHttpResponse response;
    try {
      response = await http.send(
        url,
        headers: _baiduHeaders,
        timeout: const Duration(seconds: 20),
      );
    } on TimeoutException {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待百度网盘 / 百度 App 扫码确认…',
      );
    }
    _expectOk(response);
    final String raw = response.text.trim();
    final int brace = raw.indexOf('{');
    final int end = raw.lastIndexOf('}');
    if (brace < 0 || end <= brace) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待百度网盘扫码确认…',
      );
    }
    final Map<String, dynamic> json = _objectOf(
      jsonDecode(raw.substring(brace, end + 1)),
    );
    final int errno = _intOf(json['errno'], fallback: 1);
    if (errno == 1) {
      return const PanQrUpdate(
        state: PanQrState.pending,
        message: '等待百度网盘扫码确认…',
      );
    }
    if (errno != 0) {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '百度二维码已过期，请刷新',
      );
    }
    final String channelV = _stringOf(json['channel_v']);
    if (channelV.isEmpty) {
      return const PanQrUpdate(state: PanQrState.pending, message: '等待百度网盘确认…');
    }
    final Map<String, dynamic> value = _objectOf(jsonDecode(channelV));
    final int status = _intOf(value['status']);
    if (status == 1) {
      return const PanQrUpdate(
        state: PanQrState.scanned,
        message: '已扫码，请在百度网盘 / 百度 App 点「确认登录」',
      );
    }
    if (status == 2) {
      return const PanQrUpdate(
        state: PanQrState.expired,
        message: '百度二维码已过期或取消，请刷新',
      );
    }
    if (status != 0) {
      return const PanQrUpdate(state: PanQrState.pending, message: '等待百度网盘确认…');
    }
    final String bdussd = _stringOf(value['v']);
    if (bdussd.isEmpty) {
      return const PanQrUpdate(state: PanQrState.pending, message: '正在等待百度凭证…');
    }
    final Uri exchange = Uri.https(
      'passport.baidu.com',
      '/v3/login/main/qrbdusslogin',
      <String, String>{
        'v': now,
        'bduss': bdussd,
        'u': 'https://pan.baidu.com/disk/main',
        'loginVersion': 'v4',
        'qrcode': '1',
        'tpl': 'netdisk',
        'apiver': 'v3',
      },
    );
    await http.send(exchange, headers: _baiduHeaders);
    if (!_hasCookie(http.cookies, 'BDUSS')) {
      return const PanQrUpdate(
        state: PanQrState.failed,
        message: '百度已确认登录但未获取到 BDUSS，请重试',
      );
    }
    if (!_hasCookie(http.cookies, 'STOKEN')) {
      await _tryGet(
        Uri.https('pan.baidu.com', '/api/loginStatus', <String, String>{
          'clienttype': '0',
          'app_id': '250528',
          'web': '1',
        }),
        headers: _baiduHeaders,
      );
    }
    if (!_hasCookie(http.cookies, 'STOKEN')) {
      await _tryGet(
        Uri.https('pan.baidu.com', '/disk/main'),
        headers: _baiduHeaders,
      );
    }
    return PanQrUpdate(
      state: PanQrState.authorized,
      credential: _formatCookies(http.cookies),
      message: '百度网盘凭证已获取',
    );
  }

  static const Map<String, String> _baiduHeaders = <String, String>{
    'User-Agent': panQrPcUa,
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://pan.baidu.com/',
  };
}

void _expectOk(PanQrHttpResponse response) {
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw PanQrHttpException('接口返回 HTTP ${response.statusCode}');
  }
}
