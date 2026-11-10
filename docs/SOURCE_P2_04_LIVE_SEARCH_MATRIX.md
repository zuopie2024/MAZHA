# SOURCE-P2-04 真机搜索能力矩阵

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

| # | sourceKey | instantiate | init | home | category | search | detail | player | 搜索结果（quick） |
| - | --- | :--: | :--: | :--: | :--: | :--: | :--: | :--: | --- |
| 1 | YGP | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 2 | 剧圈 | PASS | PASS | PASS | PASS | PARTIAL | PASS | FAIL | keyword=空枪，n=0（接口返回空列表） |
| 3 | MTV | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 4 | UC | PASS | PASS | PARTIAL | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 5 | 风云 | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 6 | YpanSo | PASS | PASS | PARTIAL | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 7 | 高中教育 | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 8 | push_agent | PASS | PASS | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 9 | Aid | PASS | PASS | PARTIAL | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | keyword=人工呼吸，n=0 |
| 10 | BpanSo | PASS | PASS | PARTIAL | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 11 | alllive | PASS | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 12 | 有声小说 | PASS | PASS | PASS | PASS | FAIL | PASS | PARTIAL | org.json.JSONException：返回体不是 JSON 对象 |
| 13 | MTV1 | PASS | PASS | PASS | PASS | PARTIAL | PASS | PARTIAL | keyword=连麻Swimming，n=0 |
| 14 | 比特 | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 15 | 文采 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 16 | 吃瓜 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 17 | 厂长 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 18 | 斗鱼js | PASS | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 19 | Bili | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 20 | 奶酪 | PASS | PASS | PASS | NOT_APPLICABLE | PASS | NOT_APPLICABLE | NOT_APPLICABLE | keyword=妈妈发疯了，n=1（203ms） |
| 21 | 奥特 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 22 | 光影 | PASS | PASS | PASS | NOT_APPLICABLE | PASS | NOT_APPLICABLE | NOT_APPLICABLE | keyword=你先和她领证一年，我就不嫁了，n=1（2170ms） |
| 23 | dr_兔小贝 | PASS | PASS | PASS | PASS | PARTIAL | PASS | PARTIAL | keyword=无数据,防无限请求，n=0（站源自身提示） |
| 24 | seed | PASS | PASS | PASS | PASS | PARTIAL | FAIL | NOT_APPLICABLE | keyword=生化危机：爆发夜 Resident Evil，n=0 |
| 25 | Dm84 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 26 | ZPan | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 27 | 多多 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 28 | 立播 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 29 | 少儿教育 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 30 | JPan | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 31 | Biliych | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 32 | 海绵 | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 33 | 看球 | PASS | PASS | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 34 | 视界 | PASS | PASS | PASS | PASS | PASS | PASS | PARTIAL | keyword=黑牢城，n=2（99ms） |
| 35 | 点我切源 | PASS | PASS | PASS | PASS | PARTIAL | FAIL | NOT_APPLICABLE | keyword=4K，n=0 |
| 36 | cc | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 37 | 玩偶 | PASS | PASS | PASS | PASS | PASS | PARTIAL | FAIL | keyword=由你主动吻我吧，n=1（412ms） |
| 38 | MDrive | PASS | PASS | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 39 | 荐片 | PASS | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 40 | 糯米 | FAIL | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | 未执行：实例化失败 |
| 41 | 新6V | PASS | PASS | PASS | PASS | FAIL | PASS | PARTIAL | ArrayIndexOutOfBoundsException length=1; index=1 |
| 42 | 热播 | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 43 | 虎牙js | PASS | PASS | PASS | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 44 | 抠搜 | PASS | PASS | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 45 | AiDj | PASS | PASS | PASS | PASS | FAIL | PASS | PARTIAL | Exception：搜索空响应（检查 deviceId/installId） |
| 46 | 瓜子 | PASS | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 47 | 小学课堂 | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |
| 48 | 初中课堂 | PASS | PASS | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | 未执行：首页没有可用的搜索关键词（keywordEvidence=无） |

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
