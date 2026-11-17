# P7 公共运行时消费与站源生态验证（任务 A–E）

基线：代码 `b386b72` / 证据 `8ee7315`，装机 `versionCode=2024`、SHA256 `AF0636E9…`。
本批交付：`9fdeb5a`（字段过边界 + 节点日志 + js-api 归类）、`873bdec`（整轮预算）、`7ffe70b`（单次抓取截止）。
最终 APK：`versionCode=2028`、`18,445,108 B`、SHA256 `9FE65751CD0317B0BA425EC5CDA4908261D9600DECB3802217C1A17C71F042B4`，装机 `2026-11-17 17:09`。

---

## 一、任务 A：递归发现真机验证（真实外部订阅）

样本：`https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json`（**storeHouse 多仓索引**，10797 字符，93 个子源地址）。
它不是「为验证代码而造」的样本：属生态里影视仓/TVBox 衍生的实际分发格式。

设备节点日志（`docs/evidence/source_p7_runtime/device_node_log_2028.txt`，`source_03_b.log`）：

```
SOURCE_03_C node depth=0 fmt=urlsIndex ok=false sites=0 child=93 url=https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json err=配置里没有 sites（不是 TVBox 订阅）
SOURCE_03_C node depth=1 fmt=tvboxJson ok=true sites=163 child=0 url=https://qist.wyfc.qzz.io/jsm.json
SOURCE_03_C node depth=1 fmt=tvboxJson ok=true sites=56  child=0 url=https://gh-proxy.org/https://raw.github.com/tly824/TM-TY/main/8.10.json
SOURCE_03_C node depth=1 fmt=tvboxJson ok=true sites=168 child=0 url=https://mpimg.cn/text.php
SOURCE_03_C node depth=1 fmt=tvboxJson ok=true sites=24  child=0 url=http://47.96.82.41/rose/18/xgg.json
SOURCE_03_C node depth=1 fmt=tvboxJson ok=true sites=234 child=0 url=https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json
SOURCE_03_C node depth=1 fmt=tvboxJson ok=true sites=48  child=0 url=https://dxawi.github.io/0/0.json
SOURCE_03_C node depth=1 fmt=unknown  ok=false sites=0  child=0 url=http://xn--6orr3pi6g9uu.top/ err=SocketException: HTTP connection timed out after 0:00:10
```

| 项 | 结果 |
| --- | --- |
| 格式识别 | `urlsIndex`（storeHouse 分支），93 个子地址 |
| 递归深度 | 根 depth=0，子配置 depth=1（`maxDepth=2` 未触顶） |
| 节点数 / 成功抓取 | 8 / 7（首轮，`maxNodes=8` 截断）；预算生效后 4–5 节点 |
| 合并站点 | 首轮 672，后续轮 364–474（取决于子源可达性） |
| 依赖 | 199–299 条（spider jar / js 库 / 解析器） |
| 重复 / 环形 | 单元测试覆盖（A→B→A 只抓一次、重复子地址只抓一次），真机样本无环 |
| 404 / 超时 / 错误内容 | `xn--6orr3pi6g9uu.top` → SocketException 10 s 超时；`qist.wyfc.qzz.io` 首轮 connect timeout 10 s，第二轮成功（163 站） |
| 深度/数量上限截断 | **确实发生**：根有 93 个子地址，`maxNodes=8` 只抓到 7 个；预算 25 s 又进一步压到 4–5 个 |
| 来源追踪 | `SubscriptionCrawlResult.siteSources`：站点 key → 首次出现的配置地址 |

**根节点 `ok=false` 是语义缺陷**：storeHouse 索引本身没有 `sites`，被判「不是 TVBox 订阅」，但子节点照常展开。报告里必须区分「索引节点无 sites」与「配置解析失败」。

### 本批抓到的两个真实缺陷（已修）

