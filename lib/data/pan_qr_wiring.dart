import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/catvod/pan_account_store.dart';
import 'package:m3_catvod/catvod/pan_qr_http.dart';
import 'package:m3_catvod/catvod/uc_session.dart';
import 'package:m3_catvod/data/native_pan_qr.dart';
import 'package:m3_catvod/data/native_quark_qr_backend.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

/// 多账号安全索引。所有扫码 Provider 成功后都经它落 Keystore，
/// 并把当前账号同步到既有单槽凭据，播放链路继续读单槽即可。
final Provider<PanAccountStore> panAccountStoreProvider =
    Provider<PanAccountStore>((Ref ref) => PanAccountStore());

/// 每次扫码登录使用独立 HTTP 会话；不同网盘之间不共享 Cookie，
/// 也不写入站点 Cookie jar。
final Provider<PanQrHttp Function()> panQrHttpFactoryProvider =
    Provider<PanQrHttp Function()>((Ref ref) => TvBoxPanQrHttp.new);

/// 夸克 TV（设备码）授权：只服务本人网盘的 TV 接口与既有
/// `QuarkTvLoginView`，不改变旧的原生通道协议。
final Provider<PanQrProvider> quarkQrProviderProvider = Provider<PanQrProvider>(
  (Ref ref) {
    final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
    return QuarkQrProvider(
      backend: backend,
      readCredential: backend.hasNativeSession,
    );
  },
);

/// 夸克网页分享扫码（官方 PC 登录协议）。分享转存/直链读 [QuarkCredential]
/// 的 Web Cookie，因此与 TV token 分开授权，互不冒充。
final Provider<PanQrProvider> quarkWebQrProviderProvider =
    Provider<PanQrProvider>((Ref ref) {
      final PanAccountStore accounts = ref.watch(panAccountStoreProvider);
      return QuarkNativeQrProvider(
        http: ref.watch(panQrHttpFactoryProvider)(),
        saveCredential: (String cookie) => accounts.upsert('quark', cookie),
        readCredential: () => accounts.readActiveCredential('quark'),
        clearCredential: () => accounts.signOutActive('quark'),
      );
    });

final Provider<PanQrProvider> aliyunQrProviderProvider =
    Provider<PanQrProvider>((Ref ref) {
      final PanAccountStore accounts = ref.watch(panAccountStoreProvider);
      return AliyunNativeQrProvider(
        http: ref.watch(panQrHttpFactoryProvider)(),
        saveCredential: (String refreshToken) =>
            accounts.upsert('aliyun', refreshToken),
        readCredential: () => accounts.readActiveCredential('aliyun'),
        clearCredential: () => accounts.signOutActive('aliyun'),
      );
    });

/// 百度：扫码拿到 Cookie 后先经 `refreshBaiduSession` 真校验，
/// 不把游客/空 Cookie 账号写进索引。
final Provider<PanQrProvider> baiduQrProviderProvider = Provider<PanQrProvider>(
  (Ref ref) {
    final PanAccountStore accounts = ref.watch(panAccountStoreProvider);
    return BaiduNativeQrProvider(
      http: ref.watch(panQrHttpFactoryProvider)(),
      saveCredential: (String cookie) async {
        final BaiduSessionResult result = await refreshBaiduSession(cookie);
        if (result.valid == false) {
          throw StateError('百度登录态校验未通过');
        }
        await accounts.upsert('baidu', result.cookie);
      },
      readCredential: () => accounts.readActiveCredential('baidu'),
      clearCredential: () => accounts.signOutActive('baidu'),
    );
  },
);

/// UC：与百度共用原生扫码壳，但校验接口是 `/1/clouddrive/member`。
final Provider<PanQrProvider> ucQrProviderProvider = Provider<PanQrProvider>((
  Ref ref,
) {
  final PanAccountStore accounts = ref.watch(panAccountStoreProvider);
  return UcNativeQrProvider(
    http: ref.watch(panQrHttpFactoryProvider)(),
    saveCredential: (String cookie) async {
      final UcSessionResult result = await refreshUcSession(cookie);
      if (result.valid == false) {
        throw StateError('UC 登录态校验未通过');
      }
      await accounts.upsert('uc', result.cookie);
    },
    readCredential: () => accounts.readActiveCredential('uc'),
    clearCredential: () => accounts.signOutActive('uc'),
  );
});

/// 115：原生 API 扫码（UID/CID/SEID），凭据同样进多账号索引。
final Provider<PanQrProvider> pan115QrProviderProvider =
    Provider<PanQrProvider>((Ref ref) {
      final PanAccountStore accounts = ref.watch(panAccountStoreProvider);
      return Pan115NativeQrProvider(
        http: ref.watch(panQrHttpFactoryProvider)(),
        saveCredential: (String cookie) => accounts.upsert('pan115', cookie),
        readCredential: () => accounts.readActiveCredential('pan115'),
        clearCredential: () => accounts.signOutActive('pan115'),
      );
    });

/// 登录中心注册表：五家全部使用官方原生二维码协议。
final Provider<PanQrRegistry> panQrRegistryProvider = Provider<PanQrRegistry>((
  Ref ref,
) {
  return PanQrRegistry(<PanQrProvider>[
    ref.watch(quarkWebQrProviderProvider),
    ref.watch(aliyunQrProviderProvider),
    ref.watch(baiduQrProviderProvider),
    ref.watch(ucQrProviderProvider),
    ref.watch(pan115QrProviderProvider),
  ]);
});
