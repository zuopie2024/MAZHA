# SOURCE-P7 外部订阅真实导入与站源生态兼容性验证

基线：`fda1a42`（`a74af9f` 为发现层实现，`4825953`/`fda1a42` 为文档与真机证据）。
本批目标不是继续扩解析代码，而是**用真实设备网络与真实站源**验证发现层、规则分类与公共运行时，
并修掉现场暴露的公共层缺口。

---

## 一、外部订阅真实导入（第一阶段）

样本：`http://tvbox.xn--4kq62z5rby2qupq9ub.top/`（用户指定，未替换成其它源）。

### 1.1 真实网络响应

| 项 | 设备实测（`/system/bin/curl`，UA `okhttp/3.15`） | Windows 侧对照 |
| --- | --- | --- |
| 最终状态 | `200` | `200` |
| 重定向 | 1 次（`302` → `200`） | 1 次 |
| `Content-Type` | `image/jpeg` | `image/jpeg` |
| 字节数 | `34,815` | `34,815` |
| 正文实际类型 | JSON（`{` 在 offset 0，`}` 在 33204） | 同 |
| 耗时 | ≈1.02 s | ≈0.9 s |

结论：这是**「图片马」订阅**——服务器用 jpg 的 MIME 发 JSON。发现层不依赖 `Content-Type`，
只看正文能否解出 `sites` / `urls`，所以能正确识别为 `tvboxJson`。
原始响应已留档：`docs/evidence/source_p7_subscription_crawl/subscription_root_response.bin`
（34,815 B，SHA256 `7EB53686C7AD48B107AD4949FA7B6575B24DF1892F49F7484CD9DA357BD82E4E`）。

### 1.2 配置识别结果（真实解析）

| 字段 | 值 |
| --- | --- |
| `sites` | **100** |
| `parses` | 4 |
| `lives` | 2 |
| 顶级 `spider` | `http://oss4liview.moji.com/thd_file/2026/11/17/ff5af105e608d6389b89d59586515c70.jpg;md5;5a934007fb34ec762c2e7d25dbdc865d`（jar 伪装成 jpg） |
| 顶级其它键 | `wallpaper`、`logo`、`headers`、`doh`、`rules`、`ads` |
| `sites[].type` 分布 | `type=3` × 100（全部内置 spider） |
| `sites[].api` 形态 | `csp_*` × 100（`csp_WexAppV7Guard`×10、`csp_BiliGuard`×7、`csp_NewDouBanGuard`×2，其余 1 个/源） |
| 可搜索站点 | 92 / 100 |

真机解析日志（`/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log`）：

```
SOURCE_03_C crawl nodes=1 fetched=1 sites=100 deps=5
SOURCE_03_C crawl nodes=1 fetched=1 sites=100 deps=5
SOURCE_03_C crawl nodes=1 fetched=1 sites=49  deps=2   ← 另一条订阅（www.饭太硬.cc/tv）
SOURCE_03_C crawl nodes=1 fetched=1 sites=49  deps=2
```

设备「订阅源」页把该样本标为**当前使用**，`我的`页 hero 显示 **143 个站点**（100 + 49 去重后合并）。

### 1.3 递归发现链

| 节点 | 深度 | 格式 | 站点 | 子节点 | 结果 |
| --- | --- | --- | --- | --- | --- |
| `http://tvbox.xn--4kq62z5rby2qupq9ub.top/` | 0 | `tvboxJson` | 100 | 0 | OK |

该样本**没有** `urls` / `proxy`，因此本次真机只覆盖「单层配置」路径；
`urls` / `proxy` / 导航页 / 环形引用等分支由 `test/subscription_crawl_test.dart` 的 12 例离线覆盖，
**真机递归状态 = NOT_TESTED**（不虚构通过）。

### 1.4 重复 / 循环 / 失效 / 超时 / 冲突

- 重复与循环：由 `visited` 集合 + `maxDepth=2` + `maxNodes=8` 保证（真机样本未触发，离线用例覆盖 A→B→A）。
- 失效子节点：本次用第二订阅 `www.饭太硬.cc/tv` 做了对照——设备侧 `curl` 返回 `status=000`（连接失败），
  IDN 正确解析为 `xn--sss604efuw.cc` 后仍失败，属于**网络/DNS 问题而非格式问题**，如实记录。
