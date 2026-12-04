/// 网盘提供商识别（E-W1 → P7 重写）。
///
/// 本文件只负责「把一条线路 / 一个请求 / 一个分享链接认成哪个网盘」，
/// 供应商的**契约**（登录机制、二维码类型、轮询与成功判定、凭据形态…）
/// 放在 `cloud_provider.dart` 的注册表里，两者是数据与判定的关系。
///
/// 判定优先级（强证据 → 弱证据），与用户 §2.2 一致：
///   1. 实际请求的 host + path（`identifyPanRequest`，对齐映匣
///      `LoginPrompt.confirmingDrive()/creates()`）；
///   2. 线路 scheme（`quark://` / `115://` / `baidu://` …）；
///   3. 分享链接 host（`pan.quark.cn` / `pan.baidu.com` …）；
///   4. 线路名里的**品牌词**（夸克 / 百度 / 阿里 / UC / 115 / 天翼 / 123）。
///
/// 明确不再做的事：把「嘟嘟」「优汐」「夸父」这类**插件家族名**当成网盘品牌。
/// 插件家族不等于网盘供应商：同一个玩偶插件里可以同时挂夸克、百度、115 三条线路，
/// 线路叫什么名字不能决定它走哪个盘。这类方案会被记成 `familyScheme`，
/// 由上层给出「该线路由插件自己登录」的说明，而不是猜一个盘再弹错二维码。
library;

import 'cloud_provider.dart';

/// 网盘提供商。
enum PanProvider {
  /// 夸克网盘（站源 `quark://`）。
  quark,

  /// 夸克网盘自有账号盘（`quarkown://`）。
  quarkTv,

  /// 百度网盘（`baidu://` / `pan.baidu.com`）。
  baidu,

  /// UC 网盘（`uc://` / `drive.uc.cn`）。
  uc,

  /// 阿里云盘（`aliyun://` / `alipan.com`）。
  aliyun,

  /// 115（`115://` / `115.com`）。
  pan115,

  /// 天翼云盘（`tianyi://` / `cloud.189.cn`）。
  tianyi,

  /// 123 云盘（`123://` / `123pan.com`）。
  pan123,

  /// 玩偶 / Wex 配置中心：**插件家族**自己的登录，不是某一家网盘。
  wex,

  /// 无法确认。
  unknown,
}

/// provider 的证据来源。
enum PanEvidence {
  /// 来自实际请求的 host + path（最强）。
  request,

  /// 来自线路 scheme。
  scheme,

  /// 来自分享链接 host。
  shareUrl,

  /// 来自线路名里的品牌词。
  label,

  none,
}

/// 识别结果。
class PanDetection {
  const PanDetection({
    required this.provider,
    required this.evidence,
    this.scheme = '',
    this.shareHost = '',
    this.requestPath = '',
    this.familyScheme = '',
    this.labelProviders = const <PanProvider>{},
    this.labelConflict = false,
  });

  /// 无法识别时的空结果。
  static const PanDetection none = PanDetection(
    provider: PanProvider.unknown,
    evidence: PanEvidence.none,
  );

  final PanProvider provider;
  final PanEvidence evidence;

  /// 命中的 scheme（不含 `://`）。
  final String scheme;

  /// 命中的分享链接 host（小写）。
  final String shareHost;

  /// 命中的请求路径（`/cas/ajax/getServiceTicketByQrcodeToken`）。
  final String requestPath;

  /// 命中的**插件家族** scheme（`dudu` / `yx` / `dd`）。
  ///
  /// 它只说明「这条线路属于某个插件家族」，不说明是哪家网盘 ——
  /// 上层据此提示「在插件里登录」，不得据此选二维码。
  final String familyScheme;

  /// 线路名里声称的品牌集合（可能多个，如「夸克/百度」）。
  final Set<PanProvider> labelProviders;

  /// 强证据与线路名互相矛盾。
  final bool labelConflict;

  bool get known => provider != PanProvider.unknown;

  /// 属于插件家族、需要插件自己登录的线路。
  bool get needsPluginLogin => familyScheme.isNotEmpty && !known;

  String get providerId => panProviderId(provider);

  String get providerLabel => panProviderLabel(provider);

  /// 供应商契约（未知时为 null）。
  CloudProviderSpec? get spec => cloudProviderById(providerId);

  String get evidenceLabel => switch (evidence) {
    PanEvidence.request => 'request:$requestPath',
    PanEvidence.scheme => 'scheme:$scheme',
    PanEvidence.shareUrl => 'share:$shareHost',
    PanEvidence.label => 'label',
    PanEvidence.none => 'none',
  };

  /// 日志用的一行摘要（不含任何凭据）。
  String get summary =>
      'provider=$providerId evidence=$evidenceLabel'
      '${familyScheme.isEmpty ? '' : ' family=$familyScheme'}'
      '${labelConflict ? ' label_conflict=1' : ''}'
      '${labelProviders.isEmpty ? '' : ' label=${labelProviders.map(panProviderId).join("+")}'}';

  @override
  String toString() => 'PanDetection($summary)';

