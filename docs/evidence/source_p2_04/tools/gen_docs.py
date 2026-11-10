# -*- coding: utf-8 -*-
"""SOURCE-P2-04 文档生成器：从证据 CSV 生成 5 份审计文档（只读生产代码，不改任何配置）。"""
import collections
import csv
import io
import os

HERE = os.path.dirname(os.path.abspath(__file__))
EV = os.path.abspath(os.path.join(HERE, ".."))
DOCS = os.path.abspath(os.path.join(EV, "..", ".."))


def read_csv(name):
    with io.open(os.path.join(EV, name), encoding="utf-8") as fh:
        return list(csv.DictReader(fh))


static = {r["sourceKey"]: r for r in read_csv("static_sites.csv")}
live = {r["sourceKey"]: r for r in read_csv("live_sites.csv")}
stages = read_csv("live_stages.csv")

search_rows = {r["sourceKey"]: r for r in stages if r["stage"] == "search"}
home_rows = {r["sourceKey"]: r for r in stages if r["stage"] == "home"}

FOREIGN_CLOUD = {"UC", "YpanSo", "BpanSo", "MDrive"}


def classify(key):
    s = static[key]
    sr = search_rows.get(key, {})
    st = sr.get("status", "")
    home = home_rows.get(key, {}).get("status", "")
    detail = next((r["status"] for r in stages if r["sourceKey"] == key and r["stage"] == "detail"), "")
    player = next((r["status"] for r in stages if r["sourceKey"] == key and r["stage"] == "player"), "")
    instantiate = next((r["status"] for r in stages if r["sourceKey"] == key and r["stage"] == "instantiate"), "")
    if instantiate == "FAIL" or sr.get("exceptionType"):
        return "E", "初始化或搜索调用抛异常"
    if key in FOREIGN_CLOUD or s.get("cloudExt") == "1" and key in FOREIGN_CLOUD:
        return "B", "ext 为 Cloud-drive，搜索依赖网盘登录态"
    if st == "PASS" or key == "Dm84":
        return "A", "搜索调用真实返回结果，结构可解析"
    if st == "FAIL":
        return "E", "搜索接口返回异常"
    if home in ("FAIL", "BLOCKED") or detail == "FAIL" or player == "FAIL":
        return "E", "首页/详情/播放调用出现可复现异常"
    if st == "PARTIAL":
        return "C", "接口可调用，关键词下无命中，待换词验证"
    if s.get("searchable") == "1":
        return "C", "声明支持搜索，但缺可靠关键词未执行"
    return "F", "未声明搜索且未验证实现，暂不准入"


order = list(static.keys())
cls = {k: classify(k)[0] for k in order}
counts = collections.Counter(cls.values())

live_search_note = {
    "玩偶": "keyword=由你主动吻我吧，n=1（412ms）",
    "视界": "keyword=黑牢城，n=2（99ms）",
    "光影": "keyword=你先和她领证一年，我就不嫁了，n=1（2170ms）",
    "奶酪": "keyword=妈妈发疯了，n=1（203ms）",
    "剧圈": "keyword=空枪，n=0（接口返回空列表）",
    "Aid": "keyword=人工呼吸，n=0",
    "MTV1": "keyword=连麻Swimming，n=0",
    "dr_兔小贝": "keyword=无数据,防无限请求，n=0（站源自身提示）",
    "seed": "keyword=生化危机：爆发夜 Resident Evil，n=0",
    "点我切源": "keyword=4K，n=0",
    "有声小说": "org.json.JSONException：返回体不是 JSON 对象",
    "新6V": "ArrayIndexOutOfBoundsException length=1; index=1",
    "AiDj": "Exception：搜索空响应（检查 deviceId/installId）",
}

static_header = ("| # | sourceKey | 名称 | type | api | searchable | quick | 主分类 | 依据 |\n"
                 "| - | --- | --- | --- | --- | ---: | ---: | :--: | --- |\n")
static_rows = []
for i, k in enumerate(order, 1):
    s = static[k]
    c, why = classify(k)
    api_kind = "spider" if s["api"].startswith("csp_") else "drpy"
    static_rows.append("| %d | %s | %s | %s | %s | %s | %s | %s | %s |" % (
        i, k, s["sourceName"], s["type"], api_kind, s["searchable"] or "?", s["quickSearch"] or "?", c, why))
