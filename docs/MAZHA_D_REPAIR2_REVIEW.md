# D-REPAIR-2：阶段 D 最终技术审查（只读）

> 本文件是**只读审查**结论。没有改业务代码、没有构建 APK、没有连接设备做点击或输入。
> 审查对象：QR Provider 接线方案、`subscription_ids.v1` 稳定性、真机自动化操作纪律。
> 基线：P0 `d2a9dbb` → `89977e9` / `6cede0c` / `2a410c0` → 文档 `7624b74`；APK 2056；阶段状态 PARTIAL。

## 0. 结论速览

| 审查项 | 结论 |
|---|---|
| QR 接线方案能否直接实施 | **不能直接实施**：按现方案改造会把夸克从**原生通道**切到**HTTP 扫码接口**，不是「行为等价」（§1.4） |
| `subscriptionId` 稳定性 | 基本可用，但有 **3 个缺口**：序号不落盘、`rebind` 无调用方、id 在建源时生成而非加订阅时生成（§2） |
| 真机操作纪律 | 本轮 20 次循环属**违规操作**（未读界面、盲点、连按返回）；锁屏原因 **UNKNOWN**（§3） |
| 是否可以批准接线 | **暂不批准**：需先按 §1.5 改造后端适配层（夸克走 `m3catvod/quark` 通道），再单独审批 |

## 1. QR Provider 接线方案复核

### 1.1 方案原文要点（`docs/MAZHA_D_REPAIR_QR_WIRING_PLAN.md`）

- 新增 `lib/ui/pan/pan_qr_provider_view.dart`：`PanQrProviderView({provider, qrBuilder, onAuthorized, onClose})`，
  负责 `request()` → 每 2 s `poll()` → 状态映射到 `PanQrLoginShell` → `dispose/onClose` 调 `cancel()`。
- 改两处保护文件：`quark_tv_login_view.dart:203` 与 `aliyun_qr_login_view.dart:18`，把外壳换成该适配器。
- 声称「保留同一外壳、同一视觉；夸克轮询逻辑下沉到 Provider（行为等价）」。

### 1.2 夸克现有登录状态机（事实，`lib/ui/pan/quark_tv_login_view.dart`）

| 行 | 事实 |
|---|---|
| `:35` | `static const MethodChannel _ch = MethodChannel('m3catvod/quark');` |
| `:43-45` | 状态：`Timer? _poll`、`Timer? _ttl`、`int _sinceRenew` |
| `:47-51` | `initState` → `unawaited(_start())` |
| `:54-58` | `dispose` → `_poll?.cancel(); _ttl?.cancel();` |
| `:62-102` | `_start()` → `invokeMapMethod('startAuth')` 取 `qrBase64` + `queryToken`；失败置 `_error`；成功起 **2 s 周期轮询** + **150 s TTL 提示**（不自动换码，避免把正在扫的码作废） |
| `:104-134` | `_tick()` → `invokeMapMethod('poll', {queryToken})`；`confirmed` → `_exchange(code)`；`expired` → 取消轮询 + `_start()` 换新码；`waiting` → 按 `_sinceRenew % 30` 刷文案；异常 → 只改状态文案 |
| `:136-173` | `_exchange(code)` → `invokeMapMethod('exchange', {code})`；成功 `_finished = true` + `Haptics.success()` + 420 ms 后 `pop(true)` |
| `:175-179` | `_cancel()` → 取消两个 Timer + `pop(false)` |
| `:181-186` | `_refresh()` → `_start(keepOldQr: true)`（旧码保留到新码到位） |
| `:203-213` | `PanQrLoginShell(title/status/error/finished/busy/qr/onRefresh/onClose/footnote)` |
| `:373`/`:383` | 另有 `surface: sheet` / `card` 两种承载形态，走 `PanQrDrawerSheet` / `PanQrDrawerCard`，**不经过 `PanQrLoginShell`** |

### 1.3 阿里现有登录状态机（事实，`lib/ui/pan/aliyun_qr_login_view.dart`）