  @override
  bool operator ==(Object other) =>
      other is PanDetection &&
      other.provider == provider &&
      other.evidence == evidence &&
      other.scheme == scheme &&
      other.shareHost == shareHost &&
      other.requestPath == requestPath &&
      other.familyScheme == familyScheme &&
      other.labelConflict == labelConflict &&
      _sameSet(other.labelProviders, labelProviders);

  @override
  int get hashCode => Object.hash(
    provider,
    evidence,
    scheme,
    shareHost,
    requestPath,
    familyScheme,
    labelConflict,
    Object.hashAll(labelProviders.map((PanProvider p) => p.name).toList()..sort()),
  );
}

bool _sameSet(Set<PanProvider> a, Set<PanProvider> b) =>
    a.length == b.length && a.containsAll(b);

/// 注册表 id → `PanProvider`（`quark_tv` 之外的 id 与注册表一致）。
PanProvider _providerOfId(String id) => switch (id) {
  'quark' => PanProvider.quark,
  'quark_tv' => PanProvider.quarkTv,
  'baidu' => PanProvider.baidu,
  'uc' => PanProvider.uc,
  'aliyun' => PanProvider.aliyun,
  'pan115' => PanProvider.pan115,
  'tianyi' => PanProvider.tianyi,
  'pan123' => PanProvider.pan123,
  'wex' => PanProvider.wex,
  _ => PanProvider.unknown,
};

/// provider 的稳定 id（落库/日志/测试用）。
String panProviderId(PanProvider provider) => switch (provider) {
  PanProvider.quark => 'quark',
  PanProvider.quarkTv => 'quark_tv',
  PanProvider.baidu => 'baidu',
  PanProvider.uc => 'uc',
  PanProvider.aliyun => 'aliyun',
  PanProvider.pan115 => 'pan115',
  PanProvider.tianyi => 'tianyi',
  PanProvider.pan123 => 'pan123',
  PanProvider.wex => 'wex',
  PanProvider.unknown => 'unknown',
};

/// provider 的中文名（UI 用；未知时明确写「未知网盘」而不是猜一个）。
String panProviderLabel(PanProvider provider) => switch (provider) {
  PanProvider.quarkTv => '夸克网盘',
  PanProvider.unknown => '未知网盘',
  _ => cloudProviderById(panProviderId(provider))?.label ?? '未知网盘',
};

/// 供应商契约（未知或注册表里没有时 null）。
CloudProviderSpec? panProviderSpec(PanProvider provider) =>
    provider == PanProvider.unknown
    ? null
    : cloudProviderById(panProviderId(provider));

/// `yx` / `dudu` / `dd` 这类**插件家族** scheme（不指向任何具体网盘）。
const Set<String> _familySchemes = <String>{'dudu', 'dd', 'yx', 'wex', 'wanou'};

/// scheme → provider。`unknown` 表示 scheme 不认识（交给上层按未知处理）。
PanProvider panProviderFromScheme(String scheme) {
  final String key = scheme.trim().toLowerCase();
  if (key == 'quarkown') return PanProvider.quarkTv;
  if (_familySchemes.contains(key)) return PanProvider.unknown;
  final CloudProviderSpec? spec = cloudProviderFromScheme(key);
  return spec == null ? PanProvider.unknown : _providerOfId(spec.id);
}

/// 分享链接 host → provider；非 http(s)、带 userInfo、或 host 不认识 → unknown。
PanProvider panProviderFromShareUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return PanProvider.unknown;
  if (uri.scheme != 'http' && uri.scheme != 'https') return PanProvider.unknown;
  if (uri.userInfo.isNotEmpty) return PanProvider.unknown;
  final CloudProviderSpec? spec = cloudProviderFromShareHost(uri.host);
  return spec == null ? PanProvider.unknown : _providerOfId(spec.id);
}

/// 站源原始线路名 → 声称的品牌集合。
///
/// 只认**品牌词**（夸克 / 百度 / 阿里 / UC / 115 / 天翼 / 123）；
/// 「优汐」「嘟嘟」「夸父」是插件家族或线路家族名，刻意不认 ——
/// 哪条线路走哪个盘只能由请求、scheme 或分享 URL 决定。
Set<PanProvider> panProvidersFromLabel(String label) {
  final String text = label.trim().toLowerCase();
  final Set<PanProvider> out = <PanProvider>{};
  if (text.isEmpty) return out;
  for (final CloudProviderSpec spec in cloudProvidersFromBrandWords(text)) {
    out.add(_providerOfId(spec.id));
  }
  // `UC` 是纯字母，用词边界避免命中 `chun`、`duck` 这类子串。
  if (RegExp(r'(^|[^a-z])uc([^a-z]|$)').hasMatch(text)) {
    out.add(PanProvider.uc);
  }
  return out;
}