- 截断：`nodes=1` 远小于 `maxNodes=8`，本样本不存在截断；`maxNodes` 截断行为只有离线用例覆盖。
- 冲突处理：`TvBoxConfig.merge()` 按 `sites[].key` 先到者胜；真机合并后 143 站 = 100 + 49 − 6 个同 key，
  与实现一致（合并发生在 `parsedConfigProvider`，最多 8 条订阅）。

### 1.5 依赖收集（收集 ≠ 可运行）

真机 `deps=5` / `deps=2`。依赖表包含 `spider`（jar）、`js:` 源、`parses[].url`，
本批**新增** `sites[].ext` 里的 http(s) 地址（douban/txt 列表、附加 js）。
依赖仅代表「已收集」，本批没有逐个下载验证可运行性 —— 这部分如实标 **PARTIAL**。

---

## 二、站源能力矩阵（第二阶段）

规则类型分布（真实配置）：

| 运行规则 | 本样本数量 | 状态 |
| --- | --- | --- |
| CatVod / Java Spider（`type=3`，`csp_*`） | 100 | 实测 |
| CMS API（`type=1` JSON） | 0 | NOT_TESTED |
| XML（`type=0`） | 0 | NOT_TESTED |
| DRPY / DRPY2 / DRPY3（`js:`） | 0 | NOT_TESTED |
| QuickJS / Python | 0 | NOT_TESTED |
| XBPQ / XYQ | 0 | NOT_TESTED |
| XPath / JsonPath | 0 | NOT_TESTED |

> 说明：这批外部订阅是「纯内置 spider」生态，因此本批能真实覆盖的只有 Java 运行时一类；
> 其它类型标 NOT_TESTED 而不是按 README 猜覆盖率。

### 2.1 逐项能力（以真实聚合搜索与真机观感为准）

| # | 能力 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 配置识别 | PASS | 302→200、`image/jpeg`、JSON 识别、100 站解析 |
| 2 | 初始化 | PASS | `crawl` 成功后内核加载 `spider` jar，首页有内容 |
| 3 | 首页 | PASS | `p7_crawl_app_2023.png`（推荐/热门电影/热播剧集均出图） |
| 4 | 分类 | NOT_TESTED | 未逐个站点验证分类树 |
| 5 | 筛选 | NOT_TESTED | 同上 |
| 6 | 搜索 | PASS（源级分布见下） | `p7_search_results_143sites.png` |
| 7 | 详情 | PARTIAL | 详情页能开，但样例源「该来源没有可用线路」 |
| 8 | 线路 | PARTIAL | 同上，部分源无线路 |
| 9 | 选集 | PARTIAL | 有线路的源可展开；本次未逐源点数 |
| 10 | 播放地址 | PASS（部分源） | 观看记录里 `wynw3ub`、`免费分享` 有真实进度 |
| 11 | 播放器真实播放 | PASS（部分源） | `p7_watch_history_playback.png`：22% / 13% 进度条 |

**单源失败不判整站无效**：搜索回执里 `busy` / `failed` / `timeout` 的源仍保留在列表里，可重试。

### 2.2 一次真实聚合搜索的源级分布（关键词「可能的爱」）

真机日志（`AGG search` / `AGG budget`）：

```
AGG request sid=1 src=WexAiGuaZi kw=可能的爱 budget_ms=20000
AGG search  sid=1 src=UC(🌈优汐┃搜搜) kw=可能的爱 dur=5ms status=failed n=0 err=PlatformException
AGG search  sid=1 src=WexAiBoBo(🎇伯伯┃秒播🎇) kw=可能的爱 dur=5ms status=busy n=0 err=SourceBusy
AGG budget  sid=1 kw=可能的爱 ms=45000 timeout=BudgetExceeded
```

界面汇总行（同一会话）：`20 源有结果 · 17 无结果 · 54 超时 · 8 失败 · 23 源忙`。
其中「超时/失败/忙」是真实运行期结论，不是「没搜到」；这与 `SearchSession.statusSummary`
的语义一致（`timeout`/`failed`/`busy` 各自单列，`notParticipating` 不与 `empty` 混淆）。

