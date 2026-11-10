# SOURCE-P2-04-R1｜准入矩阵差异核实与重点站源补验

- 基线：代码 `a59f859`、文档 `3c1a7e6`、APK `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85`
- 本阶段性质：只读复核 + 真机补验 + 文档修订；**生产代码零改动**
- 证据目录：[docs/evidence/source_p2_04_r1](evidence/source_p2_04_r1)

---

## 1. 原始 P2-04 结论（复核对象）

| 分类 | 数量 | 判定口径 |
| --- | ---: | --- |
| A 可参与聚合 | 5 | 玩偶、视界、光影、奶酪、Dm84 |
| B 认证后可参与 | 4 | UC、YpanSo、BpanSo、MDrive（`ext {Cloud-drive}`） |
| C 接口存在待验证 | 8 | 风云、Aid、MTV1、比特、dr_兔小贝、荐片、抠搜、瓜子 |
| D 不支持搜索 | 0 | 未反编译 jar，无法确证 |
| E 运行异常 | 21 | 12 站探针期 8 s 超时 + 9 站解析/初始化异常 |
| F 暂不准入 | 10 | 未声明搜索且未验证实现 |

## 2. 本次复核发现（四条）

1. **Dm84 的 A 类依据不成立。** P2-04 探针里 Dm84 的 `search` 阶段是 `NOT_APPLICABLE`（home 8 s 超时→没有关键词），
   A 类实际来自 P2-02/P2-03 聚合会话中的偶发命中（10 组里 1 有结果 / 1 空 / 4 超时），属"证据不足但被沿用"。
2. **E 类混装了两种性质。** 12 个 8 s 超时站中，R1 复测有 6 站恢复响应（ZPan、多多、少儿教育、JPan、Biliych、海绵），
   超时是**当时网络/上游状态**，不是站点确定性缺陷；另 5 站仍超时（文采、吃瓜、厂长、奥特、立播）。
3. **configVersion 不一致的根因已定位**：设备侧用户禁用了 `seed`，哈希输入是 47 站；宿主复算用 48 站。
   算法、初始值、乘数、位宽、字段全部一致，复算 47 站得到 `497e334e`，与设备逐字符相同。
4. **探针结果存在轮次波动**：6 站首轮正常、本轮超时（剧圈、MTV、UC、风云、YpanSo、斗鱼js），
   说明单轮探针不足以下"永久失效"结论，分类必须以可复现证据为准。

## 3. 任务 1：Dm84 的 A 类依据逐项回答

| # | 问题 | 结论 | 证据 |
| --- | --- | --- | --- |
| 1 | A 类的具体依据是哪一次测试 | **不是 P2-04 探针**，而是 P2-02/P2-03 聚合会话的偶发命中 | `evidence/source_p2_04/_agg_per_source.txt`：Dm84 1 有结果 / 1 空 / 4 超时；`live_sites.csv` 中 Dm84 search=`NOT_APPLICABLE` |
| 2 | 使用的真实关键词 | R1：`八仙！`（取自首页首条）；历史聚合：`黑色五叶草 第二季` | `dm84_recheck.log` |
| 3 | quickSearch 还是 normalSearch | 探针与聚合首轮均走 **quickSearch**（`searchContent(kw, true)`），仅在空结果时聚合才重试 normal | `CatVodEngine.probeSites()` / `CatVodEngine.search()` |
| 4 | 实际返回多少条 | **0 条**（`{"list":[]}`，11 B，2 ms） | `dm84_recheck.log` search 记录 |
| 5 | vodId 是否有效 | 搜索无返回，无法从搜索获得 vodId；首页 `vod_id`（如 `6343.html`）有效 | home 阶段 `vod_id_count=36` |
| 6 | 能否正确回源详情 | **能**：`detail` PASS，1866 ms，521 B，`vod_id=6343.html` | detail 记录 |
| 7 | 详情是否真实可解析 | **是**：含 `type_name`（奇幻,搞笑）、`vod_name`（八仙！）、`vod_pic`、`vod_year`、`vod_remarks` | `raw_preview` |
| 8 | 是否因静态声明/历史信息被误列 A | **是**：`searchable=1` + 聚合偶发命中，缺可复现的搜索命中与有效 vodId 证据 | 上述 1、4 |

**结论：A → C（接口存在待验证）。** 理由：搜索实现存在、返回结构合法、详情可回源可解析，
但两轮真实关键词下均为 0 命中，不具备 A 类"可参与聚合"的可靠性；且播放阶段未返回 URL。

## 4. 任务 2：E 类拆分（E1 / E2）

判定口径：

- **E1 确定性运行异常**：同一站点在 P2-04 与 R1 两轮中出现可复现的初始化/解析/接口/运行时异常，或稳定的确定性失败。
- **E2 探针期超时、尚未确认失效**：连续两轮均为 8 s 无响应，但没有站点侧异常证据。

