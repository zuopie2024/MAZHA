/// 网盘供应商注册表（P7 §2.2）。
///
/// 为什么要有这个文件：以前 `pan_provider.dart` 只有 `quark / quarkTv / baidu /
/// uc / aliyun / unknown` 六个值，而且线路上写了「优汐」「嘟嘟」这类**插件家族名**
/// 时会被直接当成 UC / 百度网盘 —— 插件家族和网盘供应商是两件事，同一个插件
/// 家族（玩偶 / Wex）里可以同时挂夸克、百度、115 等不同网盘。
///
/// 这里把「一个网盘供应商长什么样」收敛成数据：
/// - 它自己的 ID / 显示名；
/// - 从请求里认出它的规则（host + path，对齐映匣
///   `Runtime/JavaHost/.../LoginPrompt.java` 的 `confirmingDrive()/creates()`）；
/// - 从分享链接 / 线路 scheme 认它的规则；
/// - 登录机制与二维码载荷类型（文本 / 图片 URL / 二进制 / 插件自持 / 无）；
/// - 轮询与成功判定、凭据形态、账号有效性检查路径、取消与过期说明。
///
/// 识别优先级（用户 §2.2 的硬要求）：
/// 1. 实际请求的 host + path（[identifyCloudRequest]）；
/// 2. 请求参数里的 provider（[identifyCloudProviderParam]）；
/// 3. 线路 scheme（`quark://`、`115://` 等，[cloudProviderFromScheme]）；
/// 4. 分享链接 host（[cloudProviderFromShareHost]）；
/// 5. 线路名里的**品牌词**（只作弱证据，且不再认插件家族名）。
library;

/// 登录机制：二维码是驱动器自己发的，还是插件/配置中心自己管。
enum CloudLoginMechanism {
  /// 网盘官方接口：`start` 拿 token / 二维码，`poll` 换登录态。
  qr,

  /// 插件或插件家族的配置中心自己登录（`loginStart / loginPoll / loginCancel`）。
  pluginConfigCenter,

  /// 只能网页会话登录（Cookie / refresh_token 由用户在网页里完成）。
  webSession,

  /// 尚不清楚，需要按真实请求再定。
  unknown,
}

/// 二维码载荷类型（用户 §2.3 的 A–F 六种）。
enum CloudQrPayload {
  /// A：接口给一段文本，应用自己画二维码（夸克 / UC / 阿里）。
  text,

  /// B：接口给图片 URL（百度）。
  imageUrl,

  /// C：接口给二进制或 Base64 图片。
  binary,

  /// D/E：二维码由插件或插件配置中心自己创建，应用拿不到内容。
  pluginOwned,

  /// 没有二维码（例如 115 的扫码 token 走另一套接口时）。
  none,
}

/// 一次网盘登录请求在协议里的角色。
enum CloudRequestRole {
  /// 生成二维码 / token（上游 `creates()`）。
  create,

  /// 轮询扫码结果并换登录态（上游 `confirmingDrive()`）。
  confirm,

  /// 其它网盘接口（列目录、取播放地址等），只用来认供应商。
  other,
}

/// 一条「按请求认供应商」的规则。`pathPrefix` / `pathSuffix` 都为空表示只认 host。
class CloudRequestRule {
  const CloudRequestRule({
    required this.host,
    this.pathPrefix = '',
    this.pathSuffix = '',
    this.role = CloudRequestRole.other,
    this.note = '',
  });

  final String host;
  final String pathPrefix;
  final String pathSuffix;
  final CloudRequestRole role;

  /// 这一条在协议里的含义（写给人看，也进日志）。
  final String note;

  bool matches(Uri uri) {
    if (uri.host.toLowerCase() != host.toLowerCase()) {
      return false;
    }
    final String path = uri.path;
    if (pathPrefix.isNotEmpty && !path.startsWith(pathPrefix)) {
      return false;
    }
    if (pathSuffix.isNotEmpty && !path.endsWith(pathSuffix)) {
      return false;
    }
    return true;
  }
}

