# P9 第一片：百度网盘登录闭环（会话真校验 + 统一 QR Drawer）

## 1. 动机

`lib/ui/pan/pan_login_center.dart` 顶部原本写着「百度/115 目前只有识别没有协议」——
也就是说 MAZHA 认得百度网盘线路，却没有**拿到授权**的正规路径，
用户只能去第三方源内置组件里登录，这违反了 P9「统一 QR Drawer 收口」的要求。

所以这一片不是做一个「百度专用弹窗」，而是把百度接进**已有的** `PanQrProvider` 体系：
夸克、阿里、百度三家共用同一个抽屉、同一套凭据存储与同一套「是否已登录」判定。

## 2. 上游依据（GPL-3.0，与 MAZHA 同协议）

| 上游文件 | 移植内容 |
| --- | --- |
| `C:\pt\up\MisaTV\lib\services\drive\baidu_session_io.dart` | `refreshBaiduSession` 的探测链与判定顺序 |
| `C:\pt\up\MisaTV\lib\services\drive\quark_session_io.dart` | `sanitizeCookie`、`mergeSetCookies` |

探测端点（上游原文，未改）：

```
https://pan.baidu.com/api/gettemplatevariable?fields=["bdstoken","uk"]&channel=chunlei&web=1&app_id=250528&clienttype=0
```

响应语义：`errno == 0` → 登录态（可能带 `uk`）；`errno == -6` → 未登录；其它 → 未知。
缺 `uk` 时按上游顺序回退 `xpan/nas?method=uinfo`，再回退 `mbd.baidu.com/userx/v1/info/get`。

## 3. 落地文件

- `lib/catvod/pan_cookie.dart`（新）：`sanitizeCookie`（丢键名带 `$` 的坏键）、`mergeSetCookies`（同名大小写不敏感覆盖）。
- `lib/catvod/baidu_session.dart`（新）：
  - `BaiduSessionResult{cookie, changed, valid(bool?), userId}`
  - `evaluateBaiduProbe(originalCookie, raw, {ukFromUinfo})` —— **顺序不可换**：先合并 `Set-Cookie`，再按 `errno` 判 `true / false / null`；
  - `refreshBaiduSession(cookie, {probe, uinfoProbe})` —— 空 cookie 不发请求；探测抛错时 cookie 原样返回、`valid = null`；
  - `BaiduCredential`：`isSessionCookie`（必须含 `BDUSS=`）、`load/save/clear`，落在 `KeystoreSecureStore`，键 `baidu.cookie.v1`。
- `lib/ui/pan/baidu_login_view.dart`（新）：内嵌 WebView 打开 `https://pan.baidu.com/`，经 `m3catvod/cookies` 通道读 cookie；
  点「校验并保存」时**先真校验再存**：`valid == true` 保存、`false` 提示 `errno -6`、`null` 提示网络未通且**不保存**。
- `lib/data/pan_qr_provider.dart`：新增 `BaiduQrProvider`（`webAssistedQr` + `webView` 引擎，`payload` 留空不伪造码串），默认注册表变三家。
- `lib/data/pan_qr_wiring.dart`：`baiduQrProviderProvider` 桥接凭据读写与 `validate`。
- `lib/ui/pan/pan_login_center.dart`：`PanLoginKind.baidu` → `BaiduLoginView`。
- `lib/l10n/pan_strings.dart`：`pan.baidu` 七语言词条。

## 4. 真机踩到的两个真 bug（都已修）

| APK | 现场 | 原因 | 修法 |
| --- | --- | --- | --- |
| 2209 | 抽屉里只剩「百度网盘登录 / 检测登录」，网页与页脚全没了 | 嵌入态用了 `Scaffold + Expanded`，底部面板给的是松高约束，`Expanded` 分到 0 高度 | 嵌入态不用 Scaffold |
| 2210 / 2211 | 网页出来了，但页脚「校验并保存」被顶出可视区 | 网页区写死 360，加上页头页脚超过抽屉可用高度（约 430dp） | `LayoutBuilder` 定高 `clamp(220, 430)`，网页区 `Expanded` 吃剩余，页脚常驻 |

（`p9_0_before_2209_embedded_collapsed.png` 是第一处现场，`p9_1_..._2213.png` 是修好后的最终形态。）

## 5. 测试

- 新增 `test/p9_baidu_pan_test.dart` **21 passed**：cookie 清洗 2 / 合并 2 / `evaluateBaiduProbe` 6 / `refreshBaiduSession` 4 / `isSessionCookie` 1 / Provider 6。
  其中刻意覆盖的失败语义：**5xx 与非 JSON 不得当成登出**、**没有新 cookie 时 `changed == false`**、**`cancel` 后不复活**、**`validate` 返回 null 时按「有凭据」处理**（一次超时不能把用户踢下线）。
- 既有测试按新能力同步更新（不是掩盖）：`test/pan_login_center_test.dart` 增「WebView 引擎的百度映射到百度登录体」、默认注册表断言 3 家；`test/qr_wiring_test.dart` 的 P0A-3 改为 `{quark, aliyun, baidu}`。
- 全量 `flutter test --no-pub`：**1243 passed / 18 failed**（基线 1221 + 新增 22；18 条与 `base_fail.txt` 逐条一致，无新增）。
- `flutter analyze lib --no-pub`：**0 error**（304 issues 均 warning/info）。

## 6. 产物

APK **2213**：`39,318,006 B` / `SHA-256 4A0DD15EB711557298A01AF5B26FF1469DCA8635174A0D42A16B8FD010F57215`，`adb install -r` Success。

真机（SM-W9025 内屏 1856×2160 / 420dpi）路径：
我的 → 网盘账号 → 夸克卡片「扫码登录」→ 抽屉三家 chip → 百度网盘 → `百度网盘登录` + 百度网盘首页渲染 + 页脚「还没有登录态，请先登录 / 检测登录状态」。

## 7. 如实标注

- **PASS**：百度接入统一抽屉、真实探测端点、真校验后保存、未登录/未知如实提示、凭据存安全存储、三家注册表与单测同步。
- **PARTIAL**：真机没有可用的百度账号，因此「扫码登录成功 → 保存 → 重启仍在线 → 网盘线路能出选集」这条端到端链路**未走通**；`validate` 的真实返回只在单测里注入验证过。
- **NOT TESTED**：百度网盘线路登录后的取流（`playerContent` 里 `errno -6` 之外的分支）；UC 网盘仍是「只有识别」。
- 下一步：UC 网盘接入同一抽屉，或补齐「登录后网盘线路出选集/取流」的闭环验证。
