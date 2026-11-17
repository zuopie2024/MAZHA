// 阿里云盘官方网页扫码登录的**探测层**（不含任何伪造逻辑）。
//
// 背景（见 docs/SOURCE_P7_ALIYUN_QR_REAL_LOGIN_VERIFY.md）：
//   · 裸 HTTP 直接打 passport 的 generate/query，轮询首跳即 EXPIRED；
//   · 原因是官方页面带 Baxia 风控参数，裸客户端缺上下文；
//   · 本文件因此不再自己"造码"，而是把**官方登录页**装进 WebView，
//     让官方页面自己出码、自己轮询、自己显示成功。
//
// 本文件只做两件不带副作用的事：
//   1. 给出官方登录页地址；
//   2. 从 Cookie **名字**判断"网页是否已登录"，用于驱动 UI 状态。
// 绝不读取、记录、上传任何 Cookie 值或令牌值。
import 'dart:io';

enum AliyunWebLoginPhase { loading, scanning, authorized, blocked }

class AliyunWebLoginProbe {
  const AliyunWebLoginProbe._();

  /// 登录完成后的落地页（只用于判断"是否已经离开登录页"）。
  static const String driveHome = 'https://www.alipan.com/drive/home';

  /// 官方网页登录入口。参数与官方 `mini_login.htm` 一致，不含任何自造参数。
  static String loginUrl({int? rnd}) {
    final int seed = rnd ?? DateTime.now().millisecondsSinceEpoch;
    return 'https://passport.aliyundrive.com/mini_login.htm'
        '?lang=zh_cn&appName=aliyun_drive&appEntrance=web&styleType=vertical'
        '&bizParams=&notLoadSsoView=false&notKeepLogin=false&isMobile=false'
        '&rnd=$seed';
  }

  /// **登录成立**才会出现的 Cookie 名（只比名字，不碰值）。
  ///
  /// 注意：`cookie2`、`_tb_token_`、`XSRF-TOKEN` 在**未登录**的 passport 页
  /// 就已经存在（2026-11-17 真机实测：`cookies=XSRF-TOKEN,_samesite_flag_,`
  /// `_tb_token_,_uab_collina,arms_uid,cookie2,t,tfstk`），把它们当登录标志会
  /// 误报"已登录"。因此这里只保留登录后才下发的名字。
  static const Set<String> sessionCookieNames = <String>{
    'LOGIN-TOKEN',
    '__cn_logon__',
    'csg',
  };

  /// 未登录时也可能存在的名字，仅用于排除误判。
  static const Set<String> preLoginCookieNames = <String>{
    'cookie2',
    '_tb_token_',
    'XSRF-TOKEN',
    't',
    'tfstk',
    'arms_uid',
    '_uab_collina',
    '_samesite_flag_',
  };

  /// 把 Cookie 头拆成名字集合；值一律丢弃。
  static Set<String> cookieNames(String rawCookieHeader) {
    return rawCookieHeader
        .split(';')
        .map((String part) => part.split('=').first.trim())
        .where((String name) => name.isNotEmpty)
        .toSet();
  }

  /// 网页是否已经登录（只依据 Cookie 名，不解析任何值）。
  static bool looksAuthorized(String rawCookieHeader) {
    final Set<String> names = cookieNames(rawCookieHeader);
    return names.any(sessionCookieNames.contains);
  }

  /// 交给日志/证据的只有名字，且排序稳定。
  static String namesForLog(String rawCookieHeader) {
    final List<String> names = cookieNames(rawCookieHeader).toList()..sort();
    return names.join(',');
  }

  /// 官方网页是否把 `refresh_token` 交给第三方客户端？
  ///
  /// 结论（本轮已核）：**不会**。官方 OAuth 换 refresh_token 需要
  /// `openapi.alipan.com/oauth/authorize` + 已注册的 client_id；网页登录只下发
  /// 绑定在浏览器上的 Cookie 会话。此处把这个事实写成常量，供 UI 如实展示，
  /// 避免任何"看起来登录成功就等于拿到令牌"的误判。
  static const String noOfficialExchange =
      '官方网页登录只下发 Cookie 会话，不向第三方客户端交付 refresh_token';

  /// 当前平台是否具备可用的 WebView（仅 Android/iOS）。
  static bool get platformSupportsWebView =>
      Platform.isAndroid || Platform.isIOS;
}
