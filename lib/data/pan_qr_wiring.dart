import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/catvod/uc_session.dart';
import 'package:m3_catvod/data/native_quark_qr_backend.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';

/// 扫码 Provider 的唯一注入点。
///
/// 生产上：
/// - 夸克走 [NativeQuarkQrBackend]，即原生 `m3catvod/quark` 的
///   `startAuth / poll / exchange` 三步，**不碰**网页扫码协议；
/// - 阿里走 [AliyunQrProvider]（`webAssistedQr` + `webView`），授权仍由官方页面
///   事件驱动，Provider 只做能力声明与本地凭据判定，不虚构远程轮询。
///
/// 任何 UI 都通过这里拿 Provider，不允许自己 `new` 一个，也不允许再直连通道。
final Provider<PanQrProvider> quarkQrProviderProvider = Provider<PanQrProvider>(
  (ref) {
    final NativeQuarkQrBackend backend = NativeQuarkQrBackend();
    return QuarkQrProvider(
      backend: backend,
      // 原生把 token 存在 Android 侧（Keystore），Dart 侧拿不到明文 cookie：
      // 这里**不写** `quark_cookie`，否则会把标记串当 cookie 存下去。
      readCredential: backend.hasNativeSession,
    );
  },
);

final Provider<PanQrProvider> aliyunQrProviderProvider =
    Provider<PanQrProvider>((ref) {
      final AliyunTokenStore store = AliyunTokenStore();
      return AliyunQrProvider(
        saveCredential: (String refreshToken) async {
          await store.saveSession(
            AliyunSession(accessToken: '', refreshToken: refreshToken),
          );
        },
        readCredential: () async {
          final AliyunSession session = await store.loadSession();
          final String token = session.refreshToken;
          return token.isEmpty ? null : token;
        },
        clearCredential: store.clear,
      );
    });

/// 百度：网页登录拿 Cookie，保存前必须过 `refreshBaiduSession` 真校验。
///
/// 凭据走 `BaiduCredential`（Keystore），因此这里只桥接读写方法，
/// Provider 自己不接触明文落盘位置。
final Provider<PanQrProvider> baiduQrProviderProvider = Provider<PanQrProvider>(
  (ref) {
    final BaiduCredential credential = BaiduCredential();
    return BaiduQrProvider(
      saveCredential: credential.save,
      readCredential: () async {
        await credential.load();
        final String cookie = BaiduCredential.cookie;
        return cookie.isEmpty ? null : cookie;
      },
      clearCredential: credential.clear,
      validate: (String cookie) async {
        final BaiduSessionResult result = await refreshBaiduSession(cookie);
        return result.valid;
      },
    );
  },
);

/// UC：与百度同一套形态，差别是校验打 `/1/clouddrive/member`。
///
/// 凭据走 `UcCredential`（Keystore）；`validate` 结果 `null`（网络没通）时
/// Provider 会按「有凭据」处理，不能因为一次超时把用户踢下线。
final Provider<PanQrProvider> ucQrProviderProvider = Provider<PanQrProvider>((
  ref,
) {
  final UcCredential credential = UcCredential();
  return UcQrProvider(
    saveCredential: credential.save,
    readCredential: () async {
      await credential.load();
      final String cookie = UcCredential.cookie;
      return cookie.isEmpty ? null : cookie;
    },
    clearCredential: credential.clear,
    validate: (String cookie) async {
      final UcSessionResult result = await refreshUcSession(cookie);
      return result.valid;
    },
  );
});

/// 注册表本身也做成 Provider：UI 要「列出这台机器上可用的扫码方式」时读它。
final Provider<PanQrRegistry> panQrRegistryProvider = Provider<PanQrRegistry>((
  ref,
) {
  return PanQrRegistry(<PanQrProvider>[
    ref.watch(quarkQrProviderProvider),
    ref.watch(aliyunQrProviderProvider),
    ref.watch(baiduQrProviderProvider),
    ref.watch(ucQrProviderProvider),
  ]);
});
