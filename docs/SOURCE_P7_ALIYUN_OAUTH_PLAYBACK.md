# P7 第三批：阿里云盘 OAuth 授权与真实播放闭环

- 日期：2026-11-16
- 基线提交：`defe107`（第三轮报告 `7a198c6`、服务 `1204016`）
- 本批结论一句话：**授权实现被阻断**——jar 里那个 `client_id` 属于 AList（`redirect_uri=https://alist.nn.ci/tool/aliyundrive/callback`），不是 MAZHA 可用的凭据；同时「分享直链」这条老接口已 410 下线。因此本轮只交付：①阻断证据与合法路径判定；②不依赖签发令牌的协议层（请求构造 + 错误分类）与 8 例离线测试。**未做任何绕过，也未伪造任何直链、令牌或登录态。**

---

## 一、第一阶段：OAuth 合法性与可行性核验

### 1.1 jar 里的那串 client_id 是谁的

`C:\pt\p7\gao.dump.txt`（`classes.dex` 的 `dexdump -d` 产物）中 `string@0a69` 完整内容：

```
client_id=76917ccccd4441c39457a04f6084fb2f&redirect_uri=https://alist.nn.ci/tool/aliyundrive/callback&scope=user:base,file:all:read,file:all:write&state=
```

同一个 dex 里还有：

```
open.aliyundrive.com/oauth/users/authorize?client_id=76917ccccd4441c39457a04f608...
open.aliyundrive.com/adrive/v1.0/
```

判定：`redirect_uri` 指向 **`alist.nn.ci/tool/aliyundrive/callback`**，这是 AList 项目注册的第三方应用。按任务书「不得仅凭 JAR 中存在 Client ID 就认定可以直接复用」，结论是 **不可复用**——把它写进 MAZHA 等于冒用他人应用身份，且 AList 侧一旦改回调或撤销应用，MAZHA 会立即全线失效。

### 1.2 官方是否还有「自有应用注册」这条路

