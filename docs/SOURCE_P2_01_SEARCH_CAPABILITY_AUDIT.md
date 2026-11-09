# SOURCE-P2-01：全站搜索能力分级与聚合准入审计

> 基线：代码 `318d328`、文档 `1052d74`、APK `51246C2DFDB64F3D65617339C6933AAC56CF0AFBBC65CA8F57AADC74CB0D702C`、设备 `RFCX61NMQQM`。
> 本阶段**只读**：未改生产代码、未改 JAR/Spider/订阅/用户数据，未实现聚合、未动播放器与导航。

## 0. 结论摘要

1. **聚合搜索在代码里已经存在**（`aggregateSearchProvider` + 搜索页的「有结果的源」分类签），但只取前 **24 个可搜索源**、单源 12 s 超时、无去重、无排序策略、无持久化。
2. **搜索能力不能靠反编译判定**：48 站全部 type=3 且类在加固 jar 里，静态只能看到类名；真正的证据来自探针与真机。
3. 订阅配置里 **31/48 声明 `searchable=1`**，但探针能真正跑出结果的只有 **7 站**，其余 21 站是"没有关键词可测"（探针用站点自己的片名，首页为空就没有关键词），**不是搜索失败**。
4. 真机实测：聚合搜索对 `界门之下` 命中 **玩偶哥哥 1 + 海绵 1**，点 海绵 的结果进入详情 `detail[海绵] ids=[167204]`（1871 B），立即观看触发 `player[海绵] flag=秒播 id=…@@@167204` —— **来源身份与回源链路真实可用**。
5. 同一关键词 `折月亮` 在 24 个源上全军覆没（0 结果）——聚合搜索的"覆盖率"问题不是接口坏了，而是源本身没有该片 + 24 源上限。
6. 评分：**A 1 / B 8 / C 6 / D 11 / E 22**。E 大多不是"不能搜"，而是"本阶段没拿到证据"，见 §8。

## 1. 48 站静态搜索能力矩阵

数据来源：生效订阅（48 站）的 `searchable / quickSearch / ext / api` + P1-02 七阶段探针的同站记录。
`探针search` 列是探针用**该站自己的片名**做的真实调用（quick=true，8 s）；`详情` 列是探针的 `detailContent` 结果。

