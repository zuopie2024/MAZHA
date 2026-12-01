# P9 第二片：UC 网盘接入统一 QR Drawer（访客态识别 + 通用网页登录容器）

## 1. 动机

`pan_login_center.dart` 里 UC 原本被归到 `PanQrEngine.native` → 复用夸克登录体，
但 UC 的真实授权协议与夸克不同（域名、`/member` 接口、Cookie 名都不同），
复用等于「拿夸克的码去登 UC」，实际登不上。这一片把 UC 变成独立的网页登录体，
并抽出一个两家共用的容器，避免百度/UC 两份一样的坑再踩一遍。

## 2. 上游依据（GPL-3.0，与 MAZHA 同协议）

`C:\pt\up\MisaTV\lib\services\drive\uc_session_io.dart`：

- 端点：`https://pc-api.uc.cn/1/clouddrive/member?entry=ft&fr=pc&pr=UCBrowser&fetch_subscribe=true&_ch=home`
- 判定：`HTTP 200 + code == 0` → 登录态；`401` 或 `code == 31001` → **明确访客**；其它形态再打 `https://fast.uc.cn/api/info?fr=pc&pr=UCBrowser` 用昵称复核。
- 上游注释原文：「UC 登录页一打开就会下发 `__pus` / `PUVID` 等访客 Cookie；只看『有 Cookie』会把访客态当成登录成功，蜘蛛随后所有网盘接口都返回『没有返回数据』。」

## 3. 落地

| 文件 | 内容 |
| --- | --- |
| `lib/catvod/uc_session.dart`（新） | `UcSessionResult`、`evaluateUcProbe`、`refreshUcSession`（可注入 probe）、`UcCredential`（Key：`uc.cookie.v1`，只认 `__puus=`） |
| `lib/ui/pan/web_cookie_login_view.dart`（新） | 通用「网页登录 + Cookie 校验」容器：`title / homeUrl / cookieMarker / check / onAuthorized`；三条硬规矩写进注释 |
| `lib/ui/pan/uc_login_view.dart`（新） | `UcLoginView`：`https://drive.uc.cn/` + `__puus=` 判定 + `refreshUcSession` 校验后才保存 |
| `lib/data/pan_qr_provider.dart` | `UcQrProvider extends BaiduQrProvider`（同形态、不同 id/label/入口），默认注册表 4 家 |
| `lib/data/pan_qr_wiring.dart` | `ucQrProviderProvider`：桥接 `UcCredential` + `validate = refreshUcSession(...).valid` |
| `lib/ui/pan/pan_login_center.dart` | `PanLoginKind.uc`；`native` 分支不再把 `uc` 当夸克 |
| `lib/l10n/pan_strings.dart` | `pan.uc` 七语言 |

## 4. 通用容器里固化的三条经验（都来自上一片的真机事故）

1. 嵌入抽屉**不能**用 `Scaffold + Expanded` —— 松高约束下 `Expanded` 分到 0，网页与页脚一起消失。
2. 网页区**不能**写死高度 —— 抽屉可用高度约 430dp，写死会把页脚按钮顶出去。
   正确做法：整体 `clamp(220, 430)` 定高 + 网页区 `Expanded` 吃剩余。
3. **先校验再保存** —— 网页一打开就有访客 Cookie，直接存等于假登录。

## 5. 测试

- 新增 `test/p9_uc_pan_test.dart` **17 passed**：`evaluateUcProbe` 6（含 401 / 31001 / 5xx 不当登出 / 昵称复核 / `changed` 语义）、`refreshUcSession` 4（空 Cookie 不发请求、正常不打二次、异常才复核、探测抛错保留原 Cookie）、`isSessionCookie` 1、`UcQrProvider` 6（声明、request、poll、hasCredential 三态、cancel、signOut）。
- 既有测试同步更新：`test/pan_login_center_test.dart` 里「`uc` + native → 夸克登录体」改为 `PanLoginKind.none`，新增「`uc` + webView → `PanLoginKind.uc`」，默认注册表断言 4 家；`test/qr_wiring_test.dart` 集合改 4 家。
- 全量 `flutter test --no-pub`：**1261 passed / 18 failed**（18 条与基线同集，未新增）。
- `flutter analyze lib --no-pub`：**0 error**。

## 6. 产物

APK **2214**：`39,328,498 B` / `SHA-256 EC07ADF398ABF56A5D8DD6EBC2BE3F37826DF6B602F2D2031C8151102DA0FE0C`，`adb install -r` Success。

真机（SM-W9025 内屏 1856×2160 / 420dpi）：
我的 → 网盘账号 → 夸克卡片「扫码登录」→ 抽屉出现 **4 个 chip**（夸克 `(1089,804)` / 阿里 `(1392,804)` / 百度 `(1089,951)` / UC `(1383,951)`）→ 点 UC：标题 `UC网盘登录`、WebView 渲染 UC 网盘官方页、页脚「还没有登录态，请先登录 / 检测登录状态」。

证据：`p9_2_pan_drawer_four_providers_2214.png`、`p9_3_uc_login_in_drawer_2214.png`。

## 7. 如实标注

- **PASS**：UC 独立登录协议进统一抽屉、访客态不被当登录、真校验后保存、注册表与测试同步、真机入口与容器渲染正常。
- **PARTIAL**：没有可用 UC 账号，「扫码登录成功 → 保存 → 重启仍在线 → 网盘线路出选集」端到端未走通。
- **NOT TESTED**：UC 登录后取流；优汐/嘟嘟仍是「第三方内置组件才能扫码」，未接入。
- 下一步：把「登录之后网盘线路能出选集并播放」做成可验证闭环（需要一台真能登录的网盘账号，或改用公开分享链接走 `MediaPlan` 的网盘直链分支）。