| 行 | 事实 |
|---|---|
| `:16-25` | `showAliyunQrLoginDrawer` → `showPanQrLoginDrawer(title/subtitle/icon/content)` |
| `:47-69` | 只读 JS `_extractJs`：`<img>` 取 `src`、`<canvas>` 取 `toDataURL`，不写 DOM |
| `:85-100` | `WebViewController` 挂 `onPageFinished → _inspect(url) + _extract(attempt: 0)`，`loadRequest(loginUrl())` |
| `:102-110` | `dispose` → `loadRequest(about:blank)` 让后台页停轮询 |
| `:127-166` | `_extract` 最多重试 6 次（间隔 `700 + attempt*300` ms），取不到 → `_extractFailed = true` |
| `:182-204` | `_inspect` 读 Cookie **名字**（值本地丢弃）→ `looksAuthorized` 判定 `authorized/scanning` |
| `:210-247` | `PanQrLoginBody(...)` + `Stack` 里 1×1 `Opacity(0)` 的 `WebViewWidget` |
| 关键差异 | **没有定时轮询**：授权状态只在 `onPageFinished` 时判定；**不写凭据**：只改状态，凭据由其他模块读 Cookie |

### 1.4 方案与现状的三处不成立（审查发现）

**① 「行为等价」不成立 —— 协议通道不同（阻断级）**

- 现有夸克扫码：`MethodChannel('m3catvod/quark')` → Kotlin `QuarkTvAuth`（`android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt:39` 定义通道，`:85-87` 处理 `startAuth/poll/exchange`，TV 设备码流程）。
- 方案里的 `QuarkQrProvider`：`QuarkPanQrBackend` → `QuarkPan`（`lib/catvod/quark_pan.dart`，`https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin` + `...getServiceTicketByQrcodeToken`）。
- 这是**两套不同的登录链路**（原生通道 vs 网页 QR token 接口）。按方案直接替换，用户的登录路径会被换掉，不是「逻辑下沉」。
- 现有 `QuarkPan` 链路的真实使用方是 `lib/ui/pan/pan_login_view.dart:36`（另一个登录页）与 `lib/catvod/catvod_repository.dart:846`（播放取地址），不是扫码 Drawer。

**② 阿里「轮询」在现状里不存在**

方案写「每 2 s poll」，但阿里没有 poll 接口：授权信号来自 `onPageFinished` + Cookie 名判定（`:91-98`、`:182-204`）。
`AliyunQrProvider.poll` 只是读本地凭据是否有值（`lib/data/pan_qr_provider.dart`）。把它接进 Drawer 需要新增「定时读 Cookie」或「等页面跳转」的驱动，属于**新行为**，不是等价替换。

**③ `PanQrLoginShell` 不是唯一入口**

`quark_tv_login_view.dart:373`/`:383` 的 `PanQrDrawerSheet`/`PanQrDrawerCard` 是另外两种承载形态，走页面内的 `_body(...)` 而不是 `PanQrLoginShell`。
方案只改 `:203` 的 page 形态，会让三种形态的驱动方式分裂（page 走 Provider、sheet/card 仍走老状态机）。

### 1.5 若要批准，最小改造应是（建议，不是已完成）

1. **夸克后端适配到原生通道**：新增 `NativeQuarkQrBackend implements QuarkQrBackend`，内部调
   `MethodChannel('m3catvod/quark')` 的 `startAuth/poll/exchange`，把 `qrBase64` 解成 `Uint8List` 供 `PanQrLoginShell.qr` 使用；
   `QuarkPanQrBackend` 保留给 `pan_login_view.dart` 那条链路，两条不混用。
2. **阿里不套 poll**：Provider 需要 `PanQrEngine.webView` 时，驱动改由「页面跳转/ Cookie 名变化」触发，
   或在 Provider 侧显式声明 `pollInterval = null`；UI 不能假装 2 s 轮询。
3. **三种承载形态统一**：要么在 `PanQrLoginBody` 层注入 Provider 驱动，要么明确只改 page 形态并在文档写清另外两种暂不迁移。
4. 以上都动保护文件 → 需要**再单独审批一次**。

### 1.6 Provider 的创建 / 注入 / 释放 / 取消机制（现状）

| 项 | 现状 |
|---|---|
| 创建 | `PanQrRegistry` 默认注册 `QuarkQrProvider()` 与 `AliyunQrProvider()`（`lib/data/pan_qr_provider.dart`），构造函数可注入 `QuarkQrBackend` 与三个凭据回调 |
| 注入 | **无生产代码注入点**：`git grep` 全仓只有 `lib/data/pan_qr_provider.dart` 自身与测试引用 |
| 释放 | Provider 无 `dispose`；一次 `request()` 产生的 `_cancelled` 集合随实例生命周期存在 |
| 取消 | `cancel(challenge)` 把 token 放进 `_cancelled`；随后 `poll()` 立即返回 `cancelled` 且**不发网络请求**（单测断言 `pollCount == 0`） |
| 过期 | `QuarkQrProvider.poll` 映射 `QuarkScanState.expired → PanQrState.expired`（terminal） |