/// 一个网盘供应商的完整契约。
class CloudProviderSpec {
  const CloudProviderSpec({
    required this.id,
    required this.label,
    required this.login,
    required this.qrPayload,
    this.schemes = const <String>[],
    this.shareHosts = const <String>[],
    this.brandWords = const <String>[],
    this.requestRules = const <CloudRequestRule>[],
    this.startPath = '',
    this.pollPath = '',
    this.accountCheckPath = '',
    this.credentialShape = '',
    this.pollSpeedNote = '',
    this.cancelNote = '',
  });

  /// 稳定 ID（存储 key、provider 参数都用它）。
  final String id;

  /// 界面上显示的名字。
  final String label;

  final CloudLoginMechanism login;
  final CloudQrPayload qrPayload;

  /// 线路 scheme / 播放地址前缀（`quark://`、`115://`…）。
  final List<String> schemes;

  /// 分享链接 host。
  final List<String> shareHosts;

  /// 线路名里可以出现的**品牌词**（不是插件家族名）。
  final List<String> brandWords;

  /// 请求级识别规则。
  final List<CloudRequestRule> requestRules;

  /// 协议里的二维码生成接口（写进文档与日志，便于对照上游）。
  final String startPath;

  /// 轮询接口。
  final String pollPath;

  /// 账号有效性检查接口。
  final String accountCheckPath;

  /// 凭据形态（cookie / BDUSS cookie / refresh_token…）。
  final String credentialShape;

  /// 轮询节奏（上游 `settleMillis()`）。
  final String pollSpeedNote;

  /// 取消与过期的处理约定。
  final String cancelNote;

  bool get knowsRequest => requestRules.isNotEmpty;

  CloudRequestRule? ruleFor(Uri uri) {
    for (final CloudRequestRule rule in requestRules) {
      if (rule.matches(uri)) return rule;
    }
    return null;
  }

  /// 这条请求是否属于「二维码生成」或「扫码确认」。
  CloudRequestRole roleOf(Uri uri) => ruleFor(uri)?.role ?? CloudRequestRole.other;
}

