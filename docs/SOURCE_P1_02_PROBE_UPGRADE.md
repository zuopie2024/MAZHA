# SOURCE-P1-02：站源探针口径升级

> 基线：`main @ cdbf119`（P0 修复 `ea70d4b`）。设备 `RFCX61NMQQM`。
> 本阶段只升级探针与文档：**不改站源业务、不改 JAR/订阅/用户数据、不动播放器与导航**。

## 1. 问题

旧探针用 `countVodIds(home)` 判断首页好坏，只有一行文本结论：

```
probe 风云 [风云] ids=0 detail=-
```

它把五种完全不同的情况压成同一个 `ids=0`：只返回分类、返回空列表、上游无数据、
返回结构异常、需要额外初始化参数。SOURCE-P1-01 因此有 6 个站只能标 BLOCKED。

## 2. 新探针结构

### 2.1 七个阶段，逐条记录

| 阶段 | 调用 | 超时 | 说明 |
| --- | --- | --- | --- |
| `instantiate` | `engine.spider(key)` | — | 类加载 + ext 注入 |
| `init` | 同上调用内完成 | — | 失败时记 NOT_TESTED |
| `home` | `spider.homeContent(true)` | 8 s | 主判定 |
| `category` | `spider.categoryContent(tid, "1", true, {})` | 8 s | **tid 取自该站首页真实分类**；没有分类参数 → NOT_APPLICABLE |
| `search` | `spider.searchContent(key, true, "1")` | 8 s | **关键词取该站自己的片名**；没有 → NOT_APPLICABLE |
| `detail` | `spider.detailContent([vod_id])` | 8 s | vod_id 来自首页；首页没有则用分类第一页 |
| `player` | `spider.playerContent(flag, vid, [])` | 10 s | 只记 PLAY_URL_RETURNED / RESOLVED |

每阶段一行 JSON：

```
PROBE {"site_key":"风云","site_name":"风云","site_type":3,"api":"csp_FyGuard",
"stage":"home","status":"PARTIAL","started_at":…,"duration_ms":812,
"return_length":25,"has_class":true,"class_count":1,"has_list":true,"list_count":0,
"has_vod_id":false,"vod_id_count":0,"exception_type":"","exception_message":"",
"note":"仅返回分类（1 个），无 vod_id","raw_preview":"{\"class\":[{\"type_id\"…"}
```

结尾一行汇总：

```
PROBE_SUMMARY tested=48 pass=25 partial=13 blocked=5 fail=5 elapsed_ms=283090
```

### 2.2 字段

`site_key / site_name / site_type / api / stage / status / started_at / duration_ms /
return_length / has_class / class_count / has_list / list_count / has_vod_id /
vod_id_count / exception_type / exception_message / note / raw_preview`

- `raw_preview` 上限 **220 字符**（`ProbeAnalysis.inspect(raw, 220)`），末尾补 `…`。
- `exception_message` 上限 220 字符。
- 两者都先过 **脱敏**：`token / cookie / password / passwd / pwd / auth / secret /
  stoken / access_token / refresh_token / key / sign` 的 JSON 值与 query 参数、
  `Bearer <token>` 全部替换为 `***`。

### 2.3 状态判定（`ProbeAnalysis`）

| 阶段 | PASS | PARTIAL | BLOCKED | FAIL |
| --- | --- | --- | --- | --- |
| home | 有 `vod_id`；或**只返回 class** | 有 `list` 但为空；空容器 `[]`/`{}` | 超时；云盘类前置条件未满足 | 空串；非 JSON（HTML/纯文本）；NPE 等异常 |
| category | 有 `vod_id` | 空列表 / 有结构无条目 | 超时；无真实参数 | 结构异常、解析异常 |
| search | 有 `vod_id` | 返回结构但无条目 | 超时 | 结构异常 |
| detail | 有 list 且有非空播放字段 | 有 list 但播放字段为空 | 超时 | 空串、非 JSON、`list` 为空 |
| player | — | 有返回（无论 URL 是否可解析） | 超时 | 空串 / 异常 |

关键口径：

- **只返回 class 不判 FAIL**（分类型站源的正常结构）。
- **list 为空不判站源不可用**（上游没内容 ≠ 兼容性缺陷）。
- **详情字节数不作为有效性**：以 `list` 条目与 `vod_play_url` 是否非空判定。
- **播放只到「URL 返回 / 可解析」两级**；`PLAYER_PREPARED` / `PLAYBACK_STARTED`
  需要播放器侧证据，探针一律 `NOT_TESTED`，不伪造 PASS。
- 网盘类（`csp_MyDrive*` / 含 `cloud`）在首页为空时记 BLOCKED（需登录），而不是 FAIL。

### 2.4 顺带修掉的探针缺陷

1. `firstVodId` 以前会把 `"vod_id":""` 之后紧邻的 `"type_id"` 当成 id（日志里能看到
   `vod_id=type_id`）。现在逐个候选跳过空值、JSON 结构字符与 `type_id/vod_name` 之类的占位串。
2. 首页只有 class 的站点，以前 `detail/player` 全部 NOT_APPLICABLE；现在用**分类第一页**
   作为数据源，能真正测到详情与播放。

## 3. 自动化测试

`android/catvod/src/test/java/com/m3catvod/catvod/ProbeAnalysisSelfTest.java`（无 JUnit，javac + java）：

