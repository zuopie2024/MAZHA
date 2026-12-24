# MAZHA P12 Stage 5 — P11 站点矩阵闭包审计（2 FAIL + 36 NOT_TESTED）

- 审计日期：2026-12-24
- 审计范围：只读核对 `M3CatVod/docs/evidence/p11/` 的 P11 真机 sweep 证据，不修改仓库代码、不提交。
- 证据基线：
  - `M3CatVod/docs/evidence/p11/p11_matrix.json`（逐站结构化事件，站点索引 `sites[i=N]`）
  - `M3CatVod/docs/evidence/p11/p11_matrix.txt`（第 N+2 行 = 站点 N）
  - `M3CatVod/docs/evidence/p11/p11_summary.json`（聚合统计）
  - `M3CatVod/docs/evidence/p11/device_sweep.md`（报告叙述；仅作交叉核对，冲突时以原始日志/矩阵为准）
  - 原始设备日志：`_p11/compat_live_p11.txt`（3754 行；下文 `Lxxxx` 均指该文件行号）
  - 工具行为依据：`M3CatVod/lib/dev/compat_sweep.dart`、`M3CatVod/lib/catvod/playback_error_diagnostics.dart`、`M3CatVod/lib/catvod/catvod_repository.dart`

> 结论优先：**36 个 NOT_TESTED 一律不计为 PASS**；**0 个站点被证据判定为 MAZHA 播放/解析缺陷**。2 个 FAIL 均为已解析线路后的原生播放器取流被上游拒绝（HTTP 403 / HTTP 404），不是播放解析代码崩溃。

---

## 1. 结论摘要

### 1.1 P11 最终状态（49 站）

| 最终 play 状态 | 数量 | 站点 i |
|---|---:|---|
| PASS | 11 | 5, 10, 11, 19, 22, 24, 28, 32, 33, 34, 43 |
| FAIL | 2 | 16, 27 |
| NOT_TESTED | 36 | 其余（见 §4 / §5） |

- `sites=49`、`visited=49`、`fatal=0`、`marks=11`（`p11_matrix.txt:1`）。
- 线路尝试 74 次、解析成功 29 条；播放运行 21 次（`p11_summary.json`）。
- 阶段统计：home 28P/5F/16E；category 23P/2F/3E/21NA；search 14P/10F/8E/17NA；detail 23P/1F/2E/23NA；play 11P/2F/36NT（`device_sweep.md:20-29`）。

### 1.2 两个 FAIL 的原因

| i | 站点 | 失败阶段 | 细分原因 | 归因 |
|---:|---|---|---|---|
| 16 | 花生 | 3 条线路均 RESOLVED/hls → 3 次播放均在初始化取流阶段失败 | `HTTP_403` | 上游 CDN/边缘拒绝（访问限制）；非 MAZHA 解析缺陷 |
| 27 | 九五 | 3 条线路均 RESOLVED/hls → 3 次播放均在初始化取流阶段失败 | `HTTP_404` | 上游媒体资源不存在/不可用；非 MAZHA 解析缺陷 |

### 1.3 36 个 NOT_TESTED 原因分布

| 细分码 | 数量 | 站点 i |
|---|---:|---|
| `NO_CANDIDATE`（候选为伪 ID / folder，detail 空） | 2 | 1, 8 |
| `DETAIL_FAIL`（原生 spider detail 解析异常） | 1 | 2 |
| `AUTH_REQUIRED`（夸克 / 百度登录门禁） | 2 | 3, 38 |
| `EMPTY`（home/category 空结果） | 17 | 4, 12, 13, 15, 21, 26, 30, 35, 36, 39, 41, 42, 44, 45, 46, 47, 48 |
| `UPSTREAM_TIMEOUT`（home 20s 超时） | 3 | 14, 18, 29 |
| `NO_LINE / EMPTY_PLAYER`（playerContent 返回空 URL） | 4 | 6, 7, 9, 20 |
| `NO_LINE / UPSTREAM_TIMEOUT`（playerContent 20s 超时） | 1 | 31 |
| `SPIDER_EXCEPTION`（原生 spider 异常：参数/解析/越界/NPE） | 3 | 17, 23, 49 |
| `NO_LINE / SECURITY_INVALID_URL`（磁力/非 HTTP URL 被安全校验拦截） | 1 | 25 |
| `NO_LINE / PAN_UPSTREAM_ERROR`（网盘 Provider 上游 DioException） | 1 | 37 |
| `NO_LINE / MIXED`（失效 URL 被拦截 + 网盘 Provider 返回空） | 1 | 40 |
| **合计** | **36** | |

> 注：`PLAYER_BLOCKED` 未作为单站根因使用。36 站的 `play=NOT_TESTED` 是 sweep 的机械结果：只有 `LINE=RESOLVED` 的站点才会进入播放分支（`compat_sweep.dart:646-649`），36 站均没有可播放线路，因此播放器从未启动；“被谁阻塞”已由上面的细分码给出。

### 1.4 归因分布（49 站中未 PASS 的 38 站）

| 归因 | 数量 | 站点 i |
|---|---:|---|
| 上游/接口/插件/内容/网络 | 32 | 2, 4, 6, 7, 9, 12, 13, 14, 15, 16, 17, 18, 20, 21, 23, 26, 27, 29, 30, 31, 35, 36, 37, 39, 40, 41, 42, 44, 45, 46, 47, 49 |
| 鉴权门禁（设备缺登录态） | 2 | 3, 38 |
| Sweep 候选选择限制（非产品播放缺陷） | 2 | 1, 8 |
| 播放链能力边界（磁力 URL 被安全校验拦截） | 1 | 25 |
| 特殊/工具型伪源（无视频内容） | 1 | 48 |
| **MAZHA 播放/解析缺陷（证据判定）** | **0** | — |
| **RUNTIME_MISSING / ENV（证据判定）** | **0** | — |

---

