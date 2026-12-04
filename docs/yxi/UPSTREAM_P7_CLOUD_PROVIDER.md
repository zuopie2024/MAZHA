# P7 · P0：网盘供应商识别与二维码登录（对照映匣）

- MAZHA 基线：`332a9cd`
- 映匣参考：`jo32/tvbox-silicon` @ `e5460d3d0d23cdbb0d24a81905221337dd75e2ab`
- 提交：`7f63224`（本模块）

## 1. 上游协议事实（不是猜的）

`Runtime/JavaHost/src/main/java/tvbox/runtime/LoginPrompt.java`（213 行）是宿主侧唯一的网盘登录判定点，它不实现登录，只做三件事：**看请求认出哪家盘**、**从响应里取二维码**、**从响应里取账号**。

| 上游函数 | 判定内容 | 我们对应的规则 |
|---|---|---|
| `confirmingDrive(host, path)` | `uop.quark.cn` + `/cas/ajax/getServiceTicketByQrcodeToken` → quark；`api.open.uc.cn` → uc；`passport.baidu.com` + `/v3/login/main/qrbdusslogin` → baidu；`passport.aliyundrive.com` + `/qrcode/query.do` → aliyun | `CloudRequestRule(role: confirm)` |
| `creates(drive, path)` | quark/uc `/cas/ajax/getTokenForQrcodeLogin`；baidu `/v2/api/getqrcode`；aliyun `/qrcode/generate.do` | `CloudRequestRule(role: create)` |
| `confirms(drive, path, response)` | quark/uc `status == 2000000` 且 `data.members.service_ticket` 非空；baidu `Set-Cookie` 含 `BDUSS=`；aliyun 响应体含 `CONFIRMED` | 写进注释，供后续轮询实现用 |
| `capture()` | quark/uc 由 `data.members.token` 拼扫码页（**文本二维码**）；baidu 取 JSONP `imgurl`（**图片 URL**）；aliyun 取 `content.data.codeContent`（**文本二维码**） | `CloudQrPayload.{text,imageUrl,binary}` |
| `settleMillis()` | baidu/quark/uc 每 1.5 s，其余 4 s | `CloudProviderSpec.pollSpeedNote` |
| `signedIn()` | 落 `{drive,time,signedIn,quarkCookie,quarkServiceTicket,ucCookie,baiduCookie,token}` | `credentialShape` |

115 / 天翼 / 123 的二维码协议来自 `Sources/TVCore/CloudDriveQRLogin.swift` 的 `Drive` 分支：

- 115：`https://qrcodeapi.115.com/api/1.0/web/1.0/token/` → `.../get/status/` → `https://passportapi.115.com/app/1.0/{app}/1.0/login/qrcode/`
- 天翼：`/family/manage/getQrCodeUUID.action` → `/family/manage/qrcodeLoginResult.action`
- 123：`https://login.123pan.com/api`

## 2. MAZHA 侧的结构性限制（必须先说清）

`lib/catvod/js/js_host_libs.dart:13-15` 的注释写明：蜘蛛的 `req/http` 需要**同步回调**宿主，而 `flutter_js` 的 `sendMessage` 是单向的 fire-and-forget，所以网络请求留在 Dart 侧由 `JsSpiderEngine` 做「请求-回放」。

后果：**MAZHA 的插件不会像映匣（OkHttp）那样自己把登录跑完**，也就无法照搬「从插件响应里抓二维码」。所以本轮做的是两件不冲突的事：

1. 把「哪家盘 / 哪种二维码 / 怎么轮询 / 怎么判定成功」变成 MAZHA 自己的 `CloudProviderSpec` 契约（原生登录用）；
2. 对插件自家登录（玩偶/Wex 配置中心）如实标注 `pluginConfigCenter` + `pluginOwned`，不假装能用原生二维码代替。

## 3. 新契约：`lib/catvod/cloud_provider.dart`（新增，505 行）

