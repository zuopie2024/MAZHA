# P7 阿里云盘旧式二维码登录链路追踪（只读）

- 日期：2026-11-16
- 基线：`main @ b13bcff`
- 范围：只读追踪 `gao.jar`（`android/app/src/main/assets/spiders/gao.jar` → `classes.dex`）里的阿里云盘二维码登录实现，判断它是否已经具备「官方扫码登录 → 可用会话」的能力
- 本轮不做：不写登录界面、不扫码、不提取 Cookie、不实现任何绕过、不改 `android/`、`pubspec.yaml`、`spider/`
- 结论：**A**（旧二维码可以独立完成阿里云盘登录，且凭据形态与 MAZHA 现有 `aliyun_pan.dart` 会话层一致，优先复用该链路）— 见第 8 节的确认边界

---

## 1. 结论（A/B/C/D）

| 选项 | 判定 | 依据 |
| --- | --- | --- |
| A 旧二维码可独立完成登录并取得可用会话 | **命中**（代码层 confirmed，端到端仍需一次真实扫码） | 二维码是阿里云盘 passport 官方网页登录（`appName=aliyun_drive&fromSite=52&appEntrance=web`）；token 交换走 `auth.aliyundrive.com/v2/account/token`，请求体只有 `refresh_token` + `grant_type`，**没有任何第三方 client_id / client_secret**；随后用该 access_token 调 `api.aliyundrive.com/adrive/v2/*` |
| B 只能登录、凭据不能用于文件 API | 不成立 | `j.b()` 就是用同一个 access_token 去调 `file/list`、`file/copy`、`file/get_download_url`、`adrive/v2/batch` 的 |
| C 实际依赖 AList OAuth 应用 | 不成立 | AList 的凭据是另一条链路（`open.aliyundrive.com/oauth/users/authorize?client_id=76917ccccd4441c39457a04f6084fb2f&redirect_uri=https://alist.nn.ci/tool/aliyundrive/callback`，`gao.dump.txt` `string@0a69`）；二维码链路里没有出现该 client_id |
| D 只是弹窗展示、没有完整登录实现 | 不成立 | 生成 → 轮询（1 秒）→ 取凭据 → 换 access_token → 调文件接口，四段都有可执行字节码 |

一句话：**这条二维码是阿里云盘自己的网页扫码登录，不是第三方应用授权**；登录得到的 refresh_token 喂给消费者 token 接口换 access_token，正是 MAZHA 协议层现在缺的那一环。

---

## 2. 旧式弹窗的定位

### 2.1 应用里那个三选一弹窗不属于这两个 jar

- 对 `lib/**`、`android/**` 全文搜索 `选择任意网盘扫码后即可播放`、`夸克扫码登录`、`优汐扫码登录`、`嘟嘟扫码登录` → 0 命中（`lib/catvod/catvod_models.dart:11/18/19` 仅有无关键注释）。
- 对 `fallback.dex`（1,643,820 B）与 `gao.dex`（1,156,116 B）做 UTF-8 / UTF-16 字节级扫描 → 四个串均不存在。
- 结论（observed）：该弹窗由**订阅下发的第三方 spider jar** 里的 `Pan.proxyInput()` / `proxyDrive` 路径创建，MAZHA 既改不了它的布局，也无法从中复用。

### 2.2 阿里云盘扫码对话框在 `gao.jar` 里是另一套实现

`Lcom/github/catvod/spider/merge/a/j` 的「Token」对话框（`gao.dump.txt` 166522–166700）：

```
AlertDialog.Builder.setTitle("請輸入Token")   // string@0e51
        .setView(customView)                  // 分支 0 = ImageView(二维码)
        .setNeutralButton("QRCode",  merge/a/g)   // 重新生成二维码
        .setNegativeButton(取消, …)
        .setPositiveButton(确定, merge/a/h)       // 手填 token
        .show()
```

- `merge/a/g.onClick`（166677，`10bfb0`）：`j.d()` 关对话框 → `new merge/a/f(j, 0)` → `Init.execute(...)` → 走分支 0（生成二维码）。
- `merge/a/h.onClick`（166752，`10bffc`）：读 `EditText.getText().toString()` → `j.d()` → `new merge/a/b(j, text, …)` → 手动 token 路径。
- 也就是说：**同一个对话框既是「贴 token」入口，也是「扫码登录」入口**；扫码不是独立页面。

