# P7 第四批：阿里云盘官方网页扫码登录接入

日期：2026-11-17　基线：`2d3abee`（安全存储交付）

## 一、本批做了什么

把「导入 refresh_token」从主入口降级为高级入口，主入口改成 **扫码登录**：

| 文件 | 作用 |
| --- | --- |
| `lib/catvod/aliyun_web_login.dart` | 官方登录页地址、会话 Cookie **名**判定、阻断说明常量（纯函数，可单测） |
| `lib/ui/pan/aliyun_qr_login_view.dart` | 用 Android WebView 装**官方** `mini_login.htm`，二维码由官方页面自己生成/轮询/显示状态 |
| `lib/ui/pan/aliyun_view.dart` | 主按钮「扫码登录」→ 上面这个页面；「导入 refresh_token」降级为 `TextButton`（底层能力保留） |
| `lib/l10n/pan_strings.dart` | 新增 7 个 key × 七语：`pan.qrLogin`/`pan.qrScanHint`/`pan.qrReload`/`pan.qrCancel`/`pan.qrWaiting`/`pan.qrWebLoggedIn`/`pan.qrNoCredential` |
| `test/aliyun_web_login_test.dart` | 8 例：Cookie 名解析、已登录判定、日志脱敏、`loginUrl` 参数、阻断常量 |

**没有做的事（明确）**：不自绘二维码；不伪造 `umidToken`/`uab`/`et`/`pip`；不注入 JS 改登录结果；不借用 AList 的 `client_id`；不依赖任何第三方 OAuth 中转；不把网页「登录成功」当成 MAZHA 会话建立。

## 二、为什么是「官方网页环境」而不是自己拼 HTTP

上一轮（`3a77981`）实测结论：

| 尝试 | 结果 |
| --- | --- |
| `generate.do` 裸请求 | 200，能拿到 `t`/`ck`/`codeContent` |
| `query.do` 带 `t`+`ck` 轮询 | **首次即 `EXPIRED`**，四个变体全一样 |
| 官方 `mini_login.htm` 内联配置 | 含 `"baxiaParamsType":["uab","umid","et","pip"]` |
| `newlogin/umid/get.do` | 404，拿不到官方 umid |

→ 裸 HTTP 拿不到活码。官方页面之所以能出码，是因为它在**真实浏览器上下文**里由阿里自己的 JS 带上风控参数。所以本批把「浏览器上下文」这件事交给系统 WebView，而不是继续猜参数。

## 三、授权交付机制：本批的结论是「阻断」

链路拆开看：

1. **官方网页扫码**（passport）成功后，浏览器里落地的是 **Cookie 会话**（`cookie2`、`_tb_token_` 等），绑定在 WebView 的 Cookie 罐里；
2. MAZHA 的协议层（`lib/catvod/aliyun_pan.dart`）走的是 **Bearer + `x-share-token`**，需要 `access_token`；
3. 换 `access_token` 的唯一官方入口是 `POST https://auth.alipan.com/v2/account/token`，入参 `{refresh_token, grant_type}`；
4. 而 `refresh_token` 的合法来源是 **官方 OAuth 授权码流程**：`openapi.alipan.com/oauth/authorize` → `oauth/access_token`，它要求 **已注册的 client_id**（jar 里那个 `76917ccccd4441c39457a04f6084fb2f` 属于 AList，`redirect_uri = https://alist.nn.ci/tool/aliyundrive/callback`，不可挪用）。

**阻断点**：官方网页登录**不会**把 `refresh_token` 交给第三方客户端。能拿到它的做法只有两种，两种本批都禁止：

- 拦截 passport 轮询响应里的 `bizExt` 并解出 `refresh_token` —— 这是从页面数据里刮凭据，且依赖未公开结构；
- 复用别人的 `client_id` + 别人的 `redirect_uri` —— 越权使用第三方身份。

所以本批交付的是：**能扫码、能显示官方状态、但不能建立 MAZHA 会话**，并在 UI 上把这句话直接写给用户（`pan.qrWebLoggedIn` / `pan.qrNoCredential`），不制造"已登录"的假象。

## 四、官方支持的替代路径

| 路径 | 说明 | 本批状态 |
| --- | --- | --- |
| A. 申请自有 OAuth 应用 | `https://www.alipan.com/developer` 真实存在，注册后拿到自己的 `client_id` + 回调，即可走 `openapi.alipan.com/oauth/authorize` → `oauth/access_token` → `refresh_token` | 需你本人登录阿里云账号提交，环境内不可代做 |
| B. 高级 · 导入 refresh_token | 与旧 jar 的「請輸入Token」同形态，令牌经 Keystore 保存、自动续期 | 已实现，现降级为高级入口 |
| C. 网页 Cookie 会话直连 | 用 Cookie 调 `api.alipan.com` | 不做：会话短命、需 `x-canary` 网页上下文、且绕开官方授权模型 |

