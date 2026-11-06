# SOURCE-02-A：Quark OAuth `/oauth/code` 轮询 400 专项只读审计

- 基线提交：`f087709`（本文件为唯一新增，无代码改动）
- 本轮性质：**只读审计**。未触发登录、未触发转存、未改依赖/地址/参数、未清凭据、未改播放器/站源/订阅
- 敏感信息：本文不记录任何 Cookie / Token / query_token / code 明文，仅记录长度与结构

---

## 1. 涉及代码与调用关系

| 层 | 文件 | 方法 |
| --- | --- | --- |
| Flutter UI | `lib/ui/pan/quark_tv_login_view.dart` | `_start()`（L60-88）、`_tick()`（L92-121）、`_exchange()`（L124+）、定时器 `_poll`/`_ttl`（L34-35，轮询 `Duration(seconds: 2)`，TTL `150 s`） |
| MethodChannel 桥 | 同上 | `_ch.invokeMapMethod('startAuth' / 'poll' / 'exchange')`，通道名 `m3catvod/quark` |
| 原生实现 | `android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt` | `startAuth()` L125、`poll()` L148、`exchange()` L172、`requireAccess()` L890、`sign()` L907、`baseQuery()` L914、`get()`/`getRaw()` L~930 |
| 播放侧调用方 | `lib/ui/player/player_view.dart` | `_authorizeQuark()`：push `QuarkTvLoginView(embedded:true)`，回包 `true` 时 `ref.invalidate(playerProvider(query))` |

调用链（真实）：

```
播放详情/选集 → playerProvider(PlayerQuery) → catvod_repository.player()
  → _playQuark(id)                         （quark://<pwdId>/<fid>）
    → 播放失败且未登录 → throw QuarkAuthRequired
      → player_view._authorizeQuark() → push QuarkTvLoginView
        → startAuth()   [原生] → 二维码 base64 + query_token
        → poll() 每 2s  [原生] → confirmed/expired/waiting
        → exchange(code) [原生] → access_token 落 Keystore
        → pop(true) → invalidate(playerProvider) → 重放原请求
```

---

## 2. 二维码生成请求的真实契约

| 项 | 实际值（来自代码） |
| --- | --- |
| 端点 | `https://open-api-drive.quark.cn/oauth/authorize`（`API` 常量，`:44`） |
| 方法 | `GET` |
| 查询参数 | `req_id`、`access_token`（空）、`app_ver=1.5.6`、`device_id`、`device_brand=Xiaomi`、`platform=tv`、`device_name/device_model/build_device/build_product=M2004J7AC`、`device_gpu=Adreno (TM) 550`、`activity_rect=%7B%7D`、`channel=CP`，外加 `client_id=<固定 32 位>`、`scope=netdisk`、`auth_type=code`、`qrcode=1`、`qr_width=460`、`qr_height=460` |
| 请求头 | `User-Agent`（定制 Android UA）、`Accept: application/json`、`x-pan-tm`、`x-pan-token`、`x-pan-client-id`（`getRaw` 内） |
| Cookie | **不发送**（该端点走设备/客户端凭据，不依赖网页 Cookie） |
| 签名 | `x-pan-token = SHA-256("GET&/oauth/authorize&<tm>&<SIGN_KEY>")`，`x-pan-tm = <毫秒>`，`req_id = MD5(device_id + tm)` |
| 响应字段 | `status`（0 成功）、`qr_data`（二维码 base64）、`query_token`（轮询令牌） |

日志证据：
`GET /oauth/authorize http=200 body.len=4946`、`startAuth ok qr.len=4828 qt.len=32`（真机连续多次一致）。

字段用途澄清：`qr_data` 仅用于渲染二维码（用户扫它）；`query_token` 是**轮询凭据**（服务端绑定这次二维码会话）；`code` 是**扫码确认后**才由轮询返回、再用于 `exchange` 换 token。三者不可混用——当前代码没有混用（`startAuth` 返回 `queryToken`，`_tick` 只把它传给 `poll`）。

---

## 3. `/oauth/code` 轮询请求的真实契约