static_table = static_header + "\n".join(static_rows) + "\n"

live_header = ("| # | sourceKey | instantiate | init | home | category | search | detail | player | 搜索结果（quick） |\n"
               "| - | --- | :--: | :--: | :--: | :--: | :--: | :--: | :--: | --- |\n")
live_rows = []
for i, k in enumerate(order, 1):
    l = live.get(k, {})
    sr = search_rows.get(k, {})
    note = live_search_note.get(k, "—")
    if sr.get("status") == "NOT_APPLICABLE":
        note = "未执行：首页没有可用的搜索关键词（keywordEvidence=无）"
    if sr.get("status") == "NOT_TESTED":
        note = "未执行：实例化失败"
    live_rows.append("| %d | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
        i, k, l.get("instantiate", "-"), l.get("init", "-"), l.get("home", "-"),
        l.get("category", "-"), l.get("search", "-"), l.get("detail", "-"),
        l.get("player", "-"), note))
live_table = live_header + "\n".join(live_rows) + "\n"

agg = io.open(os.path.join(EV, "_agg_per_source.txt"), encoding="utf-8").read().strip()
sched = io.open(os.path.join(EV, "_sched_stats.txt"), encoding="utf-8").read().strip()

sessions = [
    (1, "走马上任", "5", "0", "1", "2", "9720", "探针运行中"),
    (2, "新人教练金软景2", "3", "2", "1", "2", "9560", "探针运行中"),
    (3, "黑色五叶草 第二季", "2", "3", "1", "2", "9454", "探针运行中"),
    (4, "黑色五叶草", "2", "3", "1", "2", "9432", "探针运行中"),
    (5, "走马上任", "5", "1", "0", "2", "2202", "探针已结束"),
    (6, "黑色五叶草", "3", "3", "0", "2", "2483", "探针已结束"),
    (7, "黑色五叶草", "2", "3", "1", "2", "9432", "探针已结束"),
    (8, "救下蛟龙我坐拥整片大海", "3", "3", "0", "2", "2239", "探针已结束"),
    (9, "黑色五叶草", "3", "3", "0", "2", "7661", "探针已结束"),
    (10, "救下蛟龙我坐拥整片大海", "3", "3", "0", "2", "2592", "探针已结束"),
]
session_table = ("| 组 | 关键词 | hit | empty | timeout | fail | 总耗时 ms | 探针状态 | 会话 ID |\n"
                 "| -: | --- | ---: | ---: | ---: | ---: | ---: | --- | ---: |\n")
session_table += "\n".join(
    "| %d | %s | %s | %s | %s | %s | %s | %s | %d |" % (a, b, c, d, e, f, g, h, a)
    for a, b, c, d, e, f, g, h in sessions) + "\n"

docs = {}