```
enum CloudLoginMechanism { qr, pluginConfigCenter, webSession, unknown }
enum CloudQrPayload     { text, imageUrl, binary, pluginOwned, none }
enum CloudRequestRole   { create, confirm, other }

class CloudRequestRule  { host, pathPrefix, pathSuffix, role, note; bool matches(Uri) }
class CloudProviderSpec { id, label, login, qrPayload, schemes, shareHosts,
                          brandWords, requestRules, startPath, pollPath,
                          accountCheckPath, credentialShape, pollSpeedNote, cancelNote;
                          ruleFor(Uri), roleOf(Uri), knowsRequest(Uri) }
```

`kCloudProviders` 共 8 家：`quark`、`uc`、`baidu`、`aliyun`、`pan115`、`tianyi`、`pan123`、`wex`。其中 `wex` 的 `brandWords` 为空 —— **玩偶/Wex/嘟嘟是插件家族，不是网盘品牌**。

## 4. 识别优先级（对齐用户 §2.2）

`detectPanProvider({id, lineName, shareUrl, request})`：

1. `request`（实际 HTTP 请求的 host + path）→ `PanEvidence.request`
2. `id` 的 scheme → `PanEvidence.scheme`；`dudu/dd/yx/wex/wanou` 是**家族 scheme**，返回 `unknown` + `familyScheme` + `needsPluginLogin = true`
3. `shareUrl` 的 host → `PanEvidence.shareUrl`
4. **唯一的**品牌词 → `PanEvidence.label`；一句话里出现两家（`夸克/百度`）返回 `unknown`

改动后的行为对照：

| 输入 | 改前 | 改后 | 依据 |
|---|---|---|---|
| `dudu://share123` | baidu | unknown + `familyScheme=dudu` + `needsPluginLogin` | 嘟嘟是玩偶家族 |
| `yx://share123` | uc | unknown + `familyScheme=yx` | 优汐是家族，不是 UC |
| 线路名「优汐 1」 | uc | unknown | 不是品牌词 |
| 线路名「夸克 1」 | quark | quark（弱证据） | 品牌词仍有效 |
| 线路名「夸克/百度」 | quark | unknown（`labelProviders.length == 2`） | 不许猜 |
| `uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken` | 认不出 | quark（`evidence=request`） | 上游 `confirmingDrive()` |
| `115://`、`https://115.com/s/…`、`tianyi://`、`123://`、`https://www.123pan.com/s/…` | unknown | pan115 / tianyi / pan123 | 上游 `CloudDriveQRLogin.Drive` |

## 5. 同步修的两处

- `lib/ui/pan/pan_login_center.dart` 的 `panLoginProviderId`：`pan115/tianyi/pan123/wex → null`。**契约登记了但登录体还没接**，不能先摆一个假二维码顶上去。
- `lib/catvod/pan_provider.dart` 的 `PanProvider` 扩到 9 个枚举值，`panProviderLabel` 统一走注册表（`quarkTv → 夸克网盘`、`unknown → 未知网盘`）。

## 6. 测试

| 套件 | 结果 |
|---|---|
| `test/pan_provider_test.dart` | **32 passed**（新增：家族 scheme、请求级识别、两家品牌词冲突、115/天翼/123） |
| `test/cloud_pan_line_login_test.dart` + `test/pan_login_center_test.dart` + `test/cloud_line_chips_test.dart` + `test/p6_tmdb_worker_line_test.dart` | **28 passed** |
| `flutter analyze lib --no-pub` | 0 error |

## 7. 状态

| 项 | 状态 | 说明 |
|---|---|---|
| 8 家供应商契约与请求级识别 | **PASS** | 有单测；规则逐条对齐上游函数 |
| 家族 scheme 不再冒充网盘品牌 | **PASS** | 嘟嘟/优汐不再是百度/UC |
| Drawer 按 provider 驱动、支持三类二维码 | **NOT TESTED** | 本轮只做了契约与识别，Drawer 侧仍走 `showPanLoginForProvider` 的既有实现 |
| 嘟嘟 / 玩偶线路真机取证 | **NOT TESTED** | 需要一条真实嘟嘟线路；且插件式登录在 MAZHA 是请求-回放架构，不能照搬上游「插件自跑登录」 |
| 115 / 天翼 / 123 原生登录 | **BLOCKED** | 契约已登记，登录体与轮询未实现，`panLoginProviderId` 明确返回 null（不摆假二维码） |
