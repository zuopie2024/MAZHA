# P9 网盘账号中心：四家入口补齐与统一扫码抽屉实测

背景：`docs/yxi/MAZHA_CLOUD_LOGIN_AUDIT.md` 第一阶段审计时，百度 / UC 还是「未实现」；
后续两片（`UPSTREAM_P9_BAIDU_LOGIN.md`、`UPSTREAM_P9_UC_LOGIN.md`）把协议与登录页做完了，
但**网盘账号页仍只画了夸克与阿里** —— 也就是说百度、UC 的实现是点了也到不了的死代码。

## 1. 本轮改了什么

`lib/ui/pan/pan_accounts_view.dart`：

- 新增两行卡片「百度网盘」「UC 网盘」，各自带 `扫码登录` 按钮；
- 登录态由两个 `FutureProvider` 提供（进页面先 `load()` 把 Keystore 里的 Cookie 读回内存，
  否则刚启动 App 会误报「未登录」）：

```dart
final FutureProvider<bool> baiduLoggedInProvider = FutureProvider<bool>((Ref ref) async {
  await BaiduCredential().load();
  return BaiduCredential.isLoggedIn;
});
final FutureProvider<bool> ucLoggedInProvider = FutureProvider<bool>((Ref ref) async {
  await UcCredential().load();
  return UcCredential.isLoggedIn;
});
```

- 点击后推 `BaiduLoginView(embedded: false)` / `UcLoginView(embedded: false)` 全页登录（返回后 `ref.invalidate` 刷新状态）；
- 优汐 / 嘟嘟仍然标注「未接入」，不出按钮。

## 2. 统一扫码抽屉（既有实现，本轮真机确认）

`showQuarkTvLogin` → `showPanLoginCenter` → `showPanQrLoginDrawer` + `_PanLoginCenterBody`。
真机上看到的是一个抽屉、四个网盘 chip，点谁换谁的登录体：

| chip | 抽屉里的内容 | 真机表现 |
| --- | --- | --- |
| 夸克网盘 | `QuarkTvLoginView(surface: sheet, embedded: true)` | 真实二维码（可扫） |
| 阿里云盘 | `AliyunQrLoginDrawer` | 二维码 + 明确的阻断说明（见下） |
| 百度网盘 | `BaiduLoginView(embedded: true)` | 官方网页登录体 + `检测登录` |
| UC 网盘 | `UcLoginView(embedded: true)` → `WebCookieLoginView` | 官方网页登录体 + `检测登录状态` |

阿里抽屉里的原文（如实记录，不是我们编的提示）：

> 官方页面已登录，但未向第三方客户端交付 refresh_token
> 阻断点：官方 OAuth 换令牌需要已注册的客户端应用；网页会话只存在浏览器 Cookie 中。

这是本轮**没有强行绕过**的边界：换 refresh_token 需要注册 OAuth 客户端，扫码本身也必须由用户完成。

## 3. 测试

`test/p9_pan_accounts_entries_test.dart`（3 passed）：

1. 四家都在页面上（夸克 / 阿里 / 百度 / UC）—— 守的正是「注册表里有、页面上没有」这类死代码；
2. `扫码登录` 恰好 4 个入口（不是只显示状态）；
3. 未接入的两家仍如实标注，且不出按钮。

相关回归：`pan_login_center_test`、`pan_qr_drawer_parity_test`、`pan_qr_shell_test`、
`p9_baidu_pan_test`、`p9_uc_pan_test` 全绿（合计 30+）。

## 4. 真机验证（APK 2275，SM-W9025 内屏 1856×2160 / 420dpi）

- 我的 → 网盘账号：`夸克网盘`(未登录) / `阿里云盘`(扫码登录·打开网盘) / **`百度网盘`(未登录·扫码登录)** / **`UC 网盘`(未登录·扫码登录)** / `优汐网盘`(未接入) / `嘟嘟网盘`(未接入)；
- 夸克「扫码登录」→ 统一抽屉，四个 chip + 真实二维码；
- 抽屉内点「百度网盘」→ 同一抽屉换成百度登录体，页脚 `检测登录状态`；
- 抽屉内点「阿里云盘」→ 二维码 + 上面的阻断说明；
- 抽屉外，百度卡片进全页 `百度网盘登录`：真实 `pan.baidu.com` 页面（`去登录` / `还没有登录态，请先登录`）；
- UC 卡片进全页 `UC网盘登录`：真实 `drive.uc.cn` 页面（`6TB 超大空间 / 不限速 / 4K 在线播` + `还没有登录态，请先登录`）。

APK 2275：`40,054,928 B` / `SHA256 14152DDB8EB1DBAE1B3AB459CD7A926446FD16FCA4E2721B38C24A21414EA6BF`。