1. **多仓结果被外层超时丢掉**
   - 现象：`crawl nodes=8 … sites=672` 之后，`site.initialize` 仍是 `sites=143`。
   - 根因：`catvod_providers.dart` 对单条订阅 `parse().timeout(30s)`；多仓 93 个子地址、单个地址最坏 25 s（connect 10 s + receive 15 s）→ 30 s 直接判超时，**已经抓到的部分结果整份丢弃**，而爬取协程继续在后台跑到结束。
   - 修复：`SubscriptionCrawler.budget`（默认 25 s）——到点带**已合并的部分结果**返回（`873bdec`）；再把单次 `fetch` 用「剩余预算」封顶，避免一个卡住的地址把整轮拖过外层超时（`7ffe70b`）；外层超时放宽到 45 s。
   - 真机验证（2028）：
     ```
     17:09:42 SOURCE_03_C crawl nodes=4 fetched=2 sites=214 deps=117
     17:09:42 SOURCE_03_B site.initialize sites=347 lives=11 parses=49
     17:11:51 SOURCE_03_C crawl nodes=5 fetched=3 sites=364 deps=203
     17:11:51 SOURCE_03_B site.initialize sites=484 lives=31 parses=60
     ```
     修复前同一份配置停在 `sites=143 lives=7 parses=4`。我的页统计同步变为 **484 个站点 / 3 条订阅 / 26307 ms**（`p7_sites_484_hero.png`）。
   - 仍存在：`TimeoutException after 0:00:01.443464: Future not completed` —— 预算只剩 1.4 s 时给子节点，属预期截断，节点上记错误而不是崩掉整轮。

2. **节点无明细**
   - 现象：只有 `crawl nodes=… fetched=… sites=…` 一行汇总，无法回答「哪一层、哪个地址、为什么失败」。
   - 修复：`SubscriptionCrawler.log` 回调，逐节点输出 `depth/fmt/ok/sites/child/url/err`；URL 只保留 `scheme://host/path`，**query 与 fragment 一律丢弃**（测试断言 `token=`/`sign=` 不出现在日志里）。
   - 接线：`catvod_repository.dart` 传 `log: (m) => sourceLog('SOURCE_03_C $m')`。

---

## 二、任务 B：规则类型生态扩展（真实仓库 / 提交 / 许可）

| 项目 | 分支 / HEAD | 许可 | 与本任务相关的真实内容 |
| --- | --- | --- | --- |
| FongMi/TV | `fongmi` / `097917c`（2026-11-13，5.8.8） | GPL-3.0 | 顶层含 `catvod/chaquo/quickjs/nodejs/runtime/thunder/tvbus/hook` → Java + QuickJS + Node + Python(chaquo) 多运行时 |
| FongMi/CatVodSpider | `main` / `ab5b005`（2026-11-13） | **无 license 字段** | `app/docs/examples/jar/json`；spider 类与 `catvod-api.jar` |
| FongMi/quickjs | `fongmi` / `0b213e9`（2026-11-02） | MIT | 内核 JS 引擎 |
| hjdhnx/drpy3 | `main` / `e5b89fd`（2026-10-01） | MIT | DRPY3 规则 |
| hjdhnx/dr_py | `main` / `ca23ffd`（2024-05-30） | LGPL-3.0 | DRPY/DRPY2（Python 侧） |
| qist/tvbox | `master` / `8bab420`（2026-11-17） | 无 license | `XBPQ/`、`XYQ.json`、`XYQBiu/`、`XYQHiker/`、`py/`、`js/`、`jar/` |
| takagen99/TV、CatVodOpen/catvod、WebHomeTV/TV | — | — | **仓库 404**，本轮无法核对（NOT_TESTED） |

许可证纪律：GPL-3.0（FongMi/TV）与 LGPL-3.0（dr_py）在未完成合规评估前**不得复制代码**；本批只做能力对照与格式判断，未搬运任何实现。

### 规则类型覆盖表（MAZHA 现状）

| 类型 | 配置写法 | 运行时依赖 | MAZHA 现状 | 结论 |
| --- | --- | --- | --- | --- |
| CMS / CMS API | `type:1` + `api: http…/api.php/provide/vod/` | 无（Dart 直连） | 支持 | PASS（历史批次已验证） |
| CatVod（Java spider） | `type:3` + `api: csp_*Guard` | `spider` jar + DexClassLoader | 支持 | **PARTIAL**：143 站里 88 可实例化、83 失败（见任务 E） |
| DRPY2/DRPY3（js 地址直填） | `api: https://…/drpy2.min.js` | 内核 JS 线程 | 内核能跑；Dart 侧分类曾漏判 | 本批修 `isSpiderSite` 后 PASS（分类）；端到端 PARTIAL |
| Java Spider / JAR | `spider` 直链（含 `;md5;`、jpg 伪装） | 内核下载 + 校验 + 加载 | 支持 | PARTIAL（见 `spider` 依赖） |
| QuickJS（`js_` 前缀） | `api: js_https://…` | 内核 JS | 支持 | 未取到独立样本 → NOT_TESTED |
| Python | `api: py_*` / `chaquo` | FongMi 用 chaquo 运行时 | **无运行时** | NOT_SUPPORTED |
| XBPQ | `api: xbpq_*` | 规则引擎 | **无** | NOT_SUPPORTED |
| XYQ | `type:4` + `api: xyq_*` | 规则引擎 | 仅 `type==4` 分支注释，无实现 | NOT_SUPPORTED |
| XPath / JsonPath | 规则内表达式 | 解析器 | 无通用解析器 | NOT_SUPPORTED |
| XML / JSON 配置 | 订阅本身 | Dart | 支持（JSON；XML 未取到样本） | JSON PASS / XML NOT_TESTED |