/// 全部供应商。顺序即界面里的展示顺序，也是「一个请求同时像两个供应商」时的优先级。
const List<CloudProviderSpec> kCloudProviders = <CloudProviderSpec>[
  CloudProviderSpec(
    id: 'quark',
    label: '夸克网盘',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.text,
    schemes: <String>['quark'],
    shareHosts: <String>['pan.quark.cn'],
    brandWords: <String>['quark', '夸克'],
    startPath: 'https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin',
    pollPath: 'https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken',
    accountCheckPath: 'https://pan.quark.cn/account/info',
    credentialShape: 'cookie(__pus 等) + serviceTicket',
    pollSpeedNote: '1.5s',
    cancelNote: '关掉抽屉即停轮询；token 过期由 poll 返回 expired',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'uop.quark.cn',
        pathSuffix: '/cas/ajax/getTokenForQrcodeLogin',
        role: CloudRequestRole.create,
        note: '夸克二维码 token',
      ),
      CloudRequestRule(
        host: 'uop.quark.cn',
        pathSuffix: '/cas/ajax/getServiceTicketByQrcodeToken',
        role: CloudRequestRole.confirm,
        note: '夸克扫码确认换 serviceTicket',
      ),
      CloudRequestRule(host: 'pan.quark.cn', note: '夸克网盘业务接口'),
      CloudRequestRule(host: 'drive.quark.cn', note: '夸克网盘业务接口'),
    ],
  ),
  CloudProviderSpec(
    id: 'uc',
    label: 'UC 网盘',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.text,
    schemes: <String>['uc'],
    shareHosts: <String>['drive.uc.cn', 'fast.uc.cn'],
    brandWords: <String>['uc'],
    startPath: 'https://api.open.uc.cn/cas/ajax/getTokenForQrcodeLogin',
    pollPath: 'https://api.open.uc.cn/cas/ajax/getServiceTicketByQrcodeToken',
    accountCheckPath: 'https://drive.uc.cn/account/info',
    credentialShape: 'cookie(__pus 等)',
    pollSpeedNote: '1.5s',
    cancelNote: '关掉抽屉即停轮询',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'api.open.uc.cn',
        pathSuffix: '/cas/ajax/getTokenForQrcodeLogin',
        role: CloudRequestRole.create,
        note: 'UC 二维码 token',
      ),
      CloudRequestRule(
        host: 'api.open.uc.cn',
        pathSuffix: '/cas/ajax/getServiceTicketByQrcodeToken',
        role: CloudRequestRole.confirm,
        note: 'UC 扫码确认',
      ),
      CloudRequestRule(host: 'drive.uc.cn', note: 'UC 网盘业务接口'),
      CloudRequestRule(host: 'fast.uc.cn', note: 'UC 分享接口'),
    ],
  ),
  CloudProviderSpec(
    id: 'baidu',
    label: '百度网盘',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.imageUrl,
    schemes: <String>['baidu'],
    shareHosts: <String>['pan.baidu.com'],
    brandWords: <String>['baidu', '百度'],
    startPath: 'https://passport.baidu.com/v2/api/getqrcode',
    pollPath: 'https://passport.baidu.com/channel/unicast',
    accountCheckPath: 'https://pan.baidu.com/rest/2.0/xpan/nas?method=uinfo',
    credentialShape: 'cookie(BDUSS / STOKEN / PTOKEN)',
    pollSpeedNote: '1.5s',
    cancelNote: '关掉抽屉即停轮询',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'passport.baidu.com',
        pathSuffix: '/v2/api/getqrcode',
        role: CloudRequestRole.create,
        note: '百度二维码图片',
      ),
      CloudRequestRule(
        host: 'passport.baidu.com',
        pathSuffix: '/channel/unicast',
        role: CloudRequestRole.confirm,
        note: '百度扫码轮询',
      ),
      CloudRequestRule(
        host: 'passport.baidu.com',
        pathPrefix: '/v3/login/main/qrbdusslogin',
        role: CloudRequestRole.confirm,
        note: '百度换 BDUSS',
      ),
      CloudRequestRule(host: 'pan.baidu.com', note: '百度网盘业务接口'),
    ],
  ),
  CloudProviderSpec(
    id: 'aliyun',
    label: '阿里云盘',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.text,
    schemes: <String>['aliyun', 'alipan'],
    shareHosts: <String>['alipan.com', 'aliyundrive.com'],
    brandWords: <String>['aliyun', 'alipan', '阿里'],
    startPath: 'https://passport.aliyundrive.com/newlogin/qrcode/generate.do',
    pollPath: 'https://passport.aliyundrive.com/newlogin/qrcode/query.do',
    accountCheckPath: 'https://user.aliyundrive.com/v2/user/get',
    credentialShape: 'refresh_token（bizExt 里的 token）',
    pollSpeedNote: '4s',
    cancelNote: '关掉抽屉即停轮询；扫码后未确认会返回 waiting',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'passport.aliyundrive.com',
        pathSuffix: '/qrcode/generate.do',
        role: CloudRequestRole.create,
        note: '阿里二维码 content',
      ),
      CloudRequestRule(
        host: 'passport.aliyundrive.com',
        pathSuffix: '/qrcode/query.do',
        role: CloudRequestRole.confirm,
        note: '阿里扫码轮询',
      ),
      CloudRequestRule(host: 'openapi.alipan.com', note: '阿里云盘业务接口'),
      CloudRequestRule(host: 'api.aliyundrive.com', note: '阿里云盘业务接口'),
    ],
  ),
  CloudProviderSpec(
    id: 'pan115',
    label: '115',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.text,
    schemes: <String>['115', 'pan115'],
    shareHosts: <String>['115.com', 'anxia.com'],
    brandWords: <String>['115'],
    startPath: 'https://qrcodeapi.115.com/api/1.0/web/1.0/token/',
    pollPath: 'https://qrcodeapi.115.com/get/status/',
    accountCheckPath: 'https://webapi.115.com/user/info',
    credentialShape: 'cookie(UID / CID / SEID / KID)',
    pollSpeedNote: '2s',
    cancelNote: '关掉抽屉即停轮询',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'qrcodeapi.115.com',
        pathPrefix: '/api/1.0/web/1.0/token',
        role: CloudRequestRole.create,
        note: '115 二维码 token',
      ),
      CloudRequestRule(
        host: 'qrcodeapi.115.com',
        pathPrefix: '/get/status',
        role: CloudRequestRole.confirm,
        note: '115 扫码状态',
      ),
      CloudRequestRule(
        host: 'passportapi.115.com',
        pathPrefix: '/app/1.0/',
        role: CloudRequestRole.confirm,
        note: '115 app 扫码换 cookie',
      ),
      CloudRequestRule(host: 'webapi.115.com', note: '115 业务接口'),
    ],
  ),
  CloudProviderSpec(
    id: 'tianyi',
    label: '天翼云盘',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.text,
    schemes: <String>['tianyi', '189'],
    shareHosts: <String>['cloud.189.cn'],
    brandWords: <String>['天翼', '189'],
    startPath: 'https://api.cloud.189.cn/family/manage/getQrCodeUUID.action',
    pollPath: 'https://api.cloud.189.cn/family/manage/qrcodeLoginResult.action',
    accountCheckPath: 'https://api.cloud.189.cn/getUserInfo.action',
    credentialShape: 'accessToken / sessionKey',
    pollSpeedNote: '2s',
    cancelNote: '关掉抽屉即停轮询；uuid 过期返回 expired',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'api.cloud.189.cn',
        pathSuffix: '/family/manage/getQrCodeUUID.action',
        role: CloudRequestRole.create,
        note: '天翼二维码 uuid',
      ),
      CloudRequestRule(
        host: 'api.cloud.189.cn',
        pathSuffix: '/family/manage/qrcodeLoginResult.action',
        role: CloudRequestRole.confirm,
        note: '天翼扫码结果',
      ),
    ],
  ),
  CloudProviderSpec(
    id: 'pan123',
    label: '123 云盘',
    login: CloudLoginMechanism.qr,
    qrPayload: CloudQrPayload.text,
    schemes: <String>['123', 'pan123'],
    shareHosts: <String>['123pan.com', '123684.com', '123865.com'],
    brandWords: <String>['123'],
    startPath: 'https://login.123pan.com/api/user/qrcode/generate',
    pollPath: 'https://login.123pan.com/api/user/qrcode/result',
    accountCheckPath: 'https://login.123pan.com/api/user/info',
    credentialShape: 'token（登录返回的 JWT）',
    pollSpeedNote: '2s',
    cancelNote: '关掉抽屉即停轮询',
    requestRules: <CloudRequestRule>[
      CloudRequestRule(
        host: 'login.123pan.com',
        pathPrefix: '/api',
        role: CloudRequestRole.confirm,
        note: '123 云盘扫码登录',
      ),
    ],
  ),
  CloudProviderSpec(
    id: 'wex',
    label: '玩偶配置中心',
    login: CloudLoginMechanism.pluginConfigCenter,
    qrPayload: CloudQrPayload.pluginOwned,
    schemes: <String>['wex'],
    shareHosts: <String>[],
    // 「玩偶」「Wex」「嘟嘟」都是**插件家族**名，不是网盘品牌：
    // 它们只能通过请求/参数认出真正的网盘，所以这里不列 brandWords。
    brandWords: <String>[],
    credentialShape: '插件自己的账号文件（app-signed-in / login-prompt.json）',
    pollSpeedNote: '由插件决定',
    cancelNote: '由插件决定；MAZHA 侧只能给出「在插件里完成」的说明',
    requestRules: <CloudRequestRule>[],
  ),
];