---

## 3. 二维码归属判定

| 判据 | 观察 |
| --- | --- |
| 域名 | `passport.aliyundrive.com`（阿里云盘 passport） |
| 参数 | `appName=aliyun_drive&fromSite=52&appEntrance=web&isMobile=false&lang=zh_CN` |
| 是否有 client_id | 生成/轮询 URL 里**没有** `client_id`；`j.f()` 请求头只有 `User-Agent` + `Referer` |
| 与 AList 关系 | AList 走 `open.aliyundrive.com/oauth/users/authorize?client_id=76917…`，回调 `alist.nn.ci`；两者域、参数、凭据形态都不同 |
| 结论 | 阿里云盘官方网页扫码登录（对应网盘自己 Web 端的「扫码登录」），非 AList、非其它第三方应用授权 |

---

## 4. 完整调用链（含 dex 行号）

### 4.1 生成二维码

`Lcom/github/catvod/spider/merge/a/f;.run:()V`（class 166187，方法 166521）

```
case 0:
  GET https://passport.aliyundrive.com/newlogin/qrcode/generate.do
      ?appName=aliyun_drive&fromSite=52&appName=aliyun_drive&appEntrance=web
      &isMobile=false&lang=zh_CN&returnUrl=&bizParams=&_bx-v=2.2.3     // string@0a6a, 10bd8e
  → merge/A/u.k(url, HashMap)                 // HTTP GET
  → merge/c/e.g(String)                        // JSON 解析
  → .c() / .d()                                // 取 content.data
  → new merge/a/c(j, String, merge/c/e)        // 拉二维码图 + 起轮询
  → Init.run(Runnable)
```

### 4.2 轮询扫码状态

`Lcom/github/catvod/spider/merge/a/b;.run:()V`（方法 165954，反汇编 `10bac4`）

```
case 0:
  GET https://passport.aliyundrive.com/newlogin/qrcode/query.do
      ?appName=aliyun_drive&fromSite=52&_bx-v=2.2.3                  // string@0a6b
  → u.g(url, HashMap, HashMap)
  → merge/c/e.g → .c().d().f()                 // boolean：是否已确认
  → Base64.decode(node.c(), 0)                 // 确认后才走
  → new String(bytes) → merge/A/T.c(String, Class)
  → merge/c/a 模型 → .a() → .b()               // 取出凭据字符串
  → merge/a/j.s(String)                        // 交给会话对象

case 1 (轮询注册):
  Executors.newScheduledThreadPool(1)
  scheduleAtFixedRate(new merge/a/b(j, data, 2), 1, 1, TimeUnit.SECONDS)   // 每秒一次

case 2 / 其它:
  u.k(url, null) → j.s(String)                 // 手填 token 路径
```

### 4.3 写入会话并换 access_token

`merge/a/j.s:(Ljava/lang/String;)V`（170225）

```
f.c().e(token)                     // 存进配置字段（后面 q() 当 refresh_token 用）
SpiderDebug.log("Token:" + token)  // ⚠ jar 自己把令牌打进日志
u.j("Token:" + token)
this.q()                           // 立刻换 access_token
this.u()                           // 刷新 UI
```

`merge/a/j.q:()Z`（169741，`10d018`）

```
refreshToken = f.c().c()
JsonObject { "refresh_token": refreshToken, "grant_type": "refresh_token" }
POST https://auth.aliyundrive.com/v2/account/token      // j.p(...)
→ Gson → merge/c/p → f.f(accessToken 等)
```

`merge/a/j.p:(String, JsonObject)String`（167482）+ `merge/a/j.f:()Ljava/util/HashMap;`（167056）

```
if (!url.startsWith("https")) url = "https://api.aliyundrive.com/" + url
headers = f()   // 只有 UA(Chrome/122) 与 Referer: https://www.aliyundrive.com/
u.f(url, body, headers)
```

→ **没有任何 client_id / client_secret / X-Canary**，这是消费者（Web）token 接口的用法。

### 4.4 用会话调文件接口

`merge/a/j.b:(String,String,boolean)String`（167768）

