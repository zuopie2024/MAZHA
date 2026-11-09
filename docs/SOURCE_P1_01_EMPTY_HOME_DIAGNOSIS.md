# SOURCE-P1-01：首页空站源与剩余失败定性审计

> 只读审计。基线：代码 `ea70d4b`、文档 `c425a6c`、APK `99554523…78BD`。
> 环境：SM-W9025 / `RFCX61NMQQM`；应用 0.1.0；探针 `probe done, tested=48`。
> 本阶段**未修改任何代码、订阅、JAR、配置与用户数据**。

## 0. 口径说明（很重要）

内核探针 `probeSites()` 判定"首页有内容"的方式是统计返回 JSON 里的 `"vod_id"` 个数（`CatVodEngine.java:378-389`）：

```java
String home = withTimeout(() -> spider.homeContent(true), 8);
int ids = countVodIds(home);   // 只数 "vod_id"
```

因此 **`ids=0` 有三种完全不同的含义**：

1. 首页只返回分类（`{"class":[…]}`），本来就没有推荐位 —— 属正常结构；
2. 首页返回空列表 / 空壳 JSON；
3. 上游真的没内容或请求失败但被 spider 吞掉。

本阶段无法仅凭探针区分这三者（探针不记录响应长度与 `class` 键），这是**探针口径限制**，不是站源结论。下文对每个站点给出可确证的部分，并把不可确证的部分标为 BLOCKED 或 NOT_TESTED。

## 1. A 组：10 个 `ids=0` 站源

### 1.1 配置事实（来自生效订阅，只读解析）

| key | api | ext | 类型推断 |
| --- | --- | --- | --- |
| UC | `csp_UuSsGuard` | `{Cloud-drive: …}` | 网盘类 |
| YpanSo | `csp_YpanSoGuard` | `{Cloud-drive: …}` | 网盘类 |
| BpanSo | `csp_BpanSoGuard` | `{Cloud-drive: …}` | 网盘类 |
| MDrive | `csp_MyDriveGuard` | `{Cloud-drive: …}` | 网盘类（站名「我的云盘」） |
| 风云 | `csp_FyGuard` | `{type, name}` | 需分类参数 |
| AiDj | `csp_AiDjGuard` | `{type, name, danMu}` | 需分类参数 |
| 视界 | `csp_App99Guard` | 字符串，364 字符 | 内嵌配置 |
| 有声小说 | `csp_YueTingGuard` | 无 | 常规点播/音频 |
| 海绵 | `csp_HmysGuard` | 无 | 常规点播（设备上有 `sp_Hmys.xml` 持久化） |
| 瓜子 | `csp_AppgzGuard` | 无 | 常规点播 |

### 1.2 逐站结论

| key | 实例化 | 首页 | 详情 | 归因 | 可修复性 |
| --- | --- | --- | --- | --- | --- |
| UC | PASS | BLOCKED | NOT_TESTED | 网盘类：首页列的是"我的云盘"，未授权/未登录时必然为空；`appSx.xml` 说明该站有独立持久化状态 | 无需修代码；属"需用户登录"的预期空态 |
| YpanSo | PASS | BLOCKED | NOT_TESTED | 同上（Cloud-drive） | 同上 |
| BpanSo | PASS | BLOCKED | NOT_TESTED | 同上（Cloud-drive） | 同上 |
| MDrive | PASS | BLOCKED | NOT_TESTED | 同上（Cloud-drive），站名即「我的云盘」 | 同上 |
| 风云 | PASS | BLOCKED | NOT_TESTED | ext 声明了 `type/name`，首页无参数时返回空的可能性高 | 需分类页验证后才能定性 |
| AiDj | PASS | BLOCKED | NOT_TESTED | 同上（`type/name/danMu`） | 需分类页验证后才能定性 |
| 视界 | PASS | BLOCKED | NOT_TESTED | ext 为 364 字符内嵌配置，首页空可能与配置解析有关 | 需抓 ext 内容后判断 |
| 有声小说 | PASS | BLOCKED | NOT_TESTED | 无 ext、无异常；`homeContent` 返回不含 `vod_id` | 需看 `class` 结构才能定性 |
| 海绵 | PASS | BLOCKED | NOT_TESTED | 同上；`sp_Hmys.xml` 存在，说明站点写入了状态 | 同上 |
| 瓜子 | PASS | BLOCKED | NOT_TESTED | 同上 | 同上 |

**A 组共同点**：10 站全部**能实例化、`homeContent` 8 s 内正常返回、无异常**，没有任何一个抛错。也就是说它们不是"运行时坏了"，而是"返回里没有 `vod_id`"。

**其中 4 站（UC/YpanSo/BpanSo/MDrive）有明确解释**：网盘类站点的首页内容来自用户自己的网盘，未授权时为空是设计行为，**不应算兼容性缺陷**。

## 2. B 组：剩余 6 个失败站源

| key | 实际异常（原文片段） | 触发位置 | 归因 | 结论 |
| --- | --- | --- | --- | --- |
| 剧圈 | `IllegalStateException: 源站 8 秒没有响应（站点可能已宕机或换域名）` | `withTimeout(homeContent, 8)` | 上游慢/不可达（P0 前是"缺类"，现已能加载） | BLOCKED（需放宽超时或换线路复测） |
| 文采 | 同上 | 同上 | 上游 | BLOCKED |
| 奥特 | 同上 | 同上 | 上游 | BLOCKED |
| 立播 | 同上 | 同上 | 上游 | BLOCKED |
| cc | `NullPointerException: Attempt to read from field 'java.util.LinkedHashMap com.github.catvod.spider.merge.j.a.h' on a null object reference in method 'String com.github.catvod.spider.XPath.homeContent(boolean)'` | `XPath.homeContent` | **单站实现/参数缺失**：`XPath` 依赖的配置对象 `merge.j.a` 为 null（未从 `ext` 初始化） | FAIL（单站问题，非公共运行时） |
| 糯米 | `NoSuchMethodError: No super method init(Landroid/content/Context;)V in class Lcom/github/catvod/crawler/Spider` | 反射调用 `init(Context)` | **基类版本差异**：该站 class 按"新 API"编译，宿主的 `com.github.catvod.crawler.Spider`（base.apk 内）没有 `init(Context)` 单参方法 | FAIL（单站兼容，需适配层） |

