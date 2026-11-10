# SOURCE-P2-06-3-0｜有限扩源规划与准入复核（只读）

- 阶段性质：**只读规划**。不修改生产代码、不扩白名单、不改人工隔离名单、不重建 APK。
- 基线：`HEAD=696ae35`（`SOURCE-P2-06-2.2-R1` 审计提交）、branch `main`、工作区 clean。
- 代码基线：健康度持久化 `d0e571a`、文档 `9b5bd42`、冷启动审计 `696ae35`。
- APK：`17,043,715 B / 8aeee68dce0b2f2f2af0e1edad1bd7309fb49f86935bfa0a3e7316f46e673d48`，设备 `versionName=0.1.0`、`lastUpdateTime=2026-11-10 14:11:01`（本轮实测，与任务给定一致）。

---

## 1. 「当前配置」是怎么确认的

旧 CSV 不能当作当前事实，因此本轮**重新拉取订阅并按真实实现复算指纹**，两边对齐后才使用矩阵：

| 步骤 | 做法 | 结果 |
|---|---|---|
| 拉订阅 | `GET http://www.xn--sss604efuw.cc/tv`（UA `okhttp/3.12.0`） | 19,951 B JPEG，`\xff\xd9` 在 offset 2,399 |
| 解隐写 | EOI 之后跳过噪声前缀，从 base64 起点 `ew0KInNwaWRlciI6` 开始解码 | 13,155 B UTF-8 JSON |
| 修语法 | 订阅里第 13 行是 **JS 注释行** `//{"key":"原创",…}`；逐行跳过 `//` 前缀后再解析（不改数据） | 48 sites / 6 lives / 0 parses |
| 复算指纹 | `dart run docs/evidence/source_p2_06_3_0/tools/config_probe.dart`，直接调用 `fingerprintOf()`（`lib/config/config_fingerprint.dart`） | `fp2:caa8f73927f82eec8974a3ad47428ecd`（48 站）/ `….9032d8ac0dc3b8187ef620096ed412b0`（47 站，`disabled={"seed"}`） |
| 与设备对照 | 同一次冷启动日志 `AGG config ver=…` | **完全一致** → 本轮矩阵就是设备当前有效配置 |

> 说明：`原创` 站在订阅里被 `//` 注释掉，因此解析结果 48 站不含它；这与设备 `sites=48` 一致。

---

## 2. 48 站能力矩阵（当前）

完整数据：`docs/evidence/source_p2_06_3_0/site_matrix_p2_06_3_0.csv`（原始字段）与 `site_matrix_merged.csv`（并入健康度/历史分类）。

| 维度 | 数值 | 备注 |
|---|---|---|
| 站点数 | 48 | `enabled_sites=47`（`seed` 被用户停用） |
| type | 全部 `3`（内置 csp） | 无 xml/json/js 直连源 |
| `searchable=1` | 31 | |
| `quickSearch=1` | 24 | 运行时 `quick=false`，本轮不验证 quick 路径 |
| `filterable=1` | 0 | 全部无筛选 |
| 有 `ext` | 30（其中 JSON 形态 19） | 只记录存在性与长度，不输出内容 |
| API 复用 | 14 站共用 6 个 api | `csp_BiliGuard`×7（MTV/Bili/Biliych/少儿教育/小学课堂/初中课堂/高中教育）、`drpy2.min.js`×3（虎牙js/斗鱼js/dr_兔小贝）、`csp_S_zpsGuard`×2（ZPan/JPan）、`csp_T4Guard`×2（光影/奶酪） |
| 健康度记录 | 6 条：玩偶 `verified`；视界/光影/奶酪/海绵/Dm84 `candidate` | 设备 payload：`fp=fp2:caa8f739…9032d8ac…`、`manual={}` |
| 人工隔离 | 0 | 质量隔离（配置层）仍为 新6V / AiDj |

历史分类沿用 P2-06 规划口径（A4 / B5 / C5 / D20 / E14），本轮**逐项复核**见 §3–§5，未直接采信旧结论。

---

## 3. A 类逐站复核（不得互相替代）

今日定向证据来自 3 轮聚合搜索（`round1_black_clover.log`、`round2_jiaolong.log`、`round1b_black_clover.log`）+ 逐站详情/播放日志。