```
if (!url.startsWith("https")) url = "https://api.aliyundrive.com/" + url
headers = f()
if (path.contains("file/list")) headers.put("x-share-token", merge/c/o.e())
headers.put("X-Canary", "client=Android,app=adrive,version=v4.3.1")
// 同一个方法里现场拼授权头（gao.dump.txt 168552 / 10c8d4 起）：
//   stringBuilder = token_type + " " + access_token        // merge/c/p.d() + " " + merge/c/p.b()
//   headers.put("authorization", stringBuilder.toString())  // 小写键，值形如 "Bearer eyJ…"
u.f(url, body, headers)
// 失败 → j.q() 续期 → 重试一次
```

> 同文件里还有**第二个**请求构造器（169418 / `10ce64`），基址是 `https://open.aliyundrive.com/adrive/v1.0/`，授权头取自 `c.b().b()`（另一套 open token）。它属于 AList/open API 那条链路，**不是**扫码登录得到的消费者会话，两者不要混用。

调用的路径包括 `adrive/v2/file/list`、`adrive/v2/file/copy`、`adrive/v2/file/get_download_url`、`adrive/v2/batch`（`file/delete` 清理），以及分享元信息与转存。

### 4.5 落盘（jar 自身行为，MAZHA 不照抄）

`merge/c/a.run()` 内部：`merge/o/c.g("aliyun")` 取文件 → `FileOutputStream` → 写 `merge/c/c.toString()` 字节。

→ **refresh_token 明文存在一个名为 `aliyun` 的文件里**，而且 `s()` 还会把 token 打到 logcat。这是第三方 jar 的做法，MAZHA 侧必须换成 Keystore 保护存储。

---

## 5. 凭据类型与生命周期

| 项 | 结论 | 证据 |
| --- | --- | --- |
| 扫码成功后拿到什么 | 一个凭据字符串（jar 直接当作 **refresh_token** 使用） | `j.s()` 写入 → `j.q()` 读同一字段做 `refresh_token` |
| 是否给 Cookie | 否，代码路径里没有任何 Cookie 存取 | 全程只处理 token 字符串 |
| 是否给 authorization code | 否 | 没有 code→token 交换，直接 refresh_token |
| access_token 来源 | `POST https://auth.aliyundrive.com/v2/account/token`，`grant_type=refresh_token` | `j.q()` |
| 有效期 | jar 没有过期时间字段、没有定时续期；只在请求失败时 `q()` 续一次并重试 | `j.b()` 尾部 |
| 退出/失效 | 清掉配置里的该字段（等价于删除 `aliyun` 文件）；refresh_token 失效后只能重新扫码 | `merge/a/j.d()` 关闭对话框 + 配置写入 |
| 风险 | jar 把 token 明文落盘 + 打日志 | 4.5 |

---

## 6. 这些凭据能否用于 MAZHA 现有接口

| 接口 | 能否使用 | 依据 |
| --- | --- | --- |
| `POST /adrive/v2/file/list` | 能（代码层 confirmed） | `j.b()` 同一条链路、同一 access_token；分享列表另带 `x-share-token` |
| `POST /adrive/v2/file/copy`（转存） | 能（代码层 confirmed） | 同上，转存后拿自有 `file_id` |
| `POST /adrive/v2/file/get_download_url` | 能（代码层 confirmed） | 同上 |
| 直接取分享文件直链 | **不能** | `/adrive/v2/file/get_share_link_download_url` 已 **410**（`aliyun_route_probe_20261116.json`），架构只能是「分享 → 转存 → 自有文件直链」 |
| 未登录/匿名 | 只能拿一级元信息 | `share_link/get_share_by_anonymous` 可用；`file/list` 返回 `AccessTokenInvalid`（已在前几轮实测） |

**注意**：以上三行是「代码层 confirmed」——字节码确实是这么调的；但 access_token 是否被服务端接受，还需要**一次真实扫码**才能升级为端到端 confirmed。本轮按任务要求没有扫码，不把推断写成已实现。

---

## 7. 端点实测（未扫码、无凭据）

