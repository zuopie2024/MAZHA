# P7 第二批：夸克 / UC / 百度 扫码链路核实矩阵

日期：2026-11-16　基线：`802108e`　约束：原始 jar 只读、不重打包、不写入真实凭据。

评级口径：
- **CONFIRMED**：有可执行的接口/代码/实测响应（给出文件:行 或 原始响应）；
- **INFERRED**：只有域名、类名或上下文线索，能推断方向但拿不到协议细节；
- **UNKNOWN**：没有证据，不编造。

## 矩阵

| 能力 | 夸克 | UC | 百度 |
| --- | --- | --- | --- |
| 二维码生成 | **CONFIRMED**（MAZHA 自有实现，jar 侧 UNKNOWN） | **UNKNOWN** | **UNKNOWN** |
| 轮询接口 | **CONFIRMED**（MAZHA 自有实现） | **UNKNOWN** | **UNKNOWN** |
| 成功回调 | **CONFIRMED**（票据 → Cookie 落盘） | **UNKNOWN** | **UNKNOWN** |
| 失效/超时处理 | **CONFIRMED**（150s 提示 + expired 自动换码） | **UNKNOWN** | **UNKNOWN** |
| 统一 UI 接入 | **CONFIRMED**（`showQuarkTvLogin`，已接到「我的 → 网盘账号」） | **UNKNOWN**（无实现可接） | **UNKNOWN**（无实现可接） |

## 1. 夸克（对照基线，不重写）

`lib/catvod/quark_login.dart:1-9` 记录了 2026-10 的实测：

```
POST https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin   {}
  → 200 {"status":2000000,"data":{"members":{"token":"sta3263..."}}}
GET  https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken?token=<token>
  → 200 {"status":50004001,"message":"Query result is empty"}   // 尚未扫码，接口正常
```

链路映射：

| 能力 | 实现 | 证据 |
| --- | --- | --- |
| 生成 | `QuarkLogin.requestToken()`（`quark_login.dart:59`）取 `data.members.token` | 代码 + 注释里的实测响应 |
| 轮询 | `QuarkLogin.poll(token)`（`:89`）→ `status==2000000` 取 `service_ticket` | 同文件 `:103-124` 的分支：`50004001`=未扫码、`50004xx`=已扫待确认、其它=过期 |
| 成功回调 | 票据回传 UI（`quark_tv_login_view.dart:111-125` 的 `poll` 分支 `confirmed`） | 代码 |
| 失效/超时 | 轮询定时器 2s（`:91`）、150s 提醒（`:93-95`）、`expired` 自动换码（`:120-122`） | 代码 |
| 统一 UI | `showQuarkTvLogin`（`quark_tv_login_view.dart:655`），入口「我的 → 网盘账号」 | 真机截图 `docs/evidence/source_p7_pan_login/p7_quark_login_only.png` |

结论：夸克这条链**已经是可用的真实实现**，本轮只作为对照，不改协议、不重写。

## 2. UC（UNKNOWN）

jar 内只有两处字符串，且都是域名：

```
fallback.dump.txt:70580  const-string v6, "https://drive.uc.cn"
fallback.dump.txt:83184  const-string v8, "drive.uc.cn"
```

- 没有 `uc.cn` 的登录/二维码/票据端点；
- `spider/Uc` 类存在，但方法体里看不到 `https://.../api/...` 之类的授权调用（对照夸克：MAZHA 侧有完整端点，jar 侧则因加密无明文）；
- 因此：UC 的二维码生成、轮询、回调、过期处理**全部 UNKNOWN**，不写接口、不猜参数。

若要推进，需要一条真实 UC 分享链接 + 抓取其网页端请求，才能从「域名级」升到「协议级」。

## 3. 百度（UNKNOWN）

```
gao.dump.txt:2403  const-string v10, "pan.baidu.com"   // 出现在 AList 的 playerContent 分支
```

- 仅此一处，且是「识别百度分享」的分支，不是授权链路；
- 没有 `passport.baidu.com`、`pan.baidu.com/rest/2.0/xpan`、`bdstoken`、`BDUSS` 等关键串；
- 因此百度扫码链**全部 UNKNOWN**。

## 4. 阿里云盘（非 DOCX 三家，但本轮已有实测，供参考）

| 能力 | 结论 | 证据 |
| --- | --- | --- |
| 二维码生成 | **CONFIRMED（jar 内）** | `gao.dump.txt:166539` `passport.aliyundrive.com/newlogin/qrcode/generate.do?appName=aliyun_drive&fromSite=52` |
| 轮询 | **CONFIRMED（jar 内）** | `gao.dump.txt:165975` `.../qrcode/query.do?...` |
| 成功回调 | **CONFIRMED（jar 内）** | `gao.dump.txt:169779` `https://auth.aliyundrive.com/v2/account/token` + `refresh_token` |
| 失效/超时 | INFERRED | jar 内未见明确过期分支，只有 `query.do` 的状态字段 |
| 匿名分享元信息 | **CONFIRMED（实测）** | `docs/evidence/source_p7_aliyun/aliyun_share_anonymous_ok.json` |
| 匿名列目录/直链 | **FAIL（实测）** | `aliyun_file_list_anonymous.json` → `AccessTokenInvalid` |

## 5. 结论与下一步

1. **夸克**：已具备完整链路，可直接作为「统一扫码展示层」的样板；
2. **UC / 百度**：本轮只有域名级线索，协议 UNKNOWN。按 DOCX 要求「不得编造接口」，两家保持未接入；
3. 要推进 UC/百度，最小必要证据是：一条真实分享链接 + 其网页端授权请求（二维码 generate/query 的 URL、参数、返回结构）。这一步需要联网抓取，且不涉及账号凭据；
4. 三家均未把「二维码显示成功」当成播放通过——播放闭环仍以真实直链 + 播放器起播为准。