```
javac -encoding UTF-8 -d out ProbeAnalysis.java ProbeRecord.java ProbeAnalysisSelfTest.java
java -cp out ProbeAnalysisSelfTest
→ all 46 assertions passed
```

覆盖：分类-only、空 list、正常 list、`[]`/`{}` 空容器、HTML 异常、空串、超时、
云盘前置条件、详情四种状态、播放四级标记、分类/搜索的 NOT_APPLICABLE、脱敏
（token/cookie/auth/Bearer）、preview 截断、JSON 转义。

## 4. 真机结果（2026-11-09，48 站全覆盖）

```
PROBE_SUMMARY tested=48 pass=25 partial=13 blocked=5 fail=5 elapsed_ms=283090
```

336 条阶段记录（48 站 × 7 阶段，实例化失败与未适用项同样落一条），原始日志：
`docs/evidence/source_p1_02/probe_run_2026-11-09.log`。

| 阶段 | PASS | PARTIAL | BLOCKED | FAIL | NOT_APPLICABLE | NOT_TESTED |
| --- | --- | --- | --- | --- | --- | --- |
| instantiate | 47 | 0 | 0 | 1 | 0 | 0 |
| init | 47 | 0 | 0 | 0 | 0 | 1 |
| home | 25 | 13 | 5 | 4 | 0 | 1 |
| category | 14 | 4 | 0 | 4 | 25 | 1 |
| search | 4 | 9 | 0 | 3 | 31 | 1 |
| detail | 9 | 2 | 0 | 2 | 34 | 1 |
| player | 0 | 6 | 2 | 2 | 37 | 1 |

### 4.1 六个重点复核站源（P1-01 的 BLOCKED）

| key | home | category | search | detail | player | 结论 |
| --- | --- | --- | --- | --- | --- | --- |
| 风云 | PARTIAL（class 1，list 0） | NOT_APPLICABLE（首页无 type_id） | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 结构正常但无条目，仍需 ext 参数 |
| AiDj | PASS（class 2） | **PASS（18 条）** | PARTIAL | **PASS（1441 B）** | **PARTIAL（URL 可解析）** | 分类型站源，**完全可用** |
| 视界 | PASS（class 18） | **PASS（20 条）** | PARTIAL | **PASS（728 B）** | PARTIAL（URL 返回） | 分类型站源，**可用** |
| 有声小说 | PASS（class 2） | **PASS（20 条）** | PARTIAL | **PASS（195,610 B）** | PARTIAL（非 http URL） | 分类型站源，**可用** |
| 海绵 | PASS（class 5） | **PASS（20 条）** | PARTIAL | **PASS（2362 B）** | PARTIAL（非 http URL） | 分类型站源，**可用** |
| 瓜子 | PASS（class 4） | PARTIAL（空） | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | 分类返回空，需再确认 |

**这是本阶段最重要的结论**：P1-01 里被判为"首页空"的 6 个站中，有 4 个其实是
**分类型站源**（AI 剧集、视界、有声小说、海绵），首页只给分类、内容在
`categoryContent` 里，而且详情能正常返回。它们不是兼容性缺陷，之前的 BLOCKED
完全来自探针口径。

### 4.2 基准与其余站源

- 玩偶：home PASS、detail PARTIAL（返回 200 但 `vod_play_url` 为空，需带参数二次解析）、player FAIL（`ArrayIndexOutOfBoundsException`，说明该站 `playerContent` 需要的不是裸 vod_id）。
- Dm84：home PASS、detail PASS（521 B）、player PARTIAL（返回非 http，走解析器）。
- 新6V / 多多 / MTV1 / dr_兔小贝：detail PASS；player 多为 PARTIAL（非 http 或相对路径）。
- 仍失败：`糯米`（实例化 `NoSuchMethodError`）、`cc`（`XPath.homeContent` NPE）、`YGP/厂长/热播`（返回空）、`seed/点我切源`（详情空壳）。

## 5. 覆盖核对

- 48 站全部进入探针，`instantiate` 记录 48 条（含 1 条 FAIL）。
- 7 个阶段全部有记录；不适用的阶段写 `NOT_APPLICABLE` 并给出理由，不留空。
- 分类/搜索**没有使用假参数**：`tid` 来自该站首页 `type_id`，关键词来自该站自己的 `vod_name`；
  取不到就记 `NOT_APPLICABLE`，不制造失败。

## 6. 限制

1. `player` 只到 URL 层，`PLAYER_PREPARED`/`PLAYBACK_STARTED` 仍是 NOT_TESTED（需要播放器内证据）。
2. 分类只测第一个分类的第 1 页，未遍历全部分类。
3. 搜索只测一个关键词，未测分页与 quick/normal 两条路径。
4. 耗时：全量一次约 **283 s**（逐站串行，单阶段 8 s 硬超时）。这是后台线程，不影响前台。

## 7. 下一步（等批准）

1. 用新口径重跑 P1-01 的三份文档结论（已在本文件 §4.1 给出首批）。
2. 需要"真实起播"证据时，把 `PLAYER_PREPARED`/`PLAYBACK_STARTED` 接到播放器回调，而不是在探针里伪造。
3. 聚合搜索依赖的 `category/search` 数据现在已经有了，可按站源质量排序后再设计。