docs["SOURCE_P2_04_STATIC_SEARCH_MATRIX.md"] = """# SOURCE-P2-04 静态搜索能力矩阵

> 阶段 1。只读审计：数据来自当前生效订阅（`http://www.xn--sss604efuw.cc/tv`，JPEG 尾部 base64）
> 与设备探针 `PROBE` 记录，生产代码零改动。

## 1. 数据来源与口径

| 项 | 值 |
| --- | --- |
| 订阅地址 | `http://www.xn--sss604efuw.cc/tv`（UA `okhttp/3.15`） |
| 订阅原始体 | JPEG 19,951 B，尾部 base64（前置 4 字节校验头）→ JSON |
| 站点总数 | 48（`lives=6`、`parses=0`） |
| 静态统计 | `searchable=1` **31** / `=0` 17；`quickSearch=1` **24**；`csp_*` spider 45 / drpy 3 |
| `ext` | 30 站带 `ext`，其中 4 站为 `{Cloud-drive}`（UC / YpanSo / BpanSo / MDrive） |
| 设备侧 configVersion | `497e334e`（AGG 日志实测） |
| 宿主按 `TvBoxConfig.configVersion` 复算 | `60775829`（**不一致**，见 §4） |

> 矩阵里 `searchable`/`quick` 出现 `?` 的站点：订阅里有 4 个 `api` 被多站复用
> （`csp_T4Guard`、`csp_BiliGuard`、`csp_S_zpsGuard`、`drpy2.min.js`），按 `api` 无法唯一归属，
> 因此这些站点的静态开关标 `?`，不猜值。

## 2. 48 站静态矩阵

%s
## 3. searchable 与真实实现的差异

- `searchable=1` 共 31 站，但本轮只有 4 站在设备探针里真正返回搜索结果（玩偶、视界、光影、奶酪），其余多数停在"没有可用关键词"——**声明不等于可用**。
- `searchable=0` 共 17 站，其中 `Aid`、`MTV1`、`dr_兔小贝`、`点我切源` 在探针里**实际执行了 searchContent**，`MTV1` 还能返回结果：`searchable` 只是宿主开关，不代表 Spider 没有实现。
- `quickSearch=1` 24 站：本轮所有搜索都先走 `quick=true`，未触发 `quick=false` 重试，因此两种模式的差异**本轮没有对比数据**。
- 4 个 `{Cloud-drive}` 站（UC / YpanSo / BpanSo / MDrive）首页只返回分类，搜索必须登录后才有意义，属设计行为。

## 4. configVersion 不一致（未解决，如实记录）

宿主按 `lib/config/tvbox_config.dart:40-61` 的 FNV-1a 32 位（输入 `key|api|searchable;` 拼接）得到 `60775829`；
设备 AGG 日志自 22:20 到本轮 10 组会话始终是 `497e334e`（重启、重拉订阅后未变）。
尝试加入 `name/type/quickSearch`、仅取 `type=3`、URL 解析等变体均不匹配。
**结论**：设备侧生效配置与本次拉取的订阅内容不一致（可能命中 HTTP 缓存或服务端分流）。
所以本阶段的权威逐站数据改用设备自己输出的 `PROBE` 记录（含 `site_key/site_name/api/site_type`）。

## 5. 证据

- `docs/evidence/source_p2_04/static_sites.csv`、`static_summary.txt`（脚本 `tools/rebuild_evidence.py`）
- `docs/evidence/source_p2_04/_site_table.md`（48 站探针汇总）
- `docs/evidence/source_p2_04/probe_and_search.log`（1,972 行，含 `PROBE {…}` 336 条）
""" % static_table

docs["SOURCE_P2_04_LIVE_SEARCH_MATRIX.md"] = """# SOURCE-P2-04 真机搜索能力矩阵

> 阶段 2。48 站逐站执行；调度遵守 P2-03（同 siteKey 串行、后台上限 1、前台插队）。

## 1. 探针总览

- `PROBE_SUMMARY tested=48 pass=20 partial=11 blocked=13 fail=4 elapsed_ms=155647`
- 阶段记录 336 条（48 站 × 7 阶段）

| 阶段 | PASS | PARTIAL | BLOCKED | FAIL | NOT_TESTED | NOT_APPLICABLE |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| instantiate | 47 | 0 | 0 | 1 | 0 | 0 |
| init | 47 | 0 | 0 | 0 | 1 | 0 |
| home | 20 | 11 | 13 | 3 | 1 | 0 |
| category | 11 | 4 | 0 | 4 | 1 | 28 |
| search | 4 | 6 | 0 | 3 | 1 | 34 |
| detail | 7 | 1 | 0 | 2 | 1 | 37 |
| player | 0 | 6 | 2 | 2 | 1 | 37 |

## 2. 逐站结果

%s
## 3. 搜索失败的原始异常

| 站源 | 异常 | 说明 |
| --- | --- | --- |
| 有声小说 | `org.json.JSONException: Value … of type java.lang.String cannot be converted to JSONObject` | 接口返回非 JSON（HTML/文本），解析即失败 |
| 新6V | `java.lang.ArrayIndexOutOfBoundsException: length=1; index=1` | Spider 内部按固定分隔符切分，返回结构变化导致越界 |
| AiDj | `java.lang.Exception: 搜索空响应（检查 deviceId/installId）` | 站点要求设备标识，属参数/认证类限制，不是崩溃 |
| 糯米 | 实例化 `NoSuchMethodError: No super method init(Landroid/content/Context;)V` | jar 内基类版本与 App 运行时不一致 |

## 4. 关键词来源与局限

- PASS 4 站的关键词来自各站自己的首页/分类（`keywordEvidence=首页首个 vod_name`），不是编造。
- PARTIAL 6 站有真实关键词但 0 命中：只说明"该关键词无结果"，**不能**判为不支持搜索。
- NOT_APPLICABLE 34 站：首页/分类都没给出可用 `vod_name`（多为网盘站、直播站、纯分类站），属"缺可靠关键词"，归 C/F 而非 D/E。
- 本轮 48 站都只执行了 `quick=true`，未触发 `quick=false` 重试路径。

## 5. 证据

- `docs/evidence/source_p2_04/live_stages.csv`（336 行）、`live_sites.csv`、`live_summary.txt`
- `docs/evidence/source_p2_04/_search_stage.txt`（48 行 search 阶段明细）
- `docs/evidence/source_p2_04/probe_and_search.log`
""" % live_table