/// 按 ID 找供应商。
CloudProviderSpec? cloudProviderById(String id) {
  final String key = id.trim().toLowerCase();
  if (key.isEmpty) return null;
  for (final CloudProviderSpec spec in kCloudProviders) {
    if (spec.id == key) return spec;
  }
  return null;
}

/// 按请求 host + path 认供应商（优先级最高的一条）。
///
/// 返回命中规则里的供应商与角色；认不出返回 null —— 宁可不认，也不用线路名猜。
({CloudProviderSpec provider, CloudRequestRole role, String note})?
identifyCloudRequest(Uri uri) {
  if (uri.host.isEmpty) return null;
  for (final CloudProviderSpec spec in kCloudProviders) {
    final CloudRequestRule? rule = spec.ruleFor(uri);
    if (rule != null) {
      return (provider: spec, role: rule.role, note: rule.note);
    }
  }
  return null;
}

/// 按请求参数里的 provider 字段认供应商（第二优先级）。
///
/// 插件常把 `provider=quark`、`type=uc`、`drive=baidu` 这类字段带在 body / query 里。
CloudProviderSpec? identifyCloudProviderParam(String? raw) {
  final String key = (raw ?? '').trim().toLowerCase();
  if (key.isEmpty) return null;
  final CloudProviderSpec? direct = cloudProviderById(key);
  if (direct != null) return direct;
  for (final CloudProviderSpec spec in kCloudProviders) {
    if (spec.schemes.contains(key)) return spec;
  }
  return null;
}