## 2. 分类码定义（本报告口径）

| 编码 | 含义 | 判定证据 |
|---|---|---|
| `HTTP_403` | 线路已 RESOLVED，原生播放器初始化阶段取流返回 HTTP 403 | `PLAY` 事件 `em=HTTP_403 ...`，状态码来自原生 Media3 `InvalidResponseCodeException`（`playback_error_diagnostics.dart:333,357-359`） |
| `HTTP_404` | 同上，HTTP 404 | 同上 |
| `AUTH_REQUIRED` | 产品/网盘 Provider 明确报需要登录/授权 | 线路 `em` 明文（夸克授权、百度登录） |
| `EMPTY` | 数据阶段（home/category）返回空内容，无候选进入 detail | `HOME`/`CAT` 为 `EMPTY`，原始输出长度为 0 / 空对象 / 只有 filters 无 class |
| `DETAIL_FAIL` | `detailContent` 抛异常 | `DETAIL st=FAIL` + 原生堆栈 |
| `NO_CANDIDATE` | sweep 取到的候选全部为非真实详情 ID（伪 ID 或 `vod_tag:folder`），detail 返回空 | 候选原始 ID + `DETAIL st=EMPTY` |
| `NO_LINE / EMPTY_PLAYER` | 线路解析 `playerContent` 返回空 URL（urlLen=0，0B） | `LINE st=EMPTY ... urlLen:0` / app 日志 `player[...] -> 0B` |
| `NO_LINE / UPSTREAM_TIMEOUT` | 线路解析 20s 超时 | `LINE FAIL` 20s，任务 abandoned |
| `NO_LINE / SECURITY_INVALID_URL` | 解析出的媒体地址未过 MAZHA URL 安全校验（磁力/失效） | `LINE FAIL ek=security`，`媒体地址未通过安全校验（invalid url）` |
| `NO_LINE / PAN_UPSTREAM_ERROR` | 网盘 Provider 上游请求失败 | `LINE FAIL ek=pan`，`上游请求失败（DioException）` |
| `NO_LINE / MIXED` | 同站多条线路分别命中“失效 URL 安全校验”与“Provider 空结果” | 逐条 `LINE` 事件 |
| `UPSTREAM_TIMEOUT` | 首页/搜索阶段超时（非播放阶段） | `HOME FAIL 20s` / `SEARCH FAIL 10s` |
| `SPIDER_EXCEPTION` | 原生 CatVod spider 抛异常（空响应 JSON 解析、数组越界、NPE、非法参数等） | 堆栈中的 `com.github.catvod.spider.*` 类 |

---

## 3. 两个 FAIL 逐站判定

> 证据列中的 `Lxxxx` 均指 `_p11/compat_live_p11.txt`；矩阵记录见 `p11_matrix.json sites[i=N]` 与 `p11_matrix.txt` 第 N+2 行。

| i | 站点（显示名） | P11 过程 | 细分码 | 证据 | 归因与说明 | 真机复验动作 |
|---:|---|---|---|---|---|---|
| 16 | 花生（🥜花生┃不卡） | home/cat/search/detail 全 PASS；3 个候选各 1 条线路全部 `RESOLVED hls`（urlLen=226，`header=false`）；3 次 `PLAY` 全部 `states=0 samples=0`，`em=HTTP_403 / PLAYER init failed ... Source error` | `HTTP_403` | L1120（line RESOLVED）、L1170/L1247/L1331（3 次 PLAY FAIL）、L1354（SITE_END line_ok=3/3 play=FAIL）；矩阵 `sites[i=16]` | 线路解析与页面进入均正常；原生播放器在取流初始化时收到上游 HTTP 403（Media3 真实响应码，见 `playback_error_diagnostics.dart:357-359`）。站点配置 `header=false`，日志无法进一步区分是 CDN 地域/防盗链/过期还是 header 要求；无 MAZHA 异常栈。 | 换候选/换集/换其他线路，或等源恢复后在同一 release 包重跑；若仍全 403，保持“上游访问拒绝”结论，不计 PASS。 |
| 27 | 九五（⚽九五┃看球） | home/cat/detail PASS；3 条线路全部 `RESOLVED hls`（urlLen=104，`header=false`）；3 次 `PLAY` 全部 `states=0 samples=0`，`em=HTTP_404 / PLAYER init failed ... Source error` | `HTTP_404` | L2097（line RESOLVED）、L2160/L2241/L2322（3 次 PLAY FAIL）、L2330（SITE_END）；矩阵 `sites[i=27]` | 3 个候选的直播线路均被上游以 HTTP 404 拒绝（资源/线路已失效）；无 MAZHA 异常栈。 | 直播线路时效性强，需在新鲜时段重跑；若仍全 404，保持“上游资源不可用”结论。 |

补充观察（不改变 FAIL 结论）：
- P11 的 11 个 PASS 中有 4 个是靠后续尝试才通过的：i11 首跑 `HTTP_404`（L882）→ 第 2 条线路 PASS（L947）；i28 首跑 `playback_timeout`（L2388）→ 第 2 条 PASS（L2454）；i34 首跑 `playback_timeout`（L3152）→ 第 2 条 PASS（L3254）；i33 首跑播放初始化 UNKNOWN 失败（L2852）→ 第 2 条 PASS（矩阵 `sites[i=33]` runs=2）。因此单条线路失败不等于站点不可用；但 i16/i27 已各试 3 个候选 × 3 次播放全部同码失败，结论较稳固。

---

## 4. 36 个 NOT_TESTED 逐站判定

> 表内 `h/c/s/d` = home/category/search/detail 的 P11 状态（P=PASS、F=FAIL、E=EMPTY、-=NOT_APPLICABLE）；`play` 全部为 NOT_TESTED。  
> `证据` 中 `Lxxxx` 指 `_p11/compat_live_p11.txt`；每站同时有 `p11_matrix.json sites[i=N]` 与 `p11_matrix.txt` 第 N+2 行的矩阵记录。  
> “停点”描述“在哪一步断掉、为什么没有 RESOLVED 线路”，不等于产品功能判定。

