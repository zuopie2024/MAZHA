# SOURCE-01 阶段验收核验（只读）

- 基线提交：`cdbfa94`（本轮新增仅本文件，无代码改动）
- 设备：SM-W9025（Samsung W25 / Android 15）
- 测试源：巴士动漫（Dm84）为固定播放源；订阅来自 `http://www.xn--sss604efuw.cc/tv`
- 阅读前提：本文件只写**本会话里有证据**的结论；没有证据的一律 `NOT_TESTED`，不拿「初始化成功」冒充「可播放」。

---

## 1. 已通过能力及证据（代码实现 / 日志证据 / 真机证据三层分开）

### 1.1 订阅解析与 48 站配置来源

| 层 | 证据 |
| --- | --- |
| 代码 | `lib/catvod/catvod_repository.dart:407 _tryParseJson` / `:446 _parseConfigText` / `:506 _stripJsonComments` / `:521 extractLinks` / `:553 _configScore` / `:579 resolveSpider`；图片马走 base64 解码分支 |
| 日志 | `SUB parse … sites=48 lives=6 parses=0`；`in.bmp` 命中后解出配置；`fallback spider jar ready` |
| 真机 | 订阅页「已订阅 48 条 · 解析耗时 901 ms」；首页/换源面板「共 48 个站点」 |

配置构成（已核验）：48 站全部 `type=3`（csp_* 45 个 + drpy2 三个：`虎牙js`/`斗鱼js`/`dr_兔小贝`），lives=6，parses=0；spider 指向的 jpg 伪装 jar 已 HTTP 404，45 个 csp 站全部回落到内置 `assets/spiders/fallback.jar`。

> 状态：**PASS（解析层面）**。注意这只证明「配置读进来了」，不等于 48 站都能搜/能播。

### 1.2 多订阅合并与单订阅失败隔离

| 层 | 证据 |
| --- | --- |
| 代码 | `lib/providers/catvod_providers.dart` `parsedConfigProvider`：activeUrl 优先 + 其余（≤8 条）逐条 `parse` 后 `TvBoxConfig.merge`；单条失败只 `debugPrint('SUB merge skip …')`，全失败才抛 |
| 日志 | `SUB merge partial 1/2 失败=https://cdn.qiaoji8.com/tvbox.json` |
| 真机 | 第二条订阅填入一个不可达地址后，界面站点数仍为 48、首页照常可用 |

> 状态：**PASS**。

### 1.3 JS 宿主 API 实际调用结果

| 层 | 证据 |
| --- | --- |
| 代码 | `android/catvod/.../JsSpider.java`：`pdfh→parseDomForUrl`、`pdfa→parseDomForArray`、`pd→parseDomForUrl(html,rule,urlKey)`、新增 `pdfl`；`Spider.loadFunClass()` 双路 classloader；补 `getProxyUrl/getProxy/setItem/getItem/ocr` |
| 日志 | `js init(rule) done` → `home` 返回真实分类 `{"class":[{"type_id":"8","type_name":"娱乐"},{"type_id":"1","type_name":"网游"},{"type_id":"2","type_name":"单机"},{"type_id":"3","type_name":"手游"}],"filters":{…}}` |
| 真机 | 换源面板搜 `js` → 虎牙/斗鱼两站可见；`dr_兔小贝` 返回 `{"type_id":"4","type_name":"国学"}` |

遗留：drpy2 的 `init_test` 仍报 `not a function`（已确认不影响 `home`/分类；`js init(rule) done` 为干净日志）。

> 状态：**PASS（home/分类）**；**搜索/详情/播放未逐站验证**（见 §2）。

### 1.4 Jar MD5 下载与缓存校验

