# P7 生态对标与方案分级（第一阶段：盘点与架构识别）

日期：2026-11-17　基线：`ea39cea`（versionCode 2022）

本文件回答三件事：成熟项目**真实**怎么登录/取凭据、各方案属于 A–E 哪一档、
MAZHA 现有实现与它们的差距。所有"已读源码"的判断都标了来源；没有读到的写 **UNVERIFIED**，
不用 README 的功能介绍代替实现证据。

---

## 一、方向纠正（阿里云盘）

| 结论 | 依据 |
| --- | --- |
| 个人开发者 OAuth 不再作为默认路线 | 用户告知：2025-07-01 起个人申请暂停、企业需联系官方 |
| 网页扫码只产 Cookie，换不到 refresh_token | 第四批实测（`docs/SOURCE_P7_ALIYUN_WEB_QR.md`） |
| 自建 OAuth 需要已注册应用 | `POST https://openapi.alipan.com/oauth/access_token` → `AppNotExists`（`docs/evidence/source_p7_aliyun_oauth/p1_token_probe.json`） |
| 已有 OAuth 代码保留为**备用** | `lib/catvod/aliyun_oauth.dart`、`test/aliyun_oauth_test.dart`、`test/aliyun_oauth_store_test.dart` 均未删除，界面入口保留「OAuth 应用（需本人注册）」 |
| 扫码 Drawer / 原生二维码 / Keystore 保留 | `lib/ui/pan/pan_qr_login_drawer.dart`、`lib/ui/pan/aliyun_qr_login_view.dart`、`lib/catvod/secure_store.dart` 未改 |

---

## 二、成熟项目真实登录方式（逐个读代码，非 README）

| 项目 | 最新提交 | 登录凭据来源 | 是否依赖开发者应用 | 是否依赖作者中转 | 许可证 |
| --- | --- | --- | --- | --- | --- |
| OpenListTeam/OpenList | `de1cdb3` 2026-11-16 | `refresh_token`（`drivers/aliyundrive/util.go` 的 `refreshToken()`：`POST https://auth.alipan.com/v2/account/token`，body 只有 `refresh_token` + `grant_type`） | 否 | 否 | AGPL-3.0 |
| messense/aliyundrive-webdav | `00caff6` 2026-02-20（2025-05-10 `8d9dfa8` 把 backend 重写为 Rust） | 早期 Python 版：二维码走作者自建中转 `aliyundrive-oauth.messense.me`，再换 refresh_token；Rust 版登录路径 **UNVERIFIED**（需要重读 `backend/` 源码） | 二维码路径需要（注册客户端在中转侧） | 是 | MIT |
| tickstep/aliyunpan | `d05d19a` 2026-09-07（v0.4.0） | 二维码走作者自建 `{webHost}/auth/tickstep/aliyunpan/token/qrcode/...`，refresh_token 本机 AES 解密 | 中转侧需要 | 是 | Apache-2.0 |
| FongMi/CatVodSpider | `ab5b005` 2026-11-13 | 不含网盘登录；提供 Java / Python / QuickJS / WASM 爬虫运行时与 `catvod-api.jar` | 否 | 否 | 见仓库 |
| FongMi/TV | **UNVERIFIED**（本轮未拉取源码，仅从 CatVodSpider 提交信息确认二者共用 `quickjs-wrapper` 与 `catvod-api.jar`） | — | — | — | — |
| WebHomeTV / digfaq-tvbox | **UNVERIFIED**（本轮未取到可信仓库与源码） | — | — | — | — |

> 说明：不复用 AList 的 `client_id=76917ccccd…`（`redirect_uri=https://alist.nn.ci/...`），
> 不冒用 redirect_uri，不伪造 Baxia 参数（`uab/umid/et/pip`），不把网页 Cookie 当 Bearer —— 这些边界未变。

---

## 三、阿里云盘方案分级

| 档 | 方案 | 判定 | 依据 |
| --- | --- | --- | --- |
| A | 不需要个人开发者应用的官方授权 | **不存在**（截至本轮实测） | 官方网页只下发 Cookie；开放平台换 token 必须已注册应用 |
| B | 导入用户已有合法凭据（refresh_token） | **可落地**，已实现 | `lib/catvod/aliyun_auth.dart`（`auth.alipan.com` → 回落 `auth.aliyundrive.com`）、`AliyunView` 的高级导入入口、Keystore 存储 |
| C | 依赖第三方中转 | **不采用** | webdav/tickstep 的中转会把 refresh_token 交给作者服务器，凭据离开设备；自建中转需先有应用 |
| D | 必须取得当前无法申请的应用 | **暂停** | 个人申请已暂停；用户没有可用凭据 |
| E | 只有分享解析/元数据 | 已实现但不构成闭环 | `AliyunPan.shareByAnonymous` 只能拿一级元信息；列目录/直链需 token |