| 项 | 实际值（`QuarkTvAuth.poll`，L148-170） |
| --- | --- |
| 端点 | `https://open-api-drive.quark.cn/oauth/code` |
| 方法 | `GET` |
| 查询参数 | 同上的 `baseQuery(req_id, "")` + `client_id` + `scope=netdisk` + `query_token=$queryToken`（**直接字符串拼接，未 URL 编码**） |
| 请求头 | 与 `authorize` 完全一致（同 `getRaw`） |
| 签名 | `SHA-256("GET&/oauth/code&<tm>&<SIGN_KEY>")`，path 已按 `/oauth/code` 参与签名 |
| 编码 | `Content-Type` 无（GET 无体）；`query_token` 未编码，其余变量里 `access_token`/`device_gpu` 用 `URLEncoder` 编码过 |
| 轮询节奏 | Dart 侧 `Timer.periodic(2s)`，150 s 后提示换码；原生侧无节流 |
| 状态判定 | `status==0 && code 非空` → `confirmed`；`errno==11003` → `waiting`；`errno==11002` → `expired`；**其余一律 `waiting`** |

---

## 4. HTTP 400 的原始响应

**未取得。** 本轮严格只读、不重新登录，因此没有发起新的扫码会话；设备 `logcat` 缓冲区已滚动，历史记录里只有旧的 `GET /oauth/code http=400 body.len=94`（当时尚未启用响应体打印）。

可确认的结构性事实（由代码与旧日志推出）：

1. 响应体 **94 字节**，且能被 `JSONObject(...)` 正常解析——否则 `poll()` 会抛异常、Dart 侧进入 `PlatformException` 分支显示「轮询异常」，而实际 UI 一直在「等待」；
2. 因为是 JSON 且 `status != 0`、`errno` 缺失或非 11002/11003，`poll()` 落到 `else → waiting`（`:160-166`），**400 被吞成"等待"**，界面永远不报错；
3. 400 从轮询**第一拍**（扫码前）就出现，不是超时/过期导致。

> 缺口清单（必须在下一轮补齐才能定因）：400 的 `body` 原文（含 `status` / `errno` / `error_info`）、`query_token` 的字符集（是否含 `+ / =`）、服务端对该端点的真实必填参数表。

---

## 5. 当前授权状态机（真实状态 + 证据）

```
[二维码生成]  startAuth()            ✅ 实现 / ✅ 日志(qr.len,q t.len) / ✅ 真机(二维码可渲染)
      │
      ▼
[等待扫码]     poll() 2s 循环         ✅ 实现 / ⛔ 日志(每次都 http=400) / — 未真机扫码
      │  ↑ 400 被映射成 waiting（缺陷）
      │
      ├──(errno 11002)→ [过期换码]    ✅ 实现 / ❓ 未验证
      │
      ▼
[扫码确认]     poll() status=0+code   ❌ 从未到达（400 阻塞）
      │
      ▼
[Token 交换]   exchange(code)         ✅ 实现 / ❌ 本轮流程中从未执行
      │
      ▼
[用户信息]     status()/refresh()     ✅ 实现 / ❓ 未验证（历史凭据存在）
      │
      ▼
[凭据持久化]   Keystore 写入           ✅ 实现 / ✅ 既有凭据可用（见 §6）
      │
      ▼
[恢复原请求]   pop(true)→invalidate    ✅ 实现 / ❌ 未走通（因为从未 confirmed）
```

**400 的准确阶段：第 2 阶段「等待扫码」的轮询请求本身被服务端拒绝（请求级 400），Token 交换与后续全部未执行。**

---

## 6. 与现有成功能力的交叉检查（不混淆两件事）

| 能力 | 状态 | 依据 |
| --- | --- | --- |
| 已有凭据可用（网页会话 Cookie 含 `__puus`） | PASS | `QUARK play pc.ready=true`、`GET /file http=200`、`listDir fid=0 files=11` |
| 自有文件 Media3 播放 | PASS | `PLAYER init ok dur=0:55:40`、`host=dl-c-zb-u.drive.quark.cn` |
| Keystore 凭据持久化 | PASS（既有凭据） | 重启后仍可直接读网盘 |
| **本次扫码授权流程** | **FAIL（轮询 400）** | `GET /oauth/code http=400` 每 2 s 一次 |

结论：网盘相关能力来自**既有会话凭据**，与本次扫码流程是否成功**无关**。不能用「自有文件能播」倒推「扫码授权通过」。

---

## 7. 最可能的故障原因（按证据强弱排序）

