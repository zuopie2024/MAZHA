# P7 阿里云盘原生二维码真实授权验证（最终验证批）

- 日期：2026-11-16
- 基线：`main @ 1f9c5b4`，工作区 clean
- 通道：`generate.do → query.do → 扫码确认 → 凭据解析 → /v2/account/token → /adrive/v2/file/list`
- 结果：**二维码能生成，但会话在生成后第一次轮询就是 `EXPIRED`，拿不到可扫的有效码**；下游全部未执行
- 结论：**本轮验证 FAIL（阻断在「轮询」一环），阻断原因是阿里云盘登录页的 Baxia 风控参数，不是我们的参数拼错**

---

## 一、验收矩阵

| 项目 | 结果 | 证据 |
| --- | --- | --- |
| 二维码生成 | **PASS** | `GET generate.do` → HTTP 200，`content.data` 含 `t`/`ck`/`codeContent`/`resultCode=100`/`processFinished` |
| 用户扫码 | **NOT_TESTED** | 二维码在生成后立即被判 `EXPIRED`，没有可扫的有效码；让你扫一张已过期的码没有意义，故未打扰 |
| 轮询 | **FAIL** | 4 种传输方式各轮询 1 次，全部 `EXPIRED`；从未出现 `NEW`/`SCANED`/`CONFIRMED` |
| 凭据解析 | **NOT_TESTED** | 没有 `CONFIRMED`，没有 `bizExt` 可解 |
| Token 交换 | **NOT_TESTED** | 没有 refresh_token |
| 文件列表 | **NOT_TESTED** | 没有 access_token |
| 安全 | **PASS** | 未打印/未落盘 token、`t`、`ck`、二维码内容；未读取任何浏览器 Cookie；未使用 AList client_id |

> 反编译结论不能冒充真机证据：上一轮 `1f9c5b4` 的调用链是 **代码层 confirmed**；本轮把它拿到真实服务端跑，卡在第一跳之后就失败了。

---

## 二、实测过程（可复现）

### 2.1 生成

```
GET https://passport.aliyundrive.com/newlogin/qrcode/generate.do
    ?appName=aliyun_drive&fromSite=52&appName=aliyun_drive&appEntrance=web
    &isMobile=false&lang=zh_CN&returnUrl=&bizParams=&_bx-v=2.2.3
```

- HTTP **200**，`content.data` 键：`t`、`ck`、`codeContent`、`resultCode`、`processFinished`
- `resultCode=100`，`processFinished=true`，`t` 长度 13（整数型），`ck` 长度 32
- 生成后 cookie：`XSRF-TOKEN`、`_samesite_flag_`、`cookie2`、`t`（32 位）、`_tb_token_`
- 本地用 `qrcode` 库把 `codeContent` 渲染成 `C:\pt\p7\qr\login_qr.png`（已删除，不入库）

### 2.2 轮询（4 种方式）

| 方式 | 结果 |
| --- | --- |
| `GET query.do?…&t=<json t>&ck=<ck>` | 200 / `EXPIRED` |
| 同上 + `Referer: https://passport.aliyundrive.com/` | 200 / `EXPIRED` |
| 登录页里的**官方原样** URL（只带 `appName`+`fromSite`） | 200 / `EXPIRED` |
| 用 cookie 里的 `t`（32 位）代替 json 的 `t` | 200 / 返回 HTML（非 JSON） |

四次都是「生成完立刻查就是 EXPIRED」，中间没有任何扫码动作，也没有人为等待过期。

### 2.3 对照：官方登录页到底怎么拿码

抓 `https://passport.aliyundrive.com/mini_login.htm?lang=zh_cn&appName=aliyun_drive&appEntrance=web`（13,084 B）内联配置：

```json
"getQRCodeApi": "/newlogin/qrcode/generate.do?appName=aliyun_drive&fromSite=52",
"checkQRCodeApi": "/newlogin/qrcode/query.do?appName=aliyun_drive&fromSite=52",
"baxiaParamsType": ["uab", "umid", "et", "pip"],
"defaultView": "qrcode"
```

→ 官方页面默认就展示二维码，但它同时加载阿里 **Baxia 风控**参数（`uab` / `umid` / `et` / `pip`）。只带 UA + Referer 的裸客户端能拿到 `codeContent`，**但服务端把这条扫码会话直接判为失效**。

---

## 三、阻断点定位

| 项 | 内容 |
| --- | --- |
| 阻断位置 | 轮询阶段第一跳：`query.do` 返回 `qrCodeStatus=EXPIRED` |
| 直接原因 | 生成请求缺少 Baxia 风控参数与页面会话，服务端不承认这条二维码会话 |
| 不是原因 | 参数拼写、`t`/`ck` 类型、cookie 复用、URL 形态——这些都已逐一试过（见 2.2） |
| 未采取措施 | 不生成 `umidToken`/`uab`/`et`/`pip`，不伪造签名，不抓浏览器 Cookie，不复用 AList client_id —— 这些都属于绕过风控，任务书明确禁止 |
| 结论 | 该二维码链路在当前形态下**无法由 MAZHA 独立完成登录** |

---

## 四、这意味着什么

1. `1f9c5b4` 的调用链本身是真实存在的（jar 确实这么调），但**这条路今天在服务端已不可用**——jar 作者之所以在同一个对话框里放 `請輸入Token` + `QRCode` 两个入口，很可能就是这个原因。
2. 因此「复用旧二维码完成登录」的路线 **A 不成立**：不是凭据不可用，而是**拿不到凭据**。
3. 也排除了 B/C/D 的争论意义：本轮实证把结论从「代码层可复用」修正为「端到端不可用」。

---

## 五、下一步可选项（按合法性排序）

| 方案 | 说明 | 代价 |
| --- | --- | --- |
| **① 申请 MAZHA 自有 OAuth 应用** | `alipan.com/developer` 门户真实存在（`client_id` 由阿里签发给你的应用），授权走 `open.aliyundrive.com/oauth/users/authorize` → 回调拿 code → 换 token | 需要你登录阿里云账号提交应用、等审核；这是唯一长期合法路径 |
| ② 用户手动提供 refresh_token（自行获取后粘贴） | 与 jar 的「請輸入Token」同形态：用户在**官方客户端**里取到自己的 refresh_token，粘贴进 MAZHA，MAZHA 用 Keystore 保存并自行刷新 | 体验差、要写清获取步骤；不抓取、不自动化、不代取 |
| ③ 暂不做阿里云盘，先推进站源生态 | 阿里云盘分享播放保持「未接入」状态（现有 `_looksLikeUnsupportedPan` 守卫已挡住并给出提示） | 阿里云盘能力延后 |

**不建议**：任何以「模拟浏览器跑 Baxia」为前提的方案——那是绕过风控，且会随阿里前端升级立刻失效。

---

## 六、本轮改动与状态

- 代码改动：**无**（未改 `lib/`，未加依赖）
- 新增：本文件 + `docs/evidence/source_p7_aliyun/aliyun_qr_real_verify_20261116.json`
- 临时文件：`C:\pt\p7\qr\login_qr.png`、`result.json`、探测脚本均已删除/留在仓库外
- 测试：`flutter test test/aliyun_pan_test.dart test/aliyun_pan_session_test.dart` → **13 passed**
- 保护范围：`android/`、`pubspec.yaml`、`spider/` 相对 `2692892` diff 0
- 真实凭据：**零**（没扫码、没换 token，也就没有任何 token 需要清理）
