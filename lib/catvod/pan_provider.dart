/// 网盘提供商识别（E-W1）。
///
/// 设计与 MarcoMovie `WoggSource` 对齐（`_shareProvider` / `_labelProviders` /
/// `_providerLabel`），但只在 MAZHA 自己的数据模型上落地，不复制它的业务代码：
///   夸克 → quark     嘟嘟 → baidu（百度网盘）     优汐 → uc（UC 网盘）
///
/// 判定优先级（强证据 → 弱证据）：
///   1. scheme（`quark://` / `quarkown://` / `baidu://` / `uc://` / `yx://` /
///      `dudu://` / `aliyun://` …）—— 站源显式告诉我们的
///   2. 分享链接 host（`pan.quark.cn` / `pan.baidu.com` / `drive.uc.cn` /
///      `alipan.com` …）—— URL 自身能证明的
///   3. 线路名（`夸克` / `百度` / `嘟嘟` / `优汐` / `UC` / `阿里`）—— 仅辅助
///
/// 线路名与强证据冲突时**以强证据为准**，并记录 `labelConflict`
/// （MarcoMovie 的纠正规则：名字不能反过来推翻 URL）。
library;

/// 网盘提供商。
enum PanProvider {
  /// 夸克网盘（站源 `quark://`，自有盘 `quarkown://`）。
  quark,

  /// 夸克网盘自有账号盘（`quarkown://`）。
  quarkTv,

  /// 百度网盘（玩偶线路名里的「嘟嘟」）。
  baidu,

  /// UC 网盘（玩偶线路名里的「优汐」，`yx://` / `uc://`）。
  uc,

  /// 阿里云盘。
  aliyun,

  /// 无法确认。
  unknown,
}

/// provider 的证据来源。
enum PanEvidence {
  scheme,
  shareUrl,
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

  /// 线路名里声称的 provider 集合（可能多个，如「夸克/百度」）。
  final Set<PanProvider> labelProviders;

  /// 强证据与线路名互相矛盾。
  final bool labelConflict;

  bool get known => provider != PanProvider.unknown;

  String get providerId => panProviderId(provider);

  String get providerLabel => panProviderLabel(provider);

  String get evidenceLabel => switch (evidence) {
    PanEvidence.scheme => 'scheme:$scheme',
    PanEvidence.shareUrl => 'share:$shareHost',
    PanEvidence.label => 'label',
    PanEvidence.none => 'none',
  };

  /// 日志用的一行摘要（不含任何凭据）。
  String get summary =>
      'provider=$providerId evidence=$evidenceLabel'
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
      other.labelConflict == labelConflict &&
      _sameSet(other.labelProviders, labelProviders);

  @override
  int get hashCode => Object.hash(
    provider,
    evidence,
    scheme,
    shareHost,
    labelConflict,
    Object.hashAll(labelProviders.map((PanProvider p) => p.name).toList()..sort()),
  );
}

bool _sameSet(Set<PanProvider> a, Set<PanProvider> b) =>
    a.length == b.length && a.containsAll(b);

/// provider 的稳定 id（落库/日志/测试用）。
String panProviderId(PanProvider provider) => switch (provider) {
  PanProvider.quark => 'quark',
  PanProvider.quarkTv => 'quark_tv',
  PanProvider.baidu => 'baidu',
  PanProvider.uc => 'uc',
  PanProvider.aliyun => 'aliyun',
  PanProvider.unknown => 'unknown',
};

/// provider 的中文名（UI 用；未知时明确写「未知网盘」而不是猜一个）。
String panProviderLabel(PanProvider provider) => switch (provider) {
  PanProvider.quark => '夸克网盘',
  PanProvider.quarkTv => '夸克网盘',
  PanProvider.baidu => '百度网盘',
  PanProvider.uc => 'UC网盘',
  PanProvider.aliyun => '阿里云盘',
  PanProvider.unknown => '未知网盘',
};

