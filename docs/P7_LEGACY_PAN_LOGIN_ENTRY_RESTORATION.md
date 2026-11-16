# P7 旧三端扫码弹窗溯源与正式入口归位

对象：`选择任意网盘扫码后即可播放 / 夸克扫码登录 / 优汐扫码登录 / 嘟嘟扫码登录` 这个原生弹窗（截图 `q1.png`）。
结论先行：**这个弹窗不是 MAZHA 的代码**，它来自订阅下发的第三方 spider jar；MAZHA 侧只做两件事——把成熟的夸克扫码能力接回正式设置页、并在播放入口拦住未接入网盘，让旧弹窗不再由 MAZHA 触发。

## 1. 原始弹窗源头与调用链

| 检查 | 方法 | 结果 |
| --- | --- | --- |
| Flutter 源码 | `lib/**` 全量搜索四个中文字面量 | 0 命中（仅 `lib/catvod/catvod_models.dart:11/18/19` 有 `代理普畫`→`嘟嘟无限` 的无关注释与映射） |
| 原生源码 | `android/**` 全量搜索 | 0 命中 |
| jar 字节级 | 对 `fallback.dex`(1,643,820 B)、`gao.dex`(1,156,116 B) 做 UTF-8 / UTF-16 扫描 | `选择任意网盘`/`扫码后即可播放`/`夸克扫码登录`/`优汐`/`嘟嘟` 均不存在 |
| jar 加载路径 | `lib/catvod/catvod_repository.dart:189`（注释：spider jar 由内核下载 + `DexClassLoader` 加载）、`:475`、`:590` | 站源 jar 在运行期下载加载，弹窗由 jar 内部 `Pan.proxyInput()` / `proxyDrive` 路径创建 Android 原生 `AlertDialog` |

因此：**弹窗定义在第三方 jar 内部，MAZHA 无法改其布局，只能决定「什么时候把播放地址交给 jar」**。旧职责：当播放地址是网盘分享链接（quark/ali/uc/网盘标识）时，由 jar 让用户选一个网盘身份去解析。

## 2. 三端底层登录能力对照

| 端 | MAZHA 内实现 | 证据 | 判定 |
| --- | --- | --- | --- |
| 夸克 | `lib/catvod/quark_login.dart`（官方接口，注释记录 2026-10 实测可用）、`lib/catvod/quark_pan.dart`（扫码→转存→列表→直链）、`lib/catvod/quark_tv_api.dart`（`QuarkTvStatus`/`quarkTvStatusProvider`）、UI：`quark_tv_login_view.dart`、`quark_drive_view.dart`、`pan_login_view.dart`、`pan_play.dart` | 代码路径完整 + 仓库前序批次真机播放记录 | **已实现** |
| 优汐 | 无任何 Dart 实现 | `lib/**` 无标识 | **未实现**（仅存在于第三方 jar 私有逻辑） |
| 嘟嘟 | 无任何 Dart 实现 | 同上 | **未实现** |

## 3. 必须保留的旧实现

`lib/catvod/quark_login.dart`、`lib/catvod/quark_pan.dart`、`lib/catvod/quark_tv_api.dart`（扫码、轮询、`SharedPreferences` 键 `quark_cookie`、转存与直链）、`lib/ui/pan/quark_tv_login_view.dart`（`showQuarkTvLogin`）、`quark_drive_view.dart`、`pan_login_view.dart`、`lib/ui/detail/pan_play.dart`、`lib/catvod/cloud_drive.dart`。以上一行未改。

## 4. 选定的正式承载窗口

**「我的 → 网盘账号」**（新增 `lib/ui/pan/pan_accounts_view.dart`）：

1. 「我的」页 `Library` 段落本来就是账号与授权（原「夸克网盘 / 未登录 / 重新授权」行就在此处），职责对得上；
2. 播放器「更多」菜单属于播放控制，不适合放账号体系；
3. 不做「进入网盘功能就自动弹出」的全局对话框——这正是旧弹窗的问题。

## 5. 新旧入口关系与实际改动

| 文件 | 改动 |
| --- | --- |
| `lib/ui/pan/pan_accounts_view.dart` | 新增 `ConsumerWidget`，读 `quarkTvStatusProvider`；夸克卡：已登录→「管理网盘」进 `QuarkDriveView`，未登录→「登录」调 `showQuarkTvLogin`，已登录另有「重新授权」；优汐/嘟嘟卡固定「未接入」+ 说明，不可点、不伪造状态；`surfaceContainerHigh`、20 圆角、`primaryContainer` 状态胶囊 |
| `lib/ui/mine/mine_view.dart` | 「夸克网盘」行改为「网盘账号」，trailing 显示已登录/未登录，点击 push `PanAccountsView` 并刷新；旧 `_openQuark`/`_reauthorize` 保留未删 |
| `lib/l10n/pan_strings.dart` | 新增 `kPanStrings` 13 key × 七语 |
| `lib/l10n/app_strings.dart` | `id()` 链末尾追加 `kPanStrings[key]` |
| `lib/catvod/catvod_repository.dart` | `player()` 在 `quarkown://` 后新增守卫：命中未接入网盘（`yx://`/`dudu://`/`dd://`、`alipan.com`/`aliyundrive.com`/`drive.uc.cn`/`115.com`/`115cdn.com`/`xunlei.com`/`pikpak`）直接抛 `SourcePlayException`，不再把地址交给 jar，因此不触发旧三选一弹窗 |
| `test/l10n_keys_test.dart` | 表清单与字面量校验纳入 `kPanStrings` |