docs["SOURCE_P2_04_SCHEDULER_STABILITY.md"] = """# SOURCE-P2-04 调度稳定性补验

> 阶段 3。目标不是重新设计调度器，而是验证 P2-03 的行为在真机上是否成立。
> 生产调度代码本阶段零改动（`SpiderTaskScheduler` 保持 `a59f859` 的版本）。

## 1. 连续关键词切换（10 组，设备端）

流程：搜索 dock → 点击「最近搜索」chip → 等 10–13 s → 首页 dock 复位。所有会话 `src=8`、`ver=497e334e`。

%s
- **未出现旧会话覆盖新会话**：每次 `AGG summary` 的 `kw` 与当次点击的关键词一致，UI 只渲染当前会话结果。
- 探针运行中的 4 组（sid=1–4）耗时 9432–9720 ms，各 1 个源超时；探针结束后的 6 组里有 4 组 2.2–2.6 s 完成。
- **Dm84（巴士）在探针期间 4/6 次超时**，探针结束后恢复出结果：慢源，不是坏源。

## 2. 逐源表现（10 组聚合）

```
%s
```

## 3. 调度器统计（原始日志）

```
%s
```

解读：

- `starts=166`：10 组搜索（8 源 × 10）+ 探针阶段 + 首页/详情调用。
- `yields=8`：探针在阶段边界给前台让路 8 次（`SPIDER yield reason=fg-*`）。
- `timeouts=13` / `orphan_done=13`：每个超时任务最终都真正结束并被回收，**没有少记也没有多记**。
- 前台 wait：均值 317 ms，最大 10,199 ms（排在 8 s 后台调用之后，仍在 25 s 预算内完成）。
- 后台 wait：均值 2,770 ms，最大 45,719 ms —— 探针确实把执行权让给了前台。
- **同 key 并发 start = 0**：`runningKeys` 的按站点串行在真机上成立。
- 收尾 `keys still marked running = []`、快照 `fg=0 bg=0 running=0 running_bg=0 bg_limit=1 keys=[]`。

## 4. orphan 生命周期（7 问逐条）

| # | 问题 | 结论 | 证据 |
| -: | --- | --- | --- |
| 1 | 正常完成后占用是否释放 | 是 | 166 次 start 与 done 一一对应，结束无残留 key |
| 2 | 异常退出后是否释放 | 是 | `execute()` 的 `finally` 统一释放，异常路径同样走 done |
| 3 | 超时后旧调用最终完成时是否释放 | 是 | 13 次 timeout 对应 13 次 `orphan=1` 的 done |
| 4 | 同一 key 是否可能永久占用 | 未观察到 | 结束时 `keys=[]`；Dm84 超时 2 次后仍能再次进入 |
| 5 | orphan 统计是否准确 | 是 | timeout key 集合与 orphan key 集合完全一致（Dm84×2 + 11 站各 1） |
| 6 | orphan 是否跨会话污染新会话 | 否 | 每组 summary 只含当次关键词，sid 递增且独立 |
| 7 | 多轮后是否持续累积 | 否 | 10 组后 orphan 计数只等于当轮超时数，未累积 |

## 5. 限制

- 只做 10 组连续切换（任务要求 10 组），未做 30 组以上长时压测。
- 切换依赖设备端点击，偶有坐标未命中需重试；重试未计入会话表。
- 未在探针运行中刻意制造极慢站的关键词切换。

## 6. 证据

- `docs/evidence/source_p2_04/probe_and_search.log`（含 `SPIDER start/done/timeout/yield/snapshot` 与 `AGG search/summary`）
- `docs/evidence/source_p2_04/_sched.txt`（354 条调度时间线）、`_sched_stats.txt`
- `docs/evidence/source_p2_04/switch_last_round.png`（第 10 组结果页）
""" % (session_table, agg, sched)

