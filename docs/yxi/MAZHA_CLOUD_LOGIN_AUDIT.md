# MAZHA 网盘登录审计（YXI 第一阶段）

审计时间：2026-11-27
范围：`lib/**` 全部网盘登录相关代码（只读，未改动任何文件）
方法：`Select-String` 全仓检索 + 逐文件读实现，所有结论带 `文件:行`

## 一、结论先行

1. MAZHA 只有 **2 个网盘** 真正实现了登录：**夸克**（原生 TV 协议 + 网页协议两条）与 **阿里云盘**（webAssistedQr + WebView）。
2. 百度、UC、115、天翼、123pan、光雅 **没有任何登录实现**，只有「链接识别/文案」层的枚举值与正则。
3. 已存在**统一扫码抽象** `PanQrProvider` / `PanQrRegistry`，但 **注册表没有任何消费者**——抽象建成、未接线，UI 仍各走各的。
4. 夸克存在**三套呈现**（原生 sheet、嵌进网盘页、旧扫码页）+ 一套网页登录页；阿里走扫码抽屉。这就是「重复弹窗 / 重复页面 / 独立二维码 UI」的具体来源。
5. `CloudDriveStore`（`cloud_drive_<kind>_credential`）**只有定义、零读取点**：即「登录后凭证是否真正传递给插件」当前答案是 **没有通过这条通路传递**。

## 二、抽象层现状（真实代码）

| 位置 | 事实 |
|---|---|
| `lib/data/pan_qr_provider.dart:20` | `enum PanQrCapability`（能力声明：原生扫码 / WebView 等） |
| `:36` | `enum PanQrEngine { native, webView, none }` |
| `:38` | `enum PanQrState { pending, scanned, authorized, expired, cancelled, failed }` |
| `:41` | `class PanQrChallenge`（一次扫码会话） |
| `:65` | `class PanQrUpdate`（一次轮询结果） |
| `:87-108` | `abstract class PanQrProvider`：`request()` / `poll(challenge)` / `cancel()` / `hasCredential()` / `signOut()` + `id`/`capability`/`engine` |
| `:110-133` | `abstract class QuarkQrBackend` + `QuarkPanQrBackend`（`newSession/poll/exchangeTicket`） |
| `:135-223` | `class QuarkQrProvider implements PanQrProvider` |
| `:225-296` | `class AliyunQrProvider implements PanQrProvider` |
| `:298-321` | `class PanQrRegistry`（默认只注册 `QuarkQrProvider()` + `AliyunQrProvider()`，`:302`） |
| `lib/data/pan_qr_wiring.dart:16-24` | `quarkQrProviderProvider` → `QuarkQrProvider(backend: NativeQuarkQrBackend(), readCredential: backend.hasNativeSession)` |
| `:26-42` | `aliyunQrProviderProvider` → `AliyunQrProvider(saveCredential: AliyunTokenStore.saveSession, readCredential: loadSession().refreshToken, clearCredential: store.clear)` |
| `:44-49` | `panQrRegistryProvider` 注册两项 |

**关键缺陷**：全仓检索 `panQrRegistryProvider` 只命中 `pan_qr_provider.dart` 与 `pan_qr_wiring.dart` 自身，**没有任何 UI 或业务读取它**（`Select-String panQrRegistryProvider` 仅 2 处定义）。抽象层是「死代码级」的存在。

## 三、逐盘审计

### 3.1 夸克（quark）——已实现（两套协议、三套呈现）

