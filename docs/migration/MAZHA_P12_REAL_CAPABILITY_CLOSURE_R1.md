# MAZHA P12 真实能力收口报告（R1）

- 任务：`MAZHA-P12-REAL-CAPABILITY-CLOSURE-R1`（任务 `m08223`）
- 日期：2026-12-24
- 基线：`7f8f3b6f85028e99fb98f6063ea2fab4c7721e05`（origin/main，分支 `main`）
- 测试设备：Samsung Galaxy Z Fold6（SM-W9025，Android 15），展开态内屏 1856×2160 px，DeviceState=3（OPENED）；普通 Release 安装验证。
- 结论：**PARTIAL**

> 本轮把「已有代码 / 假成功 / 仅占位」与「可验证真实能力」拆开核对。原生二维码生成、账号安全存储、代理预算、Spider host 的 JVM 级实现已完成；真实账号扫码授权、授权后直链播放、外部 QuickJS/Python/Node 运行时与部分自有网盘能力仍存在客观缺口，因此不宣称 PASS。

## 1. 本轮交付

### 1.1 网盘

- 五家官方原生二维码（夸克、阿里云盘、百度、UC、115）：`lib/data/native_pan_qr.dart`，接口分别走官方二维码申请/轮询；每次 `request()` 先 `clearSession()`，避免跨账号/跨网盘 Cookie 串号。
- 多账号安全库：`lib/catvod/pan_account_store.dart`（索引 `pan.accounts.index.v1`，账号键 `pan.account.v1.<provider>.<accountId>`；支持迁移、upsert、切换、删除、登录态回退；修复了 `_activeMap` 临时 Map 未挂回索引导致 active 指针不落盘的缺陷）。
- 统一原生二维码页：`lib/ui/pan/pan_native_qr_login_view.dart`（支持 `payload` 自绘和百度 `qrImageBytes` 图片；轮询 2s；过期/取消/失败态；关闭时 cancel）。
- 登录入口接线：`lib/ui/pan/pan_login_center.dart`、`lib/data/pan_qr_wiring.dart`（registry 五家；每家独立 HTTP 会话；百度/UC 先校验会话再保存）。
- 网盘账号页：`lib/ui/pan/pan_accounts_view.dart`（五家卡片、115 文案「扫码授权」、账号列表/切换/删除；保留 P9 契约的 4 个「扫码登录」与 2 个「未接入」）。
- 阿里云盘卡片文案改为官方原生二维码说明（`lib/ui/pan/pan_accounts_view.dart`）。
- 分享播放：移除 `catvod_repository.dart` 的 Quark 分享特例，统一 CloudDrive handle；`_playQuark` 在 Web Cookie 可用时走 `QuarkCloudDriveProvider.resolveDownload(persistToDrive:true)`，失败再回落旧 TV 路径；`playerProvider` 对 `CloudDriveException(needsAuth:true)` 留待恢复请求；`player_view.dart` 对所有网盘授权错误提供「去扫码授权」并 invalidate 同 query 重播。
- 夸克 TV 自有盘：`lib/ui/pan/quark_drive_view.dart` 增加目录下钻/返回上级/面包屑；修复未登录时显示原始 `PlatformException(quark_error, not logged in, null, null)`，改为「尚未授权夸克 TV 自有盘 / 去授权」引导页。

### 1.2 原生代理