关键词：`K1=黑色五叶草 第二季`、`K2=救下蛟龙我坐拥整片大海`。

| 站 | 搜索 K1 | 搜索 K2 | 详情回源 | 线路/选集 | playerContent | 播放 URL | 真实起播 |
|---|---|---|---|---|---|---|---|
| **玩偶** | hasResults n=1 / 494ms | hasResults n=1 / 436ms | `detail[玩偶] /voddetail/134272.html → 459B`，`vod_play_from` 含 6 条线路 | 详情页可见线路，未逐集点选 | 需夸克链路 | 未到 URL 阶段 | **BLOCKED**：夸克授权未确认，未起播 |
| **视界** | hasResults n=1 / 587ms | empty / 643ms | `detail[视界] 94088 → 65,327B` | `vod.len=5 ep.len=4` | `player[视界] flag=FF有广 → 934B`（含 m3u8 直链） | **PASS**：`AGG playback level=playUrlReturned` | **FAIL**：`PLAYER init failed … Source error`（m3u8） |
| **光影** | empty / 2,382ms | hasResults n=1 / 2,286ms | `detail[光影] 148963 → 1,725B` | `vod.len=11 ep.len=2` | `player[光影] flag=wsym3u8 → 287B`（本地 6678 代理） | **PASS**：`level=playUrlReturned` | **FAIL**：`PLAYER init failed … Source error`（m3u8） |
| **奶酪** | empty / 441ms | empty / 268ms | **NOT_TESTED**（两关键词 0 命中，无 vodId 可回源） | — | — | — | **NOT_TESTED** |

结论：
- 搜索能力 4/4 站可执行（有 2 站出现空结果，属关键词覆盖差异，不是接口失效）。
- 详情回源 3/4 站实测可解析；奶酪因 0 命中无法回源，不能标 PASS。
- **播放 URL 可得 2/4；真实起播 0/4 今日达成；因此今日无一站达成"搜索+详情+起播"全 PASS**（玩偶缺授权、视界/光影 m3u8 起播失败）。因此「A 类」应读作"搜索已验证"，不能读作"可播放"。
- 与 P2-06-2.1 的结论一致：搜索成功不得覆盖详情/播放证据。

---

## 4. B 类认证源（5 站）

数据：`b_class_auth.csv`（只记录 `ext` 是否含认证标记与长度，不输出 ext 原文）。

| 站 | ext 长度 | Cloud-drive 标记 | 今日探针 home | 未登录可见行为 | 是否适合普通影视搜索 | 结论 |
|---|---|---|---|---|---|---|
| UC | 40 | 是 | BLOCKED（8,002ms） | 无条目可判 | 否（云盘检索语义） | 需独立认证流程 |
| YpanSo | 40 | 是 | PARTIAL（6,571ms，category PARTIAL） | 仅部分分类 | 否 | 需独立认证流程 |
| BpanSo | 40 | 是 | PARTIAL（7ms，category PARTIAL） | 仅部分分类 | 否 | 需独立认证流程 |
| MDrive | 40 | 是 | BLOCKED（5ms，实例级失败） | 无条目 | 否（"我的云盘"是配置项） | 不参与聚合 |
| 立播 | 77 | 是 | BLOCKED（8,003ms） | 无条目可判 | 未定（名字像普通影视，但 ext 带认证） | 先按认证源处理 |

说明：
- 5 站全部 `requiresLogin`（`(site.ext ?? '').contains('Cloud-drive')`，`lib/providers/catvod_providers.dart:252-255`），也都**不在**首批白名单。
- 本轮**没有**触发授权、没有清理 Token、没有切换账号；"登录后行为"记为 **NOT_TESTED**，需人工授权后才可测。
- 登录失败与网络失败的区分：本阶段无登录动作，无法产生该证据；现有可判信号只有探针的 `BLOCKED/FAIL` 与 `exception_type`，不足以区分"认证失败"与"网络失败"。

---

## 5. C 类待验证源（5 站）