| 事实 | 证据 |
|---|---|
| 开发者门户存在 | `GET https://www.alipan.com/developer` → 200，`<title>阿里云盘开发者门户</title>` |
| 门户自带 web client_id | 页面内联 `Global = { auth_endpoint: 'https://auth.aliyundrive.com', client_id: '25dzX3vbYqktVxyX', pds_endpoint: 'https://api.aliyundrive.com' }` |
| OAuth 授权端点仍在服务 | `GET https://open.aliyundrive.com/oauth/users/authorize`（无参）→ **405**（路由存在，需要参数） |
| 根路径不存在 | `GET https://open.aliyundrive.com/` → 404；`GET https://openapi.alipan.com/` → 404 |
| 第三方接入在收紧 | 社区记录：AList 已停止「阿里云盘 Open / 115 Open」授权（[小红书记录](https://www.xiaohongshu.com/discovery/item/684bded6000000002001f5de)） |

门户页面是 SPA，**应用注册与审核状态必须登录阿里云账号后才能看到**，这一步在当前环境不可代做，也不该用抓取/冒充的方式绕过。

### 1.3 授权地址、回调、权限、刷新（能确认的与不能确认的）

| 项 | 结论 | 依据 |
|---|---|---|
| 授权地址 | `https://open.aliyundrive.com/oauth/users/authorize?client_id=…&redirect_uri=…&scope=…&state=…` | dex 字符串 + 端点 405（存在） |
| 回调 URI | **必须与应用注册时填的一致**；AList 用的是 `https://alist.nn.ci/tool/aliyundrive/callback`，MAZHA 需自建回调或使用官方支持的 App 方案 | dex 字符串 |
| 权限范围 | 参考 scope：`user:base,file:all:read,file:all:write`。**MAZHA 只需要 `user:base,file:all:read` 加「转存」所需写权限**，不得擅自扩大 | dex 字符串 + 转存需要 |
| Token 端点 | `https://auth.aliyundrive.com/v2/account/token`（`grant_type=refresh_token`） | dex 字符串（`gao` 的 `merge/a/j.q()`） |
| 刷新规则 / 有效期 | **无法确认**（没有可用的自有 client_id，拿不到真实令牌，不能凭 jar 猜测写死） | — |

**阻断判定**：在拿到 MAZHA 自己的 `client_id`（以及对应回调）之前，OAuth 登录、令牌签发、令牌刷新都无法做真实验证。按任务书要求「没有可合法使用的授权方案，停止该授权实现，记录阻断原因，不绕过限制」，本轮**停止授权实现**。

---

## 二、顺手钉死的一件事：分享直链这条路已经没了

无令牌路由探针（完整结果见 `docs/evidence/source_p7_aliyun/aliyun_route_probe_20261116.json`）：

| 路由 | 状态 | 含义 |
|---|---|---|
| `POST /adrive/v2/file/list` | 401 | 存在，需要令牌 |
| `POST /adrive/v2/file/copy` | 401 | 存在（转存） |
| `POST /adrive/v2/file/get_download_url` | 401 | 存在（自有文件直链） |
| `POST openapi.alipan.com/adrive/v1.0/openFile/list` | 401 | 存在（开放平台） |
| `POST openapi.alipan.com/adrive/v1.0/openFile/getDownloadUrl` | 401 | 存在（开放平台） |
| `POST /adrive/v2/file/get_share_link_download_url` | **410** | **已下线** |
| `POST /adrive/v3/file/get_share_link_download_url` | 404 | 不存在 |
| `POST /adrive/v2/share_link/get_share_token` | 404 | 不存在 |

这条证据决定了架构：**「分享 → 直链」不可能了**，只能是「分享 → 转存到自有网盘 → 自有文件直链」。这也解释了为什么 jar 里同时存在 `file/copy` 与 `get_download_url` 两组调用。

---

## 三、第二阶段：授权与会话管理 —— 未实现（阻断）

- 独立登录入口、官方授权页/二维码、回调、令牌保存、自动刷新、重新授权、退出清除：**全部 NOT_IMPLEMENTED**。
- 原因：无合法 `client_id` / 回调，无法走通一次真实授权；没有真实授权就无法验证保存/刷新/失效逻辑，写了也只是空壳。
- 安全前提也已确认：Keystore 保护需要 `android/` 侧平台通道或新增 `flutter_secure_storage` 依赖，两者都在保护范围内，需要你在任务书里明确授权后再动。

**需要你提供的一项**：MAZHA 自己的阿里云盘开放平台应用（`client_id` + 回调 URI + 审核通过状态）。拿到后第二阶段可以一轮做完。

---

## 四、第三阶段：协议层（不依赖令牌签发）—— 已完成并测试

在 `lib/catvod/aliyun_pan.dart` 追加「已授权会话」层，**不改动** `shareIdOf()` / `shareByAnonymous()`：

| 方法 | 真实路由 | 说明 |
|---|---|---|
| `AliyunSession` | — | `accessToken` / `refreshToken` / `expiresAt`；`expiredAt(now)` 提前 60 秒判过期；`toString()` 刻意不含令牌 |
| `listShareWithSession()` | `POST /adrive/v2/file/list` | 带 `Authorization: Bearer`，解析 `items`，`name`/`file_name` 双键兼容 |
| `copyShareFileToDrive()` | `POST /adrive/v2/file/copy` | 转存分享文件，回传新 `file_id`；无 `file_id` 视为失败，不臆造 |
| `downloadUrlOfOwnFile()` | `POST /adrive/v2/file/get_download_url` | 解析 `url` / `expiration`，空地址抛错 |
| `downloadUrlOfShare()` | —（410 已下线） | 直接抛 `ApiGone`，**不发请求、不回退** |
| `statusCodeOf()` | — | 401→`AccessTokenInvalid`（needsLogin）、403→`Forbidden`、404→`NotFound`、410→`ApiGone`、429→`TooManyRequests` |

错误分类按要求分开：登录失效、分享不存在、无权限、接口下线、网络错误各自有独立 code，不会被统一成「登录失败」。

`test/aliyun_pan_session_test.dart` 8 例（全部离线，令牌用脱敏串 `test-access-token`）：

1. `listShareWithSession` 带 Bearer、body 含 `share_id`/`parent_file_id`、解析 folder/file
2. 401 → `AccessTokenInvalid` + `needsLogin=true`
3. 404/403 与登录失败区分（`needsLogin=false`）
4. `copyShareFileToDrive` 走转存并回传 `file_id`
5. `downloadUrlOfOwnFile` 解析 url + 过期时间
6. `downloadUrlOfShare` 抛 `ApiGone` 且**零请求**
7. 空令牌直接拒绝且零请求
8. 过期判定边界 + `toString()` 不泄漏令牌

结果：`aliyun_pan_session_test`(8) + `aliyun_pan_test`(5) = **13 passed**。

---

## 五、第四阶段与第五阶段：播放器接入、W25 真机 11 项 —— 未执行（阻断）

没有真实 `access_token` ⇒ 拿不到真实列目录、拿不到真实直链 ⇒ 播放器无从接起。**11 项全部 NOT_TESTED，不虚报 PASS。**

已确认可用的部分只有第三轮那条：匿名分享元信息（`shareByAnonymous()`，公开分享 `cwmBZMHz549` 返回真实 `share_name` / `file_infos`）。

---

## 六、门与产物

| 项 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | **238 issues / 0 error**（43 warning，与本批无关的既有告警） |
| `flutter test aliyun_pan + aliyun_pan_session + l10n_keys` | **33 passed** |
| 现有匿名接口测试 | 保持通过（5 例未改） |
| APK（arm64 release） | **18,353,924 B**，SHA256 `C80A288ABE2B75BF6DB137F6F28575D84E86B3FBFD0C07944D2527793461CAA5`，`versionName=0.1.0`，`versionCode=2007`，装机 `2026-11-16 19:57:20` |
| 保护范围 `android/` `pubspec.yaml` `spider/` | 相对 `2692892` diff **0** |
| 真实令牌 | 未产生、未记录、未截图（本批没有任何真实令牌） |

---

## 七、下一步（等你一个决定）

1. **A（推荐）**：你到 https://www.alipan.com/developer 申请 MAZHA 自己的应用，把 `client_id` + 回调 URI + 审核状态给我 → 第二阶段一轮做完（Keystore 存储需要你同时批准 `pubspec.yaml` 或 `android/` 的最小改动）。
2. **B**：不申请应用，改用「阿里云盘官方网页扫码登录会话」（与夸克同构，走用户本人授权的 Cookie/令牌），但这就不是 OAuth，需要你确认接受该形态。
3. **C**：先不做阿里云盘，把第三批顺序让给「开放式站源生态」第一阶段（真读源码 + 差距清单）。

在你回复前我不动授权代码，也不会拿 AList 的 `client_id` 去试一次「能不能用」。