/// 按播放地址 scheme 认供应商（`quark://`、`115://`）。
CloudProviderSpec? cloudProviderFromScheme(String scheme) {
  final String key = scheme.trim().toLowerCase();
  if (key.isEmpty) return null;
  for (final CloudProviderSpec spec in kCloudProviders) {
    if (spec.schemes.contains(key)) return spec;
    if (spec.id == key) return spec;
  }
  return null;
}

/// 按分享链接 host 认供应商。
CloudProviderSpec? cloudProviderFromShareHost(String host) {
  final String key = host.trim().toLowerCase();
  if (key.isEmpty) return null;
  for (final CloudProviderSpec spec in kCloudProviders) {
    for (final String known in spec.shareHosts) {
      if (key == known || key.endsWith('.$known') || key.startsWith('$known.')) {
        return spec;
      }
    }
  }
  return null;
}

/// 线路名里的品牌词（弱证据，只认品牌，不认插件家族名）。
/// 线路名里能认出的**所有**品牌（按 [kCloudProviders] 顺序，去重）。
///
/// 「夸克/百度」这种一句话点到两家的，要能把两家都返回给上层，
/// 由上层判成「猜不出」——只返回第一家会让冲突被悄悄消解掉。
List<CloudProviderSpec> cloudProvidersFromBrandWords(String label) {
  final String text = label.trim().toLowerCase();
  if (text.isEmpty) return const <CloudProviderSpec>[];
  final List<CloudProviderSpec> out = <CloudProviderSpec>[];
  for (final CloudProviderSpec spec in kCloudProviders) {
    for (final String word in spec.brandWords) {
      if (text.contains(word)) {
        out.add(spec);
        break;
      }
    }
  }
  return out;
}

CloudProviderSpec? cloudProviderFromBrandWord(String label) {
  final List<CloudProviderSpec> hits = cloudProvidersFromBrandWords(label);
  return hits.isEmpty ? null : hits.first;
}

/// 该供应商的登录是不是「应用自己就能做完」的。
bool cloudProviderHasNativeLogin(CloudProviderSpec spec) =>
    spec.login == CloudLoginMechanism.qr;

/// 二维码是不是图片（界面上要用图片组件而不是画二维码）。
bool cloudProviderQrIsImage(CloudProviderSpec spec) =>
    spec.qrPayload == CloudQrPayload.imageUrl ||
    spec.qrPayload == CloudQrPayload.binary;