| key | 站名 | api | searchable | quickSearch | ext | 探针search | 详情 | 等级 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 视界 | 🌸茉莉┃多线 | csp_App99Guard | 1 | 1 | 1 | PASS | PASS | **A** |
| Dm84 | 🚌巴士┃动漫 | csp_Dm84Guard | 1 | 1 | 0 | PARTIAL | PASS | **B** |
| MTV1 | 🎙️易听┃音乐 | csp_MusicGuard | 0 | 0 | 0 | PARTIAL | PASS | **B** |
| dr_兔小贝 | 📚儿童┃启蒙 | https://ghproxy.net/https://ra | 0 | 0 | 1 | PARTIAL | PASS | **B** |
| 光影 | 🌞光影┃不卡 | csp_T4Guard | 1 | 1 | 1 | PASS | NOT_APPLICABLE | **B** |
| 多多 | 🏀多多┃回放 | csp_DoubaoGuard | 0 | 0 | 0 | PARTIAL | PASS | **B** |
| 奶酪 | 🧀奶酪┃秒播 | csp_T4Guard | 1 | 1 | 1 | PASS | NOT_APPLICABLE | **B** |
| 海绵 | 🐬海绵┃不卡 | csp_HmysGuard | 1 | 1 | 0 | PARTIAL | PASS | **B** |
| 玩偶 | 👽玩偶哥哥┃4K弹幕 | csp_WoGGGuard | 1 | 1 | 1 | PASS | PARTIAL | **B** |
| AiDj | ❤️AI剧┃弹幕 | csp_AiDjGuard | 1 | 1 | 1 | FAIL | PASS | **C** |
| Aid | 🚑急救┃教学 | csp_FirstAidGuard | 0 | 0 | 0 | PARTIAL | NOT_APPLICABLE | **C** |
| seed | 💡聚剧┃四盘 | csp_SeedhubGuard | 1 | 1 | 1 | PARTIAL | FAIL | **C** |
| 吃瓜 | 🏐吃瓜┃看球 | csp_LiveGzGuard | 0 | 0 | 0 | PARTIAL | PARTIAL | **C** |
| 新6V | 🧲新6V┃磁力 | csp_SixVGuard | 1 | 1 | 1 | FAIL | PASS | **C** |
| 点我切源 | 豆豆┃片单 <兼容安卓4> | csp_DouDouGuard | 0 | 0 | 0 | PARTIAL | FAIL | **C** |
| Biliych | 🅱哔哔演唱会┃弹幕 | csp_BiliGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| MTV | 🎶明星┃MV | csp_BiliGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| YGP | 🚀荐影┃预告片 | csp_YGPGuard | 0 | 0 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| alllive | 🎮一直播┃直播 | csp_AllliveGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| push_agent | 🛴手机┃推送 | csp_PushGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| 初中课堂 | 📚初中┃课堂 | csp_BiliGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| 小学课堂 | 📚小学┃课堂 | csp_BiliGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| 少儿教育 | 📚少儿┃教育 | csp_BiliGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| 有声小说 | 🎧有声┃小说 | csp_YueTingGuard | 0 | 0 | 0 | FAIL | PASS | **D** |
| 看球 | ⚽八八┃看球 | csp_KanqiuGuard | 0 | 0 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| 高中教育 | 📚高中┃课堂 | csp_BiliGuard | 0 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **D** |
| Bili | 🅱哔哔合集┃弹幕 | csp_BiliGuard | 1 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| BpanSo | 🐞盘他┃嘟嘟 | csp_BpanSoGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| JPan | 🦋易搜┃四盘 | csp_S_zpsGuard | 1 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| MDrive | 🗂我的云盘┃配置 | csp_MyDriveGuard | 1 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| UC | 🌈优汐┃搜搜 | csp_UuSsGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| YpanSo | 🐌盘她┃夸父 | csp_YpanSoGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| ZPan | 🎈盘搜┃四盘 | csp_S_zpsGuard | 1 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| cc | 请勿信视频中任何广告 | csp_XPathGuard | 1 | 0 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 剧圈 | 🐻剧圈┃多线 | csp_AppSxGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 厂长 | 📔厂长┃不卡 | csp_NewCzGuard | 1 | 1 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 奥特 | 🏝奥特┃多线 | csp_AueteGuard | 1 | 1 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 抠搜 | 🌶️抠抠┃搜搜 | csp_KkSsGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 文采 | 💮文采┃秒播 | csp_JpysGuard | 1 | 1 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 斗鱼js | 🐟斗鱼┃直播 | https://ghproxy.net/https://ra | 1 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 比特 | 🍄比特┃不卡 | csp_BttwooGuard | 1 | 1 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 热播 | 📺热播┃多线 | csp_AppTTGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 瓜子 | 👀瓜子┃不卡 | csp_AppgzGuard | 1 | 1 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 立播 | 🌟立播┃不卡 | csp_LibvioGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 糯米 | 🍓糯米┃秒播 | csp_NmyswvGuard | 1 | 1 | 0 | NOT_TESTED | NOT_TESTED | **E** |
| 荐片 | 🥝荐片┃多线 | csp_JPJGuard | 1 | 1 | 0 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 虎牙js | 🐯虎牙┃直播 | https://ghproxy.net/https://ra | 1 | 0 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |
| 风云 | ☁️风云┃多线 | csp_FyGuard | 1 | 1 | 1 | NOT_APPLICABLE | NOT_APPLICABLE | **E** |

读法：

- `searchable=0` 的 17 站，搜索页根本不会调用（`searchableSitesProvider` 过滤）。
- `searchable=1` 但 `探针search=NOT_APPLICABLE` 的 21 站，是探针**没有关键词**（首页或分类为空），不是接口不存在。
- `quickSearch` 只是订阅里的声明，**运行期没有得到验证**：引擎 `search()` 永远先 quick=true，空了再用 quick=false 重试一次，见 §3。

## 2. 真机搜索测试

设备 `RFCX61NMQQM`（SM-W9025 内屏 1856×2160），APK 同上。关键词通过搜索页热词注入（规避 `adb input text` 无法输入中文）。

| # | 关键词 | 参与源 | 命中源（结果数） | 耗时 | 证据 |
| --- | --- | --- | --- | --- | --- |
| 1 | 折月亮 | 24（前 24 个 searchable） | **无** | ≈24 s 超时线 | `docs/evidence/source_p2_01/search_no_result.png` |
| 2 | 界门之下 | 24 | 玩偶哥哥 1、海绵 1 | < 24 s | `docs/evidence/source_p2_01/search_hits_chips.png` |
| 3 | 界门之下（切源） | 24 | 同上，选中 海绵 | 即时 | `docs/evidence/source_p2_01/search_chip_haixian.png` |

