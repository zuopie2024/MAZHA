# P7 · 阿里云盘成熟实现移植（第 1 轮）

日期：2026-11-17
基线：`3a77981`（上一轮二维码真实复测，判定 EXPIRED）

## 一、对标源码（真读代码，不是 README）

| 项目 | 许可 | 实际读到的文件 | 结论 |
|---|---|---|---|
| OpenList（OpenListTeam/OpenList） | AGPL-3.0 | `drivers/aliyundrive/util.go` | **登录方式只有 refresh_token 导入**；`refreshToken()` 直接 `POST https://auth.alipan.com/v2/account/token`，body `{refresh_token, grant_type:"refresh_token"}`，**不带 client_id / client_secret** |
| aliyundrive-webdav（messense） | MIT | `backend/refresh_token.py`、`src/login/mod.rs` | 二维码走**它自己的中转服务**（`aliyundrive-oauth.messense.me`）；真正可离线复用的一段是「authCode/refresh_token → access_token」 |
| aliyunpan（tickstep） | Apache-2.0 | `internal/functions/panlogin/login_helper.go` | 二维码同样走**作者自建服务**（`{webHost}/auth/tickstep/aliyunpan/token/qrcode/create|result|retrieve`），并用本机 key 做 AES 解出 `secureRefreshToken`；客户端本身不含建码能力 |

三条线共同结论：

1. **没有任何一个成熟项目在客户端裸做阿里云盘二维码建码**。能扫码的两个项目都把「建码 + 轮询 + 换 token」放在自己的服务器上。
2. 二维码在官方 `passport` 侧对裸客户端首跳即 `EXPIRED`（`docs/SOURCE_P7_ALIYUN_QR_REAL_LOGIN_VERIFY.md`），补 `umidToken` 也无效（本轮加测：`newlogin/umid/get.do` → 404，`query.do` 带 `umidToken` 仍 `EXPIRED`）。
3. 因此「不申请开发者应用 + 不依赖第三方中转 + 不伪造风控参数」三条同时成立时，**唯一真实可用的授权入口是 refresh_token 会话**；这正是 OpenList / aliyundrive-webdav 的正式做法。

## 二、实际移植了什么

| 能力 | 来源 | MAZHA 实现 |
|---|---|---|
| refresh_token → access_token | OpenList `util.go` 的同一端点与同一请求体 | `lib/catvod/aliyun_auth.dart` · `AliyunAuth.loginWithRefreshToken()`（主域名 `auth.alipan.com`，失败回落 `auth.aliyundrive.com`） |
| 自动续期 | 同上（令牌接口会轮换 refresh_token） | `AliyunAuth.ensureFresh()`：距过期 <2 分钟才刷新；**必须落盘轮换后的新 refresh_token** |
| 会话持久化 | — | `lib/catvod/aliyun_token_store.dart` |
| 分享元信息 | 上轮实测 | `AliyunPan.shareByAnonymous()`（不变） |
| 分享列目录 | OpenList `getFiles()` 同接口 | `AliyunPan.listShareWithSession()`（`/adrive/v2/file/list`，带 `share_id`） |
| 转存到自有网盘 | OpenList `batch()` 的 copy 语义 | `AliyunPan.copyShareFile()` → `/adrive/v2/file/copy`，返回 `drive_id + file_id` |
| 自有文件直链 | 同上 | `AliyunPan.downloadUrlOfOwnFile()` → `/adrive/v2/file/get_download_url` |
| 起播 | — | `lib/ui/pan/aliyun_view.dart` → 现有 `PlayerView`，直接把真实 URL 交给播放器 |

代码为**按协议独立重写**（Dart），没有复制 Go/Rust 源码，故不构成许可证传染；来源与端点已在上表逐条标注。

## 三、为什么没有二维码

- `passport.aliyundrive.com/newlogin/qrcode/generate.do` 能出码，但 `query.do` 首跳即 `EXPIRED`（4 种参数组合 + 本轮 `umidToken` 变体全部失败）。
- `openapi.aliyundrive.com/oauth/qrcode/{sid}/status` 是公开的，**建码那一步需要已注册客户端凭据**（messense 的中转服务就是干这个）。
- 复刻「中转服务」等于自建一个持有客户端凭据的服务器；在没有自有 OAuth 应用之前做不到，做了也是把他的服务换个域名。

结论：二维码入口在 MAZHA 内**不伪造**，界面上明确写「导入 refresh_token」，并保留 `pan.yunNeedLogin` 的说明。

## 四、安全与边界（如实）

- 令牌**不进日志、不进报告、不进 Git**；`AliyunSession.toString()` 只输出过期时间（有单测守住）。
- 期望中的 Keystore 存储**本轮未达成**：`pubspec.yaml` 与 `android/` 都在受保护范围，当前依赖里没有 `flutter_secure_storage`，也无法在不改 `android/` 的前提下自己写 Keystore 通道。
  现状是 `ObfuscatedSecretBox`（Base64，**混淆不是加密**），UI 上直接写 `pan.yunObfuscated` 告知用户。
  要达到 Keystore 级别，只需放开 `pubspec.yaml` 一处依赖并替换 `AliyunSecretBox` 实现——这是一行依赖的事，但需要授权。
- 未改动 `android/`、`pubspec.yaml`、`spider/`。

## 五、测试

| 文件 | 例数 | 覆盖 |
|---|---|---|
| `test/aliyun_auth_test.dart` | 8 | 换 token、域名回落、令牌被拒、空输入、过期判定与自动刷新、落盘不含明文、退出清理、坏数据不崩 |
| `test/aliyun_pan_test.dart` | 5 | 链接解析、匿名元信息、Forbidden 透传、匿名列目录/直链必须要求登录 |
| `test/aliyun_pan_session_test.dart` | 8 | Bearer、401/404/403 区分、转存 file_id、直链 url+expiration、410 零请求 |
| `test/l10n_keys_test.dart` | 20 | 七语齐全、插值一致、禁照抄中文、key 全部可解析 |

合计 **41 passed**；`flutter analyze lib --no-pub` → **239 issues / 0 error**。

## 六、真机状态

- APK：`18,376,988 B`，SHA256 `3DF3789E00F53D85DC572CCAC8F42BCD3481237C4C40688679CF18C7926F8D9B`，`versionCode=2008`，`adb install -r --user 0` → `Success`（2026-11-17 10:18:30）。
- 设备侧：`Bouncer` 安全锁屏窗口存在时，adb 注入的触摸全部被吞（`input keyevent` 正常），因此「我的 → 网盘账号 → 阿里云盘」这一步需要用户解锁后手动点；随后 12 项验收要用户自己的 refresh_token 才能继续（令牌只应由用户本人粘进 MAZHA，不经执行侧）。
- 未完成项如实记为 **NOT_TESTED**，不以单测冒充真机。

## 七、下一步

1. 用户解锁 → 我的 → 网盘账号 → 阿里云盘 → 导入 refresh_token（令牌由用户本人在设备上粘贴）。
2. 用一条公开分享链接跑「解析 → 列目录 → 转存 → 取直链 → 起播 → 拖动暂停 → 重启保活 → 退出清理」。
3. 若要 Keystore 存储，需要放开 `pubspec.yaml` 一处依赖。