- `ProxyHeaderTickets` + `ProxyUrls`：凭据 URL 改为 `hc=<HMAC 128-bit 票据>`（Host 绑定、24h 滑动 TTL、上限 512、start/stop 清空；空/未知/过期/不匹配 403 且不请求上游）。
- `UpstreamTransport.deadlineNanos` 覆盖 DNS/connect/TLS/头/体及重定向；`ProxyServer` CAS 连接计数；`HlsProxy`/`DashProxy`/`MediaStreamProxy` 接入票据。
- 自测：10 个 JVM 自测全部通过（`ProxyCredentialBudgetSelfTest` 81、`HlsManifestSelfTest` 102、`DashManifestSelfTest` 45、`DashProxySelfTest` 37、`MediaStreamProxySelfTest` 94、`ProxyDecisionSelfTest` 39、`ProxyDiagSelfTest` 30、`ProxyRuntimeSelfTest`、`RedirectHeaderSelfTest` 27、`UpstreamTransportSelfTest` 103 通过/2 skipped）。
- 残余：旧 `h=` 兼容、`writeRequest` 取消/预算检查、DNS 不可强关、stop 线程等待 500ms、HLS/DASH 子 URL 共享票据策略未变；未跑 instrumentation/真机网络代理 E2E。

### 1.3 Spider host

- JS `host.dialog(options[, callback])`：options/inputs/buttons、select/multiselect、QR/image、动态更新、busy 防重复、关闭/超时/owner 销毁稳定错误码；`host.openWeb`：WebView + cookie 完成轮询、外链/intent/`view`/关闭；Activity/manifest 注册 `SpiderWebActivity`（exported=false）。
- 新增 `SpiderHostUi.kt`、`SpiderWebActivity.kt`、`spiderhost/{SpiderHostService,SpiderDialogSession,SpiderWebOptions,SpiderHostException,OpenWebResult,SpiderHostPresenter}.java` 与两份 JVM 自测；共享接入点 `HybridJsSpider.java`、`CatVodEngine.java`、`MainActivity.kt`、`AndroidManifest.xml`、`AppWindowGuard.kt`。
- 自测：`SpiderHostServiceSelfTest` 133 checks、`SpiderWebOptionsSelfTest` 57 checks 全部通过；`:app:assembleDebug` 成功。
- 残余：无真实 JS/JAR 端到端、无真机；openWeb 无文件选择/下载/onNewIntent，JS 收不到失败码，无本地 `spider.html`/`window.spiderBack()`，对话框非逐像素对齐，旧 JsSpider 回退无 host，120s 人工输入超时为新策略。

### 1.4 运行时

- 现有内置 JS 路径可用（旧 QuickJS Android 1.4.6 + Dart `flutter_js ^0.8.7`）。
- 外部 RuntimeModule 未接入：仓库无 `assets/runtime.json`、无匹配 host 签名的外部 runtime APK；`RuntimeModule` 强制校验签名/包名/资产/hash，无法靠把现有 AAR 直接加入宿主实现；外部 `fongmi-quickjs-ng-0.17-v13` 仅曾作为本地 debug 测试模块安装。
- Python：上游 Chaquopy 17.2.0 存在但 M3 无依赖/资产/调用点 → **BLOCKED**。
- Node.js/Thunder：只有 seam，无 runtime 资产 → **NOT_SUPPORTED**。
- 详见 `docs/evidence/p12/runtime_asset_audit.md`。

## 2. 验证记录

### 2.1 自动化与静态分析

| 项 | 结果 | 证据 |
|---|---|---|
| 全量 Flutter 测试（P12 首轮最终） | `+3020 ~9: All tests passed!`，`TEST_EXIT=0`（05:12） | `docs/evidence/p12/full_tests.txt` / `_p12/full_tests_final.log` |
| 云盘定向测试（修复 Quark TV 页后重跑） | 9 文件 `+76: All tests passed!` | 命令见 §5 |
| 本次新增单测 | `p12_native_pan_qr_test.dart` 6 tests；`p12_pan_account_store_test.dart` 4 tests；`pan_provider_test.dart` 新增 auth-stash test | 仓库 `test/` |
| `flutter analyze --no-pub`（全项目） | exit 1；592 issues；17 errors 全在 `backup/` 旧文件，生产代码无 error | 运行日志 |
| `flutter analyze --no-pub lib`（生产 lib） | exit 1；371 issues；日志内生产源无 error（含既有 warning/info） | `docs/evidence/p12/analyze_lib_final.txt` |
| 代理 JVM 自测 | 10 组全部 exit 0（合计见上） | `docs/evidence/p12/proxy_selftest.txt` |
| Spider JVM 自测 | 2 组 exit 0（133 + 57 checks） | `docs/evidence/p12/spider_selftest.txt` |
| Spider Android debug 构建 | `:app:assembleDebug` BUILD SUCCESSFUL（5m47s） | 子任务报告 |
| Release 构建 | 2530/2531 均 `BUILD_EXIT=0`；最终 2531：`versionCode=2531`，APK 42,265,883 B，mtime 2026-12-24 23:42:33，SHA-256 `B457E7D97FA46CA0E9CBC53C13C5CA44C2ABA16D29F7C34697B86DC68B8F21F5` | `docs/evidence/p12/build_release_2531.txt` |