| 审计项 | 事实与位置 |
|---|---|
| 登录触发位置 | ①「我的」页：`lib/ui/mine/mine_view.dart:194`、`:218` → `showQuarkTvLogin(context)`；②网盘账号页：`lib/ui/pan/pan_accounts_view.dart:50`、`:60`；③旧扫码页内跳转：`lib/ui/pan/pan_login_view.dart:377` |
| 当前 UI 容器 | ①原生 sheet：`quark_tv_login_view.dart:406-415`（`QuarkTvSurface.sheet`）；②嵌入网盘页：`quark_drive_view.dart:50`（`QuarkTvLoginView(embedded: true)`）；③旧全屏扫码页：`pan_login_view.dart:19-24`（`title` 默认「网盘源需使用夸克 APP 扫码登录」） |
| 二维码生成方式 | 原生通道 `m3catvod/quark` 的 `startAuth`（`pan_qr_wiring.dart:8-14` 注释 + `NativeQuarkQrBackend`）；旧路径用 `QuarkPan.newSession()`（`pan_login_view.dart:125`，走 `getTokenForQrcodeLogin` 等价协议 + `qr/qr.dart` 本地画码） |
| 轮询与授权完成 | 原生：`poll` / `exchange`；旧路径：`QuarkPan.poll(token)`（`pan_login_view.dart:179`）→ `QuarkScanState.confirmed` 后 `QuarkCredential.save(cookie)`（`:198`） |
| Cookie / Token / Session 存储 | 原生：Android Keystore（`pan_qr_wiring.dart:19-21` 明确「原生把 token 存在 Android 侧（Keystore），Dart 侧拿不到明文 cookie」）；旧路径：`QuarkCredential`（`lib/catvod/quark_pan.dart`，cookie jar + `__puus`/`__pus`/`x-pan-token`，见 `quark_pan.dart:51-65`、`:90-94`）；扫码会话缓存键 `quark_scan_session`（`pan_login_view.dart:60`） |
| 插件是否有独立授权协议 | 是。夸克站源 `quark://` 与自有盘 `quarkown://` 是两条不同语义（`lib/catvod/pan_provider.dart:20-24`），播放时 `quarkown://` 走 `resolver: 'QUARK'`（`lib/ui/detail/pan_play.dart:58-60`、`:93-99`），分享播放走 `quarkTvApi.saveSharePlay`（`pan_play.dart:29`） |
| 凭证是否真正传递给插件 | **部分**：播放链路由 `quarkTvApi` 直接持有会话（原生侧）完成，不是把 cookie 写进站源 `ext`；`CloudDriveStore` 通路为空（见 §四） |
| 是否重复弹窗 / 重复页面 / 独立二维码 UI | **是，三处并存**：原生 sheet、网盘页内嵌、旧扫码页（`PanLoginView` 自己 `newSession` + 自绘二维码）。另有网页登录页 `PanWebLoginView`（`pan_play.dart:36-38`） |

### 3.2 阿里云盘（aliyun）——已实现（WebView 辅助扫码）

| 审计项 | 事实与位置 |
|---|---|
| 登录触发位置 | `lib/ui/pan/aliyun_qr_login_view.dart:20` → `showPanQrLoginDrawer(...)`（走统一抽屉） |
| 当前 UI 容器 | 统一扫码抽屉 `lib/ui/pan/pan_qr_login_drawer.dart:12`（`showPanQrLoginDrawer`）+ `PanQrDrawerSheet:58` / `PanQrDrawerCard:117` / `PanQrDrawerHeader:197` |
| 二维码生成方式 | `AliyunQrProvider`（`pan_qr_provider.dart:225-296`）声明 `webAssistedQr` + `webView`：授权发生在**官方网页**里，Provider 只做能力声明与本地凭据判定（`pan_qr_wiring.dart:11-14` 注释原文） |
| 轮询与授权完成 | 由官方页面事件驱动，Provider **不虚构远程轮询**（同上注释） |
| 凭据存储 | `AliyunTokenStore`：`saveSession(AliyunSession(accessToken:'', refreshToken: rt))`（`pan_qr_wiring.dart:29-34`），`readCredential` 取 `refreshToken`（`:35-40`） |
| 独立授权协议 | 是（OAuth refresh token，与夸克 ticket→cookie 完全不同） |
| 凭证是否真正传递给插件 | **未知/间接**：与夸克同属「不写 `cloud_drive_aliyun_credential`」；插件侧是否使用 refreshToken 需在播放/解析路径另查（本轮未见直接读取点） |
| 重复 UI | 抽屉 + 另有 `lib/ui/pan/aliyun_view.dart` 网盘页；未见第二套二维码 UI |

### 3.3 百度 / UC / 115 / 天翼 / 123pan / 光雅——未实现

