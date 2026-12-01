import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/uc_session.dart';
import 'package:m3_catvod/ui/pan/web_cookie_login_view.dart';

/// UC 网盘登录：走官方网页（`https://drive.uc.cn/`），登录后由原生侧读 Cookie，
/// 再用 `/1/clouddrive/member` 真校验一次才保存。
///
/// 为什么非要校验：UC 登录页一打开就下发 `__pus` / `PUVID` 访客 Cookie，
/// 「有 Cookie 就算登录」会让蜘蛛拿到访客态，之后所有网盘接口都返回「没有返回数据」。
class UcLoginView extends StatelessWidget {
  const UcLoginView({super.key, this.embedded = true});

  final bool embedded;

  @override
  Widget build(BuildContext context) {
    return WebCookieLoginView(
      title: 'UC网盘登录',
      homeUrl: 'https://drive.uc.cn/',
      cookieMarker: '__puus=',
      embedded: embedded,
      loginHint: '在下面用 UC 账号登录（扫码或账号密码都行）',
      check: (String cookie) async {
        final UcSessionResult result = await refreshUcSession(cookie);
        return (cookie: result.cookie, valid: result.valid);
      },
      onAuthorized: (String cookie) => UcCredential().save(cookie),
    );
  }
}