| 站 | 搜索 K1/K2 | 详情 | 播放 URL | 起播 | 限制判断 | 状态 |
|---|---|---|---|---|---|---|
| Dm84 | hasResults n=1 / 747ms；empty / 832ms | 2.1 证据：`6287.html → 910B`，`vod.len=9 ep.len=1` | mp4 直链（`groupvideo.photo.qq.com` 206） | **PASS（2.1 实测）**：`PLAYER init ok dur=0:23:49` | 今日探针 home 8,001ms 超时（预算型） | **PARTIAL**（最强候选） |
| 海绵 | empty / 1,172ms；empty / 711ms | 探针 `detail PASS 241ms` | `player PARTIAL` | 未起播 | 搜索对两关键词均空 | **PARTIAL** |
| 比特 | 未执行（home PARTIAL 1,333ms） | — | — | — | 不在白名单，无单站搜索入口 | **PARTIAL** |
| 荐片 | 未执行（home PASS 6ms、category FAIL） | — | — | — | 分类阶段失败 | **PARTIAL** |
| 风云 | 未执行（home BLOCKED 8,001ms） | — | — | — | 预算型超时 | **BLOCKED** |

C 类结论：只有 Dm84 具备"搜索命中 + 详情 + 真实起播"的完整证据链；海绵缺搜索命中；比特/荐片/风云缺搜索与详情证据。**不足以整体升级为 A 类**。

---

## 6. D/E 边界与按用途的参与策略

分组依据：站名语义 + 历史分类 + 本轮探针行为（`purpose_groups.md`）。分组只用于"能不能进普通影视搜索"，不用于判定站源质量。

| 用途 | 站源（key） | 参与策略 | 理由 |
|---|---|---|---|
| 普通影视点播 | 玩偶/视界/光影/奶酪/Dm84/海绵/比特/荐片/风云/UC/Bili/瓜子/抠搜/厂长/糯米/文采/热播/剧圈/奥特/AiDj/cc/立播 | 仅经准入（两关键词命中 + 详情回源 + 起播）后可进聚合；当前只有 8 源中的 6 个在跑 | 搜索与详情/播放是三种能力，必须分开取证 |
| 网盘搜索 | MDrive/seed/ZPan/JPan/YpanSo/BpanSo | **不参与**普通影视搜索；独立入口、独立认证 | 语义是"盘内检索"，结果不是可播影视条目 |
| 磁力/下载 | 新6V | 不参与；保持质量隔离 | 搜索结果需下载器，非直接播放 |
| 音乐 | MTV1/MTV/Biliych | 不参与；独立音乐入口 | 条目为 MV/音乐，混排会污染"影视"结果 |
| 有声 | 有声小说 | 不参与；独立有声入口 | 条目为音频章节 |
| 儿童/教育 | dr_兔小贝/少儿教育/小学课堂/初中课堂/高中教育/Aid | 不参与；独立"学习/儿童"入口（可按需开启） | 内容对象不同，且多为 BiliGuard 复用 api |
| 直播/体育 | 看球/多多/吃瓜/alllive/虎牙js/斗鱼js | 不参与；直播入口独立 | 无点播详情/选集语义 |
| 推送 | push_agent | 不参与 | 是推送通道，不是内容源 |
| 片单/预告 | 点我切源/YGP | 不参与聚合；可作发现页素材 | 无完整点播链路 |

E 类（异常源）边界：**保留异常证据，健康度恢复不自动获得准入**。任何 E 类站要进聚合，必须先补齐"两关键词命中 + 详情回源 + 起播"三项，不能凭一次 `verified` 放行。

---

## 7. 当前 8 源回归基线

今日（同一 APK、同一指纹）3 轮聚合：

| sid | 关键词 | 参与源 | 命中 | 空 | 超时 | 失败 | 隔离 | 不可用 | 总耗时 |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 0 | 2 | 0 | 2,382ms |
| 2 | 救下蛟龙我坐拥整片大海 | 8 | 2 | 4 | 0 | 0 | 2 | 0 | 2,286ms |
| 3 | 救下蛟龙我坐拥整片大海 | 8 | 3 | 3 | 0 | 0 | 2 | 0 | 2,191ms |

历史 10 轮（P2-05）：`1,766–9,861ms`，探针并行期最长 9,861ms、单源 1 次超时；空闲期 ≤2,251ms。当前基线**无超时、无失败、隔离恒为 2**，与 P2-05-R2 修复后的形态一致。

---

## 8. 扩源批次（不超过 3 批）