### 1.7 `PanQrLoginShell` 如何调用 Provider（方案的设计）

方案里 Shell **不直接调用** Provider：由 `PanQrProviderView` 持有 Provider，把 `status/error/qr/qrChild/finished/busy/onRefresh/onClose` 传进 Shell。
即「Shell 保持纯展示」。这是正确的分层，问题只出在 §1.4 的后端与驱动。

### 1.8 回滚性

方案的两处改动都是入口内部替换，`showPanQrLoginDrawer` / `PanQrLoginShell` 签名不变 → **可以按文件独立回滚**（`git revert` 单个提交即可）。
但若按现方案实施，回滚会同时丢掉「Provider 化」的行为变化；建议把「后端适配层（新文件）」与「两处入口切换」拆成两个提交，前者可保留、后者可回滚。

## 2. `subscription_ids.v1` 稳定性审查（只读，`lib/data/subscription_ids.dart`）

| 审查点 | 事实 | 判定 |
|---|---|---|
| 序号是否持久化 | `static int _counter = 0;`（`:236`）只在进程内；落盘只有 `{id,url,firstSeen,siteKeys}`（`:47-52`） | **否** |
| 重启后唯一性 | id = `sub_<ms36>_<seq36>`（`:240-245`）；重启后 `_counter` 归零，唯一性只靠毫秒时间戳不同 | **概率上成立、机制上不保证**（同毫秒 + 计数器重置即撞；没有「撞了就重试」） |
| 并发创建是否原子 | `ensure` 是 `async`：`await load()` 后同步写 `state` 再 `await _persist()`。同 URL 并发第二次会读到已写入的记录；不同 URL 并发各自读当前 `state` 追加 —— Dart 单 isolate 下不会被抢占 | **同 isolate 内基本安全**；跨 isolate/进程（当前无此场景）不安全；`ensure` 与 `detach/rebind` 之间无锁 |
| 重复导入是否复用 | `ensure` → `byUrl(normalize(url))` 命中即返回原 id（`:132-160`）；测试「场景4」钉住 | **是** |
| URL 更新是否保持原 ID | `rebind(oldUrl,newUrl)` 会搬 id（`:171-186`），但 **`git grep` 显示 `rebind` 无任何生产调用方** → 改地址实际走 `rememberSiteKeys(newUrl)` → `ensure(newUrl)` → **新 id** | **否（机制在、接线缺）** |
| 相同 URL 不同配置是否误合并 | 同一 URL 归一化后就是同一条记录（`siteKeys` 被覆盖）；测试「场景5」明确断言「同 URL = 同一订阅」 | **是（设计如此）**；内容变化不会被识别成「换源」 |
| id 生成时机 | 只在 `rememberSiteKeys`（`lib/providers/catvod_providers.dart:298`，`applyConfig` 之后）触发 | 与任务书「首次建订阅时生成」有偏差：**从未解析过的订阅没有 id** |
| 删除订阅 | `detach` 置 `url=''` 并保留 id，但 **`detach` 也无生产调用方** → 删订阅后记录仍带 URL，仍进入 `candidatesForSiteKey` | 归属判定会把「已删除订阅」算作候选（偏保守，可能造成 `ambiguous`） |

### 2.1 已有测试（`test/favorite_scoped_identity_test.dart`，15 passed）

- 场景4 同一 URL 重复导入只生成一个 id（含末尾斜杠归一化）
- 场景3 `rebind` 后 id 不变、旧 URL 查不到
- 场景5 同 URL 两次 `ensure` 同 id、`siteKeys` 被更新
- 场景1/2 两订阅同 siteKey 同/不同 vodId → 两个身份
- 取消收藏写的墓碑与新身份一致
- 场景6/7/8/9/10（迁移五态、幂等、墓碑重绑）
- 场景11/12（BackupMerge / WebDAV 跨订阅合并）
- 补充：同身份同 rev 但来源不同 → 冲突不覆盖；目标身份已存在 → `collision` 不合并

### 2.2 缺失测试（建议补，不在本任务实施）