---

## 三、公共运行时问题与修复（第三阶段）

### 3.1 已确认并修复

| # | 问题 | 影响 | 修复 |
| --- | --- | --- | --- |
| 1 | 顶级 `headers` 被丢弃 | 播放/请求缺 UA、Referer、Host 覆盖，部分源必失败 | `TvBoxConfig` 新增 `headers`（Map 原样保留），并入 `merge`/`withSites`/`replacedSpider`，进配置指纹 |
| 2 | 顶级 `doh` 被丢弃 | 自定义 DoH 不生效，DNS 污染环境下整源不可用 | 新增 `doh` 列表字段，同样并入合并与指纹 |
| 3 | 顶级 `rules` 被丢弃 | 嗅探/点击/代理规则丢失 | 新增 `rules` 列表字段 |
| 4 | 顶级 `ads` 被丢弃 | 广告过滤规则丢失 | 新增 `ads` 列表字段 |
| 5 | `sites[].ext` 的 http(s) 依赖未收集 | 依赖清单不完整，误以为「无外部依赖」 | `_collectDependencies` 增加 ext URL 提取（白名单字符集，不误抓 cookie 文本） |
| 6 | 「关于 MAZHA」简介渲染成字面量 `${strings.id('about.intro1')}` | 用户可见的文案缺陷（截图 `p7_about_raw_placeholder.png`） | `lib/ui/about/about_view.dart:31-35` 去掉转义 `\$`，恢复正常插值 |

字段映射修复都落在**公共层**（`TvBoxConfig` + `SubscriptionCrawler` + 指纹），不针对单个站点。

### 3.2 回归

- `test/tvbox_config_fields_test.dart`（新增 6 例）：解析、缺省、非法形态、合并去重、
  `withSites`/`replacedSpider` 不丢字段、headers 键顺序不影响指纹。
- `test/subscription_crawl_test.dart`：新增「`sites[].ext` 里的 http(s) 地址也进依赖表」1 例（原 12 例保持通过）。
- `test/subscription_test.dart` + `test/config_fingerprint_test.dart`：**跨站回归通过**（合计 52 passed）——
  证明加入新字段后，原有「多订阅合并、冲突先到者胜、指纹不变性」没有回归。

### 3.3 仍存在的公共层缺口（未修，登记）

- `doh` / `rules` / `ads` 目前只做到**保留与进指纹**，内核侧是否真正消费需要内核接口确认（本批未改 `spider/`）。
- `sites[].ext` 依赖只收集不验证可运行。
- `PLAYER`/解析器层对 `headers` 的使用点未逐个核对。

---

## 四、聚合搜索现状审计（第四阶段）

`lib/catvod/aggregate_search_coordinator.dart`：

| 项 | 现状 |
| --- | --- |
| 已加载站源 | 143（真机 hero 显示） |
| 可搜索站源 | 配置里 `searchable=1` 的 92/100（本样本）；合并后按同一规则计算 |
| 入口 | `searchSessionProvider(keyword)` → `AggregateSearchCoordinator.run()` |
| 并发 | `concurrency = 6`（与 Java 侧 `SpiderTaskScheduler(6, …)` 对齐） |
| 单源超时 | `perSourceTimeout = 20s` |
| 整体预算 | `overallBudget = 45s`，超时收口但仍交付已到结果（真机 `BudgetExceeded` 后界面仍有 20 源结果） |
| 取消 | 新关键词作废旧 `sessionId`，迟到结果丢弃；`cancel()` 清 `_active` |
| 失败隔离 | 每源独立 try/catch，状态落 `failed` / `timeout` / `networkError` / `busy` |
| 去重 | `groupAggregateHits()` 合并同名作品；同源多结果保留 `identity` |
| 来源保留 | `hitsOf(sourceKey)` + 源 chips（带条数角标） |
| 排序 | `ranked`：按结果条数降序；结果组按标题 + 年份稳定排序 |
| 部分结果 | `Stream<SearchSession>` 增量推送，`done=false` 时界面显示「仍在搜索 + 汇总」 |