### 批次 1｜A 类可用性收口（不扩名单）

- 目标：玩偶、视界、光影、奶酪（4 站，仍是当前白名单成员）。
- 纳入依据：搜索已 4/4 可执行；缺的是"起播"与"关键词覆盖"。
- 测试关键词：`黑色五叶草 第二季`、`救下蛟龙我坐拥整片大海`、`走马上任`（三组，覆盖动画/短剧/剧集）。
- 详情回源要求：记录原始 `vodId` 与 `sourceKey`，并确认详情页 `vod_name` 与命中标题一致。
- 播放验证要求：`PLAYER init ok` + 画面截图；m3u8 源需先确认代理链路（见 §9 R-1）。
- 认证前置：玩偶需用户确认夸克授权（本阶段未触发）。
- 失败回滚：不改代码即可回滚（仅测试动作，无配置变更）。
- 是否改公共运行时：**可能需要**（m3u8 代理/播放器适配）→ 必须先提交证据等审核。
- 对当前 8 源影响：0（站集合不变）。

### 批次 2｜C→A 候选晋升（最多 2 站）

- 目标：Dm84、海绵（其余 3 站证据不足，暂不纳入）。
- 纳入依据：Dm84 已有 mp4 真实起播；海绵详情可回源。
- 测试关键词：3 组（动画/短剧/剧集各一），每站至少 2 组命中。
- 详情回源要求：同批次 1；播放要求：至少 1 条线路 `PLAYER init ok`。
- 认证前置：无。
- 失败回滚：从白名单移除该 key 即可（`kAggregateFirstBatch` 单点改动，需审核）。
- 是否改公共运行时：否（复用现有 adapter）。
- 对当前 8 源影响：8 → 10 源；并发仍 6，单轮预计 +0.5–1.5 s，需回归 15 s 预算。

### 批次 3｜认证源与特殊用途独立入口（不进聚合）

- 目标：UC / YpanSo / BpanSo / MDrive / 立播 + 音乐/有声/儿童/直播/推送（D 类）。
- 纳入依据：ext 带 `Cloud-drive` 认证语义；或内容类型与"影视点播"不同。
- 测试关键词：不适用（先做认证与入口验证）。
- 详情/播放要求：认证成功后按单站验证，不参与混排。
- 认证前置：需要用户授权与独立认证面板（当前无 UI 入口）。
- 失败回滚：保持"不纳入"，无副作用。
- 是否改公共运行时：**需要**（认证态与分组入口）→ 单独评审。
- 对当前 8 源影响：0。

---

## 9. 公共运行时缺陷（只读发现，未修）

| 编号 | 现象 | 最小复现 | 影响 | 建议方案（待审核） |
|---|---|---|---|---|
| R-1 | m3u8 源起播失败 | 聚合搜 `救下蛟龙我坐拥整片大海` → 选「光影」→ 详情 → 立即观看 → `PLAYER init failed … Source error`（视界同） | 所有 m3u8 源无法真实起播（mp4 直链如 Dm84 正常） | 检查本地 6678 代理的 `Range`/`Content-Type`/超时透传；先在测试机复现 |
| R-2 | 玩偶播放依赖夸克授权 | 玩偶详情 → 立即观看 → 授权二维码（未确认） | 玩偶无法标"起播 PASS" | 由用户完成一次授权后再测 |
| R-3 | 探针 8 s 预算导致大面积 home BLOCKED（13/48） | 冷启动后 `PROBE_SUMMARY blocked=13` | 会把"慢"误读成"死"（R3 已证明） | 扩源前先给 home 分档预算（属调度预算，禁改，需审核） |
| R-4 | 14 站共用 6 个 api | `BiliGuard`×7、`drpy2`×3、`zps`×2、`T4Guard`×2 | 单站故障可能连坐同 api 站 | 扩源时按 api 分组限流与熔断（需审核） |
| R-5 | 质量隔离仍在配置层 | `kAggregateQualityIsolated = {新6V, AiDj}` | 与 `SourceHealthStore` 的人工隔离是两套机制 | 后续合并为单一事实来源（需审核） |

---

## 10. 未测 / 未触发清单（不得以单测或旧证据冒充）

