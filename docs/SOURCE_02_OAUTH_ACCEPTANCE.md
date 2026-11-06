# SOURCE-02-C：Quark OAuth 完整授权与原始播放请求恢复验收

- 基线提交：`65cdef3`（工作区 clean）
- 设备：SM-W9025（Galaxy Z Fold4）
- 装机 APK：17,004,879 B / `9862032B58D6B9240D84F969FE7683219C11A3977E5B4D6F082ECA3C8908E678`，与仓库 `app-arm64-v8a-release.apk` 同哈希
- 代码改动：**零**（本文档为唯一新增文件）

---

## 一、执行前检查结果

| 检查项 | 结果 |
| --- | --- |
| 提交 = `65cdef3` | 是（`git rev-parse --short HEAD`） |
| 工作区 clean | 是（`git status --short` 为空） |
| APK 与提交一致 | 是（`pm path` 拉回 base.apk，SHA-256 与仓库构建相同） |
| 设备 | SM-W9025，包名 `com.m3catvod` v0.1.0 |
| 日志能否分阶段 | 能：`startAuth ok qr.len/qt.len` → `QUARK play need-auth` → `startAuth` → 轮询 → `exchange` 各有独立日志行 |

## 二、授权入口可达性判定（本轮因此停在此处）

按任务书三.7，先判定「能否在保留现有凭据的前提下打开授权页」。**结论：不能。**

代码事实（`lib/catvod/catvod_repository.dart:854-916`）：

1. 授权页（`QuarkTvLoginView`）唯一入口是播放失败页的「去扫码授权」，由 `QuarkAuthRequired` 触发；
2. `QuarkAuthRequired` 只在两条路径抛出：
   - `:891` `saved?['needLogin'] == true` —— 即 `saveSharePlayByFid` 判定**网页 Cookie 缺 `__puus`**；
   - `:912` `!QuarkCredential.isLoggedIn && saveMsg.isEmpty` —— 即**没有 TV token 且转存没给出任何原话**。
3. 反过来，凭据一旦有效，两条路径都不成立，授权页**没有其它入口**（`QuarkTvLoginView(` 全仓只有两处引用：`player_view.dart:133` 与它自身的刷新路由）。

现场状态：设备上夸克网页会话有效（「我的 → 夸克网盘」能列目录、显示账号 LIANGMINGQI），且 08:19 那次播放一路走到 `SHARE save errno=0 code=0 task=32`，说明 `__puus` 在、转存链路在跑——**第 1 条不成立**。

要让授权页重新出现，只有两条路，且都被任务书禁止：

- 清除应用数据 / 清凭据（禁止：六.1、六.2）；
- 换一台没有凭据的设备或双开分身（本次授权未覆盖）。

因此：**不进入第四节的扫码流程，不产生 C2–C9 的任何"实测"结论**。按任务书要求"立即停止并报告"。

## 三、验收矩阵

| 编号 | 项目 | 判定 | 依据 |
| --- | --- | --- | --- |
| C1 | 二维码生成及展示 | **PASS** | 08:17 会话实测：`startAuth ok qr.len=4828 qt.len=32`，页面「夸克网盘登录」原生二维码可见（`S4_08_qr.png`）。该代码路径自 `821f205` 起未改动，`65cdef3` 上同一函数 |
| C2 | 用户扫码后服务端确认 | **NOT_TESTED** | 本轮未进入扫码（授权页不可达），无任何扫码动作 |
| C3 | confirmed 状态进入 | **NOT_TESTED** | 同上；已知服务端在未确认时返回 `400 + errno=11003`，confirmed 分支从未被触发过 |
| C4 | Token Exchange 成功 | **NOT_TESTED** | `exchange` 仅在拿到 `code` 后调用，从未到达 |
| C5 | 本次新凭据成功持久化 | **NOT_TESTED** | 无新凭据产生；设备现存凭据为**历史遗留**，不能冒充本轮成果（任务书三.4 明确要求区分） |
| C6 | 用户信息获取成功 | **NOT_TESTED** | 依赖 C4 |
| C7 | 网盘目录读取成功 | **NOT_TESTED**（本轮） | 历史观察到 `listDir fid=0 files=11` 可用，但那是旧凭据，**不计入本轮验收** |
| C8 | 原始 PlaybackIntent 恢复 | **NOT_TESTED** | 未触发授权，无 PlaybackIntent 可恢复 |
| C9 | 恢复后自动进入原始播放流程 | **NOT_TESTED** | 依赖 C8 |

只有 C1 有真实证据；C2–C9 一律 NOT_TESTED，不按代码存在推断。

## 四、需要什么才能继续

任选其一，我就能把 C2–C9 一次跑完：

1. **批准一次受控清凭据**：仅清 `quark_tv_auth` 与 `quark` 两个 SharedPreferences（不卸载、不动其它数据），随后按现流程重新弹码；
2. **给一台干净设备/分身**：装同一个 APK，无任何夸克凭据；
3. **批准新增"重新授权"入口**（这是代码改动，需要你点头）：在「我的 → 夸克网盘」页加一个入口，直接 `push(QuarkTvLoginView)`，不依赖播放失败触发。这条路同时解决真实用户的"想换号/令牌过期却找不到入口"问题，建议优先。

## 五、是否需要最小修复

- **授权链路故障**：目前**没有任何证据表明故障**。已知的全部异常（400/11003）已在 SOURCE-02-B 定性为"等待扫码"的正常应答。
- **产品缺陷（建议修）**：授权入口只挂在播放失败上，凭据有效或转存给出原话时都进不去，用户无法主动换号/续期。这是本轮唯一的实质发现，属"入口缺失"，不是 OAuth 链路问题。

## 六、附：本轮未做的事（避免误读）

- 未触发任何网盘写操作（未起播、未转存、未删除）；
- 未清除/覆盖任何凭据；
- 未修改 OAuth 参数、签名、域名、端点、播放器、站源解析、转存逻辑；
- 未重复重试授权流程。
