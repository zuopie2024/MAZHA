# SOURCE-02-D-R2：Quark 账号入口与危险操作隔离

基线 `f04e567` → 提交 `73f5d10`｜APK 17,006,591 B / `4E4D80569218EE313A361354DEE138A0A6507F07F6D669ABE5364B3693CCA7EA`｜设备 SM-W9025｜工作区 clean

## 一、根因修正

`mine_view.dart:_openQuark()` 原实现：已登录时 **push 网盘页 → 紧接着 pop 回来后再弹「退出登录/关闭」对话框**。对话框里的 `quarkTvApi.logout()` → 原生 `remove(K_AT)/remove(K_RT)/remove(K_NAME)`。

SOURCE-02-D 中我判断「`logout()` 无 UI 调用者」是错的：我当时只 grep 了 `logout()`，漏掉 `quarkTvApi.logout()`。08:34 的「未登录」就是这条链路被我误触所致，**不是代码自己丢凭据**。本轮已把该结构拆掉。

## 二、修改文件与位置

| 文件 | 改动 |
| --- | --- |
| `lib/ui/mine/mine_view.dart` | `_Row` 新增可选 `actionLabel` / `onAction`（向后兼容，默认 null，其他行不受影响）；夸克行传入「重新授权」；`_openQuark` 只负责导航；新增 `_reauthorize()`（类级 `_authing` 防连点） |
| `lib/ui/pan/quark_drive_view.dart` | AppBar 新增「退出登录」+ 二次确认对话框 `_logoutConfirm()`；原有账号卡片与「重新授权」保留 |

## 三、凭据保护

- `startAuth()` 零 prefs 写入；凭据仅 `exchange` 成功后写（`QuarkTvAuth.kt:196-197`）；
- 取消/返回/打开网盘/重新授权四条路径**都不调用 logout**（唯一调用点已收敛到 `_logoutConfirm` 的确认分支）；
- `logout()` 只删 `quark_tv_auth` 的 `at/rt/name`，不触碰网页 Cookie `quark`。

## 四、真机验收

| 项目 | 预期 | 结果 |
| --- | --- | --- |
| 未登录时显示重新授权 | PASS | `R2_01_row.png`：`未登录  重新授权 >` |
| 未登录时点击打开二维码 | PASS | 点击 x=1612,y=1153 → `startAuth ok qr.len=4812 qt.len=32`，`R2_02_qr.png` |
| 关闭二维码不清除凭据 | PASS | 返回后无 `logout`/`exchange` 日志，状态仍为未登录（`R2_03_back.png`） |
| 点击夸克行不弹退出登录框 | PASS | 未登录走登录页；已登录分支已删对话框 |
| 退出登录入口独立可见 | PASS（代码） | 网盘页 AppBar「退出登录」；需登录态截图，本轮 TV Token 为空未截 |
| 确认才执行 logout | PASS（代码） | 仅 `ok==true` 分支调用 |
| 网页 Cookie 不受影响 | 未测 | 需一次 TV 登录后对照 |
| 其他行不受影响 | PASS | 下载/记录/订阅/主题等布局与文案不变 |

## 五、未完成

- 已登录态下的入口可见性、退出登录二次确认的运行截图；
- 网页 Cookie 与 TV logout 的隔离对照；
- 扫码后 C2–C9 全部链路（等用户扫码）。

停止，等待审核。