| 盘 | 代码里真实存在的东西 | 结论 |
|---|---|---|
| 百度 | `pan_provider.dart:26-27`（枚举 `baidu`，注释「玩偶线路名里的『嘟嘟』」）、`pan_provider.dart:5`、`catvod_repository.dart:646`、`:926`、`:946`（识别/文案）、`cloud_drive.dart:4` | **只有识别，没有登录** |
| UC | `pan_provider.dart:29-30`（枚举 `uc`，注释「『优汐』，`yx://` / `uc://`」）、`catvod_repository.dart:927`、`:946`、`:1388` | 同上 |
| 115 | `catvod_repository.dart:1389-1390`（仅字符串匹配） | 同上 |
| 天翼 | 全仓 0 命中（`tianyi` 检索为空） | 未接入 |
| 123pan | 全仓 0 命中 | 未接入 |
| 光雅 | 全仓 0 命中 | 未接入 |

对照上游 `Sources/TVCore/CloudDriveQRLogin.swift:10`：上游 `Drive` 枚举含 `quark, uc, baidu, aliyun, pan115, tianyi, pan123, guangya` **8 个盘**，并各自有 `start*` / `poll*` 分支（`:35-68`、`:131-164` 等）。差距 = 6 个盘的登录能力。

## 四、凭据通路审计（最严重的一条）

```dart
// lib/catvod/cloud_drive.dart
103: class CloudDriveStore {
118:   String _key(String kind) => 'cloud_drive_${kind}_credential';
120:   String? credential(String kind) { … }
128:   bool isBound(String kind) => credential(kind) != null;
130:   Future<void> bind(String kind, String credential) async { … }
134:   Future<void> unbind(String kind) async { … }
```

全仓检索 `CloudDriveStore(` / `credential(` / `cloud_drive_`：**只命中该文件自身的定义**，没有任何 UI、Provider、播放链路读取它。

因此当前事实是：
- 夸克的可用性靠**原生侧会话**（Keystore）与 `quarkTvApi` 直连，不依赖这个 store；
- 阿里靠 `AliyunTokenStore`；
- `CloudDriveStore` 是一条**写进去了也没人读**的通路，若后续把百度/UC 凭据写在这里，插件同样拿不到。

## 五、重复 UI 清单（可直接作为统一改造的清单）

| # | 容器 | 触发点 | 协议 | 备注 |
|---|---|---|---|---|
| 1 | `showQuarkTvLogin`（原生 sheet） | `mine_view.dart:194/218`、`pan_accounts_view.dart:50/60`、`pan_login_view.dart:377` | 原生 TV 扫码 | 主路径 |
| 2 | `QuarkTvLoginView(embedded: true)` | `quark_drive_view.dart:50` | 同上 | 网盘页内嵌 |
| 3 | `PanLoginView`（自绘二维码 + 自轮询） | 被 `pan_login_view.dart:377` 之外的地方直接构造 | 网页版 ticket 协议 | 与 #1 重复 |
| 4 | `PanWebLoginView` | `pan_play.dart:36-38`（`showPcLogin`） | 网页 PC 登录 | 独立页面 |
| 5 | `showPanQrLoginDrawer`（统一抽屉） | `aliyun_qr_login_view.dart:20` | 阿里 webAssistedQr | 目前只有阿里用 |

结论：**抽屉已经是「唯一容器」的雏形，但只有阿里接上了；夸克仍在抽屉之外。**

## 六、目标形态（只给方向，不在本阶段动手）

1. 唯一展示容器 = `showPanQrLoginDrawer`（`pan_qr_login_drawer.dart:12`）。
2. 每个盘一个 `PanQrProvider` 适配器（协议互不合并）：
   - 夸克：`native`（Keystore 会话，二维码由原生给），**不**再自绘二维码；
   - 阿里：`webView`（官方页面事件驱动）；
   - 百度 / UC / 115 / 天翼 / 123 / 光雅：新增适配器时各自保留独立端点与轮询码（对照上游 `CloudDriveQRLogin.swift:35-68`），**禁止**用一个通用 `poll` 猜所有盘。
3. `PanQrRegistry` 必须被 UI 真正读取（列出本机可用扫码方式）；`panQrRegistryProvider` 目前无人读，这是接线缺口而不是设计缺口。
4. 凭据落库后必须有**显式消费者**：要么回填站源 `ext`，要么交给原生播放会话；`CloudDriveStore` 现状是空通路，接线前不得声称「已登录即可播」。
5. 保留三类「非网盘二维码」的独立适配器，不进抽屉合并：插件专属二维码、TV Token（`quarkTvApi`）、配置中心登录。