| 层 | 证据 |
| --- | --- |
| 代码 | `android/kernel-vod/.../SiteLoader.kt` `ensureJar()` 新增 `splitMd5/md5Equals/md5Hex`；下载后校验、缓存命中亦校验，不匹配先删再下；`catvod_repository.resolveSpider()` 不再丢弃 `;md5;` |
| 日志 | 校验失败时 `jar md5 校验失败: <name> 期望 X 实际 Y`；当前配置的 spider jar 已 404，走 `fallback spider jar ready` |
| 真机 | 无（本轮未构造 md5 不匹配样本） |

> 状态：**代码实现 PASS，校验失败路径 NOT_TESTED**（需要有 md5 的可用 jar 才能实测）。

### 1.5 站源启停与健康状态

| 层 | 证据 |
| --- | --- |
| 代码 | `SubscriptionStore`：`_offKey='site_disabled'` / `_healthKey='subscription_health'`、`setSiteEnabled`、`markHealth`；`subscriptionProvider` 用 `disabledSites` 过滤并重建 `TvBoxConfig`（保留 spider/wallpaper/logo/parses/lives/hosts）；`source_sheet.dart` 长按=停用/启用、停用行 `Opacity(0.45)`+「已停用」徽标、`onTap` 早退，面板读未过滤配置 |
| 日志 | 无专门日志（UI 状态驱动） |
| 真机 | `S7_01_disabled_row.png`（豆豆\|片单 变灰+已停用）、`S7_03_tap_off_noop.png`（点击无反应、面板不关）、`S7_04_reenabled.png`（再长按恢复）；坏订阅 `S4_09_pan.png` 显示「上次解析失败：DioException … Connection refused」 |

> 状态：**PASS**。

### 1.6 Quark 原生二维码授权

| 层 | 证据 |
| --- | --- |
| 代码 | `_playQuark` 未登录抛 `QuarkAuthRequired(pwdId,fid,detail)` → `player_view.dart:_authorizeQuark()` push `QuarkTvLoginView(embedded:true)`；`QuarkTvAuth.getRaw` 4xx 打 body 前 240 字 |
| 日志 | `QUARK play need-auth pwdId=… fid=…`；`startAuth ok qr.len=4828 qt.len=32` |
| 真机 | 错误页「去扫码授权」→ 原生「夸克网盘登录」二维码页（`S4_08_qr.png`） |

> 状态：**PASS（授权入口与二维码）**；`/oauth/code` 轮询仍 `http=400`，即扫码后自动恢复未走通（用户手动授权亦未实测）。

### 1.7 Quark 凭据持久化

| 层 | 证据 |
| --- | --- |
| 代码 | 凭据落 Android Keystore（`PREFS="quark_tv_auth"` 存 at/rt/device_id/nickname）；`pcReady()` 判 cookie 是否含 `__puus` |
| 日志 | `QUARK play pc.ready=true`（cookie 完整） |
| 真机 | 「我的 → 夸克网盘」显示账号 `LIANGMINGQI`、`GET /file http=200`、`listDir fid=0 files=11` |

> 状态：**PASS**。

### 1.8 Quark 自有文件真实播放

| 层 | 证据 |
| --- | --- |
| 代码 | `catvod_repository.dart:777` `quarkown://` → `_playQuarkOwn(fid)` → `playUrl(fid)`；`quark_drive_view.dart:90` 生成 `quarkown://${f['fid']}` |
| 日志 | `PLAYER init ok dur=0:55:40 size=1920x1080`；`playing=true buffering=false host=dl-c-zb-u.drive.quark.cn qlen=324` |
| 真机 | `S10_01_own_play.png`（00:01/55:40）、`S10_02_own_playing.png`（00:03/55:40，画面在走） |

> 状态：**PASS**（Media3 实际解码播放，非「接口返回成功」）。

---

## 2. 48 站能力矩阵（逐站）

**必须先说清楚一件事**：本阶段**没有**对 48 站逐站跑「搜索 → 详情 → 取集 → 解析地址 → Media3 起播」的完整探针。
因此下面只把**有证据**的站写实测列，其余统一记 `NOT_TESTED`，并注明原因——不拿分类加载成功冒充可搜索/可播放。