**可确证的公共结论**：这 6 个里没有新的公共运行时缺陷。4 个是上游无响应，2 个是单站实现差异（一个空配置、一个 API 版本）。

## 3. C 组：已有首页数据的站源

> 口径：详情"返回字节"不等于有效；播放列表非空不等于能起播。下面只用**返回内容本身**判断。

| key | 首页 | 详情字节 | `play=yes` | 返回内容判读 | 结论 |
| --- | --- | --- | --- | --- | --- |
| 玩偶（基准） | 255 条 | 525 B | 是 | 含 `vod_play_from` / `vod_play_url` | PASS（基准，未修改） |
| Dm84（基准） | 36 条 | 521 B | 是 | 含播放列表结构 | PASS（基准，未修改） |
| 新6V | 18 条 | 1165 B | 是 | 含播放列表 | PASS（详情结构有效） |
| MTV1 | 24 条 | 2053 B | 是 | 音乐站，播放列表为 `…/mp3/xxx.html#歌名` | PASS（结构有效，未真实起播） |
| 多多 | 24 条 | 297 B | 是 | 含播放字段 | PASS（结构有效） |
| 吃瓜 | 20 条 | 316 B | 是 | 体育直播，含播放字段 | PARTIAL（直播源，需当时段） |
| 点我切源 | 1 条 | 11 B | 否 | 详情仅空壳 | FAIL（详情无效） |
| 奶酪 | 20 条 | 79 B | 否 | 原文：`{"code":1,"msg":"数据列表","page":1,"pagecount":0,"limit":"20","total":0,"list":[]}` —— **空列表** | FAIL（首页有、详情空） |
| 光影 | 20 条 | 79 B | 否 | 与奶酪同构（79 B 空壳） | FAIL（同上） |
| seed | 20 条 | **0 B** | 否 | 首条 id 的详情返回空串 | FAIL（0 B 单独标记，不计通过） |

**基准链路复核**：玩偶、Dm84 的首页条数与详情字节与 P0 复测一致，未因本次审计发生变化。

## 4. 归因汇总

| 类别 | 站点数 | 站点 |
| --- | --- | --- |
| 公共运行时问题 | 0 | —（P0 已修完，本轮无新增） |
| 单站实现/参数问题 | 2 | cc（配置对象为 null）、糯米（`init(Context)` 版本不符） |
| 上游服务异常/超时 | 4 | 剧圈、文采、奥特、立播 |
| 数据结构不兼容（详情空壳） | 3 | 奶酪、光影、点我切源 |
| 空详情（0 B） | 1 | seed |
| 需用户登录/授权（网盘类） | 4 | UC、YpanSo、BpanSo、MDrive |
| 探针口径无法定性（需看 `class` 结构） | 6 | 风云、AiDj、视界、有声小说、海绵、瓜子 |

## 5. 值不值得修

| 站点 | 建议 | 理由 |
| --- | --- | --- |
| UC / YpanSo / BpanSo / MDrive | **不值得修** | 网盘类，空态是"未登录"的正常表现；应做的是空态文案而不是适配 |
| 剧圈 / 文采 / 奥特 / 立播 | **暂不修** | 上游 8 s 无响应，属外部问题；可先放宽超时复测一次再定 |
| cc | 可修（单站） | 需要按该站 `ext` 初始化 `XPath` 的配置对象，改动小但属单站适配 |
| 糯米 | 可修（适配层） | 需要兼容"只实现 `init(Context)`"的 Spider 基类差异，会影响同类老包 |
| 奶酪 / 光影 / 点我切源 / seed | **暂不修** | 上游详情返回空列表，属数据侧问题 |
| 风云 / AiDj / 视界 / 有声小说 / 海绵 / 瓜子 | **先验证再定** | 需分类页/`class` 结构证据，不能凭 `ids=0` 判死 |

## 6. 下一阶段建议（不改代码的前提下）

1. 探针口径升级（需批准）：记录 `homeContent` 返回长度与是否含 `"class"` 键，才能把 A 组剩余 6 站定性。
2. 分类/搜索探针（需批准）：对风云、AiDj、视界等带 `ext` 的站点，用 `categoryContent` 验证首页空是否为正常结构。
3. 不建议现在做：网盘类适配、上游失效站点的重试策略、任何"自动修复"。

## 7. 证据索引

| 证据 | 内容 |
| --- | --- |
| `probe done, tested=48` | 48 站全量探针 |
| `probe 奶酪 … detail=79B` + `probe detail raw[奶酪]: {"code":1,…,"total":0,"list":[]}` | 详情空列表实证 |
| `probe seed … detail=0B` | 0 B 详情 |
| `probe cc failed: … XPath.homeContent … merge.j.a … null` | cc 的 NPE 精确位置 |
| `probe 糯米 failed: … No super method init(Context) … Spider` | 基类版本差异 |
| `spider jar ready: … md5=9d5f341a… size=1411181` | P0 修复仍生效 |
| 订阅解析 | sites=48 / lives=6 / parses=0；10 站的 api 与 ext 见 §1.1 |
