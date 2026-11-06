# SOURCE-02-B：Quark OAuth `/oauth/code` 400 单次受控取证

- 基线提交：`3be8ad4`（父 `f087709`）
- 取证时间：2026-11-06 08:19–08:24（设备本地）
- 设备：SM-W9025（Galaxy Z Fold4），Android 13
- 装机 APK：17,004,879 B / `9862032B58D6B9240D84F969FE7683219C11A3977E5B4D6F082ECA3C8908E678`，与仓库 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` **字节一致**（`pm path` 拉回后 SHA-256 相同）
- 代码改动：**零**。`git status --short` 空

---

## 一、结论（先给答案）

**那个 400 不是故障，是夸克对「用户还没扫码确认」的标准应答。**

```json
{"status":-1,"errno":11003,"error_info":"用户未确认授权","req_id":"d96707f2275fe68762e4cad0686bbd82"}
```

- HTTP 状态：`400`；响应体长度：**94 字节**（与历史日志 `body.len=94` 完全一致）
- JSON 解析：`status=-1`、`errno=11003`、`error_info="用户未确认授权"`、`req_id=<32 位 md5>`
- 业务码 **11003** 在 `QuarkTvAuth.kt` 的 `poll()` 里已被映射为 `waiting`——**代码对它的处理是对的**

因此 SOURCE-02-A 里排第一的假设 **H1（`query_token` 未 URL 编码）被证伪**，H2（缺参/方法不匹配）同样不成立。归入用户给定分类的 **E 的镜像**：证据充足，但结论是「请求本身无缺陷」，不存在需要修的 A/B/C/D。

## 二、取证前检查

| 项 | 结果 |
| --- | --- |
| 当前提交 | `3be8ad4` |
| 装机 APK vs 仓库构建 | 一致（SHA-256 前 16 位 `9862032B58D6B924` 相同） |
| 设备 | SM-W9025，包名 `com.m3catvod`，versionName `0.1.0` |
| 夸克凭据状态 | **TV token 有效**（所以玩家页直接进转存分支，不再弹授权页） |
| 日志能否记录状态码+响应体 | 能：`getRaw` 在 `code>=400` 时打 `GET <path> http=<code> body.len=<n> body=<前 240 字>` |
| 脱敏 | 该行只打 **path**（不含 query）与响应体，响应体本身无 token；`query_token` 从未进入日志 |
| 网盘写操作 | 本次取证只调 `authorize` + `code` 两个只读端点，未触发转存/删除 |

## 三、为什么不是"应用内抓的"

应用内的授权页只在 `!QuarkCredential.isLoggedIn` 时经播放失败页进入。当前设备**凭据有效**，该入口不出现；要让它出现必须清凭据或重装（=清数据），而任务书第四节禁止"清除或覆盖现有凭据"。

因此改为**在应用外构造与 `QuarkTvAuth.kt` 完全相同的请求**做一次受控复现：常量、参数顺序、签名口径逐字取自源码（`android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt:40-45`、`:907-925`），一步未改。脚本落在仓库外的 `D:\Programs\DeepSeek Harness\ANDMD3\probe_oauth.ps1`，不进版本库。

这也说明：**400 出现在扫码之前**，抓住它不需要真的扫一次码；扫不扫码只影响"之后能不能变成 confirmed"。

## 四、实证记录

### 4.1 取码（`GET /oauth/authorize`）

- `http=200`，`body.len=4962`
- 顶层字段：`status, req_id, qr_data, query_token`
- `query_token`：**长度 32**，字符集 `0 2 3 6 9 a c d e h i k r s t w x`（子集，纯字母数字）
- `EscapeDataString(query_token) == query_token` → **编码前后完全相同，H1 从根上不成立**

### 4.2 轮询（`GET /oauth/code`，同一 `query_token`，两种写法各一次）

| 变体 | HTTP | 长度 | 响应体 |
| --- | --- | --- | --- |
| 原样拼接（= 现网代码行为） | 400 | 94 | `{"status":-1,"errno":11003,"error_info":"用户未确认授权","req_id":"d96707…"}` |
| `url()` 编码后 | 400 | 94 | `{"status":-1,"errno":11003,"error_info":"用户未确认授权","req_id":"1d65a3…"}` |

两个 body 除了 `req_id`（每次随机）**逐字节同构**。即 M1 那个"加个 url() 就好"的猜测，即使改了也不会有任何变化。

### 4.3 请求参数（名称 / 值类型）

`req_id`(string, md5) `access_token`(string, 空) `app_ver`(string "1.5.6") `device_id`(string) `device_brand`(string) `platform`(string "tv") `device_name` `device_model` `build_device` `build_product` `device_gpu`(编码后) `activity_rect`(string "%7B%7D") `channel`(string "CP") + `client_id` + `scope=netdisk` + `query_token`

### 4.4 签名

- `tm` = 毫秒时间戳（字符串）
- `req_id` = `md5(device_id + tm)`
- `x-pan-token` = `sha256("GET&<path>&<tm>&<SIGN_KEY>")`，`path` 分别是 `/oauth/authorize`、`/oauth/code`
- Header：`x-pan-tm`、`x-pan-token`、`x-pan-client-id`；不发 Cookie

同一套签名让 `authorize` 拿到 200，说明**签名、设备标识、会话状态均正常（排除 C）**。

## 五、与代码位置的对应

| 证据 | 代码位置 |
| --- | --- |
| `errno=11003` 被当 waiting，不报错 | `QuarkTvAuth.kt:158-166` `poll()` 状态映射 |
| 400 仍打日志、不抛异常 | `QuarkTvAuth.kt:943-949` `getRaw` |
| `query_token` 未编码 | `QuarkTvAuth.kt:151`（**实测无影响，非缺陷**） |
| 签名口径 | `QuarkTvAuth.kt:907-912` |

## 六、排除项

- **A（编码/格式）**：字符集为纯字母数字，编码前后 HTTP 结果与 body 完全一致 → 排除
- **B（缺参/方法）**：与现网代码逐字相同的参数即得 11003 → 排除
- **C（签名/设备/会话）**：同签名打通 `authorize` 200 → 排除
- **D（账号/授权限制）**：`error_info` 是"用户未确认授权"，属扫码未完成，不是账号被限 → 排除

## 七、最小修复方案

**请求侧：无需改动。** 现网参数、签名、状态映射都正确。

唯一可做（**本次未做**，属代码改动）：把每次轮询的 `http=400` 日志降噪——11003 是常态，不该按错误级打印；并可在 UI 上把「等待扫码」与「请求失败」分开显示。是否要做，请裁决。

## 八、仍未闭合的一件事

要证明"扫完码能走通 confirmed → exchange → 保存凭据 → 自动恢复播放"，**必须有人拿手机真的扫一次**。这一步我无法代做。拿到一次成功扫码后，整条链就能标 PASS；在此之前，`/oauth/code` 只能算「请求正确、等待用户动作」。