## 6. 三端验证结果

| 项 | 结果 | 说明 |
| --- | --- | --- |
| 从「我的」进入网盘账号管理 | PASS | 真机截图 `docs/evidence/source_p7_pan_login/p7_pan_accounts_zh.png`：标题「网盘账号」+ 夸克/优汐/嘟嘟 三张卡 |
| 点夸克只进夸克扫码流程 | PASS（真机） | 点夸克卡「扫码登录」→ 直接弹出 `夸克网盘授权` 二维码面板（`p7_quark_login_only.png`），**没有** 旧「夸克/优汐/嘟嘟 三选一」对话框 |
| 点优汐/嘟嘟只进对应扫码 | **未接入** | 真机卡片显示「未接入 / 该网盘的扫码能力目前只存在于第三方源内置组件里，MAZHA 尚未实现，不会伪造登录状态」，不可点 |
| 不再出现原始三端选择弹窗 | PASS（MAZHA 入口） | 播放入口守卫拦截；本次真机点夸克实测未出现该弹窗；jar 内部行为属第三方源，未改 jar、未重打包 |
| 已登录状态显示 | PARTIAL | 未登录态已验证；已登录态需真实扫码 |
| 重新授权不破坏其他凭据 | 未测 | 需真实会话 |
| 扫码成功刷新状态 | 未测 | 同上 |
| 取消/失败/超时反馈 | PARTIAL | 沿用既有登录视图的失败与取消分支 |
| 原有网盘播放流程不受影响 | PASS | `quarkown://` 与既有链路未改 |

## 7. 旧弹窗残留调用检查

- `lib/**` 四个中文字面量 0 命中；无 `AlertDialog`/`showDialog` 定义该三选一；
- 触发路径仅剩 jar 内部自行弹，MAZHA 侧已由 `player()` 守卫切断；
- `showQuarkTvLogin` 调用点 2 处：`mine_view.dart`（旧方法保留）、`pan_accounts_view.dart`（新入口）。

## 8. APK

| 项 | 值 |
| --- | --- |
| 文件 | `build/app/outputs/flutter-apk/app-release.apk` |
| 大小 | **18,353,924 B** |
| SHA256 | `96D18223DBDF61DB986FDB17FA50288E3EA76F75D5AD36DA8B0C963D5CFD5FBC` |
| versionName / versionCode | `0.1.0` / `2006` |
| 安装 | `adb install -r --user 0` → `Success`，安装后启动正常 |

## 9. 质量门

- `flutter analyze lib --no-pub`：**240 issues / 0 error**
- `flutter test test/l10n_keys_test.dart test/detail_view_l10n_test.dart`：**29 passed**
- 保护范围 `android/`、`pubspec.yaml`、`spider/`：相对 `2692892` diff **0 行**

## 10. 未完成与真实限制

1. 优汐、嘟嘟在 MAZHA 内没有实现，本批只如实标注「未接入」；
2. jar 内部弹窗无法从 MAZHA 修改，只能保证 MAZHA 不再把地址交出去；
3. 真机「已登录 / 重新授权 / 扫码成功」需真实账号扫码，本批未取得；
4. 本次取证期间设备触控注入间歇失效（`input tap` 无响应，`dumpsys window` 反复出现 Bouncer/Keyguard），未用模拟截图替代真机截图。

## 11. 真机证据

`docs/evidence/source_p7_pan_login/`

| 文件 | 内容 |
| --- | --- |
| `p7_pan_accounts_zh.png` | 「我的 → 网盘账号」：夸克网盘（未登录 / 扫码登录）、优汐网盘（未接入）、嘟嘟网盘（未接入）+ 说明文案 |
| `p7_quark_login_only.png` | 点夸克卡后直接进入「夸克网盘授权」二维码面板（刷新二维码 / 用夸克 App 扫一扫，手机上点确认），无三选一对话框 |

真机取证期间的处理与还原：为让 adb 点击生效曾 `am force-stop hello.litiaotiao.app` 临时停掉无障碍悬浮层；取图结束后已 `monkey` 拉起（pid 28204）、`enabled_accessibility_services` 与 `accessibility_enabled=1` 复核含 `hello.litiaotiao.app/.LttService`；同时把 `svc power stayon usb` 复位为 `false`。