| i | 站点（显示名） | P11 停点 | 细分码 | 证据（raw L） | 归因与说明 / 后续 |
|---:|---|---|---|---|---|
| 1 | 点我切源（片单┃ `<Fix瓜子>`） | hP/cP；detail EMPTY（3 个候选均 4ms、groups=0） | `NO_CANDIDATE` | L119（分类 list[0]=`-1001`、list[1]=`msearch:###...`）、L125（`detail[-1001] -> 11B {"list":[]}`）、L129、L133、L134（DETAIL EMPTY） | 取到的不是真实详情 ID：`-1001` 为标签/category 伪条目，`msearch:###...` 为聚合搜索伪条目；detail 均返回空列表。Sweep 候选池按 search→home→cat 取前 3 个 `vodId` 且不识别伪 ID（`compat_sweep.dart:474-488`）。**Sweep 候选选择限制**；需人工/改进后的 sweep 选真实详情条目复验。 |
| 2 | MDrive（🗂我的云盘┃配置） | hP/cP（list=7）；detail FAIL（3 次，5ms） | `DETAIL_FAIL` | L148（分类返回 `vod_id:"0000"`，名称“登入自己网盘”）、L157（detail 重试1 Gson `Expected BEGIN_OBJECT but was STRING`，堆栈 L168 `MyDrive.detailContent`）、L187/L244（重试2/3 `... was NUMBER at line 1 column 5`，堆栈 L198/L228）、L245（SITE_END） | 这是“我的云盘┃配置”占位源：分类条目本身就是“登入自己网盘”的配置占位 ID（`0000`），`MyDrive.detailContent` 对未配置的响应做 Gson 解析而抛异常（外部原生 spider/配置问题，`device_sweep.md:59` 亦定性为既存外部插件/接口问题）。需用户在应用内完成云盘配置后重新取真实条目。 |
| 3 | 玩偶（👽玩偶哥哥┃4K弹幕） | hP/cP/sP/dP（3 个候选共 18/72/36 集）；15 次 LINE 全部 FAIL，`ek=pan` | `AUTH_REQUIRED` | L275/L302/L329（DETAIL PASS）、L279（及 L283…L349 共 15 条）`需要登录夸克网盘：需要一次夸克网盘授权`、L350（SITE_END att=15 ok=0） | 全部 3 候选 × 5 条线路在网盘转存/直链阶段被夸克授权门禁拦截；产品侧抛 `QuarkAuthRequired`（`catvod_repository.dart:2162/2203/2237`）。设备未完成夸克授权 → **鉴权门禁**。配置夸克授权后可复验。 |
| 4 | alllive（🎮一直播┃直播） | hP（cats=5, list=0）；cat FAIL（tried=2，huya/douyu） | `EMPTY`（CAT，上游空响应） | L358（HOME PASS）、L361-362（huya 失败：`org.json.JSONException: End of input at character 0 of`）、L369（堆栈 `Alllive.categoryContent`）、L381（douyu 同样失败）、L397（CAT FAIL） | 直播分类请求返回空响应体，`Alllive.categoryContent` 解析 JSON 失败（上游/接口空响应，无 MAZHA 异常）。需上游恢复或确认该直播源是否需要额外参数。 |
| 6 | 爱刷（♻️爱刷┃短视） | hP/cP/dP（100 集）；3 次 LINE 均 EMPTY，`urlLen=0` | `NO_LINE / EMPTY_PLAYER` | L502（DETAIL PASS）、L508/L519/L530（LINE EMPTY，flag=刷刷刷，parse=0 kind=unknown urlLen=0，ms=303/303/304）；app 日志 L507/L518/L529 `player[爱刷] -> 0B parse=- jx=- url=-`；L531（SITE_END att=3 ok=0） | `playerContent` 返回 0B/空 URL（约 303ms），上游插件/接口未给出可播地址。无解析异常栈。源恢复或线路变化后再复验。 |
| 7 | AiDj（❤️AI剧┃弹幕） | hP/cP/sP/dP（3 候选 11/71/103 集）；3 次 LINE 均 EMPTY | `NO_LINE / EMPTY_PLAYER` | L554/L565/L576（DETAIL PASS）、L560/L571/L582（LINE EMPTY，flag=AI，urlLen=0）、L583（SITE_END att=3 ok=0） | 同 i6：`playerContent` 返回 0 URL；app 日志 `player[AiDj] -> 0B`（L559/L570/L581）。上游空结果。 |
| 8 | seed（💡聚剧┃四盘） | hP/cP；sE；detail EMPTY（tried=3，6ms） | `NO_CANDIDATE` | L590（home 首个候选 `vod_id:/movies/146792/@folder, vod_tag:folder`）、L596（分类候选 `/movies/138330/@folder`）、L605/L609/L613（对 3 个 folder ID detail 均 `-> 0B`）、L614（DETAIL EMPTY） | 首页/分类返回的条目全是 `@folder` 目录项（`vod_tag:folder`）；sweep 直接拿目录 ID 调 `detailContent`，得到空。需要先进入 folder 再取真实影片。**Sweep 候选/导航限制**，非产品播放缺陷。 |
| 9 | 粤迷（🦊粤迷┃港剧） | hP/cP/sP/dP（25/50/40 集）；3 次 LINE 均 EMPTY | `NO_LINE / EMPTY_PLAYER` | L638/L649/L660（DETAIL PASS）、L644/L655/L666（LINE EMPTY，flag=粤迷，urlLen=0）、L667（SITE_END att=3 ok=0） | `playerContent` 返回空 URL（~304ms），上游空结果；无异常栈。 |
| 12 | 厂长（📔厂长┃不卡） | hE（0 类 0 条，2.4s）；sF（10s 超时） | `EMPTY`（HOME）+ `UPSTREAM_TIMEOUT` | L982（`HOME[厂长] rawLen=0 keys=[] classType=Null classLen=-1`）、L983（HOME EMPTY）、L999（SEARCH FAIL 10003ms `源站 10 秒没有响应（站点可能已宕机或换域名）`）、L1001（SITE_END） | 首页返回 0 字节空串（上游插件/接口未返回内容）；搜索 10s 无响应。两处均为上游不可用，无 MAZHA 异常。 |
| 13 | 立播（🌟立播┃不卡） | hE（15.6s，7790B 仅 filters，class=0）；sF（10s 超时）；MacCMS fallback HTTP 403 | `EMPTY`（HOME） | L1003（`MACCMS fallback failed ... status code of 403`）、L1016（`home[立播] 7790B class: "class":[]}`，无 list key）、L1018（HOME EMPTY）、L1036（SEARCH FAIL 10s 超时）、L1038（SITE_END） | 立播返回 `{filters, class:[]}`、没有片单列表；Guard 站点的 MacCMS 备用根也返回 403；搜索 10s 超时。**上游站点/接口异常或访问受限**；首页 payload 非空即返回，说明该源当前不给可用分类内容。 |
| 14 | 瓜子（👀瓜子┃不卡） | hF（20s 超时）；sF（1ms `源站忙`） | `UPSTREAM_TIMEOUT` | L1059（HOME FAIL 20003ms `源站 20 秒没有响应（站点可能已宕机或换域名）`）、L1072（SEARCH FAIL 1ms `源站忙：上一次请求仍在执行，请稍后重试`）、L1074（SITE_END） | 首页 20s 无响应；紧接着的搜索 1ms 失败是首页请求仍在占用同一站点任务导致的“源站忙”锁（次生现象，不是独立搜索缺陷）。主因上游超时。 |
| 15 | 比特（🍄比特┃不卡） | hE（5.4s，35B）；sE（272ms） | `EMPTY`（HOME） | L1082（`home[比特] 35B class: "class":[],"list":[]}`）、L1084（HOME EMPTY）、L1089（SEARCH EMPTY）、L1091（SITE_END） | 插件返回完整的空结构 `class:[], list:[]`；上游空数据。 |
| 17 | 糯米（🍓糯米┃秒播） | hF（90ms）；sE（6ms） | `SPIDER_EXCEPTION` | L1359（`java.lang.IllegalArgumentException: bound must be positive`）、L1365（堆栈 `com.github.catvod.spider.Nmyswv.homeContent`）、L1374（HOME FAIL）、L1379（SEARCH EMPTY）、L1381（SITE_END） | 原生 `Nmyswv` spider 的 `homeContent` 内部抛非法参数（随机/边界计算 bug 形态），属上游插件缺陷；应用层捕获为 `PlatformException`。 |
| 18 | 文采（💮文采┃秒播） | hF（20s 超时）；sF（1ms `源站忙`） | `UPSTREAM_TIMEOUT` | L1402（HOME FAIL 20002ms 20s 超时）、L1415（SEARCH FAIL 1ms `源站忙`）、L1417（SITE_END） | 同 i14：首页 20s 超时；搜索失败由同一站点任务仍在执行导致。 |
| 20 | 剧迷（🍊橘猫┃多线） | hP/cP/sP/dP（35/24/88 集）；6 次 LINE 均 EMPTY | `NO_LINE / EMPTY_PLAYER` | L1556/L1567/L1578/L1584/L1590/L1596（LINE EMPTY，flags=线路LK、线路4K-1、线路K+、高清B+、线路P1、线路QS+，urlLen=0）、L1597（SITE_END att=6 ok=0） | 6 条线路的 `playerContent` 全部返回空 URL（~303ms），上游空结果。 |
| 21 | 热播（📺热播┃多线） | hE（8ms，rawLen=0）；sE（2ms） | `EMPTY`（HOME） | L1604（`HOME[热播] rawLen=0 keys=[] classLen=-1`）、L1605（HOME EMPTY）、L1610（SEARCH EMPTY）、L1612（SITE_END） | 首页直接返回空串，搜索也空；上游接口/插件空结果。 |
| 23 | 荐片（🥝荐片┃多线） | hP（cats=5）；cat FAIL（tried=2）；sF | `SPIDER_EXCEPTION` | L1759（HOME PASS）、L1774-1775（`Jianpian.categoryContent` 堆栈）、L1820（CAT FAIL：`Expected BEGIN_OBJECT but was STRING at line 1 column 1 path $`）、L1850（SEARCH FAIL 同错）、L1852（SITE_END） | `Jianpian` spider 期望 JSON 对象但收到 STRING（非 JSON 响应/反爬/换域名可能），分类与搜索同错；上游插件/协议不匹配，非 MAZHA 解析代码问题（异常来自原生 spider）。 |
| 25 | 新6V（🧲新6V┃磁力） | hP/cP/dP；sF（`length=1; index=1`）；3 条 LINE 均 FAIL `ek=security` | `NO_LINE / SECURITY_INVALID_URL` | L1975/L2008（MacCMS fallback 404）、L1997（堆栈 `Xb6v.searchContent` `ArrayIndexOutOfBoundsException: length=1; index=1`）、L2007（SEARCH FAIL）、L2023/L2039/L2055（3 条 `磁力线路1`：`媒体地址未通过安全校验（invalid url），已停止加载。`）、L2056（SITE_END att=3 ok=0） | 站点线路为磁力/非 HTTP 地址，被 MAZHA 媒体 URL 安全校验拦截（安全校验属设计行为）；当前 HTTP 播放链不处理磁力。搜索另有 `Xb6v` 数组越界（上游插件 bug）。**播放链能力边界 + 上游数据形态**，非播放缺陷。 |
| 26 | Dm84（🚌巴士┃动漫） | hE（1.4s，52B 空 schema）；sE（116ms） | `EMPTY`（HOME） | L2063（`HOME[Dm84] rawLen=52 keys=[class, list, filters, parse, jx] classLen=0`）、L2064（HOME EMPTY）、L2069（SEARCH EMPTY）、L2071（SITE_END） | 返回 `class:[], list:[], filters:{}, parse:0, jx:0` 的空结构；上游空数据。 |
| 29 | 吃瓜（🏐吃瓜┃看球） | hF（20s 超时） | `UPSTREAM_TIMEOUT` | L2501（HOME FAIL 20004ms `源站 20 秒没有响应（站点可能已宕机或换域名）`）、L2505（SITE_END） | 首页 20s 无响应；上游不可用。 |
| 30 | MTV（🎶明星┃MV） | hE（597ms，`{}`）；MacCMS fallback 404 | `EMPTY`（HOME） | L2507（MacCMS fallback HTTP 404）、L2517（`HOME[MTV] rawLen=2 keys=[]`）、L2518（HOME EMPTY）、L2522（SITE_END） | 插件返回 2B 的 `{}`；Guard 备用根 404；上游空结果/站点失效。 |
| 31 | 有声小说（🎧有声┃小说） | hP/cP/dP（1394 集）；1 次 LINE FAIL（20s 超时） | `NO_LINE / UPSTREAM_TIMEOUT` | L2542（DETAIL PASS）、L2546（SPIDER task abandoned waited=20002ms budget=20s）、L2547（`player[有声小说] failed: ... 源站 20 秒没有响应（站点可能已宕机或换域名）`）、L2564（LINE FAIL 20003ms）、L2565（随后 `SPIDER busy ... abandoned-running`）、L2589（SITE_END att=1 ok=0） | `playerContent` 20 秒无响应；随后 busy 为同一请求未结束的次生现象。上游线路解析超时。 |
| 35 | ZPan（🎈盘搜┃四盘） | hE（257ms，`class:[]`）；sF（10s 超时）；MacCMS fallback 连接拒绝 | `EMPTY`（HOME）+ `UPSTREAM_UNREACHABLE` | L3284-3285（`MACCMS fallback failed ... Connection refused ... address = 107.173.211.148, port = 36994`）、L3290（`home[ZPan] 12B class: "class":[]`）、L3292（HOME EMPTY）、L3311（SEARCH FAIL 10s 超时）、L3313（SITE_END） | 插件返回空分类；Guard 备用 MacCMS 根 `107.173.211.148:36994` 连接被拒；搜索超时。上游服务不可达。 |
| 36 | JPan（🦋易搜┃四盘） | hE（1.4s）；sF（10s 超时） | `EMPTY`（HOME）+ `UPSTREAM_TIMEOUT` | L3315（HOME EMPTY）、L3332（SEARCH FAIL 10002ms 10s 超时）、L3334（SITE_END） | 首页空结果；搜索 10s 无响应；上游不可用。 |
| 37 | YpanSo（🐌盘她┃夸父） | hP；cat EMPTY（搜索源预期）；sP；dP；3 次 LINE 均 FAIL `ek=pan` | `NO_LINE / PAN_UPSTREAM_ERROR` | L3348（CAT EMPTY，tid=1）、L3354/L3356/L3358（3 条：`网盘播放失败：上游请求失败（DioException）`，39/42/48ms）、L3359（SITE_END att=3 ok=0） | 网盘 Provider 上游请求失败（DioException），未取得直链；`设备文档:60` 亦定性为上游/传输失败。需上游恢复后复验。 |
| 38 | BpanSo（🐞盘他┃嘟嘟） | hP（搜索源）；cat EMPTY；sP；dP（35 集）；3 次 LINE 均 `ek=pan` | `AUTH_REQUIRED` | L3379/L3381/L3385（3 条：`网盘播放失败：百度网盘取直链需要登录，请先在「网盘账号」完成百度登录`）、L3386（SITE_END att=3 ok=0） | 统一 Provider 明确返回百度登录门禁；设备未配置百度登录（`device_sweep.md:61`）。**鉴权门禁**；完成百度登录后可复验。 |
| 39 | 抠搜（🌶️抠抠┃搜搜） | hE（23ms，12B）；sF（10s 超时） | `EMPTY`（HOME）+ `UPSTREAM_TIMEOUT` | L3395（`home[抠搜] 12B class: "class":[]`）、L3397（HOME EMPTY）、L3418（SEARCH FAIL 10002ms 10s 超时）、L3420（SITE_END） | 首页空分类；搜索 10s 超时；上游不可用。 |
| 40 | UC（🌈优汐┃搜搜） | hP（搜索源）；cat EMPTY；sP；dP（3 候选）；4 次 LINE 尝试：2 FAIL `ek=security` + 2 EMPTY | `NO_LINE / MIXED` | L3443（cand0 DETAIL 1 集，线路名“已失效”）、L3449（cand0/g0 security：invalid url）、L3454（cand1 DETAIL 2 组 12 集）、L3460（cand1/g0 `夸父原` EMPTY，503ms）、L3466（cand1/g1 `夸父智` EMPTY，3ms）、L3477（cand2/g0 security）、L3478（SITE_END att=4 ok=0） | 2 条线路名为“已失效”，URL 被安全校验拦截；另外 2 组（夸父原/夸父智）Provider 返回空。属上游失效/空数据 + MAZHA 安全校验按设计拦截。**证据更正**：`device_sweep.md:62` 写“3 条线路中 2 条被安全校验拒绝，1 组为空”，原始矩阵与日志为 **4 次线路尝试 = 2 次安全校验失败 + 2 次 EMPTY**（`line_attempts=4`）。 |
| 41 | Bili（🅱哔哔合集┃弹幕） | hE（557ms，`{}`）；sE（124ms）；MacCMS fallback 404 | `EMPTY`（HOME） | L3480（MacCMS fallback HTTP 404）、L3490（`HOME[Bili] rawLen=2`）、L3491（HOME EMPTY）、L3496（SEARCH EMPTY）、L3498（SITE_END） | 插件返回 `{}`；备用根 404；上游空结果/站点失效。 |
| 42 | Biliych（🅱哔哔演唱会┃弹幕） | hE（113ms，`{}`）；MacCMS fallback 404 | `EMPTY`（HOME） | L3500（MacCMS fallback HTTP 404）、L3510（`HOME[Biliych] rawLen=2`）、L3511（HOME EMPTY）、L3515（SITE_END） | 同 i41：插件返回 `{}`；备用根 404。 |
| 44 | 少儿教育（📚少儿┃教育） | hE（728ms，`{}`）；MacCMS fallback 404 | `EMPTY`（HOME） | L3637（MacCMS fallback HTTP 404）、L3647（`HOME[少儿教育] rawLen=2`）、L3648（HOME EMPTY）、L3652（SITE_END） | 插件返回 `{}`；备用根 404。 |
| 45 | 小学课堂（📚小学┃课堂） | hE（177ms，`{}`）；MacCMS fallback 404 | `EMPTY`（HOME） | L3654（MacCMS fallback HTTP 404）、L3664（`HOME[小学课堂] rawLen=2`）、L3665（HOME EMPTY）、L3669（SITE_END） | 同上。 |
| 46 | 初中课堂（📚初中┃课堂） | hE（166ms，`{}`）；MacCMS fallback 404 | `EMPTY`（HOME） | L3671（MacCMS fallback HTTP 404）、L3681（`HOME[初中课堂] rawLen=2`）、L3682（HOME EMPTY）、L3686（SITE_END） | 同上。 |
| 47 | 高中教育（📚高中┃教育） | hE（170ms，`{}`）；MacCMS fallback 404 | `EMPTY`（HOME） | L3688（MacCMS fallback HTTP 404）、L3698（`HOME[高中教育] rawLen=2`）、L3699（HOME EMPTY）、L3703（SITE_END） | 同上。 |
| 48 | push_agent（🛴手机┃推送） | hE（3ms，`class:[]`） | `EMPTY`（工具伪源） | L3710（`HOME[push_agent] rawLen=12 keys=[class] classLen=0`）、L3711（HOME EMPTY）、L3715（SITE_END） | “手机推送”是推送/工具型伪源，无首页片单（设计上为空），不是可播放视频内容源；本矩阵无法也不需要以“播放”验收。 |
| 49 | cc（请勿信视频中任何广告） | hF（4ms NPE）；sF（2ms NPE） | `SPIDER_EXCEPTION` | L3725（`XPath.homeContent`）、L3735（HOME FAIL NPE：读取 `com.github.catvod.spider.merge.j.a.h` 于 null 对象）、L3742（`XPath.searchContent`）、L3751（SEARCH FAIL NPE `...j.a.h0`）、L3753（SITE_END） | `XPath`/`XPathMac` spider 读取 null 配置字段抛 NPE（XPath 规则配置/插件问题）。异常被桥接层捕获，不是 MAZHA 进程崩溃。 |

