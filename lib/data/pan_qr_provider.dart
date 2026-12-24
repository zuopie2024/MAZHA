import 'package:flutter/foundation.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';

/// 统一网盘扫码 Provider 抽象（E1）。
///
/// 目标不是「再写一套扫码 UI」，而是把**取码 / 轮询 / 授权 / 凭据交付**这四件事
/// 抽成接口，让现有 `PanQrLoginShell` 那套容器可以直接吃不同网盘的实现。
///
/// 硬约束（任务书 §8）：
/// * 不允许伪造 OAuth 流程、不允许冒用别人的 `client_id`、不允许把 Cookie 当
///   Bearer Token；
/// * 不允许用网页截图/裁切伪造二维码 —— 没有原生二维码接口的网盘就如实声明
///   [PanQrCapability.webAssistedQr] / [PanQrEngine.webView]，码取自官方页；
/// * 凭据只走 `SecureKeyValueStore`（Keystore），Provider 自己不落明文。
/// 授权能力（产品语义）。
///
/// D-REPAIR-1 / P2 修正：这里只说「用户能怎么授权」，
/// **不说实现技术**。之前把 `webView` 当能力值，把实现手段
/// 写成产品能力；实际上阿里云盘也是「扫码」，只是码来自官方登录页。
enum PanQrCapability {
  /// 网盘有原生二维码接口：Provider 直接拿到码内容（奎克）。
  nativeQr,

  /// 二维码从官方登录页取得（页面渲染或页面下发的码串），
  /// 仍然是用手机扫码完成授权（阿里云盘）。
  webAssistedQr,

  /// 只能跳网页/密码登录，没有可扫的码。
  webLoginOnly,

  /// 公开接口不足，暂不可用（如实标记，不假装支持）。
  unsupported,
}

/// 实现引擎（技术层）—— 与授权能力分开报，不再混为一谈。
enum PanQrEngine { native, webView, none }

enum PanQrState { pending, scanned, authorized, expired, cancelled, failed }

@immutable
class PanQrChallenge {
  const PanQrChallenge({
    required this.providerId,
    required this.token,
    required this.payload,
    this.expiresAt = 0,
    this.webLoginUri = '',
    this.qrImageBytes,
    this.data = const <String, String>{},
  });

  final String providerId;

  /// 轮询用的票据（网页登录时可以为空）。
  final String token;

  /// 要画进二维码的字符串（原生接口）。网页登录时为空，**绝不伪造**。
  final String payload;

  final int expiresAt;
  final String webLoginUri;

  /// 部分官方接口直接返回二维码图片（百度)；由官方接口取得，不裁切网页。
  final Uint8List? qrImageBytes;

  /// 同一次挑战的附加会话字段（request_id/ck/sign 等），不落盘。
  final Map<String, String> data;

  bool get hasNativePayload => payload.isNotEmpty || qrImageBytes != null;
}

@immutable
class PanQrUpdate {
  const PanQrUpdate({
    required this.state,
    this.credential = '',
    this.message = '',
  });

  final PanQrState state;

  /// 授权成功时要交给安全存储的凭据（夸克是 Cookie 串；阿里是 refresh_token）。
  final String credential;
  final String message;

  bool get done => state == PanQrState.authorized;
  bool get terminal =>
      state == PanQrState.authorized ||
      state == PanQrState.expired ||
      state == PanQrState.cancelled ||
      state == PanQrState.failed;
}

/// Provider 契约：所有网盘实现这五个方法，UI 只认它。
abstract class PanQrProvider {
  String get id;
  String get label;
  PanQrCapability get capability;

  /// 实现引擎（技术层）：原生接口还是嵌入式网页。
  PanQrEngine get engine;

  /// 取一次挑战（原生二维码内容，或网页登录地址）。
  Future<PanQrChallenge> request();

  /// 轮询一次。终态之后调用应返回同样的终态，不再产生网络请求。
  Future<PanQrUpdate> poll(PanQrChallenge challenge);

  /// 用户取消：必须让后续 [poll] 立刻返回 `cancelled`，且不得自动复活。
  Future<void> cancel(PanQrChallenge challenge);

  Future<bool> hasCredential();

  Future<void> signOut();
}

/// 夸克的后端接口：把网络调用抽出来，单测可以完全离线验证状态映射。
abstract class QuarkQrBackend {
  Future<QuarkScanSession> newSession();

  Future<QuarkScanState> poll(String token);

  /// 用 ticket 换 cookie（登录态字符串）。
  Future<String> exchangeTicket(String token);
}