- `GET generate.do…`（带 UA/Referer）→ **200**，`content.data` 键：`t`、`codeContent`、`ck`、`resultCode`、`processFinished`；`resultCode=100`；`codeContent` 以 `https://passport.aliyundrive.com/qrcodeC…` 开头。
- 只带 `t` 或只带 `ck` 调 `query.do` → 返回 HTML（不是 JSON）→ 两个参数缺一不可。
- `t + ck` → `{"content":{"data":{"qrCodeStatus":"EXPIRED","resultCode":100},"status":-1,"success":false}}`。
  - 状态枚举观察到的取值：`NEW` / `SCANED` / `CONFIRMED` / `EXPIRED`。
  - 确认后才会出现 `bizExt`；本轮未扫码，**不臆造其字段**。
- 证据：`docs/evidence/source_p7_aliyun/aliyun_qr_login_probe_20261116.json`（已脱敏：不含 `t`、`ck`、二维码内容、任何 token）。

---

## 8. 还需要一次真实扫码才能确认的两件事

1. `bizExt` 的真实结构，以及 jar 从 base64 里取出的到底是不是 refresh_token 本体（现在是「字节码行为推断」，标 **inferred**）。
2. 用该 access_token 调 `/adrive/v2/file/list` 是否 200（现标 **代码层 confirmed**，端到端 **inferred**）。

验证方法（下一轮，需要用户本人扫码，执行侧只记录状态码与字段名）：
1. 在**只读演示脚本**里请求 `generate.do`，把 `codeContent` 渲染成二维码；
2. 用 `t + ck` 每秒 `query.do`，只记录 `qrCodeStatus` 变化；
3. 状态到 `CONFIRMED` 后，取 `bizExt` 的**键名**（不落值），按 jar 的方式 base64 解开，确认是否含 refresh_token；
4. 用该 refresh_token 调 `auth.aliyundrive.com/v2/account/token`，只记录 HTTP 状态与返回字段名；
5. 用得到的 access_token 调 `/adrive/v2/file/list`（`parent_file_id=root`），只记录状态码与 `items` 数量；
6. 全程不把 token / cookie / 二维码内容写进日志、截图、报告或 Git。

---

## 9. 下一步实施方案（本轮不写界面）

1. **会话模型**：新增 `AliyunQrSession`（`refreshToken` 加密保存、`accessToken` 内存态、`expiresAt`），复用现有 `AliyunSession` 结构；存储走 Keystore（`flutter_secure_storage` 或等价方案，需确认 `pubspec.yaml` 里已有依赖，没有则先报预算，不擅自加包）。
2. **登录流程**：`generate → 展示二维码 → 1 秒轮询 → CONFIRMED → 取 refresh_token → token 交换`，失败态区分「二维码过期 / 已取消 / 网络」。
3. **协议层**：直接复用 `aliyun_pan.dart` 的 `listShareWithSession` / `copyShareFileToDrive` / `downloadUrlOfOwnFile`（已在 `89ac955` 落地并有 8 条测试）。
4. **播放链路**：转存 → `get_download_url` → 交给现有播放器；过期重取。
5. **合规边界**：不复制 jar 的「明文落盘 + 打日志」做法；不冒用 AList 的 client_id；只使用用户本人账号的扫码结果。

---

## 10. 证据清单

| 文件 | 内容 |
| --- | --- |
| `docs/evidence/source_p7_aliyun/aliyun_qr_login_probe_20261116.json` | 生成/轮询实测（脱敏）、状态枚举、缺失参数对照 |
| `docs/evidence/source_p7_aliyun/aliyun_route_probe_20261116.json` | 无令牌路由矩阵（401/410/404） |
| `C:\pt\p7\gao.dump.txt`（本地，不入库） | `dexdump -d` 反汇编，含第 4 节引用的全部行号 |

dex 反汇编命令：

```
D:\dev\android-sdk\build-tools\36.0.0\dexdump.exe -d classes.dex > gao.dump.txt
```

`classes.dex` 从 `gao.jar` 解出（jar 未改动，SHA256 仍为 `646c5449e06bceea84eac4f42341a887187c4f09cfcb038820418719a898669f`）。

---

## 11. 本轮改动与状态

- 代码改动：**无**（未动 `lib/` 任何逻辑，未新增界面）。
- 新增文档：本文件 + 1 个脱敏证据 JSON。
- 保护范围：`android/`、`pubspec.yaml`、`spider/` 相对 `2692892` diff 0。
- 待办：真实扫码确认（第 8 节）→ 通过后才决定是否连 OAuth 自有应用一起做。