1. **重启后 id 唯一性**：模拟 `_counter` 归零 + 同毫秒创建两个订阅，断言不撞（当前会撞）。
2. **`rebind` 接线后的端到端**：改地址 → 收藏身份不变（现在只有 `rebind` 的单元行为，没有「改地址」路径的测试）。
3. **`detach` → 重新导入**：删订阅后再导入同 URL，断言拿回同一 id。
4. **并发 `ensure`**：`Future.wait([ensure(a), ensure(a)])` 断言同 id、只有一条记录。
5. **未知 URL 的 `byUrl('')`**：`detach` 后 url 为空串，`ensure('')` 早退，但 `byUrl('')` 仍可能命中 —— 需要一条断言把语义钉住。
6. **`siteKeys` 覆盖的副作用**：同 URL 解析结果变化时，旧 `siteKeys` 消失会不会让旧收藏变成 `unmatched`（应有断言+文档说明）。

## 3. 真机自动化操作纪律审查

### 3.1 本轮实际执行的操作（按时间，全部由自动化发起）

| 时间 | 操作 | 是否读界面 |
|---|---|---|
| 15:22:55 | `adb install -r` APK 2056 | — |
| 15:23 | `am force-stop` + `am start` → 等 45 s → `screencap`（`r0`） | 读（截图） |
| 15:23 | `tap 1712 1091` → `screencap`（`r1`） | 读（截图确认「我的」） |
| 15:24 | **20 次循环**：`tap 700 1042` → 1.6 s → 截图（仅第 1/5/10/15/20 次）→ `KEYCODE_BACK` → 1.2 s | **未读**：除 5 次截图外，其余 15 次既没读界面也没校验 |
| 15:26 | `tap 700 1042` → `screencap`（黑屏）→ `dumpsys window` | 事后读 |
| 15:26 | `keyevent KEYCODE_WAKEUP` / `wm dismiss-keyguard` / `swipe 928 2000 928 600 250` | 无效（焦点仍在 Knox） |

### 3.2 逐条判定

| 问题 | 判定 |
|---|---|
| 哪些操作由自动化主动执行 | 上表全部；**没有**任何用户手动操作参与本轮 |
| 每次坐标点击前是否读了当前页面 | **否**。20 次循环只有 5 次截图，且都在点击「之后」；循环前只在 15:23 读过一次「我的」页 |
| 是否存在重复点击 | **是**：同一坐标 `(700,1042)` 连点 20 次，属盲目重试 |
| 是否存在盲点 | **是**：坐标写死后没有再确认控件位置（页面滚动/动画都会让坐标失效） |
| 是否存在无效解锁命令 | **是**：`keyevent KEYCODE_WAKEUP`、`wm dismiss-keyguard`、上滑对 `ConfirmLockPattern$KnoxWorkChallengeActivity` 均无效，仍被执行 |
| 哪条操作导致锁屏 | **UNKNOWN**。日志只能证明：循环结束时 `mCurrentFocus=null`，随后一次点击得到黑屏，再查焦点才看到 Knox 解锁页。没有 `KEYCODE_POWER`、没有长按、没有改设置项，**无法从现有记录判定具体是哪一条**（推断（非证据）：连续 `BACK` 把应用退到桌面后设备进入休眠，之后的点击唤醒了需要解锁的锁屏） |
| 产品问题 vs 测试操作问题 | **测试操作问题**：不读界面、盲点、连按返回、无效解锁命令重复执行。**产品问题（需真机复验，当前不能定论）**：2055 上「单点入口不响应」有 4 次记录，但 2056 的复验被违规循环污染，不能据此判定产品缺陷仍在 |

### 3.3 后续设备测试纪律（即刻生效）

1. 先截图/读界面，确认目标控件与坐标；
2. 只做**单次**操作；
3. 等待并**验证变化**（截图或焦点）；
4. **无变化立即停止**，不连点、不盲试解锁；
5. 每步留下截图与 `dumpsys window` 焦点，写入证据目录。

## 4. 待批准事项

- **不批准**按现方案接线（§1.4 ① 阻断）。
- 建议批准顺序：先做「原生通道后端适配层」（新文件，不碰保护文件）→ 单测 → 再单独审批两处入口切换（可独立回滚）。
- `subscriptionId` 的 3 个缺口（序号落盘、`rebind` 接线、id 生成时机）建议列为 D-REPAIR-3 的 P0，不与 QR 混在一个提交里。