**结论**：阿里云盘当前唯一能闭环的是 B（用户已有 refresh_token）。这条已在产品里，且不需要用户跑开发者后台。

---

## 四、MAZHA 现状 vs 成熟实现

| 能力 | MAZHA 现状 | 差距 |
| --- | --- | --- |
| 订阅抓取 | `CatVodRepository._getText`（`okhttp/3.15` UA、一次重试） | 无超时分级、无 HTTP/HTTPS 失败区分 |
| 格式识别 | JSON 直解 / 注释剥离 / base64（图片马）/ 网页抽链（单层） | **本轮补齐**：`lib/config/subscription_crawl.dart` 统一识别 + 递归 |
| 递归订阅 | 只有「抽链接试一次」 | **本轮补齐**：`urls` / `proxy` / HTML 三层递归、去重、限深限量 |
| 多订阅合并 | `parsedConfigProvider` 合并最多 8 条，key 冲突先到者胜 | 已具备 |
| 依赖解析 | spider 相对路径解析在 `_parseConfigText`；jar 由内核下载加载 | 依赖清单**本轮补齐**（`dependencies`），实际下载仍归内核 |
| 站源运行时 | 内核 `CatVodApi` + `maccms.dart` 兜底；C#/JS 站源由 jar 内实现 | 无自建 DRPY/QuickJS 运行时（依赖 jar） |
| 聚合搜索 | `aggregate_search_coordinator.dart`（29 KB）+ `source_health.dart`（40 KB）+ 搜索页 | 已具备并行/超时/健康度，本轮未改 |
| TMDB | `tmdb_client.dart`（33 KB）+ `tmdb_linkage_test`（language/region/image_language 联动 4 例） | 已具备语言/地区联动，未整体替换 |

---

## 五、可直接移植的模块清单

| 模块 | 来源 | 许可 | 移植方式 | 状态 |
| --- | --- | --- | --- | --- |
| 刷新令牌换会话（`auth.alipan.com/v2/account/token`） | OpenList `drivers/aliyundrive/util.go` | AGPL-3.0 | 已按协议重写为 `aliyun_auth.dart`（不复制代码，只复用协议事实） | 已完成 |
| 分享 → 转存 → 自有文件直链 | OpenList（`copy` + `get_download_url` 链路） | AGPL-3.0 | `aliyun_pan.dart` 已有 `copyShareFile` / `downloadUrlOfOwnFile`（consumer 版），开放平台版待应用凭据 | 部分完成 |
| 递归订阅发现 | 无直接来源，按 CatVod 配置语义自建 | — | `lib/config/subscription_crawl.dart` | **本批完成** |
| 多语言爬虫运行时（Java/Python/QuickJS/WASM） | FongMi/CatVodSpider `ab5b005` | 见仓库 | 需要 Android 侧 JNI/QuickJS 宿主，MAZHA 目前完全依赖 jar | 未开始（评估中） |

---

## 六、本批实际改动

- 新增 `lib/config/subscription_crawl.dart`：格式识别（TVBox / urls 索引 / base64 / HTML）、递归发现、去重、限深（2）限量（8/12）、来源保留（`siteSources`）、依赖收集。
- `lib/catvod/catvod_repository.dart` 的 `parse()` 改走发现层，失败再退回旧路径（错误信息不变）。
- 新增 `test/subscription_crawl_test.dart` 12 例，全部通过。
- 阿里云 OAuth 相关代码、扫码 Drawer、Keystore 一律未动。

## 七、未完成项（如实）

1. FongMi/TV、WebHomeTV、digfaq/tvbox 的源码级核对：**UNVERIFIED**。
2. aliyundrive-webdav 的 Rust backend 登录路径：**UNVERIFIED**（Python 版结论不能直接套用）。
3. 真实外部订阅（`http://tvbox.xn--4kq62z5rby2qupq9ub.top/`）的端到端导入与站源矩阵：**NOT_TESTED**（本轮只做了离线单元验证）。
4. 网盘聚合搜索、TMDB 数据层整体替换：未开始。