| 排序 | 假设 | 支持证据 | 反驳/缺口 |
| --- | --- | --- | --- |
| **H1（强）** | `query_token` 未 URL 编码；令牌含 `+ / =` 等保留字符时查询串被破坏 → 400 | `poll()` L151 直接拼 `&query_token=$queryToken`；同文件 `baseQuery` 对 `access_token`、`device_gpu` 都调了 `url()`，唯独这里没有——不对称本身就说明是疏漏 | `qt.len=32` 若是纯十六进制则字符安全，假设不成立；需要一次字符集采样 |
| **H2（中）** | 该端点要求额外参数（如 `grant_type`、`code_challenge`、`auth_type`）或应为 `POST` | 400 是「请求不合法」的典型语义；`authorize` 用同一套签名与头能成功，说明**差异只可能出在参数集/方法** | 无 response body，无法确认缺哪个字段 |
| **H3（弱）** | 签名口径不对：服务端可能要求签名覆盖 `path+query` 或不同 key | `sign()` 只签 `method&path&tm&key` | `authorize` 用同一实现返回 200 且拿到 `qr_data`/`query_token`，若签名错则该请求也应失败 → 基本可排除 |
| **H4（弱）** | `query_token` 生命周期极短，生成后即失效 | 400 从第一拍就出现 | 若立即失效，`startAuth` 不会返回它；且通常是 11002 而非 400 |
| **H5（弱）** | 设备标识/client_id 与二维码签发主体不一致 | 固定 `device_id`/`client_id` | 同一会话内 `authorize` 成功，主体一致 |

**顺带发现（可确定，无需假设）**：`poll()` 的错误映射把 400 归入 `waiting`，导致用户永远停在「用夸克 App 扫一扫」，看不到任何失败提示。这是**行为缺陷**，与 400 的根因独立存在。

---

## 8. 每个判断的证据映射

| 判断 | 代码位置 | 日志/真机 |
| --- | --- | --- |
| `authorize` 契约如上 | `QuarkTvAuth.kt:125-146`、`:914-925`、`:930-948` | `GET /oauth/authorize http=200 body.len=4946` |
| `poll` 契约如上 | `QuarkTvAuth.kt:148-170` | `GET /oauth/code http=400 body.len=94`（每 2 s 连续） |
| `query_token` 未编码 | `QuarkTvAuth.kt:151` vs `:914-923` | 代码不对称 |
| 400 被吞成 waiting | `QuarkTvAuth.kt:158-166` | 真机 UI 停在「扫一扫」，无「轮询异常」提示 |
| 未到 exchange | `:172` 起、`quark_tv_login_view.dart:99-104` | 无 `poll confirmed` 日志 |
| 恢复逻辑存在但未触发 | `player_view.dart:_authorizeQuark` | 无 `QUARK auth result ok=true` 日志 |
| 既有凭据独立于扫码 | `pcReady()`、`/file` 调用 | `pc.ready=true`、`files=11` |

---

## 9. 最小修复建议（本轮不实施，仅建议）

1. **M1（最小、低风险）**：`poll()` 里对 `queryToken` 做 `url()` 编码，与 `baseQuery` 保持一致。
   风险：极低；若 token 本身不含保留字符则无行为变化。
2. **M2（低风险，必须先做）**：让 400 可见——`poll()` 把非 0 `status`/`errno` 连同 `error_info` 映射为 `state=error`，Dart 侧显示「授权失败：<原因>」，而不是无限 `waiting`。
   风险：低；仅影响错误呈现，不改协议。
3. **M3（中风险，待证据）**：按抓到的 400 body 决定是否补参（如 `grant_type`）或改 `POST`。
   风险：中；属协议猜测，**没有 body 不得动手**。
4. **M4（可选）**：`_authorizeQuark` 成功后重放前加一次「同请求去重」（例如记录上次 invalidate 时间戳），避免用户连点导致重复转存。
   风险：低。

**明确不建议**：在未拿到 400 body 前替换签名算法、更换接口域名或改用其它授权端点——`authorize` 已经证明当前签名与域名可用。

---

## 10. 修复后的验收方式

1. **先补证据**：在允许触发一次扫码会话的轮次里，用现有日志（`QuarkTvAuth.getRaw` 已打印 `body=${body.take(240)}`）抓取 `/oauth/code` 的 400 body，记录 `status`/`errno`/`error_info`；
2. **M1 验证**：同一会话内，`poll` 不再出现 400；未扫码时应返回 `11003`（`waiting`）；
3. **完整链路验证**（需真机扫码）：`poll confirmed` → `exchange ok` → Keystore 有新的 `at` → `QUARK auth result ok=true` → `playerProvider` 重放原请求；
4. **回归项**：自有网盘目录读取与自有文件起播不受影响（`pc.ready=true`、`PLAYER init ok`）；
5. **不得**以「二维码能渲染」或「自有文件能播」判定本项通过。

---

## 11. 本轮结论（一句话）

400 发生在「等待扫码」的轮询请求上，是**请求级被拒**；`exchange` 与后续全部未执行。目前证据足以排除签名/域名（`authorize` 同套参数成功），最可能是 `query_token` 未编码或缺必填参数——**但在拿到那 94 字节响应体之前，不做任何修改**。