| 子类 | 数量 | 站点 | 证据摘要 |
| --- | ---: | --- | --- |
| E1 | **10** | YGP、剧圈、有声小说、seed、点我切源、cc、糯米、新6V、热播、AiDj | 见下表 |
| E2 | **5** | 文采、吃瓜、厂长、奥特、立播 | 两轮均 `8001–8002 ms` 超时，无站点异常 |
| 合计 | **15** | — | 原始 21 − 本轮恢复的 6 站 |

E1 逐条（异常类型 / 阶段 / 复现次数 / 最近复现）：

| 站点 | 异常 | 阶段 | 复现 | 最近 |
| --- | --- | --- | ---: | --- |
| YGP | 返回为空（确定性空返回） | home | 2/2 | R1 `301 ms` |
| 剧圈 | `PLAY_URL_RETURNED=false`（播放阶段确定性失败） | player | 1/1（R1 未重跑） | P2-04 |
| 有声小说 | `org.json.JSONException: Value … cannot be converted to JSONObject` | search | 2/2 | R1 `364 ms` |
| seed | 详情 `vod_id=/movies/130096/@folder` 无法回源 | detail | 2/2 | R1 |
| 点我切源 | 详情 `vod_id=-1001` 无法回源 | detail | 2/2 | R1 |
| cc | `java.lang.NullPointerException … XPath.homeContent` | home | 2/2 | R1 `2 ms` |
| 热播 | 返回为空（确定性空返回） | home | 2/2 | R1 `5 ms` |
| 新6V | `ArrayIndexOutOfBoundsException length=1; index=1` | search | 2/2 | R1 `524 ms` |
| 糯米 | `NoSuchMethodError: No super method init(Landroid/content/Context;)V` | instantiate | 2/2 | R1 |
| AiDj | `Exception: 搜索空响应(检查 deviceId/installId)` | search | 2/2 | R1 `73 ms` |

E2 逐条（保留原始超时，不声称永久失效）：

| 站点 | P2-04 home | R1 home | 结论 |
| --- | --- | --- | --- |
| 文采 | BLOCKED 8002 ms | BLOCKED 8002 ms | E2 待验证 |
| 吃瓜 | BLOCKED 8002 ms | BLOCKED 8002 ms | E2 待验证 |
| 厂长 | BLOCKED 8002 ms | BLOCKED 8002 ms | E2 待验证 |
| 奥特 | BLOCKED 8002 ms | BLOCKED 8002 ms | E2 待验证 |
| 立播 | BLOCKED 8002 ms | BLOCKED 8002 ms | E2 待验证 |

> 原始超时记录未删除：`evidence/source_p2_04/live_stages.csv` 保留首轮，R1 复测写在 `evidence/source_p2_04_r1/e1_e2_recheck.csv` 的 `new_*` 列。

## 5. 任务 3：configVersion 差异根因

**结论：输入集合不同（设备禁用 `seed`，47 站 vs 宿主 48 站），不是算法差异。**
完整推导、两端原始输入、十项检查与逐步哈希见
[config_version_comparison.md](evidence/source_p2_04_r1/config_version_comparison.md)。

关键数值：

| 口径 | 输入长度 | 结果 |
| --- | ---: | --- |
| 48 站（宿主） | 1271 | `60775829` |
| 47 站（去掉 `seed`，设备） | 1247 | `497e334e` ✅ 与设备一致 |

## 6. 任务 4：Dm84 逐阶段结果

| # | 阶段 | 状态 | 关键数据 |
| --- | --- | --- | --- |
| 1 | 实例化 | PASS | 1 ms，`csp_Dm84Guard` 加载成功 |
| 2 | 初始化 | PASS | 与实例化同一调用 |
| 3 | quickSearch | PARTIAL | keyword=`八仙！`，2 ms，`{"list":[]}`，0 条 |
| 4 | normalSearch | NOT_TESTED | 探针不重试 normal；聚合侧重试属 P2-02 逻辑，本轮未触发 |
| 5 | 返回条目解析 | FAIL | 无返回条目可解析 |
| 6 | vodId 有效性 | PARTIAL | 搜索无 vodId；首页 vodId（`6343.html`）有效 |
| 7 | 来源身份保留 | PASS | `AGG` 会话中 `sourceKey=Dm84`、`sourceName=🚌巴士┃动漫` |
| 8 | 详情回源 | PASS | 1866 ms，521 B，`vod_id=6343.html` |
| 9 | 详情结构解析 | PASS | `type_name`/`vod_name`/`vod_pic`/`vod_year`/`vod_remarks` 均可解析 |
| 10 | 线路列表 | NOT_TESTED | UI 层未取证；PROBE 未覆盖线路字段 |
| 11 | 选集 | NOT_TESTED | 同上 |
| 12 | 播放 URL | **PLAY_URL_RETURNED=false** | player 阶段 110 ms，返回 346 B 头信息（`header`+UA），无 `url` |

四级状态：`PLAY_URL_RETURNED=false`、`PLAY_URL_RESOLVED=false`、`PLAYER_PREPARED=NOT_TESTED`、`PLAYBACK_STARTED=NOT_TESTED`。
**不把"URL 返回"当播放成功，本轮连 URL 都未返回。**

