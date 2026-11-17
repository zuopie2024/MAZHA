# P7 第七批：阿里云盘 OAuth 应用链路（P1–P6）

- 基线：`ef59f84`（代码）/ `23b2a15`（文档+证据）/ versionCode 2019 / 工作区 clean
- 本轮不改：扫码 Drawer、原生二维码绘制、WebView 隐藏、夸克扫码逻辑
- 本轮新增：**本人注册的开放平台 OAuth 应用链路**（授权页 → 授权码 → 令牌交换 → Keystore → 分享 → 转存 → 直链 → 播放器）

---

## 一、P1 官方扫码后的授权结果核实

### 1.1 结论（observed）

| 凭据形态 | 是否拿到 | 证据 |
| --- | --- | --- |
| WebView Cookie（`XSRF-TOKEN`、`_tb_token_`、`cookie2`、`t`、`tfstk`、`cna`…） | 有，但**未登录也会下发** | 真机日志 `ALIYUNQR page=passport.aliyundrive.com cookies=XSRF-TOKEN,_samesite_flag_,_tb_token_,_uab_collina,arms_uid,cna,cookie2,isg,t,tfstk` |
| 官方网页登录态（`LOGIN-TOKEN` / `__cn_logon__` / `csg`） | 未观察到 | 同一日志里三个名字都不存在，`looksAuthorized == false` |
| `access_token` | 未拿到 | 网页登录只写 Cookie，不回调任何令牌 |
| `refresh_token` | 未拿到 | 同上；`POST https://auth.alipan.com/v2/account/token` 需要已有 refresh_token |
| OAuth 授权码 | 未拿到 | 需要 `client_id` 的授权页回跳 |
| 可用于网盘 API 的会话 | **没有** | 协议层要 `Authorization: Bearer <access_token>`，Cookie 无效 |

### 1.2 MAZHA 为什么拿不到可持久化 API 会话

1. 官方网页扫码（`passport.aliyundrive.com/mini_login.htm`）在**网页域**完成登录，只种 Cookie；Cookie 的域是 `passport.aliyundrive.com / alipan.com`，不是 `api.alipan.com` 的 Bearer 凭据。
2. 网页登录流程**不调用** `oauth/access_token`，因此不会产生 `refresh_token`。
3. 要把网页登录态换成 API 会话，只能走官方 OAuth 应用（`client_id` + 授权码）或消费端 refresh_token 导入，这两条都需要**应用方**的授权信息。
4. 裸客户端直接建码（`newlogin/qrcode/generate.do`）实测首次轮询即 `EXPIRED`，因为缺 Baxia 风控参数（`baxiaParamsType:["uab","umid","et","pip"]`），见 `docs/SOURCE_P7_ALIYUN_QR_REAL_LOGIN_VERIFY.md`；伪造这些参数被任务书禁止。

### 1.3 本轮新增的真实请求证据（脱敏，无任何真实凭据）

`docs/evidence/source_p7_aliyun_oauth/p1_token_probe.json`：

```
POST https://openapi.alipan.com/oauth/access_token
Content-Type: application/json
{"grant_type":"authorization_code","client_id":"mazha-probe-nonexistent","client_secret":"probe-secret","code":"probe-code","redirect_uri":"https://example.invalid/cb"}

HTTP 400
{"code":"AppNotExists","message":"app not exists","requestId":"0a00a0fb17948941720238698e1f24"}
```

→ 令牌端点**在线**，且**明确要求已注册的应用**；不带合法 `client_id/secret` 一律拒绝。

`docs/evidence/source_p7_aliyun_oauth/p1_authorize_probe.html`：`GET https://open.aliyundrive.com/oauth/users/authorize?...` → **405**（路由存在，方法/参数不满足）。

---

## 二、P2 合法凭据交付（代码已落地，凭据需你本人申请）

新增 `lib/catvod/aliyun_oauth.dart`：

| 能力 | 实现 |
| --- | --- |
| 授权页地址 | `AliyunOAuthApp.authorizeUrl({state})` → `https://open.aliyundrive.com/oauth/users/authorize?client_id=…&redirect_uri=…&scope=…` |
| 回跳解析 | `AliyunOAuthApp.codeOf(callbackUrl)`，无 `code` 返回 null |
| 换会话 | `AliyunOAuth.exchangeCode({app, code})` → `POST https://openapi.alipan.com/oauth/access_token`，JSON `{grant_type:'authorization_code', client_id, client_secret, code, redirect_uri}` |
| 续期 | `AliyunOAuth.refresh({app, refreshToken})` → `{grant_type:'refresh_token', client_id, client_secret, refresh_token}` |
| 错误分类 | `AliyunOAuthException.needsReauthorize`（`invalid_grant` / `InvalidParameter.RefreshToken` / `invalid_client`） |

**没有内置任何他人的 `client_id` / `client_secret`**：`AList` 的 `76917ccccd4441c39457a04f6084fb2f`（`redirect_uri=https://alist.nn.ci/tool/aliyundrive/callback`）属第三方应用，挪用即越权，本轮未使用。