| 项目 | 状态 | 原因 |
|---|---|---|
| B 类"登录后真实行为" | NOT_TESTED | 未触发授权（任务禁止） |
| 登录失败 vs 网络失败区分 | NOT_TESTED | 无登录动作，缺少可区分信号 |
| 奶酪 详情/播放 | NOT_TESTED | 两关键词 0 命中，无 vodId |
| 比特/荐片/风云 搜索与详情 | NOT_TESTED | 不在白名单，无单站搜索入口；探针下游未执行 |
| 玩偶 真实起播 | BLOCKED | 夸克授权未确认 |
| 视界/光影 真实起播 | FAIL | m3u8 `Source error`（R-1） |
| quickSearch 路径 | NOT_TESTED | 运行时 `quick=false`（P2-05-R1 已确认） |
| 人工隔离运行期入口 | NOT_TRIGGERED | 无 UI 入口，且 release 包无 `run-as` |

---

## 11. 证据索引与复核命令

```
docs/evidence/source_p2_06_3_0/
  sub_raw.bin                      # 订阅原始 JPEG（含尾包 base64）
  sub_config_raw.json              # 解码后的 48 站 JSON（含 // 注释行已跳过；ext 为原文，不入库）
  sub_config_redacted.json         # 同一份配置的脱敏版（ext 只留长度），入库版本
  health_state.json / health_payload_raw.txt  # 设备当前健康度（fingerprint/auto/manual）
  fp_proof.txt                     # 真实 Dart 实现复算指纹
  site_matrix_p2_06_3_0.csv        # 48 站原始字段（ext 只记存在性/长度）
  site_matrix_merged.csv           # 并入健康度与历史分类
  matrix_summary.txt
  probe_p2_06_3_0.log              # 冷启动 48 站探针（336 条 PROBE）
  probe_sites.csv / probe_sites.md # 逐站五阶段
  site_status.csv / site_status.md # 48 站 PASS/PARTIAL/BLOCKED/NOT_TESTED
  b_class_auth.csv                 # B 类认证语义（不输出 ext 原文）
  purpose_groups.md                # 用途分组
  round1_black_clover.log          # 聚合 K1
  round2_jiaolong.log              # 聚合 K2
  round1b_black_clover.log         # 聚合 K2 复跑（3 源命中）
  detail_open.log                  # 玩偶详情
  detail_guangying.log             # 光影详情
  detail_shijie.log                # 视界详情
  player_guangying.log             # 光影播放链（URL 有、起播失败）
  player_shijie.log                # 视界播放链（同上）
  ui_search.png / ui_results_round2.png / ui_chip_selected.png / ui_detail_guangying.png / ui_player_guangying.png
  tools/config_probe.dart          # 调真实 fingerprintOf() 复算
  tools/merge_matrix.py
  tools/parse_probe_sites.py
  tools/class_boundary.py
  tools/build_status.py
  tools/decode_subscription.py       # 拉取+解码+跳过注释行
  tools/redact_config.py             # 生成脱敏配置
```

复核：

```bash
# 0) 重新拉订阅并解码（生成 sub_config_raw.json；该文件含 ext 原文，不入库）
python docs/evidence/source_p2_06_3_0/tools/decode_subscription.py

# 1) 指纹（应与设备日志一致）
cd M3CatVod && dart run docs/evidence/source_p2_06_3_0/tools/config_probe.dart

# 2) 探针逐站表
python docs/evidence/source_p2_06_3_0/tools/parse_probe_sites.py

# 3) 48 站状态表
python docs/evidence/source_p2_06_3_0/tools/build_status.py

# 4) 设备指纹对照
adb logcat -d -s flutter:V | grep "AGG config ver="
```

---

## 12. 停止状态

- 生产代码：**0 改动**（`git diff --stat 696ae35..HEAD -- android lib test pubspec.yaml` 应为空）。
- 白名单 / 人工隔离名单 / 调度器 / 并发与预算 / BUSY / 持久化规则 / Quark / 播放器 / 详情页 / 导航 / TMDB / 发现页：**均未改动**。
- 未重建 APK；未触发任何授权；未清除 Token。
- 后续动作全部等待人工审核：批次 1 的 m3u8 定位需先批准 R-1 的修复范围；批次 2 需批准白名单单点改动；批次 3 需批准认证流程设计。