---

## 5. 49 站全表（对照）

> 图例：`h/c/s/d` = home/cat/search/detail；`P`=PASS、`F`=FAIL、`E`=EMPTY、`-`=NOT_APPLICABLE。`play` 列为 P11 最终值（PASS/FAIL/NT）。  
> NOT_TESTED 的细分原因见 §4；PASS 站点的结论见 `device_sweep.md:32-46` 与 `p11_matrix.json`。

| i | site key | 名称 | h/c/s/d | play | 闭包结论 |
|---:|---|---|---|---|---|
| 1 | 点我切源 | 片单┃ `<Fix瓜子>` | P/P/-/E | NT | NO_CANDIDATE（伪 ID） |
| 2 | MDrive | 🗂我的云盘┃配置 | P/P/E/F | NT | DETAIL_FAIL（配置占位/MyDrive） |
| 3 | 玩偶 | 👽玩偶哥哥┃4K弹幕 | P/P/P/P | NT | AUTH_REQUIRED（夸克，15 线） |
| 4 | alllive | 🎮一直播┃直播 | P/F/-/- | NT | EMPTY（分类，空响应） |
| 5 | MTV1 | 🎙️易听┃音乐 | P/P/-/P | PASS | 已验证 |
| 6 | 爱刷 | ♻️爱刷┃短视 | P/P/-/P | NT | NO_LINE/EMPTY_PLAYER |
| 7 | AiDj | ❤️AI剧┃弹幕 | P/P/P/P | NT | NO_LINE/EMPTY_PLAYER |
| 8 | seed | 💡聚剧┃四盘 | P/P/E/E | NT | NO_CANDIDATE（folder） |
| 9 | 粤迷 | 🦊粤迷┃港剧 | P/P/P/P | NT | NO_LINE/EMPTY_PLAYER |
| 10 | 韩剧 | 🐱韩迷┃外剧 | P/P/P/P | PASS | 已验证 |
| 11 | 光影 | 🌞光影┃不卡 | P/P/P/P | PASS | 已验证（第 2 次运行 PASS；首跑 404） |
| 12 | 厂长 | 📔厂长┃不卡 | E/-/F/- | NT | EMPTY(HOME) + 搜索超时 |
| 13 | 立播 | 🌟立播┃不卡 | E/-/F/- | NT | EMPTY(HOME) + 备用根 403 |
| 14 | 瓜子 | 👀瓜子┃不卡 | F/-/F/- | NT | UPSTREAM_TIMEOUT |
| 15 | 比特 | 🍄比特┃不卡 | E/-/E/- | NT | EMPTY(HOME) |
| 16 | 花生 | 🥜花生┃不卡 | P/P/P/P | FAIL | HTTP_403（上游） |
| 17 | 糯米 | 🍓糯米┃秒播 | F/-/E/- | NT | SPIDER_EXCEPTION（Nmyswv） |
| 18 | 文采 | 💮文采┃秒播 | F/-/F/- | NT | UPSTREAM_TIMEOUT |
| 19 | 奶酪 | 🧀奶酪┃秒播 | P/P/P/P | PASS | 已验证 |
| 20 | 剧迷 | 🍊橘猫┃多线 | P/P/P/P | NT | NO_LINE/EMPTY_PLAYER（6 线） |
| 21 | 热播 | 📺热播┃多线 | E/-/E/- | NT | EMPTY(HOME) |
| 22 | 风云 | ☁️风云┃多线 | P/P/P/P | PASS | 已验证 |
| 23 | 荐片 | 🥝荐片┃多线 | P/F/F/- | NT | SPIDER_EXCEPTION（Jianpian） |
| 24 | 皮蛋 | 🏝皮蛋┃多线 | P/P/P/P | PASS | 已验证（4/5 线成功） |
| 25 | 新6V | 🧲新6V┃磁力 | P/P/F/P | NT | NO_LINE/SECURITY_INVALID_URL（磁力） |
| 26 | Dm84 | 🚌巴士┃动漫 | E/-/E/- | NT | EMPTY(HOME) |
| 27 | 九五 | ⚽九五┃看球 | P/P/-/P | FAIL | HTTP_404（上游） |
| 28 | 多多 | 🏀多多┃回放 | P/P/-/P | PASS | 已验证（第 2 次 PASS；首跑超时） |
| 29 | 吃瓜 | 🏐吃瓜┃看球 | F/-/-/- | NT | UPSTREAM_TIMEOUT |
| 30 | MTV | 🎶明星┃MV | E/-/-/- | NT | EMPTY(HOME) + 备用根 404 |
| 31 | 有声小说 | 🎧有声┃小说 | P/P/-/P | NT | NO_LINE/UPSTREAM_TIMEOUT |
| 32 | Aid | 🚑急救┃教学 | P/P/-/P | PASS | 已验证 |
| 33 | 虎牙js | 🐯虎牙┃直播 | P/P/P/P | PASS | 已验证（第 2 次 PASS；首跑失败） |
| 34 | 斗鱼js | 🐟斗鱼┃直播 | P/P/E/P | PASS | 已验证（第 2 次 PASS；首跑超时） |
| 35 | ZPan | 🎈盘搜┃四盘 | E/-/F/- | NT | EMPTY(HOME) + 备用根连接拒绝 |
| 36 | JPan | 🦋易搜┃四盘 | E/-/F/- | NT | EMPTY(HOME) + 搜索超时 |
| 37 | YpanSo | 🐌盘她┃夸父 | P/E/P/P | NT | NO_LINE/PAN_UPSTREAM_ERROR |
| 38 | BpanSo | 🐞盘他┃嘟嘟 | P/E/P/P | NT | AUTH_REQUIRED（百度） |
| 39 | 抠搜 | 🌶️抠抠┃搜搜 | E/-/F/- | NT | EMPTY(HOME) + 搜索超时 |
| 40 | UC | 🌈优汐┃搜搜 | P/E/P/P | NT | NO_LINE/MIXED（2 invalid + 2 empty） |
| 41 | Bili | 🅱哔哔合集┃弹幕 | E/-/E/- | NT | EMPTY(HOME) + 备用根 404 |
| 42 | Biliych | 🅱哔哔演唱会┃弹幕 | E/-/-/- | NT | EMPTY(HOME) + 备用根 404 |
| 43 | dr_兔小贝 | 📚儿童┃启蒙 | P/P/-/P | PASS | 已验证 |
| 44 | 少儿教育 | 📚少儿┃教育 | E/-/-/- | NT | EMPTY(HOME) + 备用根 404 |
| 45 | 小学课堂 | 📚小学┃课堂 | E/-/-/- | NT | EMPTY(HOME) + 备用根 404 |
| 46 | 初中课堂 | 📚初中┃课堂 | E/-/-/- | NT | EMPTY(HOME) + 备用根 404 |
| 47 | 高中教育 | 📚高中┃教育 | E/-/-/- | NT | EMPTY(HOME) + 备用根 404 |
| 48 | push_agent | 🛴手机┃推送 | E/-/-/- | NT | EMPTY（工具伪源） |
| 49 | cc | 请勿信视频中任何广告 | F/-/F/- | NT | SPIDER_EXCEPTION（XPath NPE） |