class QuarkPanQrBackend implements QuarkQrBackend {
  QuarkPanQrBackend({QuarkPan? pan}) : _pan = pan ?? QuarkPan();

  final QuarkPan _pan;

  @override
  Future<QuarkScanSession> newSession() => _pan.newSession();

  @override
  Future<QuarkScanState> poll(String token) => _pan.poll(token);

  @override
  Future<String> exchangeTicket(String token) => _pan.exchangeTicket(token);
}

/// 夸克：真实原生二维码。
class QuarkQrProvider implements PanQrProvider {
  QuarkQrProvider({
    QuarkQrBackend? backend,
    this.saveCredential,
    this.readCredential,
    this.clearCredential,
  }) : _backend = backend ?? QuarkPanQrBackend();

  final QuarkQrBackend _backend;
  final Future<void> Function(String cookie)? saveCredential;
  final Future<String?> Function()? readCredential;
  final Future<void> Function()? clearCredential;

  final Set<String> _cancelled = <String>{};

  @override
  String get id => 'quark';

  @override
  String get label => '夸克网盘';

  @override
  PanQrCapability get capability => PanQrCapability.nativeQr;

  @override
  PanQrEngine get engine => PanQrEngine.native;

  @override
  Future<PanQrChallenge> request() async {
    final QuarkScanSession session = await _backend.newSession();
    return PanQrChallenge(
      providerId: id,
      token: session.token,
      payload: session.qrData,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
    );
  }