---

## 三、任务 C：公共字段从解析到运行时消费

改动前：`TvBoxConfig` 已保留 `headers/doh/rules/ads`，但 `_toKernelJson` 只发 `spider/hosts/sites` → **Dart→Java 边界二次丢失**，字段等于不存在。
改动后：`kernelConfigJson()` 统一下发（`headers` 非空才发，`doh/rules/ads` 非空才发），并有 3 条单测锁住边界。

| 字段 | 读取 | 模型 | 合并 | 指纹 | 运行时 | 结论 |
| --- | --- | --- | --- | --- | --- | --- |
| `headers` | PASS | PASS | PASS（先到者胜） | PASS | 已下发内核（`Net*.class` 有 HTTP 头机制）；**未见实际请求带该 UA** | **PARTIAL** |
| `doh` | PASS | PASS | PASS（并集） | PASS | 内核字节扫描 `doh` **0 命中** | **FAIL / NOT_SUPPORTED** |
| `rules` | PASS | PASS | PASS | PASS | 仅出现在 `classes.dex` 字面量池，无执行引擎 | **NOT_SUPPORTED** |
| `ads` | PASS | PASS | PASS | PASS | 无引擎（命中均为 `loads`/日志子串） | **NOT_SUPPORTED** |
| `sites[].ext` | PASS | PASS | PASS | — | 依赖收集 5→13、2→15；**是否真正下载/执行未观测** | **PARTIAL** |
| `spider` / JS 依赖 | PASS | PASS | PASS | PASS | 依赖表收集 PASS；jar 下载与类加载受内核控制 | **PARTIAL**（83 站实例化失败与之相关） |

内核能力证据：解包 `android/app/src/main/assets/spiders/fallback.jar` 与 `android/catvod/libs/catvod-api.jar` 到 `C:\pt\p7\jarx`，对 class/dex 做 ASCII 字节扫描。

---

## 四、任务 D：聚合搜索性能分析（真实数据）

2025+ 版新增无条件汇总行，真机实测（`kw=solo`，121 个来源）：

```
AGG summary sid=4 kw=solo ver=fp2:b86ffc1b… src=121 planned=92
  hit=6 empty=11 timeout=1 fail=52 busy=21 net=0 unknown=0 auth=1
  isolated=0 unhealthy=29 notpart=0 budget=ok max_dur=10002ms n=56 ms=16100
```

| 问题 | 证据 | 结论 |
| --- | --- | --- |
| 失败是否集中 | `fail=52`，日志逐条 `err=PlatformException`；`instantiate` 阶段 83 站失败中 82 条是 `java.lang.IllegalStateException`（message 为空） | **是**：集中在内核类加载/初始化，不是站点各自逻辑 |
| 忙碌来源 | `SPIDER busy key=… reason=abandoned-running since_abandon=57941ms`，127 条；abandon 平均 149,782 ms、最大 359,518 ms；`SPIDER timeout … wait=30000ms (任务不会被强杀，key 保持占用直到真正结束)` | **是调度残留**：上一轮/上一关键词的任务没被强杀，key 一直被占 |
| 20 s 单源预算 | `max_dur=10002ms`（本类源远低于 20 s）；超时源仅 1 | 20 s 对 `csp_*` 不算紧；**真正浪费在排队等待**（`wait=` 3.2 s 起） |
| 45 s 整体预算 | `budget=ok`、`ms=16100` | 本轮没触顶；但连续输入会并发生成多个会话（`sid=1/2/3` 为 `s`/`so`/`sol`），旧会话的 key 仍占用 |
| 失败源是否拖慢后续 | `AGG busy_retry … backoff_ms=1500 remaining_ms=35115`（只重试一次） | 有拖慢，但不是主因；主因是 abandoned 任务未终止 |
| 新关键词取消是否真释放 | 会话取消后仍见 `SPIDER busy … since_abandon=` 持续增长 | **否**：取消只停 UI 会话，内核任务继续跑 |
| 并发 6 → 12 | 未改动 | 按要求先要证据：`src=121 planned=92`、`busy=21`、`abandon` 分钟级 → 提并发只会让忙更严重 |