---

## 6. 仍需真机复验的清单（按行动分组）

> 以下均为“当前证据不足以判 PASS、需要在真机/真实源上再跑”的站点。`NOT_TESTED` 与 `FAIL` 在复验成功前保持原状态，不升格为 PASS。

1. **2 个 FAIL（优先复验）**：i16 花生（403）、i27 九五（404）——换候选/换集/换直播线路或等上游恢复后重跑；直播源尤其要求新鲜时点。
2. **完成账号/授权后可复验（2）**：i3 玩偶（夸克授权）、i38 BpanSo（百度登录）。复验需在设备完成真实登录；届时重跑网盘线路，验证是否只是 auth gate 而非内容失效。
3. **修正候选/导航后可复验（2）**：i1 点我切源（选真实详情条目，避开 `-1001`/`msearch:` 伪 ID）、i8 seed（进入 `@folder` 后的真实条目）。当前 sweep 的候选池只取前 3 个 raw `vodId`（`compat_sweep.dart:474-488`）。
4. **线路级“空/超时/上游失败”复验（7）**：i6 爱刷、i7 AiDj、i9 粤迷、i20 剧迷（playerContent 空 URL，4 站）；i31 有声小说（playerContent 20s 超时）；i37 YpanSo（网盘 Provider DioException）；i40 UC（2 条失效 URL + 2 组空 provider）。复验若仍空/超时，保持上游失败结论。
5. **源级故障/空结果，待源恢复或插件修复后再测（23）**：i2 MDrive（需用户云盘配置）、i4 alllive（分类空响应）、i12 厂长、i13 立播、i14 瓜子、i15 比特、i17 糯米、i18 文采、i21 热播、i23 荐片、i26 Dm84、i29 吃瓜、i30 MTV、i35 ZPan、i36 JPan、i39 抠搜、i41 Bili、i42 Biliych、i44 少儿教育、i45 小学课堂、i46 初中课堂、i47 高中教育、i49 cc。这些站点的停点在首页/分类/插件层，应用侧没有可复验的 RESOLVED 线路；应等上游可用/换域名/插件更新后重跑。
6. **能力边界（1）**：i25 新6V——磁力 URL 被安全校验拦截；若产品后续明确支持磁力，再纳入真机验收；当前只能判定“HTTP 播放链不适用”。
7. **非视频工具源（1）**：i48 push_agent——无首页/片单属工具型伪源；不需要按“播放 PASS”验收，建议在矩阵口径里标为 `NOT_APPLICABLE (tool source)` 而不是未来的 PASS。