UI 取证失败原因（如实记录）：多次点击后设备落到 Quark 网页视图，`uiautomator dump` 返回陈旧层级，
`mCurrentFocus=null`，为避免伪造证据，UI 级选集/播放一律记 NOT_TESTED。

## 7. 玩偶哥哥授权阻塞状态

| 环节 | 状态 | 证据 |
| --- | --- | --- |
| 搜索 | PASS | R1 404 ms，keyword=`由你主动吻我吧` |
| 详情回源 | PASS | `ids=[/voddetail/134272.html]`，459 B（P2-04） |
| 线路列表 | PASS | `轉存原畫#01$$$分享原畫#01$$$代理普畫#01` |
| 播放 URL | **BLOCKED** | Quark OAuth `GET /oauth/code http=400 {"status":-1,"errno":11003,"error_info":"用户未确认授权"}` |
| 后续动作 | 需用户在设备上手动确认夸克授权后再验 | 本阶段未发起授权、未打印 Token/Cookie |

## 8. 最终 48 站互斥分类（调整前后对照）

| 分类 | P2-04 | R1 | 变动 |
| --- | ---: | ---: | --- |
| A 可参与聚合 | 5 | **4** | Dm84 → C |
| B 认证后可参与 | 4 | 4 | — |
| C 接口存在待验证 | 8 | **14** | +Dm84、+海绵、+ZPan、+JPan、+少儿教育、+Biliych |
| D 不支持搜索 | 0 | 0 | — |
| E1 确定性运行异常 | —（E=21） | **10** | 从 E 拆出 |
| E2 探针期超时待验证 | —（E=21） | **5** | 从 E 拆出 |
| F 暂不准入 | 10 | **11** | +多多（home 正常但 `searchable=0`） |
| 合计 | 48 | **48** | `A+B+C+D+E1+E2+F = 4+4+14+0+10+5+11 = 48` ✅ |

分类明细（R1）：

- **A（4）**：玩偶、视界、光影、奶酪
- **B（4）**：UC、YpanSo、BpanSo、MDrive
- **C（14）**：风云、Aid、MTV1、比特、dr_兔小贝、荐片、抠搜、瓜子、Dm84、海绵、ZPan、JPan、少儿教育、Biliych
- **E1（10）**：YGP、剧圈、有声小说、seed、点我切源、cc、糯米、新6V、热播、AiDj
- **E2（5）**：文采、吃瓜、厂长、奥特、立播
- **F（11）**：MTV、高中教育、push_agent、alllive、斗鱼js、Bili、看球、虎牙js、小学课堂、初中课堂、多多

## 9. 本阶段判定

| 项目 | 判定 | 说明 |
| --- | --- | --- |
| Dm84 分类复核 | **PASS** | 有完整两轮证据，结论为降级 |
| E1/E2 拆分 | **PASS** | 15 = 10 + 5，原始 21 站全部有归属说明 |
| configVersion 根因 | **PASS** | 复算命中设备值，差异定位到单一过滤语句 |
| Dm84 搜索→播放链路 | **PARTIAL** | 实例化/初始化/详情 PASS；search 0 命中；player 无 URL；选集/播放 NOT_TESTED |
| 玩偶专项 | **PARTIAL** | 搜索/详情/线路 PASS，播放 BLOCKED（OAuth 未授权） |
| 48 站分类一致性 | **PASS** | 合计 48，调整前后有对照 |

## 10. 尚未解决的问题

1. Dm84 的 0 命中是否为关键词特性（`八仙！` 含全角叹号）或上游索引缺失，未做第三轮验证（任务书限 2 次有效复测）。
2. 剧圈/MTV/UC/风云/YpanSo/斗鱼js 本轮由正常转为 8 s 超时，轮次波动原因未定位（属上游网络，非调度器）。
3. 巴士 UI 级选集与播放未取证（设备停在 Quark 网页视图，dump 陈旧）。
4. E2 五站与 C 类中 `searchable=?` 的站点，需要更多真实片名才能定性。
5. 玩偶播放仍待用户手动确认夸克授权。

## 11. 下一阶段启动条件

- 可以启动：在 **A=4** 的范围内做聚合准入回归（白名单本阶段未改动，仍为原 8 源）；
- 不建议启动：把 48 源全量接入、或把 C/E2 直接提升为可参与聚合；
- 前置：Dm84 的搜索命中需第三轮验证（换纯中文关键词），巴士 UI 取证需设备恢复可控状态。

---

**证据索引**（`docs/evidence/source_p2_04_r1/`）：

`baseline.md`、`probe_rerun.log`、`e1_e2_recheck.csv`、`dm84_recheck.log`、`priority_source_test.log`、
`config_version_inputs/{sites_48_host.txt,sites_47_minus_seed_device.txt,device_site_disabled.txt,trace.txt}`、
`config_version_comparison.md`、`summary.md`、`tools/{recheck_compare.py,extract_logs.py}`、
`dm84_recheck_search.png`。