### 2.2 真机验收

- Fold6 安装 Release 2530/2531（`adb install -r` Success），展开态 1856×2160，DeviceState=3。
- 首页、我的、网盘账号页（五卡片 + 账号列表 0 个 + 优汐/嘟嘟未接入）：`docs/evidence/p12/p12_final_home.png`、`p12_final_pan_accounts.png`、`p12_pan_scrolled.png`。
- 五家官方二维码页面（Release 2529 真机）：`p12_quark_qr.png`、`p12_aliyun_qr.png`、`p12_baidu_qr.png`、`p12_uc_qr.png`、`p12_115_qr.png`。五页均显示有效二维码、App 扫码提示、刷新二维码按钮；本轮无可用测试账号/扫码条件，**未执行真实扫描授权、凭据保存后的真机播放**。
- 最终 Release 2531 重新验证夸克网页扫码页：`p12_2531_quark_qr.png`。
- 夸克「TV 自有盘」：修复前 `p12_final_quark_tv_drive.png` 暴露原始 `PlatformException`；2531 修复后 `p12_final_quark_tv_fixed2.png` 显示「尚未授权夸克 TV 自有盘 / 点击上方『去授权』扫码登录」，未再出现原始异常。
- 设备日志未见 `FATAL EXCEPTION`。
- 验收限制：以上仅证明页面、官方二维码申请/展示与未授权友好提示在真机 Release 可运行；不等于真实网盘账号授权、分享播放、授权后自动重放或所有网络条件下的解析通过。

## 3. 能力判定

| 域 | 判定 | 说明 |
|---|---|---|
| 五家官方原生二维码申请/展示 | PASS | 5 页真机可见有效二维码；官方接口真实调用；无扫码端到端 |
| 真实扫码授权与会话保存 | PARTIAL | 协议实现 + Fake HTTP 单测；无真实账号扫码真机验证 |
| 多账号存储/切换/删除 | PARTIAL | 4 个存储单测覆盖迁移/切换/删除/active 回退；真机账号列表 0 个，未验真实凭据多账号 |
| Quark 分享统一 Web 链路/授权后自动重放 | PARTIAL | 代码统一 + auth-stash 单测；未做真实分享播放/扫码后 live 重放 |
| 我的云盘 | PARTIAL | Quark TV 自有盘支持目录下钻和未授权提示；Baidu/UC/115 缺自有盘目录 API/UI；Aliyun 仅现有能力 |
| 原生代理凭据 URL 与 totalBudgetMs | PASS（JVM） | 10 组自测 + 票据/预算/上游 deadline；无 instrumentation/真机 E2E；残余缺口见 1.2 |
| Spider host | PARTIAL | JVM 自测 133+57、debug 构建通过；无真实 JS/JAR/真机 E2E；openWeb 等缺口 |
| QuickJS | PARTIAL | 内置旧 JS 路径可执行；外部 RuntimeModule 未接 |
| Python | BLOCKED | 无 Chaquopy 运行时/资产 |
| Node.js / Thunder | NOT_SUPPORTED | 仅有 seam，无 runtime 资产 |
| 49 站站点矩阵 | PARTIAL | 11 PASS / 2 FAIL / 36 NOT_TESTED；MAZHA 解析缺陷 0 |
| 构建与静态分析 | PASS（无生产 error） | Release 2530/2531 构建成功；lib analyze 371 既有 issues（无生产 error）；全项目 17 errors 均在 backup/ |
| P9 保护 | PASS | 见 §4；提交前核对 |