/// 用**实际请求**（host + path）认供应商 —— 识别优先级最高的一条。
///
/// `dudu://` 这类插件家族 scheme 会以 [PanDetection.familyScheme] 返回，
/// `provider` 保持 unknown：家族名不能决定网盘。
PanDetection identifyPanRequest(Uri uri) {
  final ({CloudProviderSpec provider, CloudRequestRole role, String note})? hit =
      identifyCloudRequest(uri);
  if (hit != null) {
    return PanDetection(
      provider: _providerOfId(hit.provider.id),
      evidence: PanEvidence.request,
      requestPath: uri.path,
    );
  }
  return PanDetection.none;
}

/// 识别一条播放目标属于哪个网盘。
///
/// [id] 是站源给播放器的目标（可能是 `quark://…` 也可能是分享链接），
/// [lineName] 是**站源原始线路名**（拿掉槽位后缀；不要传 UI 显示名
/// `夸父原/夸父智/嘟嘟无限`），[shareUrl] 是已知的分享地址（可选），
/// [request] 是这条线路真正发过的网盘请求（有就优先用它）。
PanDetection detectPanProvider({
  required String id,
  String lineName = '',
  String shareUrl = '',
  Uri? request,
}) {
  final Set<PanProvider> labelProviders = panProvidersFromLabel(lineName);

  // 0) 实际请求（最强证据）
  if (request != null) {
    final PanDetection byRequest = identifyPanRequest(request);
    if (byRequest.known) {
      return PanDetection(
        provider: byRequest.provider,
        evidence: PanEvidence.request,
        requestPath: byRequest.requestPath,
        labelProviders: labelProviders,
        labelConflict:
            labelProviders.isNotEmpty &&
            !labelProviders.contains(byRequest.provider),
      );
    }
  }

  // 1) scheme（id 优先，其次显式 shareUrl）
  for (final String source in <String>[id, shareUrl]) {
    final int sep = source.indexOf('://');
    if (sep <= 0) continue;
    final String scheme = source.substring(0, sep).toLowerCase();
    final PanProvider provider = panProviderFromScheme(scheme);
    if (provider == PanProvider.unknown) {
      if (_familySchemes.contains(scheme)) {
        // 插件家族 scheme：不说它是哪家网盘，只说「这条线路属于这个家族」。
        return PanDetection(
          provider: PanProvider.unknown,
          evidence: PanEvidence.scheme,
          scheme: scheme,
          familyScheme: scheme,
          labelProviders: labelProviders,
        );
      }
      continue;
    }
    return PanDetection(
      provider: provider,
      evidence: PanEvidence.scheme,
      scheme: scheme,
      labelProviders: labelProviders,
      labelConflict:
          labelProviders.isNotEmpty && !labelProviders.contains(provider),
    );
  }

  // 2) 分享链接 host
  for (final String source in <String>[id, shareUrl]) {
    final Uri? uri = Uri.tryParse(source.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      continue;
    }
    final PanProvider provider = panProviderFromShareUrl(source);
    if (provider == PanProvider.unknown) continue;
    return PanDetection(
      provider: provider,
      evidence: PanEvidence.shareUrl,
      shareHost: uri.host.toLowerCase(),
      labelProviders: labelProviders,
      labelConflict:
          labelProviders.isNotEmpty && !labelProviders.contains(provider),
    );
  }

  // 3) 线路名（弱证据：只有一条候选才算识别成功，多条即视为不明确）
  if (labelProviders.length == 1) {
    return PanDetection(
      provider: labelProviders.single,
      evidence: PanEvidence.label,
      labelProviders: labelProviders,
    );
  }

  return PanDetection(
    provider: PanProvider.unknown,
    evidence: labelProviders.isEmpty ? PanEvidence.none : PanEvidence.label,
    labelProviders: labelProviders,
  );
}

/// 分享链接拆出来的稳定标识（落库/去重用；拿不到就是空串）。
class PanShareRef {
  const PanShareRef({
    required this.provider,
    this.shareId = '',
    this.passcode = '',
    this.raw = '',
  });

  static const PanShareRef none = PanShareRef(provider: PanProvider.unknown);

  final PanProvider provider;
  final String shareId;
  final String passcode;
  final String raw;

  bool get hasShare => shareId.isNotEmpty;

  /// 从分享链接里取 `/s/<id>`（夸克/百度/UC 都是这个形状）。
  static PanShareRef parse(String url, {String passcode = ''}) {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null) return none;
    final PanProvider provider = panProviderFromShareUrl(url);
    final List<String> parts =
        uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    String shareId = '';
    for (int i = 0; i < parts.length; i++) {
      if (parts[i] == 's' && i + 1 < parts.length) {
        shareId = parts[i + 1];
        break;
      }
    }
    if (shareId.isEmpty && parts.isNotEmpty) shareId = parts.last;
    String code = passcode;
    if (code.isEmpty) {
      code = uri.queryParameters['pwd'] ?? uri.queryParameters['password'] ?? '';
    }
    return PanShareRef(
      provider: provider,
      shareId: shareId,
      passcode: code,
      raw: url,
    );
  }

  @override
  String toString() =>
      'PanShareRef(${panProviderId(provider)} share=$shareId pwd=${passcode.isEmpty ? "-" : "***"})';
}