证据：`p9_1_pan_accounts_four_providers_2275.png`、`p9_2_unified_drawer_quark_qr_2275.png`、
`p9_3_unified_drawer_baidu_body_2275.png`、`p9_4_unified_drawer_aliyun_blocked_2275.png`、
`p9_5_baidu_login_page_2275.png`、`p9_6_uc_login_page_2275.png`。

## 5. 结论

| 项 | 结论 |
| --- | --- |
| 四家网盘在账号页都有入口（不再有死代码） | PASS |
| 统一抽屉四家可切 | PASS |
| 百度 / UC 官方登录页真实可达 | PASS |
| 登录成功后「列出选集并取到播放地址」 | NOT TESTED（需要真实账号扫码，本轮没有可用账号） |
| 阿里 refresh_token 自动获取 | BLOCKED（需注册 OAuth 客户端，属外部依赖） |
| 优汐 / 嘟嘟 | 未接入（页面如实标注，不伪造状态） |

## 7. 2026-12-03：四家一次走完（APK 2349）—— 谁真能扫、谁只能走官方网页、谁根本不该装

以前 P9 的证据是按家分片留的（夸克/阿里/百度/UC 各一篇），从来没有一次把
**同一份账号中心、四家抽屉**顺序走完。本轮补齐，并且把每家「卡在哪」写在页面上而不是文档里。

### 7.1 账号中心（`我的 → 网盘账号`）

五张卡片，全部 `未登录`，每张下面一句各不相同的话（不是统一模板文案）：

| 网盘 | 卡片上的说明 |
|---|---|
| 夸克网盘 | （仅「扫码登录」） |
| 阿里云盘 | `粘贴你自己的 refresh_token，它只会保存在本机` |
| 百度网盘 | `走官方网页登录（扫码或账号密码），登录后本机再校验一次才保存` |
| UC 网盘 | `走官方网页登录，登录后按 /1/clouddrive/member 校验会话再保存` |
| **优汐网盘** | **`未接入`** + `该网盘的扫码能力目前只存在于第三方源内置组件里，MAZHA 尚未实现，不会伪造登录状态` |

最后一条是这次最值钱的：**没实现就直接写「未接入」**，而不是挂一个点不动的按钮。

### 7.2 四家抽屉逐一点开

| 点开的入口 | 抽屉内容 | 判定 |
|---|---|---|
| 夸克「扫码登录」 | 统一抽屉 + `夸克网盘授权 / 扫码后在本机完成授权` + **真实二维码** | 可用（缺账号扫码） |
| 阿里云盘 tab | 二维码 + `官方页面已登录，但未向第三方客户端交付 refresh_token` + 红字 `阻断点：官方 OAuth 换令牌需要已注册的客户端应用；网页会话只存在浏览器 Cookie 中。若要继续，需申请自…` | **如实阻断**（第三方客户端拿不到 refresh_token） |
| 百度网盘 tab | 抽屉内嵌官方网页（百度网盘页头）+ 底部 `还没有登录态，请先登录` + 右上 `检测登录` | 可用（走官方网页） |
| UC 网盘 tab | 抽屉内嵌 UC 云盘官方页 + `还没有登录态，请先登录` + `检测登录` | 可用（走官方网页） |

四家的**交互形态本来就不该一样**：夸克能拿授权码就真出二维码；阿里拿不到 refresh_token
就把原因写在二维码下面；百度/UC 只能让用户在官方页面上自己登，登完再点「检测登录」回来校验。

### 7.3 关掉抽屉之后

`未登录` 仍是 `未登录`，`优汐网盘` 仍是 `未接入`，没有因为点过一遍就变成「已授权」或留下半个会话
（`p9_19_after_close_still_logged_out_2349.png`）。

### 7.4 证据

`p9_14_pan_account_center_five_cards_2349.png`（五张卡片）·
`p9_15_quark_qr_drawer_2349.png`（夸克真二维码）·
`p9_16_aliyun_qr_with_blocker_text_2349.png`（阿里阻断说明）·
`p9_17_baidu_web_login_drawer_2349.png`（百度官方网页）·
`p9_18_uc_web_login_drawer_2349.png`（UC 官方网页）·
`p9_19_after_close_still_logged_out_2349.png`（关掉后不撒谎）。

### 7.5 结论

- **PASS**：四家入口都在、形态各自正确、优汐明确写「未接入」、关掉抽屉不产生虚假登录态；
  阿里把「为什么第三方拿不到 refresh_token」写在用户能看到的地方。
- **PARTIAL（等账号）**：四家的**登录成功**都还没跑过——夸克需要有人扫码，百度/UC 需要真账号，
  阿里需要用户自己的 refresh_token。这是本轮唯一缺的一环，需要你提供任一网盘账号（或阿里 token）。
- **NOT TESTED**：授权过期后的自动续期、同一账号多设备并发、退出登录（清凭据）后的表现。
