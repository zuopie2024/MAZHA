# 账号与网盘对标（MarcoMovie vs MAZHA）

## 1. MarcoMovie 实现

| 能力 | 证据 |
|------|------|
| 统一网盘登录与二维码中心 | `AccountPanel.java:29` 类注释 `Unified netdisk login & QR credential center` |
| 四盘定义 | `AccountPanel.java:74-77`：`DriveSpec("quark", "我的夸父", "夸克网盘", ..., "quark", "quarkcookie")`、`"baidu"`、`"ali"`（阿里云盘 `aliyuntoken`）等 |
| 登录态存储键 | `PREF_LOGIN_PREFIX = "netdisk_obs_login_"`（:44）、`PREF_ENABLED_PREFIX = "netdisk_obs_enabled_"`（:45） |
| Cookie 文件兼容 | `:194-201`：`quark.txt`/`.quark`/`quark_cookie.txt`、`uc.txt`、`baidu.txt` 等 |
| 凭据安全 | `SecureStorage.java`：`AndroidKeyStore`（:26）、`KeyGenParameterSpec`/`KeyProperties`（:5-7）、`KeyPermanentlyInvalidatedException` 处理（:6）、错误码 `keystore_unavailable`（:30） |
| 二维码渲染 | `CastScreen.java:15`、`GlobalSearchScreen.java:11`、`PhoneConfigDialog.java:104/190` 使用 ZXing `QRCodeWriter`（**这也解释了 MAZHA 的第三方 spider 为何需要 `com.google.zxing`**） |
| 直链与分片 | `LocalProxy`（loopback + `parseContentRange` + 206）、README 声明「本机 `127.0.0.1` 6 路并发分片回环代理」 |

## 2. MAZHA 现状

| 能力 | MAZHA | 状态 |
|------|-------|------|
| 统一扫码抽屉 | `lib/ui/pan/pan_qr_login_shell.dart`、`pan_qr_login_drawer.dart`（尺寸/圆角/入场被 3 例 parity 测试锁死） | **已具备，且优于对标项**（原生绘制，无 WebView 可见） |
| 夸克扫码 | 原生二维码 + 轮询（真机 CONFIRMED） | **已具备** |
| 阿里云 | `lib/catvod/aliyun_pan.dart`（分享解析、会话层）、`aliyun_oauth.dart`（备用）、`aliyun_token_store.dart`（Keystore 单键） | **部分**（网页扫码只产 Cookie，refresh_token 交付 BLOCKED） |
| 凭据存储 | `lib/catvod/secure_store.dart`（`KeystoreSecureStore`，`isHardwareBacked` 真机可见） | **已具备** |
| 分片/直链代理 | 无本地回环代理 | **缺失** |
| 授权失败恢复 | `aliyun_errors.dart`（6 类错误 + 文案） | **部分** |

## 3. 结论

- **值得引入（P1）**：本机 loopback + Range 分片代理（解决网盘 302/Referer/过期与播放器 seek）；思路借鉴，代码自研。
- **值得引入（P2）**：网盘凭据「文件兼容层」（识别旧 cookie/token 文件）用于从其它客户端迁移登录态。
- **不值得引入**：MarcoMovie 的账号 UI 与四盘登录面板（MAZHA 已有更统一的原生抽屉）。
- **风险**：MarcoMovie 把登录凭据同时放 Keystore 与明文 cookie 文件两条路径，MAZHA **不应**模仿明文文件路径。