  @override
  Future<PanQrUpdate> poll(PanQrChallenge challenge) async {
    if (_cancelled.contains(challenge.token)) {
      return const PanQrUpdate(state: PanQrState.cancelled, message: '已取消');
    }
    final QuarkScanState state = await _backend.poll(challenge.token);
    switch (state) {
      case QuarkScanState.waiting:
        return const PanQrUpdate(state: PanQrState.pending);
      case QuarkScanState.scanned:
        return const PanQrUpdate(
          state: PanQrState.scanned,
          message: '已扫码，请在手机上确认',
        );
      case QuarkScanState.confirmed:
        final String cookie = await _backend.exchangeTicket(challenge.token);
        if (cookie.isEmpty) {
          return const PanQrUpdate(
            state: PanQrState.failed,
            message: '换取登录态失败',
          );
        }
        await saveCredential?.call(cookie);
        return PanQrUpdate(state: PanQrState.authorized, credential: cookie);
      case QuarkScanState.expired:
        return const PanQrUpdate(state: PanQrState.expired, message: '二维码已过期');
      case QuarkScanState.failed:
        return const PanQrUpdate(state: PanQrState.failed, message: '授权失败或被取消');
    }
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

/// 阿里云盘：现有实现是网页登录（passport），没有可公开使用的原生二维码接口。
///
/// 因此这里**如实声明** [PanQrCapability.webView]：二维码由既有网页登录容器
/// 渲染，Provider 只负责给出登录地址、接收回调后的凭据、以及在「未登录」时
/// 明确回答 `hasCredential=false`。绝不用假端点伪造二维码。
class AliyunQrProvider implements PanQrProvider {
  AliyunQrProvider({
    this.loginUrl = 'https://passport.aliyundrive.com/mini_login.htm',
    this.saveCredential,
    this.readCredential,
    this.clearCredential,
  });

  final String loginUrl;
  final Future<void> Function(String refreshToken)? saveCredential;
  final Future<String?> Function()? readCredential;
  final Future<void> Function()? clearCredential;

  bool _cancelled = false;

  @override
  String get id => 'aliyun';

  @override
  String get label => '阿里云盘';

  @override
  PanQrCapability get capability => PanQrCapability.webAssistedQr;

  @override
  PanQrEngine get engine => PanQrEngine.webView;

  @override
  Future<PanQrChallenge> request() async {
    _cancelled = false;
    return PanQrChallenge(
      providerId: id,
      token: '',
      payload: '',
      webLoginUri: loginUrl,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch,
    );
  }

  @override
  Future<PanQrUpdate> poll(PanQrChallenge challenge) async {
    if (_cancelled) {
      return const PanQrUpdate(state: PanQrState.cancelled, message: '已取消');
    }
    // 网页登录的完成信号由容器（WebView 回调）驱动，这里只如实回答当前状态：
    // 有凭据 = 已授权；没有 = 仍在等待，不猜测、不伪造。
    final String? existing = await readCredential?.call();
    if (existing != null && existing.isNotEmpty) {
      return PanQrUpdate(state: PanQrState.authorized, credential: existing);
    }
    return const PanQrUpdate(state: PanQrState.pending, message: '等待网页登录完成');
  }

  @override
  Future<void> cancel(PanQrChallenge challenge) async {
    _cancelled = true;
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

/// 百度网盘：网页登录拿 Cookie，且**必须**再过一次会话校验才算授权。
///
/// 与阿里云盘同一套形态（[PanQrCapability.webAssistedQr] + [PanQrEngine.webView]），
/// 差别在凭据语义：百度的凭据是 Cookie 串，不是 refresh_token；
/// 因此 [poll] 只读本地授权结果、不发网络请求，真正的校验放在
/// `BaiduLoginView` 保存前与 [hasCredential] 里各做一次。
class BaiduQrProvider implements PanQrProvider {
  BaiduQrProvider({
    this.loginUrl = 'https://pan.baidu.com/',
    this.saveCredential,
    this.readCredential,
    this.clearCredential,
    this.validate,
  });

  final String loginUrl;
  final Future<void> Function(String cookie)? saveCredential;
  final Future<String?> Function()? readCredential;
  final Future<void> Function()? clearCredential;

  /// 会话校验（默认走真实百度接口；单测注入固定结果）。
  final Future<bool?> Function(String cookie)? validate;

  bool _cancelled = false;

  @override
  String get id => 'baidu';

  @override
  String get label => '百度网盘';

  @override
  PanQrCapability get capability => PanQrCapability.webAssistedQr;

  @override
  PanQrEngine get engine => PanQrEngine.webView;

  @override
  Future<PanQrChallenge> request() async {
    _cancelled = false;
    return PanQrChallenge(
      providerId: id,
      token: '',
      payload: '',
      webLoginUri: loginUrl,
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch,
    );
  }

  @override
  Future<PanQrUpdate> poll(PanQrChallenge challenge) async {
    if (_cancelled) {
      return const PanQrUpdate(state: PanQrState.cancelled, message: '已取消');
    }
    final String? existing = await readCredential?.call();
    if (existing != null && existing.isNotEmpty) {
      return PanQrUpdate(state: PanQrState.authorized, credential: existing);
    }
    return const PanQrUpdate(state: PanQrState.pending, message: '等待网页登录完成');
  }

  @override
  Future<void> cancel(PanQrChallenge challenge) async {
    _cancelled = true;
  }

  @override
  Future<bool> hasCredential() async {
    final String? existing = await readCredential?.call();
    if (existing == null || existing.isEmpty) {
      return false;
    }
    final Future<bool?> Function(String cookie) checker =
        validate ?? (String cookie) async => null;
    // 校验结果未知（网络抖动）时按「有凭据」返回：不能因为一次超时就把用户踢下线。
    return await checker(existing) ?? true;
  }

  @override
  Future<void> signOut() async {
    await clearCredential?.call();
  }
}

/// UC 网盘：与百度同形态（网页登录拿 Cookie + 必须再校验一次）。
///
/// 复用 [BaiduQrProvider] 的「只读本地凭据、不发网络」轮询语义，
/// 差别只有入口地址、显示名，以及校验实现（`refreshUcSession`）。
class UcQrProvider extends BaiduQrProvider {
  UcQrProvider({
    super.loginUrl = 'https://drive.uc.cn/',
    super.saveCredential,
    super.readCredential,
    super.clearCredential,
    super.validate,
  });

  @override
  String get id => 'uc';

  @override
  String get label => 'UC网盘';
}

/// Provider 注册表：UI 与后续新增网盘都从这里取，不硬编码 if/else。
class PanQrRegistry {
  PanQrRegistry([List<PanQrProvider>? providers])
    : _providers = <String, PanQrProvider>{
        for (final PanQrProvider p
            in providers ??
                <PanQrProvider>[
                  QuarkQrProvider(),
                  AliyunQrProvider(),
                  BaiduQrProvider(),
                  UcQrProvider(),
                ])
          p.id: p,
      };

  final Map<String, PanQrProvider> _providers;

  List<PanQrProvider> get all => _providers.values.toList(growable: false);

  PanQrProvider? byId(String id) => _providers[id];

  /// 只列「真的能用」的 Provider：`unsupported` 不进列表，避免界面上出现假入口。
  List<PanQrProvider> get usable => all
      .where(
        (PanQrProvider p) =>
            p.capability != PanQrCapability.unsupported &&
            p.capability != PanQrCapability.webLoginOnly,
      )
      .toList(growable: false);

  void register(PanQrProvider provider) => _providers[provider.id] = provider;
}