UI：`lib/ui/pan/aliyun_view.dart` 的 `_oauthSetup()` 对话框（`pan.oauth*` 11 个 key × 七语），字段 `client_id` / `client_secret`（遮挡） / `redirect_uri` / 授权码或回跳链接，附「复制授权页地址」；确认后换会话、把应用登记与 `kind=oauth` 一起写进 Keystore；服务端没下发 `refresh_token` 时明确提示 `pan.oauthNoRefresh` 而不是假装成功。

### 需要你本人做的一步（无法由代码代办）

1. 用**你自己的阿里云盘账号**登录 <https://www.alipan.com/developer>，创建应用，记下 `client_id`、`client_secret`；
2. 在应用里把回调地址设成你在 MAZHA 里准备填的同一个 `redirect_uri`（必须逐字符一致）；
3. 在 MAZHA「阿里云盘 → OAuth 应用（需本人注册）」里填这三项，点「复制授权页地址」，在系统浏览器打开并确认授权，把回跳链接粘贴回来，点「换取会话」。

开发者注册、审核、账号实名这些步骤只能由你本人完成，代码侧不代做、不绕过。

---

## 三、P3 Keystore 安全存储

`lib/catvod/aliyun_token_store.dart` 新增：

| 键 | 内容 |
| --- | --- |
| `aliyun.session.v1` | `{refresh_token, expires_at}`（**不含 access_token**） |
| `aliyun.session.kind.v1` | `consumer` / `oauth` |
| `aliyun.oauth.v1` | `{client_id, client_secret, redirect_uri, scope}` |
| `aliyun.nick.v1` | 昵称 |

- `saveSession(..., kind: ...)` 一次写会话 + 链路标记；刷新轮换 `refresh_token` 时整键原子替换。
- `clear()` 删会话 / 链路 / 昵称 / 应用密钥；`clear(keepOAuthApp: true)` 只留应用登记。
- 读失败不抛异常：`loadSession()` 降级为未登录并置 `lastFailureWasSecureStore`；`loadOAuthApp()` 遇坏 JSON 返回 null。
- `loadKind()` 读不到时按 `consumer` 处理（历史数据都是消费端）。

---

## 四、P4 真实网盘操作闭环

`lib/catvod/aliyun_pan.dart` 新增开放平台端点（第二 Dio，`https://openapi.alipan.com`）：

| 步骤 | 方法 | 端点 |
| --- | --- | --- |
| 分享目录 | `listShareOpen` | `POST /adrive/v1.0/openFile/list`（`share_id` + `parent_file_id`） |
| 转存本人网盘 | `copyShareOpen` | `POST /adrive/v1.0/openFile/copy`（`to_drive_id` 必填） |
| 本人文件直链 | `downloadUrlOpen` | `POST /adrive/v1.0/openFile/getDownloadUrl`（`drive_id` + `file_id` + `expire_sec`） |
| 本人资源库 | `defaultDriveIdOpen` | `POST /adrive/v1.0/user/getDriveInfo`（优先 `resource_drive_id`） |

`_decodeOrThrow` 把服务端 `code` 原样透出（`ForbiddenFile` / `NotFound` / `TooManyRequests` …），空 `url` / 缺 `file_id` 一律抛错，**不伪造地址**。

`lib/ui/pan/aliyun_view.dart` 按 `_kind` 分流：`oauth` 走上面四个开放平台方法，`consumer` 仍走 `api.alipan.com/adrive/v2/*`（保留原有能力，未删）。

> 本轮**没有**真实账号凭据，因此 P4 的真实网络验收标 **BLOCKED**（阻断点＝需要你本人注册的应用 `client_id`/`client_secret`）。已用 `_Fake implements HttpClientAdapter` 对四个端点的路径 / Bearer 头 / 请求体 / 错误映射做离线断言。

---

## 五、P5 播放器闭环

`_playFile()` 拿到真实 `url` 后交给现有 `PlayerView`（`siteKey: 'aliyun'`，`episodeUrl: target.url`，`vodName: _shareName`）；`_fresh()` 在过期前 2 分钟内按 `_kind` 自动刷新并回存。

真实起播 / 暂停 / 拖动 / 过期重取 **BLOCKED**（同一原因：没有真实授权会话）。播放器本身未改动。

---

## 六、P6 退出与安全验证

| 项 | 结果 |
| --- | --- |
| `clear()` 删除会话 / 链路 / 昵称 / 应用密钥 | PASS（单测 `logout clears session, kind and the app secret by default`） |
| `clear(keepOAuthApp: true)` 只留应用 | PASS |
| UI 退出后显示未登录 | PASS（真机当前即「未登录」，无会话可复用） |
| 日志 / 异常不含令牌 | PASS（`aliyun_oauth_test.dart` 断言异常文本不含 `client_secret`；`saveSession` 断言磁盘无 `access_token`） |

---

## 七、自动化与构建

