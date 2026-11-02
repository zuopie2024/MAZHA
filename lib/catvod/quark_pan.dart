// 夸克网盘：扫码登录 → 分享转存 → 文件列表 → 下载直链
//
// 已实测的官方接口（2026-10，本机真机验证）：
//   POST https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin  {}
//        → {"status":2000000,"data":{"members":{"token":"sta3263..."}}}
//   GET  https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken?token=<token>
//        → {"status":50004001,"message":"Query result is empty"}  未扫码
//
// 扫码确认后拿 service_ticket，再用它换 cookie（__puus）即可调 drive 接口。
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kQuarkUa =
    'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

/// 一次扫码会话。
class QuarkScanSession {
  QuarkScanSession({required this.token, required this.qrData});

  /// getTokenForQrcodeLogin 返回的 token
  final String token;

  /// 二维码里要画的字符串（夸克 APP 扫它）
  final String qrData;
}

/// 夸克盘客户端：扫码登录 + 分享文件列表 + 下载直链。
class QuarkPan {
  QuarkPan({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 15),
              headers: <String, String>{
                'User-Agent': _kQuarkUa,
                'Referer': 'https://pan.quark.cn/',
                'Origin': 'https://pan.quark.cn',
              },
            )) {
    _installCookieJar();
  }

  /// 会话票据：优先 `__puus`，没有就退回 `__pus`（网页登录页只种 `__pus`）。
  String get _jarToken => _jar['__puus'] ?? _jar['__pus'] ?? '';

  void _installCookieJar() {    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
          if (_jar.isNotEmpty) {
            options.headers['Cookie'] = cookieHeader;
          }
          // 网页版把会话值同时放在 `__pus` cookie 与 `x-pan-token` 头里，缺一个就是「require login [guest]」。
          final String tok = _jarToken;
          if (tok.isNotEmpty) {
            options.headers['x-pan-token'] = tok;
          }
          handler.next(options);
        },
        onResponse: (Response<dynamic> response, ResponseInterceptorHandler handler) {
          _absorbCookies(response);
          handler.next(response);
        },
      ),
    );
  }

  void _absorbCookies(Response<dynamic> response) {
    final List<String> raw = response.headers.map['set-cookie'] ?? const <String>[];
    for (final String line in raw) {
      final String pair = line.split(';').first.trim();
      final int eq = pair.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      _jar[pair.substring(0, eq)] = pair.substring(eq + 1);
    }
  }

  /// 脱敏指纹：只留前 4 位 + 长度，日志里绝不出现完整 token/cookie。
  static String _fp(String value) =>
      value.isEmpty ? '-' : '${value.substring(0, value.length < 4 ? value.length : 4)}…(${value.length})';

  final Dio _dio;

  /// 自管 cookie 容器（夸克登录态在 cookie 里，Dio 默认不保存）。
  final Map<String, String> _jar = <String, String>{};

  /// 拼成请求头里的 Cookie 值（只给请求用，不打印）。
  String get cookieHeader => _jar.entries.map((MapEntry<String, String> e) => '${e.key}=${e.value}').join('; ');

  /// 登录后拿到的 cookie（`__puus=...`），调盘接口都带它。
  String cookie = '';

  /// 同一次扫码会话固定用同一个 request_id（官网前端也是这样）。
  String _sessionRid = '';

  /// 当前会话的 request_id（页面重建时用来恢复，不打印全文）。
  String get sessionRid => _sessionRid;

  /// 恢复一个已存在的扫码会话（Activity 重建 / 从夸克 App 返回后继续轮询）。
  void adoptSession(String rid) {
    if (rid.isNotEmpty) {
      _sessionRid = rid;
    }
  }

  // ── 扫码登录 ───────────────────────────────────────────────

  /// 申请一个扫码 token，并给出二维码内容。
  static const String _clientId = '532';
  static const String _v = '1.2';

  String _rid() {
    // 32 位 hex 拼成 UUIDv4 形态，长度固定，避免越界。
    final String hex = DateTime.now()
        .microsecondsSinceEpoch
        .toRadixString(16)
        .padLeft(16, '0');
    final String h2 = hex + hex; // 32 位
    return '${h2.substring(0, 8)}-${h2.substring(8, 12)}-4${h2.substring(13, 16)}-'
        'a${h2.substring(17, 20)}-${h2.substring(20, 32)}';
  }

  Future<QuarkScanSession> newSession() async {
    _sessionRid = _rid();
    final Response<dynamic> r = await _dio.get<dynamic>(
      'https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin',
      // 只带文档里要求的三个参数（多余参数会让 token 绑定到网页端会话，扫码确认时判过期）。
      queryParameters: <String, dynamic>{
        'client_id': _clientId,
        'v': _v,
        'request_id': _sessionRid,
      },
    );
    final Map<String, dynamic> m = _asMap(r.data);
    if (m['status'] != 2000000) {
      throw StateError('getTokenForQrcodeLogin: ${m['message']}');
    }
    final String token =
        ((m['data'] as Map<String, dynamic>)['members'] as Map<String, dynamic>)['token']
            as String;
    debugPrint('QUARK newSession http=${r.statusCode} status=${m['status']} '
        'token#${_fp(token)} rid#${_fp(_sessionRid)}');
    // 官方网页扫码用的就是这个跳转页（从 pan.quark.cn 的 index.js 里取到）：
    //   scanLoginPage = "https://su.quark.cn/4_eMHBJ"
    //   ?token=<token>&client_id=532&ssb=weblogin&uc_param_str=&uc_biz_str=S:custom|OPT:SAREA@0|OPT:IMMERSIVE@1|OPT:BACK_BTN_STYLE@0
    // 直接把 token 放进二维码，夸克 APP 只会显示一串字符，不会弹登录确认。
    final Uri qr = Uri.parse('https://su.quark.cn/4_eMHBJ').replace(
      queryParameters: <String, String>{'token': token},
    );
    return QuarkScanSession(token: token, qrData: qr.toString());
  }

  /// 轮询扫码状态：waiting / scanned / confirmed / expired。
  Future<QuarkScanState> poll(String token) async {
    final Response<dynamic> r = await _dio.get<dynamic>(
      'https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken',
      queryParameters: <String, dynamic>{
        'client_id': _clientId,
        'v': _v,
        'token': token,
        'request_id': _sessionRid,
      },
    );
    final Map<String, dynamic> m = _asMap(r.data);
    final int status = (m['status'] as num?)?.toInt() ?? 0;
    debugPrint('QUARK poll token#${_fp(token)} rid#${_fp(_sessionRid)} '
        'http=${r.statusCode} status=$status');
    if (status == 2000000) return QuarkScanState.confirmed;
    if (status == 50004001) return QuarkScanState.waiting; // 等待扫码
    if (status == 50004002 || status == 50004003 || status == 50004004) {
      return QuarkScanState.failed;                        // 用户取消/失败，不是过期
    }
    return QuarkScanState.waiting;
  }

  /// 用 service_ticket 换 cookie（登录态）。
  Future<String> exchangeTicket(String token) async {
    final Response<dynamic> r = await _dio.get<dynamic>(
      'https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken',
      queryParameters: <String, dynamic>{
        'client_id': _clientId,
        'v': _v,
        'token': token,
        'request_id': _sessionRid,
      },
    );
    final Map<String, dynamic> m = _asMap(r.data);
    final Map<String, dynamic> data = (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final String ticket = (data['members'] as Map<String, dynamic>?)?['service_ticket']?.toString() ??
        data['service_ticket']?.toString() ??
        '';
    if (ticket.isEmpty) {
      debugPrint('QUARK exchange no ticket http=${r.statusCode} status=${m['status']}');
      throw StateError('service_ticket 为空: ${m['message']}');
    }
    // 用 ticket 换 cookie（拦截器会把 set-cookie 收进 _jar）
    final Response<dynamic> ex = await _dio.get<dynamic>(
      'https://pan.quark.cn/account/info',
      queryParameters: <String, dynamic>{'st': ticket, 'lw': 'scan'},
      options: Options(followRedirects: false, validateStatus: (int? s) => true),
    );
    debugPrint('QUARK exchange http=${ex.statusCode} ticket#${_fp(ticket)} '
        'cookies=${_jar.keys.join(',')}');
    return cookieHeader;
  }

  // ── 分享 → 文件 ────────────────────────────────────────────

  /// 解析分享链接（`https://pan.quark.cn/s/xxxx` 或带 `?pwd=`）→ 取到分享 id 与提取码。
  static ({String pwdId, String passcode}) parseShare(String link) {
    final Uri u = Uri.parse(link.trim());
    final List<String> seg = u.pathSegments;
    final String id = seg.isEmpty ? '' : seg.last;
    final String code = u.queryParameters['pwd'] ?? u.queryParameters['passcode'] ?? '';
    return (pwdId: id, passcode: code);
  }

  /// 拿分享的 stoken（分享访问令牌）。
  Future<String> shareToken(String pwdId, String passcode) async {
    final Response<dynamic> r = await _dio.post<dynamic>(
      'https://drive-pc.quark.cn/1/clouddrive/share/sharepage/token',
      queryParameters: <String, dynamic>{'pr': 'ucpro', 'fr': 'pc'},
      data: <String, dynamic>{'pwd_id': pwdId, 'passcode': passcode},
      options: Options(headers: <String, String>{'Cookie': cookieHeader}),
    );
    final Map<String, dynamic> m = _asMap(r.data);
    final Map<String, dynamic> data = (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final String st = data['stoken']?.toString() ?? '';
    if (st.isEmpty) throw StateError('share/token 失败: ${m['message']}');
    return st;
  }

  /// 列分享里的文件（第一层）。
  Future<List<QuarkFile>> listShare(String pwdId, String stoken, {String pdirFid = '0'}) async {
    final Response<dynamic> r = await _dio.get<dynamic>(
      'https://drive-pc.quark.cn/1/clouddrive/share/sharepage/detail',
      queryParameters: <String, dynamic>{
        'pr': 'ucpro',
        'fr': 'pc',
        'pwd_id': pwdId,
        'stoken': stoken,
        'pdir_fid': pdirFid,
        'force': '0',
        '_page': '1',
        '_size': '50',
        '_sort': 'file_type:asc,updated_at:desc',
      },
      options: Options(headers: <String, String>{'Cookie': cookieHeader}),
    );
    final Map<String, dynamic> m = _asMap(r.data);
    final Map<String, dynamic> data = (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final List<dynamic> list = (data['list'] as List<dynamic>?) ?? const <dynamic>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(QuarkFile.fromJson)
        .where((QuarkFile f) => f.name.isNotEmpty)
        .toList(growable: false);
  }

  /// 递归列分享里的全部文件（目录最多下钻 3 层，最多 200 个）。
  /// 公开分享不需要登录态就能列——选集先用它填真实文件名。
  Future<List<QuarkFile>> listShareDeep(
    String pwdId,
    String stoken, {
    int maxDepth = 3,
    int maxFiles = 200,
  }) async {
    final List<QuarkFile> out = <QuarkFile>[];
    Future<void> walk(String fid, int depth) async {
      if (depth > maxDepth || out.length >= maxFiles) return;
      final List<QuarkFile> kids = await listShare(pwdId, stoken, pdirFid: fid);
      for (final QuarkFile f in kids) {
        if (out.length >= maxFiles) return;
        if (f.isDir) {
          await walk(f.fid, depth + 1);
        } else {
          out.add(f);
        }
      }
    }

    await walk('0', 0);
    return out;
  }

  /// 转存到自己的盘，返回转存后的 fid（之后才能取下载直链）。
  Future<String> saveToMyDrive(
    String pwdId,
    String stoken,
    List<String> fids,
    String toPdirFid,
  ) async {
    final Response<dynamic> r = await _dio.post<dynamic>(
      'https://drive-pc.quark.cn/1/clouddrive/share/sharepage/save',
      queryParameters: <String, dynamic>{'pr': 'ucpro', 'fr': 'pc'},
      data: <String, dynamic>{
        'fid_list': fids,
        'fid_token_list': fids,
        'to_pdir_fid': toPdirFid,
        'pwd_id': pwdId,
        'stoken': stoken,
        'pdir_fid': '0',
        'scene': 'link',
      },
      options: Options(headers: <String, String>{'Cookie': cookieHeader}),
    );
    final Map<String, dynamic> m = _asMap(r.data);
    final Map<String, dynamic> data = (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final String taskId = data['task_id']?.toString() ?? '';
    if (taskId.isEmpty) throw StateError('save 失败: ${m['message']}');
    return _waitTask(taskId);
  }

  /// 用当前 cookie 打一次会员信息：code=0 才是真会话，401/20002 都是没登录。
  Future<Map<String, dynamic>> sessionInfo() async {
    final Response<dynamic> r = await _dio.get<dynamic>(
      'https://drive-pc.quark.cn/1/clouddrive/member',
      queryParameters: <String, dynamic>{'pr': 'ucpro', 'fr': 'pc', 'uc_param_str': ''},
      options: Options(
        headers: <String, String>{'Cookie': cookieHeader},
        validateStatus: (int? s) => s != null,
      ),
    );
    final Map<String, dynamic> m = _asMap(r.data);
    return <String, dynamic>{
      'http': r.statusCode ?? 0,
      'status': m['status'],
      'code': m['code'],
      'message': m['message'],
      'nick': ((m['data'] as Map<String, dynamic>?)?['nickname'])?.toString() ?? '',
    };
  }

  /// 取下载直链（必须是自己盘里的 fid）。
  Future<String> downloadUrl(String fid) async {
    final Response<dynamic> r = await _dio.post<dynamic>(
      'https://drive-pc.quark.cn/1/clouddrive/file/download',
      queryParameters: <String, dynamic>{'pr': 'ucpro', 'fr': 'pc'},
      data: <String, dynamic>{
        'fids': <String>[fid],
      },
      options: Options(headers: <String, String>{'Cookie': cookieHeader}),
    );
    final Map<String, dynamic> m = _asMap(r.data);
    final List<dynamic> list =
        ((m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{})['list'] as List<dynamic>? ??
            const <dynamic>[];
    if (list.isEmpty) throw StateError('download 失败: ${m['message']}');
    return (list.first as Map<String, dynamic>)['download_url']?.toString() ?? '';
  }

  Future<String> _waitTask(String taskId) async {
    for (int i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final Response<dynamic> r = await _dio.get<dynamic>(
        'https://drive-pc.quark.cn/1/clouddrive/task',
        queryParameters: <String, dynamic>{
          'pr': 'ucpro',
          'fr': 'pc',
          'task_id': taskId,
          'retry_index': '$i',
        },
        options: Options(headers: <String, String>{'Cookie': cookieHeader}),
      );
      final Map<String, dynamic> m = _asMap(r.data);
      final Map<String, dynamic> data = (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      final int status = (data['status'] as num?)?.toInt() ?? 0;
      if (status == 2) {
        final List<dynamic> saveAs =
            (data['save_as'] as Map<String, dynamic>?)?['save_as_top_fids'] as List<dynamic>? ??
                const <dynamic>[];
        if (saveAs.isNotEmpty) return saveAs.first.toString();
        return '';
      }
      if (status == 3) throw StateError('转存任务失败');
    }
    throw StateError('转存任务超时');
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is String && raw.isNotEmpty) {
      final dynamic j = jsonDecode(raw);
      if (j is Map<String, dynamic>) return j;
    }
    return <String, dynamic>{};
  }
}

/// 扫码状态。
enum QuarkScanState { waiting, scanned, confirmed, failed, expired }

/// 分享里的一个文件/目录。
class QuarkFile {
  const QuarkFile({
    required this.fid,
    required this.name,
    required this.isDir,
    required this.size,
  });

  final String fid;
  final String name;
  final bool isDir;
  final int size;

  String get sizeText {
    if (size <= 0) return '';
    final double gb = size / (1024 * 1024 * 1024);
    if (gb >= 1) return '${gb.toStringAsFixed(2)}GB';
    final double mb = size / (1024 * 1024);
    return '${mb.toStringAsFixed(0)}MB';
  }

  factory QuarkFile.fromJson(Map<String, dynamic> j) => QuarkFile(
        fid: j['fid']?.toString() ?? '',
        name: j['file_name']?.toString() ?? '',
        isDir: (j['file_type'] as num?)?.toInt() == 0,
        size: (j['size'] as num?)?.toInt() ?? 0,
      );
}

/// 夸克登录态的本地存档（cookie），供云盘源复用。
class QuarkCredential {
  static const String _kCookie = 'quark_cookie';
  static String _cookie = '';
  static bool _loaded = false;

  /// 只有拿到会话 cookie `__pus`/`__puus` 才算真登录。
  /// 只带 `ctoken` 的是游客页，拿它去调 drive 接口一律 401。
  static bool get isLoggedIn =>
      _cookie.contains('__pus') || _cookie.contains('__puus');
  static String get cookie => _cookie;

  static Future<void> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _cookie = prefs.getString(_kCookie) ?? '';
    if (!isLoggedIn && _cookie.isNotEmpty) {
      debugPrint('QUARK discard non-session cookie len=${_cookie.length}');
      _cookie = '';
      await prefs.remove(_kCookie);
    }
    if (isLoggedIn) {
      try {
        final Map<String, dynamic> info = await QuarkPan().sessionInfo();
        debugPrint('QUARK session probe $info');
        if (info['code']?.toString() != '0') {
          debugPrint('QUARK session invalid -> discard');
          _cookie = '';
          await prefs.remove(_kCookie);
        }
      } catch (e) {
        // 401 / 超时都当会话不可用：清掉，让 UI 回到「未登录」并重新走网页登录。
        debugPrint('QUARK session probe failed -> discard: ${e.runtimeType}');
        _cookie = '';
        await prefs.remove(_kCookie);
      }
    }
  }

  static Future<void> save(String cookie) async {
    _cookie = cookie;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCookie, cookie);
  }

  static Future<void> clear() async {
    _cookie = '';
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kCookie);
  }
}
/// 夸克登录态（供 UI 订阅刷新）。
final NotifierProvider<QuarkLoginNotifier, bool> quarkLoginProvider =
    NotifierProvider<QuarkLoginNotifier, bool>(QuarkLoginNotifier.new);

class QuarkLoginNotifier extends Notifier<bool> {
  @override
  bool build() => QuarkCredential.isLoggedIn;

  void refresh() => state = QuarkCredential.isLoggedIn;
}