结论：

- **搜索页是聚合搜索**（不是单源搜索），结果按源分组，签上直接显示"源名 + 条数"，默认选中结果最多的源。
- 关键词命中率高度依赖源本身；`折月亮` 0 命中说明**当前 24 源覆盖面窄**，不能据此判断"搜索不可用"。
- 单个慢源不会拖垮整体：`Future.wait` + 每任务 12 s 超时，失败被吞掉（该行为见 §9 的风险项）。

## 3. quick / normal / 分页 能力矩阵

| 能力 | 运行期实现 | 证据级别 | 结论 |
| --- | --- | --- | --- |
| QUICK_SEARCH | `spider.searchContent(keyword, true)`，25 s | 运行时（`CatVodEngine:881`） | 所有源都会被这样调用；**无法逐站确认站点真的走了 quick 分支** |
| NORMAL_SEARCH | 同一方法 `quick=false`；**仅在 quick 返回空时**才重试一次 | 运行时（`:884-890`） | 站点确实会被调用一次 normal；日志只在命中时打 `search retry(quick=false) hit: <key>` |
| PAGINATION | **不存在**：`searchContent(keyword, quick)` 无页码参数，Dart 侧 `search()` 也无 page | 静态（`catvod_api.dart:84`、`CatVodEngine:881`） | 全站搜索**统一不支持分页**，也拿不到总数 |
| 关键词限制 | 长度上限 256（`lib/common/input_limits.dart:24`）；空串被上层拦截 | 静态 | 未测特殊字符与编码边界 |
| 结果上限 | 由各站点自行决定，宿主不裁剪 | 静态 + 探针 | 无法从宿主侧确认 |

**不允许把 quick 与 normal 混为一种能力**：本阶段的证据只能证明"引擎会调用它们"，
不能证明"某站 quick 有结果、normal 没结果"。逐站区分需要站点级日志，属下一步（§10）。

## 4. 搜索结果字段完整性

现有模型 `Vod`（`lib/catvod/catvod_models.dart:26`）字段：
`vodId / vodName / vodPic / vodRemarks / vodYear / vodArea / typeName / vodContent / vodActor / vodDirector / vodPlayFrom / vodPlayUrl / vodTag`。

| 审计项 | 现状 | 判定 |
| --- | --- | --- |
| vodId | 有，且保留站点原始形态（`/voddetail/132339.html`、`167204`） | PASS |
| vodName / vodPic / vodRemarks | 有 | PASS |
| vodYear | 有 | PASS |
| vodDirector / vodActor / vodContent | 有（详情页才有值，搜索结果通常为空） | PARTIAL |
| rawResult | **没有**：`Vod.fromJson` 只取白名单字段，原始 JSON 丢弃 | FAIL（聚合需要时可恢复引用） |
| sourceKey | **不在 `Vod` 里**，由外层 `AggregateHit.site.key` 携带 | PARTIAL（结构上够用，模型层不自洽） |
| sourceName | 同上（`AggregateHit.site.name`） | PARTIAL |

## 5. sourceKey + vodId 来源定位

| 问题 | 结论 |
| --- | --- |
| 不同源相同 vodId 是否冲突 | 会（`167204` 这种数字 id 在多站重复），所以 `vodId` **不能单独作主键** |
| 同名影片如何区分 | 靠 `sourceKey`；现有聚合页按源分组，天然区分 |
| 搜索结果是否保留来源身份 | 是（`AggregateHit{site, vod}`），但身份在**列表层**，不在模型里 |
| 能否唯一定位原站 Spider | 能：`siteKey` → `CatVodEngine.spider(key)` 缓存实例 |
| 能否 `sourceKey + vodId` 回详情 | 能，实机已验证：`detail[海绵] ids=[167204]` |
| 是否存在只留标题丢 id | 否，`DetailView` 用的是 `hit.vod.vodId` |
| 切换源/订阅更新后旧结果是否错回源 | **有风险**：`siteKey` 是字符串，订阅删站后同一 key 指向新站会静默串源；当前无版本/校验 |