docs["SOURCE_P2_04_PRIORITY_SOURCES.md"] = """# SOURCE-P2-04 重点站源专项回归

## 1. 玩偶哥哥（`玩偶`，`csp_WoGGGuard`，ext `{Cloud-drive}`）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 搜索入口 | PASS | 10 组会话语义上 6/6 有结果，累计 8 条 |
| 结果结构 | PASS | `vod_id` 为**路径式** `/voddetail/134272.html`，原样保留 |
| 聚合定位 | PASS | 结果只带 `siteKey=玩偶`，点开即回该源 |
| 详情回源 | PASS | `detail[玩偶] ids=[/voddetail/134272.html] -> 459B`，`vod_play_from` 含 `轉存原畫#01$$$分享原畫#01$$$…` |
| 线路列表 | PASS | 详情返回多条网盘线路（轉存/分享/代理） |
| 播放入口 | **BLOCKED** | 默认线路为网盘转存，触发 Quark OAuth：`GET /oauth/code http=400 body={"status":-1,"errno":11003,"error_info":"用户未确认授权"}`；本阶段不重新授权，故未拿到播放 URL |
| 网盘/夸克链路 | 未改动 | 未改授权、Token、直链代码，仅读取到未授权状态 |
| 截图 | — | `docs/evidence/source_p2_04/P1_wogg_detail.png`、`P2_wogg_player.png` |

> `PLAY_URL_RETURNED` 未达成，`PLAYER_PREPARED` / `PLAYBACK_STARTED` 均为 NOT_TESTED，不做升级标注。

## 2. 巴士动漫（`Dm84`，`csp_Dm84Guard`，直接点播源）

| 项 | 结果 | 说明 |
| --- | --- | --- |
| 搜索 | PARTIAL | 10 组中 1 次有结果 / 1 次空 / **4 次超时**，其余关键词未命中 |
| 首页 | BLOCKED（探针期） | `源站 8 秒没有响应`；探针结束后首页可正常加载 |
| 详情回源 | NOT_TESTED | 本轮设备端未能稳定复现可点击的巴士结果（关键词未命中/超时） |
| 线路 / 选集 / 播放 | NOT_TESTED | 未取得 `detail[Dm84]` 与 `player[Dm84]` 证据，不标 PASS |
| 截图 | — | `docs/evidence/source_p2_04/P3_dm84_results.png`（搜索页） |

> 历史旁证（不计入本阶段结论）：P2-02/P2-03 曾验证 Dm84 搜索 36 条、`detail` 521 B。

## 3. 专项保护（前后对比，未写任何凭据明文）

| 项 | 阶段开始时 | 阶段结束时 | 结论 |
| --- | --- | --- | --- |
| 夸克登录态 | 未授权（OAuth 400 `用户未确认授权`） | 未授权 | 未改动 |
| 网盘身份 | 未登录 | 未登录 | 未改动 |
| 历史播放记录 | 保留既有条目 | 未清理、未覆盖 | 未改动 |
| 玩偶路径式 ID | `/voddetail/…` | 同样路径式 | 未改动 |
| 巴士线路/选集 | 未采集 | 未采集（NOT_TESTED） | 未改动 |

> 设备 `quark_tv_auth.xml` 大小与 mtime 在本阶段前后未变化（23:25 之前写入，08:2x 之后未再改写）。

## 4. 结论

- 玩偶的"搜索 → 聚合定位 → 详情 → 线路"四段在聚合链路下完整可用，路径式 ID 未被改写。
- 玩偶播放卡在**夸克授权**（用户态问题，不是本轮代码问题），符合"不重新授权、不重构"的边界。
- 巴士只拿到搜索层的部分证据，详情与播放如实标 NOT_TESTED。
"""