**公共接口缺口**：

1. `SourceDescriptor` 没有「规则类型」字段，聚合层无法按运行时分组统计或做类型级降级。
2. 没有暴露「哪些源因 `notParticipating`（未进本批）」，只有汇总行末尾可能被裁掉。
3. 健康度与质量隔离是静态/半开策略，缺少「本次为何被排除」的可解释字段。

> 单站搜索成功 ≠ 全站源聚合完成：本次已确认 20/143 源有结果、其余多为忙/超时，
> 属于运行期真实分布，不据此宣称全站可用。

---

## 五、成熟生态源码核对（第五阶段）

已在上一批取得可复核提交（`docs/SOURCE_P7_ECOSYSTEM_MATRIX.md`）：

| 项目 | 提交 | 与本批相关的可复用点 | 许可 |
| --- | --- | --- | --- |
| OpenList | `de1cdb3`（2026-11-16） | refresh_token 会话、分享/转存/直链调用链 | AGPL-3.0（复制需评估） |
| aliyundrive-webdav | `00caff6`（2026-02-20）/ Rust 重写 `8d9dfa8` | 二维码登录走作者中转；Rust 登录路径 UNVERIFIED | MIT |
| tickstep/aliyunpan | `d05d19a`（v0.4.0） | 扫码经作者服务 + 本机密钥 | Apache-2.0 |
| FongMi/CatVodSpider | `ab5b005`（2026-11-13） | Java/Python/QuickJS 运行时与 `catvod-api.jar` 形态 | 见仓库（未评估前不复制） |

FongMi/TV、WebHomeTV、digfaq/tvbox：本批仍未取得可信源码与调用链 → **UNVERIFIED**，
不写「已核对」。许可证审查与移植绑定：未经评估不复用 AGPL/GPL 代码。

---

## 六、限制与未完成

- 真机递归（`urls`/`proxy`/导航页）未触发：样本不含这些字段 → NOT_TESTED。
- 分类/筛选/选集：未逐站验证 → NOT_TESTED。
- 其他规则类型（CMS/XML/DRPY/QuickJS/Python/XBPQ/XYQ）在本样本中不存在 → NOT_TESTED。
- `doh`/`rules`/`ads` 仅保留与进指纹，内核消费未验证。
- 外部样本之外的第二个订阅 `www.饭太硬.cc/tv` 当前不可达（`status=000`），只作为「网络失败 ≠ 格式失败」的对照。

---

## 七、交付物

| 项 | 值 |
| --- | --- |
| 代码提交 | `b386b72`（公共字段 + 依赖收集 + about 修复 + 测试） |
| APK | `18,441,956 B` / SHA256 `AF0636E9546A23FE0A873C0807EA35B14C290F40C943BA3BAFE389EC42F71A2C` / `versionCode=2024` / 安装 `2026-11-17 14:56:31` |
| 保护范围 | `android/`、`spider/` 0 改动；`pubspec.yaml` 仍只有上一批 1 行 `flutter_secure_storage` |

### 7.1 装机后复验（2024）

真机日志（同一份 `source_03_b.log`，修复前后对比）：

```
修复前：SOURCE_03_C crawl nodes=1 fetched=1 sites=100 deps=5
        SOURCE_03_C crawl nodes=1 fetched=1 sites=49  deps=2
修复后：SOURCE_03_C crawl nodes=1 fetched=1 sites=100 deps=13
        SOURCE_03_C crawl nodes=1 fetched=1 sites=49  deps=15
        SOURCE_03_B site.initialize sites=143 lives=7 parses=4
```

依赖条数从 5/2 涨到 13/15，说明 `sites[].ext` 的列表/附加 js 地址确实被收进来（未验证可运行性，仍算收集）。

- 「关于 MAZHA」简介已正常渲染：`p7_about_fixed_2024.png`（修复前对照 `p7_about_raw_placeholder.png`）。
- 我的页：143 个站点、2 条订阅地址、内核已就绪、解析 1540 ms —— 顶级字段改动没有破坏合并与初始化（`p7_home_after_2024.png`）。