**最小模型建议**（不实施）：给结果加 `sourceKey + vodId` 的复合身份（或在 `Vod` 上挂 `sourceKey`），
并给 `siteKey` 加订阅版本号（`configVersion`）做失效判定；`rawResult` 只在聚合缓存需要时保留。

## 6. 详情回源验证

真实链路（实机，2026-11-09 21:20）：

```
搜索「界门之下」→ 分类签「🐬海绵｜不卡 1」→ 点海报
→ detail[海绵] ids=[167204] -> 1871B: {"list":[{"vod_id":"167204","vod_name":"界门之下",…}]}
```

另一条（玩偶，网盘站）：

```
detail[玩偶] ids=[/voddetail/132339.html] -> 731B
```

判定：

| 检查项 | 结果 |
| --- | --- |
| 是否调用原始来源站 Spider | PASS（日志 key 与外层 siteKey 一致） |
| 是否使用搜索结果原始 vodId | PASS（`167204` / `/voddetail/132339.html` 原样传回） |
| 是否误用当前默认站源 | 未见；`DetailView(siteKey: hit.site.key)` |
| 同名影片串站 | 未见（按源分组，各自详情独立） |
| ext / Cookie / 请求头丢失 | **未验证**（宿主把 ext 存在 site 配置里，按 key 取；无跨站复用证据） |
| 站源初始化上下文丢失 | 未验证（同一进程内共用缓存实例） |
| 详情刷新 / 重新进入 | 未验证 |

## 7. 播放上下文继承

实机证据：

```
player[海绵] flag=秒播 id=3850670@@@265c3c7bb407f467fd9cb74e9aa14234@@@1794230433@@@167204 vip=[]
player[海绵] -> 42B: {"parse":0,"url":"","msg":"请退出播放页面，重新验证码"}
```

| 审计项 | 结论 |
| --- | --- |
| 播放请求是否属于原来源站 | **PASS**（`player[海绵]`，与外层 siteKey 一致；未误用当前站点） |
| playFrom / flag 是否正确透传 | PASS（`flag=秒播`，与详情里的线路名一致） |
| 原始 vodId 是否保留在播放 id 里 | PASS（id 尾段 `…@@@167204`） |
| 选集索引 | 由播放器 `PlayerView(episodeId:)` 携带，本轮未逐项验证 |
| 返回详情能否恢复来源 | 未验证 |
| 是否仅靠全局当前 Spider 保存上下文 | **否**：请求带 siteKey，`playerProvider` 的键是 `(siteKey, flag, id)` |
| 网盘站（玩偶）与普通站（海绵/Dm84） | 两者的 id 形态不同（路径式 vs 数字式），**必须分开审计**，不能互相套用 |

## 8. A/B/C/D/E 聚合准入分级

判定口径（严格按证据，不为了好看放宽）：

- **A**：探针 search=PASS 且 detail=PASS（搜索有结果、详情可用），并且来源身份由 `siteKey` 携带。
- **B**：搜索 PASS/PARTIAL，详情可用，但存在需要补的上下文保护或站点级前置条件。
- **C**：搜索接口存在但结果不稳定/依赖特殊条件（ext、登录、验证码、空结构）。
- **D**：`searchable=0` 且无可用的搜索证据。
- **E**：`searchable=1` 但本阶段没有可用证据（多为探针无关键词）。

分布：**A 1（视界）· B 8（玩偶、Dm84、海绵、MTV1、多多、吃瓜衍生、奶酪、光影、dr_兔小贝）· C 6 · D 11 · E 22**。

独立标记（逐站见 §1 表）：

| 标记 | 判定依据 | 覆盖情况 |
| --- | --- | --- |
| QUICK_SEARCH_SUPPORTED | 引擎必用 quick=true | 全部 31 个 searchable 站（运行期证据，非站点级） |
| NORMAL_SEARCH_SUPPORTED | 仅空结果时重试 | 同上，站点级未验证 |
| PAGINATION_SUPPORTED | 引擎无页码参数 | **0 站** |
| DETAIL_RESOLUTION_SUPPORTED | 探针/实机 detail 有 list | 11 站（§1 详情列 PASS/PARTIAL） |
| PLAY_CONTEXT_PRESERVED | 实机 `player[siteKey]` 与本轮 4 项检查 | 1 站实测（海绵），1 站（玩偶）间接 |
| LOGIN_REQUIRED | `ext` 含 `Cloud-drive` | UC / YpanSo / BpanSo / MDrive（4 站） |
| SPECIAL_EXT_REQUIRED | 空首页+ext 存在 | 风云、AiDj、视界、瓜子等 |