| 项 | 结果 |
| --- | --- |
| `flutter test aliyun_oauth_test` | **15 passed** |
| `flutter test aliyun_oauth_store_test` | **7 passed** |
| `aliyun_auth + aliyun_pan + aliyun_pan_session + aliyun_oauth + aliyun_oauth_store + l10n_keys + pan_qr_shell` | **75 passed** |
| `flutter analyze lib --no-pub` | **238 issues / 0 error** |
| APK（arm64 release） | `18,431,088 B`，SHA256 `735C06D8074AA92B615B6A9749A1BFC2D6CD8AE5AEA602E3FE5F83AD2315E810`，`versionName=0.1.0`，`versionCode=2021`，装机 `2026-11-17 13:41:18` |
| 真机 | OAuth 对话框正常渲染（`docs/evidence/source_p7_aliyun_oauth/p7_oauth_dialog_2021.png`）：标题、说明、四个字段、复制授权页地址、返回 / 换取会话 |

---

## 八、未完成与真实阻断

| 项 | 状态 | 阻断点 |
| --- | --- | --- |
| 真实授权码交换 | BLOCKED | 需你本人在阿里云盘开放平台注册应用并给出 `client_id`/`client_secret`/`redirect_uri`；本轮实测 `AppNotExists` |
| 真实分享文件列表 | BLOCKED | 同上（`openFile/list` 需 OAuth access_token） |
| 真实转存 / 直链 | BLOCKED | 同上 |
| 真实起播 | BLOCKED | 同上 |
| 网页 Cookie → API 会话 | NOT_SUPPORTED | 官方不提供该交换，任务书亦禁止伪造；不做 |
| 扫码 Drawer / 原生二维码 / 隐藏 WebView | 未改动 | 上一批 `ef59f84` 已交付 |

**没有**用模拟响应冒充任何一项真实调用：所有真实链路在拿到你本人应用凭据之前都停在 BLOCKED，并保留可复现的探针证据。

---

## 九、第二轮补充（2026-11-17 14:05）

### 9.1 错误分类（P4 第 6 条）

新增 `lib/catvod/aliyun_errors.dart`：把服务端 `code` 归到五类，UI 不再一律说「登录失败」或「接口返回 X」。

| 分类 | 命中的 code | 文案 key |
| --- | --- | --- |
| 会话失效 | `AccessTokenInvalid` / `AccessTokenExpired` / `UserDeviceOffline` / `InvalidParameter.RefreshToken` / `invalid_grant` / `invalid_client` | `pan.errSession` |
| 分享失效 | `ShareLinkExpired` / `ShareExpired` / `ShareLink.Cancelled` / `ShareLink.Forbidden` | `pan.errShareExpired` |
| 无权限 | `ForbiddenFile` / `Forbidden` / `NoPermission` / `AccessDenied` | `pan.errNoPermission` |
| 文件不存在 | `NotFound` / `FileNotFound` / `InvalidResource.FileId` / `ItemNotFound` | `pan.errFileMissing` |
| 空间不足 | `SpaceExceeded` / `QuotaExhausted` / `SpaceNotEnough` / `InsufficientStorage` | `pan.errNoSpace` |
| 限流 | `TooManyRequests` / `Throttling` / `RequestLimitExceeded` | `pan.errBusy` |

同时修正一处语义错误：`AliyunPanException.needsLogin` 原来把 `TooManyRequests` 也算「需要重新授权」，会误导用户去重新登录；现改为只有三个 token 类 code 算会话问题，429 归 busy 重试。

新增 `test/aliyun_errors_test.dart` **9 例**（分类命中、未知 code 不误判、空串、非阿里云异常、429 不再算 needsLogin）。

### 9.2 Keystore 真机证据（P3 部分）

- 真机页面显示 `refresh_token 已加密保存在系统安全存储（Keystore）中`，这行只在 `KeystoreSecureStore.isHardwareBacked == true` 时出现，说明插件在本机可用、读写通道建立（`docs/evidence/source_p7_aliyun_oauth/p7_oauth_view_2022.png`）。
- `logcat` 过滤 `secure_storage` / `MissingPluginException` / `FlutterSecureStorage` → **无输出**。
- 写入 / 轮换 / 重启读回 / 退出清除的**真机**证据仍要等真实会话：没有会话时 `_import()` 不会落盘（换令牌失败即返回），`退出登录` 按钮也不出现。这四项当前状态 = **NOT_TESTED（需真实凭据）**，不是 PASS。

### 9.3 本轮增量数据

| 项 | 结果 |
| --- | --- |
| `test/aliyun_errors_test.dart` | **9 passed** |
| 八个相关套件合计 | **84 passed** |
| `flutter analyze lib --no-pub` | **238 issues / 0 error** |
| APK（arm64 release） | `18,433,464 B`，SHA256 `159401E981F7CB8090BE0A8AF2E8B6102A0D3123693763D56FFF8FB9F815A1DA`，`versionCode=2022`，装机 `2026-11-17 14:05:47` |