状态口径：
`P` 已用 Media3 实际播放 ｜ `A` 已取到可用播放地址（未起播）｜ `E` 已取到剧集列表 ｜ `D` 已拿到详情 ｜ `S` 已搜索出结果 ｜ `I` 仅初始化/分类 ｜ `X` 已确认不可用 ｜ `NT` 未测 ｜ `NA` 外部失效/需登录/不适用

| # | 站源（name / key） | 类型 | 搜索 | 详情 | 取集 | 解析 | 播放 | 依据 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 玩偶哥哥 \| 4K弹幕（玩偶） | csp | NT | NT | E | X | X | 剧集可取（`quark://<pwdId>/<fid>`）；Quark 分享转存 `capacity limit` 失败，见 §3 |
| 2 | 巴士 \| 动漫（Dm84） | csp | NT | D | E | A | **P** | 真机整片播放（`U6_*`/`R1_*` 系列截图、`PLAYER init ok` 多次） |
| 3 | 虎牙 \| 直播（虎牙js） | drpy2 | NT | NT | NT | NT | NT | 仅 `home` 分类 + filters（`I`），直播类不按点播判故障 |
| 4 | 斗鱼 \| 直播（斗鱼js） | drpy2 | NT | NT | NT | NT | NT | 仅确认站点加载（`I`） |
| 5 | 兔小贝（dr_兔小贝） | drpy2 | NT | NT | NT | NT | NT | `home` 返回 `{"type_id":"4","type_name":"国学"}`（`I`） |
| 6 | 豆豆 \| 片单（点我切源） | csp | NT | NT | NT | NT | NT | 启停功能实测对象（`S7_*`），业务链路未测 |
| 7 | 我的云盘 \| 配置（MDrive） | csp | NA | NA | NA | NA | NA | 配置类站点，非点播源 |
| 8–48 | 其余 41 站（荐影/易听/聚剧/光影/厂长/海锦/立播/瓜子/比特/糍米/文采/奶馥/热播/风云/视界/剧圈/荐片/夸特/新V/AiDj/看球/多多/吃瓜/alllive/MTV/有声小说/Aid/ZPan/JPan/YpanSo/BpanSo/扒搜/UC/Bili… 等） | csp | NT | NT | NT | NT | NT | 本轮未逐站探测；完整清单见 `docs/DISCOVER_SOURCE_AUDIT.md` 的能力矩阵表 |

**汇总**：`P`=1（巴士）｜`E`=2（玩偶、巴士）｜`A`=1｜`I`=3（虎牙/斗鱼/兔小贝，仅分类）｜`NA`=1（MDrive）｜`NT`=41｜`X`=1（玩偶 Quark 转存）

> 结论：**不能**说「48 站可用」。可证明的只有：配置解析 48 条、1 站真实播放、1 站剧集可取但转存受阻、3 站仅分类、1 站不适用，其余 41 站未探测。

---

## 3. 玩偶哥哥专项（三个独立结论，互不替代）

| 结论 | 状态 | 证据 |
| --- | --- | --- |
| Quark 原生授权 | **PASS** | 原生二维码页 + `startAuth ok qr.len=4828`（§1.6） |
| Quark 自有文件播放 | **PASS** | 自有盘 `01.mp4` 起播 55 分片源，host 为 Quark CDN（§1.8） |
| 玩偶哥哥分享转存 | **BLOCKED** | `/task` 返回 `status=3 code=32003 errno=-999 msg=capacity limit[{0}]`，文件未落盘（`/file/sort total=11 found=false`） |

**明确不声明**：玩偶哥哥「完整播放链路」通过。

### 端到端链路图（逐步标注证据状态）