/// scheme → provider。`unknown` 表示 scheme 不认识（交给上层按未知处理）。
PanProvider panProviderFromScheme(String scheme) {
  switch (scheme.trim().toLowerCase()) {
    case 'quark':
      return PanProvider.quark;
    case 'quarkown':
      return PanProvider.quarkTv;
    case 'baidu':
    case 'bd':
    case 'dudu':
    case 'dd':
      // 玩偶把百度网盘的线路名写成「嘟嘟」，scheme `dudu://`/`dd://` 同源。
      return PanProvider.baidu;
    case 'uc':
    case 'yx':
      // 「优汐」= UC 网盘。
      return PanProvider.uc;
    case 'aliyun':
    case 'alipan':
    case 'ali':
      return PanProvider.aliyun;
    default:
      return PanProvider.unknown;
  }
}

const Map<String, PanProvider> _shareHosts = <String, PanProvider>{
  'pan.quark.cn': PanProvider.quark,
  'pan.baidu.com': PanProvider.baidu,
  'drive.uc.cn': PanProvider.uc,
  'fast.uc.cn': PanProvider.uc,
  'www.alipan.com': PanProvider.aliyun,
  'alipan.com': PanProvider.aliyun,
  'www.aliyundrive.com': PanProvider.aliyun,
  'aliyundrive.com': PanProvider.aliyun,
};

/// 分享链接 host → provider；非 http(s)、带 userInfo、或 host 不认识 → unknown。
PanProvider panProviderFromShareUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return PanProvider.unknown;
  if (uri.scheme != 'http' && uri.scheme != 'https') return PanProvider.unknown;
  if (uri.userInfo.isNotEmpty) return PanProvider.unknown;
  return _shareHosts[uri.host.toLowerCase()] ?? PanProvider.unknown;
}

/// 站源原始线路名 → 声称的 provider 集合（大小写/网盘真名都要认）。
///
/// **只接受站源原始线路名，不接受 UI 显示名。** 玩偶的「夸父原 / 夸父智 / 嘟嘟无限」
/// 是用户确认的**线路显示名称**（见 `catvod_models.dart` 的 `_lineDisplayName`），
/// 它们既不等于网盘品牌、也不与 provider 一一对应，因此这里刻意不认 `夸父`、`嘟嘟`：
/// 那条线路到底走夸克/百度/UC，只能由 scheme 或分享 URL 决定（强证据优先）。
Set<PanProvider> panProvidersFromLabel(String label) {
  final String text = label.toLowerCase();
  final Set<PanProvider> out = <PanProvider>{};
  if (RegExp(r'(^|[^a-z])uc([^a-z]|$)').hasMatch(text) || text.contains('优汐')) {
    out.add(PanProvider.uc);
  }
  if (text.contains('夸克') || text.contains('quark')) {
    out.add(PanProvider.quark);
  }
  if (text.contains('百度') || text.contains('baidu')) {
    out.add(PanProvider.baidu);
  }
  if (text.contains('阿里') ||
      text.contains('alipan') ||
      text.contains('aliyundrive')) {
    out.add(PanProvider.aliyun);
  }
  return out;
}

/// 识别一条播放目标属于哪个网盘。
///
/// [id] 是站源给播放器的目标（可能是 `quark://…` 也可能是分享链接），
/// [lineName] 是**站源原始线路名**（拿掉槽位后缀，如 `代理普畫`；不要传 UI 显示名
/// `夸父原/夸父智/嘟嘟无限`），[shareUrl] 是已知的分享地址（可选）。
PanDetection detectPanProvider({
  required String id,
  String lineName = '',
  String shareUrl = '',
}) {
  final Set<PanProvider> labelProviders = panProvidersFromLabel(lineName);

  // 1) scheme（id 优先，其次显式 shareUrl）
  for (final String source in <String>[id, shareUrl]) {
    final int sep = source.indexOf('://');
    if (sep <= 0) continue;
    final String scheme = source.substring(0, sep).toLowerCase();
    final PanProvider provider = panProviderFromScheme(scheme);
    if (provider == PanProvider.unknown) continue;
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
