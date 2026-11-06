# SOURCE-02-D：Quark 原生重新授权入口（实施 + 验收）

- 基线：`1be5ae2` → 提交：`2b788b9`
- 修改文件：`lib/ui/pan/quark_drive_view.dart`（+111 / −1，单文件）
- APK：17,001,471 B / `8F96AC71F95768A22F8D48C09F0DD9522AE5C123DAABA2B9D7E9B2C430A8072B`
- 设备：SM-W9025；工作区 clean

## 一、凭据保护审计（实施前做的）

| 问题 | 结论 | 依据 |
| --- | --- | --- |
| 打开二维码页会不会清旧凭据 | **不会** | `startAuth()` 只发 `GET /oauth/authorize` 并返回 `qr_data/query_token`，全程无 prefs 写入 |
| 凭据什么时候被覆盖 | 仅 `exchange` 成功后 | `QuarkTvAuth.kt:196-197` `save(K_AT)/save(K_RT)`；`refresh()` 同理 `:238-239` |
| 取消/失败会不会删 | **不会** | 登录页取消走 `Navigator.pop(false)`（`quark_tv_login_view.dart:167`），无 `logout()` 调用 |
| `logout()` 被谁调用 | **没有任何 UI 调用者** | 全仓只有 `quark_tv_api.dart:59` 声明，无调用点 |
| 两个存储区是否会被合并/清空 | 不会 | 网页 Cookie（`quark` prefs）与 TV OAuth（`quark_tv_auth`）分属两套 key，本次改动只读 `status()`，不写任何 prefs |

结论：**现有流程不会在扫码前清凭据，可以实施。**

## 二、实现

`quark_drive_view.dart` 新增账号管理区（列表上方常驻卡片）：

- 当前账号：`quarkTvStatusProvider` 的 `label`（未登录时显示「未登录」）
- 登录状态：`已登录 · 空间 …` / `未登录（可点右侧重新授权）`
- **「重新授权」按钮始终可见**，不依赖 `QuarkAuthRequired`、不依赖 `needLogin`、不依赖转存返回值
- 点击 → `Navigator.push(QuarkTvLoginView(embedded: true))`，**复用现有 OAuth 全链路**，未新增任何授权代码
- `_authing` 布尔 + 按钮替换为 `CircularProgressIndicator`，**防连点开出多个会话**
- 授权返回 `true` → 刷新 `quarkTvStatusProvider` + 重列目录 + SnackBar「已重新授权，账号信息已刷新」

未改动：`/oauth/authorize`、`/oauth/code`、签名、参数、方法、域名、播放器、站源解析、转存逻辑。

## 三、验收矩阵（真机，08:34–08:36）

| 编号 | 项目 | 判定 | 证据 / 原因 |
| --- | --- | --- | --- |
| D1 | 页面出现重新授权入口 | **NOT_TESTED** | 见下「卡点」：当前设备 `QuarkTvStatus` 为**未登录**，`我的 → 夸克网盘` 行不再进 `QuarkDriveView`，而是直接进授权页，卡片未被渲染出来 |
| D2 | 已登录状态主动打开二维码 | **NOT_TESTED** | 同上；本次截图 `D1_entry.png` 里的二维码来自「我的」行入口，**不能算我们这个按钮的功劳** |
| D3 | 打开授权页不清除旧凭据 | **PARTIAL** | 静态可证（`startAuth` 零写入）+ 开码→返回后应用照常运行；但缺少「旧凭据仍可读」的前后对照，故不判 PASS |
| D4 | 取消后旧凭据仍有效 | **PARTIAL** | 返回键退出二维码页后无崩溃、无异常日志；同 D3 缺对照 |
| D5 | 新授权失败后旧凭据仍有效 | NOT_TESTED | 未制造失败场景（会碰凭据，不做） |
| D6 | 新授权成功后新凭据保存 | NOT_TESTED | 需真人扫码 |
| D7 | 授权成功后账号刷新 | NOT_TESTED | 依赖 D6 |
| D8 | 网盘目录读取 | NOT_TESTED | 当前未登录，进不去目录页 |
| D9 | 自有文件播放不受影响 | NOT_TESTED | 同上 |

## 四、卡点（下一轮要先解这个）

08:34 的现场显示：`我的 → 夸克网盘` 右侧状态从 **LIANGMINGQI 变成「未登录」**，随后点该行直接跳到「夸克网盘登录」二维码页 —— 说明 `mine_view.dart:155` 附近对「是否登录」做了分流，未登录时不进 `QuarkDriveView`。

这带来两个后果：

1. 我们的入口长在 `QuarkDriveView` 里，**未登录时用户根本到不了这个页面**，于是「始终可见」在有 cookie、无 TV token 的混合态下名不副实；
2. 08:19 之前还是 LIANGMINGQI，现在变未登录 —— 需要先查清这是 `status()` 取不到昵称（网络/接口），还是 Cookie 真的没了。**在查清前不该继续下结论**，也不该为了跑验收去登录。

## 五、建议（未实施）

把入口上移一层：在 `mine_view.dart` 的「夸克网盘」行右侧加一个常驻的「重新授权」次按钮（或长按菜单），无论是否登录都能点；`QuarkDriveView` 内的卡片保留作为账号区展示。这样 D1 才在任何状态下都成立。

——以上需要你先决定，我没有擅自扩大到第二个文件。
