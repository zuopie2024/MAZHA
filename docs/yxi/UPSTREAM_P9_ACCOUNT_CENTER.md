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