### 运行时/环境口径说明

- P11 报告列出的限制：未接入 Python runtime、未验证外部 QuickJS runtime APK、未覆盖原生 kernel-vod 路由、网盘登录态不全（`device_sweep.md:66-67`）。
- 本次 49 站的日志中，**没有任何一站点的停点被证据直接归为上述 runtime/kernel 缺失**：46 个 `csp` 为原生类路径、3 个 `js-url` 站点（i33/i34/i43）全部 PASS。网盘登录缺口只命中 i3（夸克）与 i38（百度），已归入 `AUTH_REQUIRED`。其余“ENV/RUNTIME_MISSING”保持 0 条；若后续要闭环，应在具备 Python/QuickJS/kernel-vod 和全套登录态的设备上再跑一次全矩阵，而不是现在把它们记作通过。

---

## 7. 审计发现与证据边界

1. **无 MAZHA 播放/解析缺陷证据**：全部 36 个 NOT_TESTED 的停点都发生在 detail 及之前（空数据、伪候选、插件异常、超时、鉴权）或 playerContent（空/超时/安全校验/网盘 Provider）；没有进入原生播放器后由 MAZHA 代码导致的崩溃/失败。两个 FAIL 是原生播放器收到的上游 HTTP 403/404（Media3 真实响应码由 `playback_error_diagnostics.dart:333,357-359` 提取），且无应用崩溃/ANR（`device_sweep.md:68`）。
2. **i1 / i8 是 P11 sweep 的候选选择限制**：`compat_sweep.dart:432-437,474-488` 只用 `home.list.first` 固定搜索种子、候选池按 `search→home→cat` 取最多 3 个原始 `vodId`，不识别 `vod_tag:folder` 与 `-1001`/`msearch:` 伪 ID。把它们记成产品缺陷会误导；应在设备上做人工选片/目录导航复验。
3. **UC（i40）计数证据更正**：`device_sweep.md:62` 的“3 条线路中 2 条被安全校验拒绝，1 组为空”与原始证据不一致。`p11_matrix.json sites[i=40]` 的 `SITE_END.line_attempts=4`，原始日志 L3449/L3477 为 2 次 `security` FAIL，L3460/L3466 为 2 次 `EMPTY`。建议后续修订 P11 文档时按 `4 次尝试 = 2 security + 2 empty` 记录。
4. **设备文档中的通用限制未落在具体站点上**：见 §6 运行时说明；`Python / QuickJS / kernel-vod` 在本轮 49 站的停点日志中没有直接证据。把它们写成“本轮未验证项”是准确的，写成“这些站点失败的原因”则不成立。
5. **上游根因的证据上限**：登录/授权（3、38）和原生 HTTP 403/404（16、27）有明确字符串/原生响应码；其余“EMPTY/空 URL/超时”只能定位到上游插件/接口/站点返回层面，日志未抓取对外 HTTP 请求与响应状态（配置与 URL 在证据中脱敏），因此无法进一步区分“站点宕机、换域名、反爬、地域限制、插件适配失效”等细分原因。报告只按证据能证明的层级归类，不臆测。
6. **P11 PASS 中的重试事实**：i11 / i28 / i33 / i34 均为第 2 次候选/线路运行才 PASS（见 §3 补充观察），这说明“一次失败”与“站点不可用”不能划等号，也说明 2 个 FAIL 是在 3 个候选 × 3 次运行后仍失败，结论比单线失败更可信。
7. **只读声明**：本次审计未修改 `M3CatVod` 仓库任何代码/证据文件，未创建 commit，未执行 git 操作；仅在 `_p12` 生成本报告。

---

## 8. 一句话结论

P11 的 49 站矩阵中：**11 PASS / 2 FAIL（上游 403、404）/ 36 NOT_TESTED（不得计 PASS）**。36 个 NOT_TESTED 的细分：EMPTY 17（其中 i48 为工具伪源）、home 超时 3、EMPTY_PLAYER 4、PLAYER 超时 1、spider 异常 3、DETAIL_FAIL 1、PAN 上游失败 1、MIXED 1、鉴权门禁 2（夸克/百度）、sweep 候选限制 2（伪 ID/folder）、磁力能力边界 1（i25）；按归因合并：上游/插件/空数据/超时/内容不可用 30、鉴权 2、sweep 候选限制 2、磁力能力边界 1、工具伪源 1。连同 2 个上游 HTTP 失败站点，38 个未 PASS 站点中 **上游类 32、鉴权 2、sweep 候选限制 2、磁力能力边界 1、工具伪源 1；无证据指向 MAZHA 播放/解析缺陷，无证据归因 RUNTIME_MISSING/ENV**。真机复验重点：2 FAIL 的换线重试、2 个登录态站点、i1/i8 的真实条目/目录导航、7 个线路空/超时站点，以及 23 个源级空/异常站点在源恢复后的重测。
