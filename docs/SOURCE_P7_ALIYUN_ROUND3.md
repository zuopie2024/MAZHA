# P7 第三轮：阿里云盘真实接口验证（匿名分享 → 文件信息 → 下载地址）

日期：2026-11-16　基线：`802108e`　范围：只读、不重打包、不写入任何账号凭据。

## 0. 一句话结论

| 问题 | 结论 | 证据 |
| --- | --- | --- |
| 公开分享能否匿名获取真实文件信息？ | **能，但只到一级** | `get_share_by_anonymous` 实测返回真实 `share_name` / `file_infos` |
| 是否能够取得真实下载地址？ | **不能（匿名）** | `file/list` 返回 `AccessTokenInvalid`；token 端点已下线 |
| 下载地址是否需要登录或授权？ | **需要** | 同上，服务端要求 `access_token` |
| 地址是否有有效期、刷新机制？ | 未测（拿不到地址） | 登录后才能验 |
| `cloud_drive.dart` 能否承接？ | 部分：分类与登录态容器可承接，**列目录/直链需新增** | 代码阅读：`kindOf` 已识别 aliyun，无分享 API |
| 能否形成真实播放闭环？ | **本轮不能**，缺登录令牌这一段 | — |

不把「分享网页能打开」当成接口接通：下面每一条都是接口层实测。

## 1. 匿名元信息：能用（CONFIRMED）

请求：

```
POST https://api.alipan.com/adrive/v3/share_link/get_share_by_anonymous
Content-Type: application/json
Referer: https://www.alipan.com/
X-Canary: client=web,app=adrive,version=v1.0.0
{"share_id":"cwmBZMHz549"}
```

响应（实测，原样，`docs/evidence/source_p7_aliyun/aliyun_share_anonymous_ok.json`）：

```json
{"file_count":1,"share_name":"功夫熊猫 1",
 "file_infos":[{"type":"folder","file_id":"6603ee1eab293c1f78784e7493a917da12106232","file_name":"功夫熊猫 1"}],
 "share_title":"功夫熊猫 1","has_pwd":false,"expiration":"",
 "creator_id":"05f9e79730254147a90738fcbeb5bef3","creator_name":"拳***心", ...}
```

要点：
- 公开分享、无提取码（`has_pwd:false`）、无过期（`expiration:""`）；
- 一级条目 `file_infos` 是**文件夹**，说明「元信息」不含深层目录，更不含直链；
- 同一 `share_id` 在另一个分享上返回 `{"code":"ShareLink.Forbidden"}`（`zF4iZDk7y6J`），说明该接口对失效/受限分享会明确报错，不会伪造。

对照实验：**不带** `X-Canary` 头时仍返回正常结构（`aliyun_share_anonymous_no_canary.json`），所以 `X-Canary` 不是这个接口的硬性门槛（此前一次 `Forbidden` 是分享本身的状态，不是头缺失）。

## 2. 匿名列目录：失败（服务端要求令牌）

```
POST https://api.alipan.com/adrive/v2/file/list
{"share_id":"cwmBZMHz549","parent_file_id":"root","limit":100}
→ {"code":"AccessTokenInvalid","message":"AccessToken is invalid. ErrValidateTokenFailed"}
```

`docs/evidence/source_p7_aliyun/aliyun_file_list_anonymous.json`

## 3. 分享令牌端点：当前版本已下线

```
POST https://api.alipan.com/adrive/v2/share_link/get_share_token
→ {"code":"NotFound","message":"uri(/v2/share_link/get_share_token) not exist"}
```

v3 同样 `not exist`；`openapi.alipan.com` 这两个路径直接 `404`。`docs/evidence/source_p7_aliyun/aliyun_share_token_probe.json`

含义：网页端取分享令牌走的不是这条公开路径（或需要额外客户端凭据）。**没有令牌就拿不到 `file/list` 与 `get_share_link_download_url`**，这一点是实测而不是推测。

## 4. 与 jar 内实现的对照（gao.jar，静态 CONFIRMED）

第二轮已提取的调用链与本轮实测互补：

| jar 内字符串 | 含义 | 与本轮实测的关系 |
| --- | --- | --- |
| `adrive/v3/share_link/get_share_by_anonymous` + `share_id` | 匿名分享信息 | 与实测同一接口 |
| `v2/file/get_share_link_download_url` + `shareId` / `download_url` | 分享内文件直链 | 需令牌，本轮匿名不可达 |
| `https://auth.aliyundrive.com/v2/account/token` + `refresh_token` | 账号令牌与刷新 | 印证「必须先登录」 |
| `https://open.aliyundrive.com/adrive/v1.0/` + `client_id=76917ccc…` | OAuth 客户端流程 | 说明 jar 走的是登录态，而非匿名 |

即：**jar 的做法与实测一致——匿名只到元信息，往下必须登录**。这也解释了为什么旧弹窗要求先扫码选网盘。

## 5. `cloud_drive.dart` 能否承接

| 能力 | 现状 | 结论 |
| --- | --- | --- |
| 分享链接识别（alipan/aliyundrive） | `CloudDriveLink.kindOf` 已返回 `aliyun` | 可承接 |
| 登录态存储 | `CloudDriveStore`（`kinds` 含 `aliyun`） | 可承接 |
| 分享 → 元信息 | 无 | 本轮新增 `lib/catvod/aliyun_pan.dart` |
| 列目录 / 直链 / 刷新 | 无 | 未实现（需令牌） |

新增 `lib/catvod/aliyun_pan.dart`：
- `AliyunPan.shareIdOf(url)` 解析 `alipan.com/s/*`、`aliyundrive.com/s/*`；
- `AliyunPan.shareByAnonymous(shareId)` 调真实接口，返回 `AliyunShareInfo`（含 `hasPwd`/`permanent`/`fileCount`/一级条目）；
- `listShare()` / `downloadUrl()` **匿名时如实抛 `AccessTokenInvalid`，带令牌时抛 `NotImplemented`**，绝不返回伪造地址；
- 错误保留服务端原始 `code`（`ShareLink.Forbidden` / `AccessTokenInvalid`），`needsLogin` 便于上层区分「分享失效」与「需要登录」。

测试 `test/aliyun_pan_test.dart`（5 例，全部离线）：链接解析、真实响应结构解析（含文件夹条目）、`code` 原样透出、匿名列目录/直链必须抛需要登录、空 id 拒绝。

## 6. 结论：闭环缺口在哪

```
分享链接 ──(匿名 ✅)──► 元信息 + 一级条目
                     └─(需 access_token ❌)──► 列目录 ──► 文件 id
                                                   └──► get_share_link_download_url ──► 播放
```

- 匿名段：**已接通并有实测证据**；
- 登录段：缺 `access_token`，缺的原因不是「没想到」，而是服务端拒绝匿名且旧分享令牌端点已下线；
- 因此「真实播放闭环」本轮**未达成**，标注 PARTIAL（元信息 PASS / 列目录 FAIL / 直链 NOT_TESTED / 播放 NOT_TESTED）。

## 7. 下一步（按 DOCX 顺序，不需要用户决策）

1. 阿里云盘登录段：走 jar 同款 OAuth（`open.aliyundrive.com` + `refresh_token`）或扫码登录，拿到 `access_token` 后再验 `file/list` → `get_share_link_download_url` → 播放；这一步必须以**真实账号**为前提，属于用户侧动作；
2. UC / 百度：本轮静态只到域名级证据（见下），接口协议仍 UNKNOWN，不编造；
3. 三家扫码链路矩阵见 `docs/SOURCE_P7_SCAN_CHAIN_MATRIX.md`。