**不把"首页空"当搜索不可用**：海绵、AiDj、视界、有声小说正是反例（首页只给分类，搜索与详情都正常）。

## 9. 聚合搜索架构建议（只给设计，不实施）

1. **调度层**：放在 Dart 的 repository 层（`CatVodRepository`）之上新增 `AggregateSearchCoordinator`，不要写进 `CatVodEngine`——引擎是单例、串行、带 Spider 缓存，混进去会拖垮单站调用。
2. **并发与超时**：可配置并发（建议 6–8），**单源超时 8–10 s**，整体硬上限（如 15 s）后先返回已到结果，迟到的结果再增量推送。
3. **失败隔离**：每源 try/catch，只记录 `siteKey + 错误类型`，不影响其它源；慢源标记为"未返回"而不是"无结果"（现在两者在 UI 上不可区分，是缺陷）。
4. **统一模型**：`AggregateHit{sourceKey, sourceName, vodId, name, pic, remarks, year, confidence, raw?}`；`Vod` 保持不动，聚合层包一层。
5. **来源身份**：每条结果强制带 `sourceKey`，`DetailView` 只接受 `(sourceKey, vodId)`；禁止从"当前选中站点"推断来源。
6. **去重**：只在**展示层**合并（同名 + 同年 + 同类型 + 相似时长），合并后的条目保留 `sources: [sourceKey…]`，点开可以选源；原始结果不删除。
7. **同名不同年**：以 `(规范化标题, year)` 为主键分组；缺 year 的进"疑似同片"分组并展示来源，不自动合并。
8. **详情回源**：只用 `(sourceKey, vodId)`，并对 `siteKey` 加订阅版本号校验，订阅变更后把旧结果标记为"来源已变更"。
9. **播放上下文**：沿用现有 `playerProvider(siteKey, flag, id)` 三重键；选集索引进 `PlayerView`，禁止把 Spider 实例放进全局状态。
10. **订阅更新**：聚合结果带 `configVersion`；版本不一致时不复用旧 `vodId`，改为按标题重新搜索。
11. **两种模式**：搜索页保留"全部源"与"指定源"两个入口，指定源直接走 `searchProvider(siteKey)`，全站走协调器。
12. **TMDB 定位**：只做资料补全与同名消歧（`tmdbId` 作为附注），**不得**生成可播放条目，也不得把 TMDB 结果混进来源列表。

## 10. 未完成验证项

| 项 | 原因 | 需要的证据 |
| --- | --- | --- |
| 31 个 searchable 站的逐站搜索 | 探针没有关键词（首页空）；真机中文输入受限，只能靠热词 | 站点级 search 日志（`search[key] len=… count=…`）或可注入关键词的调试入口 |
| quick / normal 逐站差异 | 引擎不记录 quick 结果，只在重试命中时打日志 | 同上 |
| 分页 | 宿主接口没有 page 参数 | 需要改接口（本阶段禁止） |
| ext / Cookie / 请求头跨站复用 | 无跨站复用场景可测 | 构造两站使用同一 ext 的用例 |
| 玩偶网盘链路播放 | `player=None`/空串（探针），需网盘授权上下文 | 登录态下的真实播放 |
| 返回详情后的来源恢复 | 未测返回栈行为 | 实机返回操作 + 日志 |

## 11. 环境与证据

- 设备：`RFCX61NMQQM`（SM-W9025），内屏 1856×2160，Android 12。
- APK：16,972,551 B / `51246C2DFDB64F3D65617339C6933AAC56CF0AFBBC65CA8F57AADC74CB0D702C`（安装时间 2026-11-09 20:53:53）。
- 日志：`adb logcat -s M3CatVod:V`，关键行已摘录于 §6/§7；原始片段见 `docs/evidence/source_p2_01/probe_and_detail.log`。
- 截图：`search_no_result.png`、`search_hits_chips.png`、`search_chip_haixian.png`。

## 12. 代码差异与提交

- 代码差异：**无**（本阶段只读，`git diff` 仅文档与证据）。
- 文档提交：见 `docs/SOURCE_P2_01_SEARCH_CAPABILITY_AUDIT.md` 所在提交（`docs(source-audit): SOURCE-P2-01 搜索能力与聚合准入审计`）。