保留能力：部分结果先行（`budget=ok` 时 `n=56` 已先行返回）、来源追踪（`src=`/`hit=` 每源明细）、失败隔离（`fail/empty/busy/auth/timeout` 各自状态）、新关键词取消旧会话（`sid` 递增）。

可解释诊断已具备：`planned=`、`isolated=`、`unhealthy=`、`notpart=`、`budget=expired|ok`、`max_dur=`、`AGG health … reason=search_hits_incomplete(n)`。

---

## 五、任务 E：全站源搜索真实覆盖

| 指标 | 数值（`kw=solo`，2028 版 484 站配置下的 121 个可搜索源） |
| --- | --- |
| 已加载站点 | 484（3 条订阅合并后） |
| 可搜索源（`sources`） | 121 |
| 实际计划参与 | 92（`planned=92`） |
| 未参与 | 29，原因 **unhealthy**（健康度隔离），不是「没结果」 |
| 命中 | 6 源 / 56 条 |
| 无结果 | 11 |
| 超时 | 1 |
| 失败 | 52（主要 `PlatformException`，与 instantiate 失败同源） |
| 需要授权 | 1（`MDrive` → `needsAuth`） |
| 忙碌 | 21（调度残留占用） |
| 预算 | `ok`，总耗时 16.1 s，最慢单源 10.0 s |

证据分级纪律：本表只记录**真机日志**；单元测试与代码存在不计入 PASS。站源「有结果」不等于「能播放」，播放侧另见任务 B 的 `player` 行（143 站探测：PASS 0 / FAIL 3 / NOT_TESTED 83）。

### 143 站逐站探测矩阵（`logcat M3CatVod:I PROBE`，1187 条）

| 阶段 | PASS | FAIL | NOT_TESTED |
| --- | --- | --- | --- |
| instantiate | 88 | 83 | 0 |
| init | 88 | 0 | 83 |
| home | 34 | 9 | 83 |
| category | 25 | 5 | 83 |
| search | 23 | 2 | 83 |
| detail | 19 | 2 | 83 |
| player | **0** | 3 | 83 |

`player` 三条失败：`LiveAiHuYa` `IllegalBlockSizeException WRONG_FINAL_BLOCK_LENGTH`、`粤迷` 空异常、`玩偶` `ArrayIndexOutOfBoundsException length=1; index=1`；其余 83 条因实例化失败而 NOT_TESTED。**不得把 player=0 说成「播放全挂」**——它只是这 3 个跑到解析阶段的源都没拿到可播地址。

---

## 六、本批修复清单（全部落公共层）

| 提交 | 改动 | 依据 |
| --- | --- | --- |
| `9fdeb5a` | `kernelConfigJson()` 下发 headers/doh/rules/ads；节点级日志；`isSpiderSite` 认同 js 地址 api | 字段在边界被丢；无节点明细；drpy2 源被误分类 |
| `873bdec` | 爬取整轮预算 25 s，到点返回部分结果 | 多仓配置被 30 s 外层超时整份丢弃 |
| `7ffe70b` | 单次抓取按剩余预算封顶 | 一个卡住的地址会拖过外层超时 |

跨站回归：`subscription_crawl_test`(16) + `kernel_config_json_test`(3) + `aggregate_search_coordinator_test` + `tvbox_config_fields_test`(7) + `config_fingerprint_test` + `subscription_test` = **86 passed**；`flutter analyze lib --no-pub` **240 issues / 0 error**。

---

## 七、未完成与下一批计划

1. **`java.lang.IllegalStateException`（82 条）**：需定位是「spider jar 未落地/校验失败」还是「类初始化依赖 ext 缺失」。下一步：在 `applyConfig` 后读取内核 spider 加载结果，把 jar 下载/md5/类名逐个上报；这是把 143 站里 83 个失败源救回来的唯一公共入口。
2. **abandoned 任务不终止**：需在 Dart 调度层为每个 key 维护超时强制释放（或让内核支持 cancel）；否则 `busy=21` 与 `since_abandon=150 s` 会持续。
3. **`headers` 是否真的用于请求**：需要能观测的站点（要求特定 UA/Referer）做对照实验，当前只能给 PARTIAL。
4. **storeHouse 根节点假失败**：`ok=false` 应改为「索引节点」状态，避免报告把「索引」误读成「坏配置」。
5. **XBPQ/XYQ/Python/XPath**：无运行时，本轮只做能力对照；接入顺序建议 DRPY3（MIT，规则样本多）→ XYQ（生态占比高）→ Python（依赖 chaquo，包体代价大）。
6. **外部源 `www.饭太硬.cc/tv`**：设备侧 `status=000`（连接失败），属网络/DNS 而非格式；未替换样本、未宣称通过。