## 4. P9 保护核对

- 清单：`C:\pt\p4\p9_manifest_before.txt`（27 条）；本轮快照 `_p12/p9_hashes_p12_start.txt`。
- 本轮 9 个 P9 文件中仅 `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` 有内容变化；该文件混有 P9.1-C 的 `ScrubPlayerBridge(...).attach(...)` 与 P12 SpiderHost 的 `attach/detach`，提交时必须按 hunk 隔离（只暂存 SpiderHost 相关行，保留 P9.1-C 工作区修改）。
- 其余 P9 文件（`android/app/build.gradle.kts`、`lib/l10n/surface_strings.dart`、`lib/ui/about/about_view.dart`、`lib/ui/navigation_dock.dart`、`lib/ui/player/stage_v2/ref_player_stage.dart`、`lib/ui/player/stage_v2/scrub_preview.dart`、`lib/ui/player/widgets/player_stage.dart`、`docs/p9/P9_1_VISUAL_AUDIT.md`、`test/p9_1_scrub_preview_test.dart` 等）保留工作区 P9 修改，不暂存、不提交。
- 提交与推送后再次核对 P9 不变，且三方 SHA 一致（见提交记录）。

## 5. 复验命令

```powershell
# 全量测试
$env:PATH='C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\flutter_js-0.8.7\windows\shared;' + $env:PATH
flutter test --no-pub
# 云盘定向测试
flutter test --no-pub test/pan_provider_test.dart test/pan_login_center_test.dart test/qr_wiring_test.dart test/p12_native_pan_qr_test.dart test/p12_pan_account_store_test.dart test/p9_pan_accounts_entries_test.dart test/p9_pan_aliyun_status_test.dart test/cloud_pan_line_login_test.dart test/p10_f_cloud_drive_test.dart
# 最终 Release
flutter build apk --release --build-number 2531
```

设备：`adb -s RFCX61NMQQM install -r build\app\outputs\flutter-apk\app-release.apk`；验证页面路径：我的 → 网盘 → 网盘账号 → 扫码登录 / TV 自有盘。

## 6. 结论与后续

代码提交（本报告与证据随后的 docs 提交一并归档）：

- `3351293` `feat(pan): real native QR login, multi-account store and auth replay`
- `8df31de` `feat(proxy): credential URL tickets and upstream request budget`
- `b084c31` `feat(spider): native dialog and openWeb host bridge`

本轮判定 **PARTIAL**。需要后续外部条件或新范围才能落 PASS 的项目：

1. 用真实账号完成五家原生二维码扫描授权、凭据保存、多账号切换/删除、分享播放、授权后自动重放的真机 E2E。
2. 补齐百度/UC/115（及阿里）自有云盘目录 API 与页面；当前我的云盘仅夸克 TV 自有盘可下钻。
3. 接入与宿主签名匹配的外部 QuickJS runtime（`runtime.json` + runtime APK/资产），并决定是否引入 Python Chaquopy 与 Node.js 运行时；否则保持 QuickJS PARTIAL、Python BLOCKED、Node NOT_SUPPORTED。
4. Spider host 的真实 JS/JAR 端到端与真机验收；openWeb 文件选择/下载/onNewIntent 等缺口。
5. 代理 instrumentation/真机网络验证与 listed 残余；49 站中 36 NOT_TESTED 的逐项归因和 2 个上游 403/404 重验。
6. 全部证据已归档到 `docs/evidence/p12/`。
