# MAZHA · YXI-P0-E 网盘凭据生命周期审计

> 基线 `ec9591c`。本轮**只审计，不修改**凭据传递架构。

## 一、凭证归属表

| 凭据 | 产出方 | 落点 | 键 / 通道 | 读取方 |
| --- | --- | --- | --- | --- |
| 夸克 cookie + mobile ticket | 原生 `m3catvod/cookies` 通道（`QuarkQrProvider`） | Android Keystore（原生侧） | 由原生模块管理 | 原生播放器 / 插件通过原生注入 |
| 阿里 refresh_token | 官方 WebView 扫码 + 用户导入 | `flutter_secure_storage` | 见 `aliyun_web_login.dart` | `AliyunQrProvider`、网盘播放链路 |
| `CloudDriveStore` 条目 | Dart 侧写入定义 | `SharedPreferences` 键 `cloud_drive_${kind}_credential`（`lib/catvod/cloud_drive.dart:103-134`） | 明文 JSON | **零读取点** |
| 观看记录 / 收藏来源标识 | 业务层 | 各自 prefs 键 | — | 与凭据无关 |

## 二、消费者清单

- `pan_qr_wiring.dart:16-49`：三个 provider 注入（quark / aliyun / 一个占位），是 UI 唯一入口；
- `pan_qr_registry` → 本轮前**零消费者**，现在由 `showPanLoginCenter()` 消费；
- `CloudDriveStore`：全仓 0 处 `read`/`get`，只有写入定义 → 名为「凭据存储」但未参与播放；
- 插件侧：`catvod_repository.dart` 在网盘线路里只做**链接识别**（`:646`、`:926-927`、`:1389-1390`），
  没有把原生凭据传给插件。

## 三、插件凭证需求

- 网盘线路要能播放，插件需要的是 **cookie（含 ticket）或直链**，不是「已登录」标志；
- 原生侧拿不到明文 cookie 时，插件只能走自己的授权（`Spider.getActivity()` + 插件二维码）；
- 因此「原生已登录」无法自动满足插件需求，中间必须有明确的一次性换取（本轮未实现）。

## 四、登录成功 → 实际播放的链路（现状）

1. 用户在抽屉里选网盘 → 该 provider `request()` 拿二维码；
2. 轮询 `poll()` → 终态写入原生存储（夸克）或 secure storage（阿里）；
3. 播放入口命中网盘线路 → `catvod_repository` 识别链接类型；
4. 需要 cookie 时：夸克由原生模块直接注入播放器；阿里需 refresh_token 换直链；
5. `CloudDriveStore` **不在这条链路上**。

## 五、安全与兼容风险

- 风险 1（高）：`CloudDriveStore` 用 prefs 明文存整条凭据 JSON，一旦被读取即泄露；
  但当前零读取 → 属「潜在」而非「正在发生」。
- 风险 2（中）：Dart 侧无法校验原生 cookie 是否过期，只能靠播放失败后重试；
- 风险 3（中）：阿里 refresh_token 依赖用户手动导入，官方 WebView 无法交付 token（见 P0-C 抽屉里的阻断提示）；
- 风险 4（低）：多盘并存时没有隔离域，未来新增盘若复用同一键前缀会互相覆盖。

## 六、本轮结论

展示层统一未改变任何凭证归属；**未擅自修改**传递架构。下一步若要让原生登录真正服务插件，
必须先定义「原生凭据 → 插件可用凭证」的换取协议，并在原生侧提供显式导出（当前没有）。