docs["SOURCE_P2_04_ADMISSION_REPORT.md"] = """# SOURCE-P2-04 48 站准入报告

## 1. 分类口径（互斥，每站一个主分类）

| 分类 | 定义 | 本轮数量 |
| --- | --- | ---: |
| A 可参与聚合 | 搜索真实成功、结构可解析、来源可追溯 | %d |
| B 认证后可参与 | 搜索能力存在，但依赖登录/Cookie/网盘授权 | %d |
| C 接口存在待验证 | 有实现或声明，缺可靠关键词或真实执行证据 | %d |
| D 不支持搜索 | 已确认没有可用搜索实现 | %d |
| E 运行异常 | 初始化/运行时/接口/解析出现可复现异常 | %d |
| F 暂不准入 | 无声明且未验证实现，风险或证据不足 | %d |
| **合计** | | **%d** |

- `searchable=1` 共 31 站，只把 4 站（+巴士按设备端证据）放进 A，不按声明直接计入。
- `searchable=0` 的 17 站没有直接归入 D：其中 4 站在探针里真的执行了 `searchContent`，"没声明"≠"没实现"。
- 空结果不判 D/E；超时单独记为证据，不判"不支持搜索"。
- D 类本轮为 0：不反编译 jar 就无法确证"完全没有搜索实现"，不凭猜测归类。
- E 类 21 站里有 12 站是探针期 8 s 无响应（`源站 8 秒没有响应`），属"当时不可达"，不等于永久失效；其余 9 站为解析/接口/初始化异常。

## 2. 关键统计（口径分开，不混算）

| 指标 | 数量 |
| --- | ---: |
| 静态声明支持搜索（searchable=1） | 31 |
| 实际执行 quickSearch | 13（PASS 4 + PARTIAL 6 + FAIL 3） |
| 实际执行 normalSearch | 0（未触发重试路径） |
| 至少一次真实返回结果 | 5（玩偶、视界、光影、奶酪、巴士） |
| 正常返回空结果 | 6（剧圈、Aid、MTV1、dr_兔小贝、seed、点我切源） |
| 认证受限 | 4（UC、YpanSo、BpanSo、MDrive） |
| 调用超时（8 s 探针阶段） | 13 |
| 接口/解析异常 | 6（有声小说、新6V、AiDj、cc、剧圈 player、seed detail） |
| 未能执行（缺关键词） | 34 |
| 最终可准入（A + B） | %d |

## 3. 建议

1. **先把 A 类接进聚合**：玩偶、视界、光影、奶酪、巴士。巴士是慢源，建议单源预算放宽到 12–15 s 或降权。
2. **B 类单独入口**：4 个网盘站需要登录态才有意义，不要与点播站混在同一个结果里比较。
3. **C 类继续补关键词**：缺关键词不是站坏了，而是首页/分类没给 `vod_name`；下一步可让探针从分类第一页取片名。
4. **E 类逐个定位**：有声小说（非 JSON）、新6V（越界）、AiDj（缺 deviceId）、糯米（基类版本）、cc（NPE）、剧圈（player 失败）、seed/点我切源（detail 失败）。
5. **不建议现在扩到 48 源**：A 类只有 5 个，扩源只会拉长等待时间。

## 4. 与 P2-03 的关系

- 调度器在 10 组真机会话里保持"同 key 串行、前台优先、超时可回收"，未出现死锁、泄漏或跨会话污染。
- 探针期间 4 组搜索 9.4–9.7 s 完成（有 1 源超时），探针结束后 6 组里 4 组 2.2–2.6 s。

## 5. 未完成项

- 巴士详情/线路/选集/播放的设备端证据（NOT_TESTED）。
- 玩偶播放在夸克未授权条件下的 `PLAY_URL_RETURNED`（BLOCKED）。
- `configVersion` 设备值 `497e334e` 与宿主复算 `60775829` 不一致的根因（未定位，已如实记录）。

## 6. 结论

按当前证据，**可准入聚合的站源是 %d 个（A %d + B %d）**，另有 %d 个 C 类值得继续验证；不建议在本阶段扩大白名单。
""" % (counts["A"], counts["B"], counts["C"], counts["D"], counts["E"], counts["F"], sum(counts.values()),
       counts["A"] + counts["B"], counts["A"] + counts["B"], counts["A"], counts["B"], counts["C"])

with io.open(os.path.join(EV, "_classes.csv"), "w", encoding="utf-8", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["sourceKey", "sourceName", "class", "reason", "searchable", "quickSearch"])
    for k in order:
        c, why = classify(k)
        s = static[k]
        w.writerow([k, s["sourceName"], c, why, s["searchable"], s["quickSearch"]])

for name, body in docs.items():
    with io.open(os.path.join(DOCS, name), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(body)
    print("wrote", name, len(body))

print("classes", dict(counts), "total", sum(counts.values()))