## 五、安全边界

- 只从 Cookie 里读 **名字**；`AliyunWebLoginProbe.namesForLog()` 排序后只输出名字，测试里显式断言不含值片段；
- `debugPrint` 只打 `page=<host> cookies=<names>`；
- 令牌存取仍走 `secure_store.dart` → `aliyun_token_store.dart`（单键 `aliyun.session.v1`，不存 `access_token`）；
- 退出走 `clear()`，含旧键清理。

## 六、测试

```
flutter test test/aliyun_web_login_test.dart test/aliyun_auth_test.dart \
             test/aliyun_pan_test.dart test/aliyun_pan_session_test.dart \
             test/l10n_keys_test.dart
→ All tests passed! (+56)
flutter analyze lib --no-pub → 239 issues / 0 error
```

## 七、APK 与真机

- APK（最终版）：`18,415,716 B`，SHA256 `BF2DA3B8EA5D9CFA7A32FD1EF77A55DCF11A2BCEC554328A06B4A8BE80F82056`，`versionCode=2011`，`flutter build apk --release --target-platform android-arm64`
- 装机：`adb install -r --user 0` → `Success`，`lastUpdateTime=2026-11-17 11:05:06`
- 中间版本 2010（`18,415,608 B` / `A980F4BF…`）只用于暴露并修正下面的误判，未作为交付版本。

真机 12 项见第八节表格；**扫码页之后的部分依赖用户本人扫码**，未发生的行为一律 NOT_TESTED。

## 八、W25 验收矩阵

| # | 项目 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 打开扫码登录 | **PASS** | 我的 → 网盘账号 → 阿里云盘 → 扫码登录，页面正常打开 |
| 2 | 官方二维码显示 | **PASS** | 官方 `mini_login.htm` 真实渲染：`扫码登录 / 短信登录 / 账号登录` 三标签 + 官方二维码 + 「请用阿里云盘 App 扫码」`docs/evidence/source_p7_aliyun/p7_aliyun_qr_webview.png` |
| 3 | App 扫码识别 | NOT_TESTED | 未扫码 |
| 4 | 官方确认授权 | NOT_TESTED | 未扫码 |
| 5 | MAZHA 收到真实凭据 | **BLOCKED** | 官方网页不下发 refresh_token（第三节） |
| 6 | Keystore 写入 | NOT_TESTED | 无凭据可写 |
| 7 | 登录状态 | NOT_TESTED | 同上 |
| 8 | 重启保持 | NOT_TESTED | 同上 |
| 9 | 自动刷新 | 由既有 8 例单测覆盖，真机 NOT_TESTED | `aliyun_auth_test.dart` |
| 10 | 退出清除 | 由既有单测覆盖，真机 NOT_TESTED | 同上 |
| 11 | 退出后重启未登录 | NOT_TESTED | 同上 |
| 12 | 高级 · 导入 refresh_token 仍可用 | 代码保留，真机 NOT_TESTED | `aliyun_view.dart` |

## 八·补 一个真机暴露并修掉的误判

2010 版本首次打开二维码页时，底栏错误显示「官方页面已登录」——原因是把 `cookie2` 当成了登录标志。真机日志给出了未登录状态的 Cookie 名单：

```
ALIYUNQR page=passport.aliyundrive.com
cookies=XSRF-TOKEN,_samesite_flag_,_tb_token_,_uab_collina,arms_uid,cna,cookie2,isg,t,tfstk
```

`cookie2`、`_tb_token_`、`XSRF-TOKEN` 在**未登录**的 passport 页就已经下发。修正：

- `sessionCookieNames` 只保留登录后才出现的 `LOGIN-TOKEN`、`__cn_logon__`、`csg`；
- 新增 `preLoginCookieNames` 记录这批"未登录也存在"的名字；
- 测试新增一条用真机 Cookie 串断言 `looksAuthorized == false`。

2011 版本复测：底栏正确显示「请用阿里云盘 App 扫描官方二维码，并在手机上确认」，不再误报已登录。

## 九、结论

扫码这一步**不再是自己造码**，而是把官方页面装进 WebView；但「扫码之后拿到可持久化凭据」这件事，在没有自有 OAuth 应用的前提下**做不到**，这不是实现没写完，而是官方授权模型不向第三方客户端下发 `refresh_token`。

要继续往下走，只剩路径 A（你注册应用）或路径 B（高级导入）。