```
站源请求  quark://<pwdId>/<fid>
   │
   ├─① 取剧集列表（玩偶站）            ✅ 有证据：选集面板显示 154 集、真实 fid
   │
   ├─② 解析 quark 协议 → 需要转存       ✅ 代码 catvod_repository.dart:844 起
   │
   ├─③ 分享 token（drive.quark.cn）     ✅ 日志：SHARE token http=200 code=0
   │
   ├─④ 分享清单 detail（byFid 命中）    ✅ 日志：SHARE byFid hit=true files=2
   │
   ├─⑤ 提交转存 save                    ✅ 日志：SHARE save errno=0 code=0，task_id=32 位
   │
   ├─⑥ 任务轮询 /task                   ⛔ 日志：status=3, code=32003, msg=capacity limit
   │
   ├─⑦ 自有网盘落地校验 /file/sort      ⛔ found=false（因 ⑥ 被拒）
   │
   ├─⑧ playUrl(ownFid) 取直链           ❓ 未走到（⑦ 无 fid）
   │
   ├─⑨ 交给 Media3 播放                 ❓ 未走到（该分支）；但同一 playUrl 在自有盘场景已 PASS
   │
   └─⑩ 起播画面                          ❓ 未走到
```

已由日志证明确实成功：① ③ ④ ⑤。
未验证：⑥（失败）⑦（失败）⑧ ⑨ ⑩（未执行）。
其中 ⑧⑨ 的**同类实现**已在「自有网盘」路径上跑通（§1.8），因此剩余不确定性集中在「转存能否落盘」这一个外部条件上。

---

## 4. P3 Range 探测：保持诊断模式

- 代码：`catvod_repository.player()` 里 `_probePlayable(url)` 发 `Range: bytes=0-1`，日志 `PLAY probe …` / `PLAY probe BLOCKED`。
- 本轮**不启用阻断**，也不设任何阈值：目前没有「可播 / 不可播」成对样本，任何阈值都会误伤能播的源。
- `SourcePlayException` 已备好，等对照样本足够再切阻断（建议样本量 ≥ 20 组，含 m3u8 与 mp4 各半）。

> 状态：**诊断态（设计如此）**，非缺陷。

---

## 5. BLOCKED 清单

| 项 | 阻塞条件 | 解除方式 |
| --- | --- | --- |
| 玩偶哥哥分享转存 → 起播 | 测试账号（LIANGMINGQI）夸克网盘**无剩余空间**，服务端 `capacity limit` 拒绝落盘 | 提供有余量的账号，或为现有账号腾出空间后重跑 |

## 6. NOT_TESTED 清单

| 项 | 原因 | 建议探针 |
| --- | --- | --- |
| 41 个 csp_* 站的搜索 / 详情 / 取集 / 解析 / 播放 | 本轮未逐站执行 | 逐站 `home → category → detail → play` 脚本化，结果回填本矩阵 |
| drpy2 三站的搜索/详情（虎牙/斗鱼/兔小贝） | 只验到分类 | 用 `search` 关键词各打一次 |
| jar md5 校验失败路径 | 无 md5 不匹配样本 | 构造错误 md5 的 jar 观察是否重下 |
| 扫码后自动恢复原播放请求 | `/oauth/code` 恒 400 | 修轮询或改手动确认流程后再测 |
| 48 站中的直播/工具/导航类 | 不适用点播口径 | 按 `NA` 处理，不判故障 |

---

## 7. 下一阶段建议（按性价比排序）

1. **先解锁夸克转存**：换有余量账号跑一次「分享 → 转存 → 起播」，把 §3 的 ⑧⑨⑩ 走完，这是唯一能一次点亮三项的改动点。
2. **逐站探针脚本化**：把「搜索/详情/取集/解析/播放」五档做成可回填表格，先跑 8–10 个高频站，避免 48 站一次性铺开。
3. **P3 转阻断**：先攒 20 组对照样本再定阈值，避免误伤。
4. **`/oauth/code` 轮询**：与 1 绑定，扫码后自动恢复是产品体验的关键一环。
