# M3CatVod 全站 TVBox 站源兼容性审计（SOURCE-AUDIT-01 执行结果）

> 本文件由**执行阶段**实测数据重写。测试全程只读：未修改生产代码、未改动订阅与用户数据、未替换或删除任何站源。
>
> 基线：`M3CatVod` @ `3be2778`（main，工作区 clean）；设备 SM-W9025 / `RFCX61NMQQM`；应用 `0.1.0`，安装时间 2026-11-09 18:54:04。

## 1. 审计范围

- 生效订阅：`http://www.xn--sss604efuw.cc/tv`（宿主以 `okhttp/3.15` UA 请求，返回 19,951 B 的 JPEG，配置 base64 藏在图片尾部，由 `lib/catvod/catvod_repository.dart:417-425` 解码）。
- 解出配置 JSON 12,291 字节：**sites = 48、lives = 6、parses = 0**。
- 48 站**全部 `type = 3`**（本仓约定：3 = 内置 spider，api 形如 `csp_XXX`；4 = JS 源）。api 分布：`csp_*` 45 条、`drpy2.min.js` 3 条（虎牙js、斗鱼js、dr_兔小贝）。
- 站源 jar：配置 `spider` 字段 = `https://xiuxiu-pro-new.meitudata.com/posters/937f5abf1c7c4ff2f170d835c5c46c21.jpg;md5;9d5f341aa5f3353b50cc3bc16b4f3e8a`。

## 2. 取证方法

- 用内核自带探针 `CatVodEngine.probeSites()`（`android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:309`）：每站 `homeContent(true)` 8 s 超时，取首条 id 再 `detailContent` 8 s，玩偶额外 `playerContent` 12 s。
- 全量抓 `adb logcat -s M3CatVod:V`，覆盖 47 个可探针站点（3 条 JS 源不进入探针）。日志 UTF-8 经 PowerShell 转码，按「GB936 取字节 → UTF-8 解码」复原。
- 设备侧交叉核对：`/data/data/com.m3catvod/files/catvod/spider.jar`、`su` 可直接读取；订阅 JSON 与日志中的站源 key 逐条对账。

## 3. 结论摘要

| 分组 | 站点数 | 说明 |
| --- | --- | --- |
| 首页有内容（可继续验证详情/播放） | **4** | 玩偶 255 条、Dm84 36 条、新6V 18 条、点我切源 1 条 |
| 加载成功但首页 0 条 | **20** | Spider 能实例化，`homeContent` 返回空 |
| 失败：类缺失 | **17** | 订阅 jar 未加载，类不在 fallback 包里 |
| 失败：源站 8 秒无响应 | **4** | YGP、文采、奥特、立播 |
| 失败：空指针 | **1** | cc（`XPath.homeContent` NPE） |
| 失败：方法签名不符 | **1** | 糯米（`NoSuchMethodError: No super method init(Context)`） |
| 探针未覆盖（JS 源） | **3** | 虎牙js、斗鱼js、dr_兔小贝 |
| 合计 | **48** | 探针实测 47 站，1 站（dr_兔小贝）属 JS 源未进入探针 |

- **真正能走到"详情返回字节"的只有 3 站**（玩偶 play=yes、Dm84 play=yes、新6V play=yes），点我切源有 1 条但 `play=no`。
- 其余 44 站不能认为"兼容"，无论它们在导航里显示得多正常。

## 4. 48 站逐站明细

| key | 名称 | type | api | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| 点我切源 | 豆豆┃片单 <兼容安卓4> | 3 | `csp_DouDouGuard` | PARTIAL | ids=1 detail=11B play=no |
| MDrive | 🗂我的云盘┃配置 | 3 | `csp_MyDriveGuard` | FAIL | java.lang.IllegalStateException: 站点「🗂我的云盘┃配置」的 spider 加载失败：Didn't fin… |
| 玩偶 | 👽玩偶哥哥┃4K弹幕 | 3 | `csp_WoGGGuard` | PARTIAL | ids=255 detail=675B play=yes |
| YGP | 🚀荐影┃预告片 | 3 | `csp_YGPGuard` | FAIL | java.lang.IllegalStateException: 源站 8 秒没有响应（站点可能已宕机或换域名） |
| MTV1 | 🎙️易听┃音乐 | 3 | `csp_MusicGuard` | FAIL | java.lang.IllegalStateException: 站点「🎙️易听┃音乐」的 spider 加载失败：Didn't find… |
| seed | 💡聚剧┃四盘 | 3 | `csp_SeedhubGuard` | FAIL | java.lang.IllegalStateException: 站点「💡聚剧┃四盘」的 spider 加载失败：Didn't find … |
| 光影 | 🌞光影┃不卡 | 3 | `csp_T4Guard` | FAIL | java.lang.IllegalStateException: 站点「🌞光影┃不卡」的 spider 加载失败：Didn't find … |
| 厂长 | 📔厂长┃不卡 | 3 | `csp_NewCzGuard` | BLOCKED | 加载成功但首页 0 条 |
| 海绵 | 🐬海绵┃不卡 | 3 | `csp_HmysGuard` | FAIL | java.lang.IllegalStateException: 站点「🐬海绵┃不卡」的 spider 加载失败：Didn't find … |
| 立播 | 🌟立播┃不卡 | 3 | `csp_LibvioGuard` | FAIL | java.lang.IllegalStateException: 源站 8 秒没有响应（站点可能已宕机或换域名） |
| 瓜子 | 👀瓜子┃不卡 | 3 | `csp_AppgzGuard` | FAIL | java.lang.IllegalStateException: 站点「👀瓜子┃不卡」的 spider 加载失败：Didn't find … |
| 比特 | 🍄比特┃不卡 | 3 | `csp_BttwooGuard` | BLOCKED | 加载成功但首页 0 条 |
| 糯米 | 🍓糯米┃秒播 | 3 | `csp_NmyswvGuard` | FAIL | java.lang.NoSuchMethodError: No super method init(Landroid/content/Con… |
| 文采 | 💮文采┃秒播 | 3 | `csp_JpysGuard` | FAIL | java.lang.IllegalStateException: 源站 8 秒没有响应（站点可能已宕机或换域名） |
| 奶酪 | 🧀奶酪┃秒播 | 3 | `csp_T4Guard` | FAIL | java.lang.IllegalStateException: 站点「🧀奶酪┃秒播」的 spider 加载失败：Didn't find … |
| 热播 | 📺热播┃多线 | 3 | `csp_AppTTGuard` | BLOCKED | 加载成功但首页 0 条 |
| 风云 | ☁️风云┃多线 | 3 | `csp_FyGuard` | FAIL | java.lang.IllegalStateException: 站点「☁️风云┃多线」的 spider 加载失败：Didn't find … |
| 视界 | 🌸茉莉┃多线 | 3 | `csp_App99Guard` | FAIL | java.lang.IllegalStateException: 站点「🌸茉莉┃多线」的 spider 加载失败：Didn't find … |
| 剧圈 | 🐻剧圈┃多线 | 3 | `csp_AppSxGuard` | FAIL | java.lang.IllegalStateException: 站点「🐻剧圈┃多线」的 spider 加载失败：Didn't find … |
| 荐片 | 🥝荐片┃多线 | 3 | `csp_JPJGuard` | BLOCKED | 加载成功但首页 0 条 |
| 奥特 | 🏝奥特┃多线 | 3 | `csp_AueteGuard` | FAIL | java.lang.IllegalStateException: 源站 8 秒没有响应（站点可能已宕机或换域名） |
| 新6V | 🧲新6V┃磁力 | 3 | `csp_SixVGuard` | NOT_TESTED | - |
| AiDj | ❤️AI剧┃弹幕 | 3 | `csp_AiDjGuard` | FAIL | java.lang.IllegalStateException: 站点「❤️AI剧┃弹幕」的 spider 加载失败：Didn't find… |
| Dm84 | 🚌巴士┃动漫 | 3 | `csp_Dm84Guard` | PARTIAL | ids=36 detail=521B play=yes |
| 看球 | ⚽八八┃看球 | 3 | `csp_KanqiuGuard` | BLOCKED | 加载成功但首页 0 条 |
| 多多 | 🏀多多┃回放 | 3 | `csp_DoubaoGuard` | FAIL | java.lang.IllegalStateException: 站点「🏀多多┃回放」的 spider 加载失败：Didn't find … |
| 吃瓜 | 🏐吃瓜┃看球 | 3 | `csp_LiveGzGuard` | FAIL | java.lang.IllegalStateException: 站点「🏐吃瓜┃看球」的 spider 加载失败：Didn't find … |
| alllive | 🎮一直播┃直播 | 3 | `csp_AllliveGuard` | BLOCKED | 加载成功但首页 0 条 |
| MTV | 🎶明星┃MV | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| 有声小说 | 🎧有声┃小说 | 3 | `csp_YueTingGuard` | FAIL | java.lang.IllegalStateException: 站点「🎧有声┃小说」的 spider 加载失败：Didn't find … |
| Aid | 🚑急救┃教学 | 3 | `csp_FirstAidGuard` | BLOCKED | 加载成功但首页 0 条 |
| 虎牙js | 🐯虎牙┃直播 | 3 | `https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js` | NOT_TESTED | JS 源，探针未覆盖 |
| 斗鱼js | 🐟斗鱼┃直播 | 3 | `https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js` | NOT_TESTED | JS 源，探针未覆盖 |
| ZPan | 🎈盘搜┃四盘 | 3 | `csp_S_zpsGuard` | BLOCKED | 加载成功但首页 0 条 |
| JPan | 🦋易搜┃四盘 | 3 | `csp_S_zpsGuard` | BLOCKED | 加载成功但首页 0 条 |
| YpanSo | 🐌盘她┃夸父 | 3 | `csp_YpanSoGuard` | FAIL | java.lang.IllegalStateException: 站点「🐌盘她┃夸父」的 spider 加载失败：Didn't find … |
| BpanSo | 🐞盘他┃嘟嘟 | 3 | `csp_BpanSoGuard` | FAIL | java.lang.IllegalStateException: 站点「🐞盘他┃嘟嘟」的 spider 加载失败：Didn't find … |
| 抠搜 | 🌶️抠抠┃搜搜 | 3 | `csp_KkSsGuard` | BLOCKED | 加载成功但首页 0 条 |
| UC | 🌈优汐┃搜搜 | 3 | `csp_UuSsGuard` | FAIL | java.lang.IllegalStateException: 站点「🌈优汐┃搜搜」的 spider 加载失败：Didn't find … |
| Bili | 🅱哔哔合集┃弹幕 | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| Biliych | 🅱哔哔演唱会┃弹幕 | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| dr_兔小贝 | 📚儿童┃启蒙 | 3 | `https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js` | NOT_TESTED | JS 源，探针未覆盖 |
| 少儿教育 | 📚少儿┃教育 | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| 小学课堂 | 📚小学┃课堂 | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| 初中课堂 | 📚初中┃课堂 | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| 高中教育 | 📚高中┃课堂 | 3 | `csp_BiliGuard` | BLOCKED | 加载成功但首页 0 条 |
| push_agent | 🛴手机┃推送 | 3 | `csp_PushGuard` | BLOCKED | 加载成功但首页 0 条 |
| cc | 请勿信视频中任何广告 | 3 | `csp_XPathGuard` | FAIL | java.lang.NullPointerException: Attempt to read from field 'java.util.… |

## 5. 公共缺陷（一次修复可同时恢复 17 站）

### 5.1 现象

17 站在 `create()` 阶段直接抛：

```
站点「…」的 spider 加载失败：Didn't find class "com.github.catvod.spider.csp_AppSxGuard"
on path: DexPathList[[zip file "/data/user/0/com.m3catvod/files/catvod/fallback-spider.jar"], …]
```

注意异常里 `DexPathList` **只有 fallback-spider.jar**，没有订阅 jar —— 说明订阅 jar 根本没有进入类加载路径。

### 5.2 根因（日志直证）

```
W M3CatVod: spider jar failed:
  https://xiuxiu-pro-new.meitudata.com/posters/937f5abf1c7c4ff2f170d835c5c46c21.jpg;md5;9d5f341aa5f3353b50cc3bc16b4f3e8a
  -> java.io.IOException: HTTP 404
```

`CatVodEngine.installSpiderJar()`（`CatVodEngine.java:714`）把配置里的 `spider` 字符串**整串**交给 `new URL(url)`，包含 TVBox 约定的 `;md5;<hash>` 后缀：

1. `;md5;…` 被当作 URL 路径的一部分 → 服务端 **404**；
2. 方法内**没有 md5 校验**（没有 split、没有 digest 比较）；
3. 失败只 `catch` 并继续（`:782` 注释「jar 拉不到也继续」），`dexLoader` 保持 `null`。

因此订阅 jar 永远装不上，只能用 `assets/spiders/fallback.jar`（685,819 B）与 `gao.jar`（266,777 B）里已有的类。

### 5.3 交叉验证

- 同一 URL 去掉 `;md5;…`：**HTTP 200，Content-Length 1,411,181**。
- 设备上残留 `spider.jar` = 1,399,753 B，md5 `10e816e12a91e021ca809ca07f58762d`（配置声明 `9d5f341a…`），属**历史文件**，当前流程不会更新它。
- 该 jar 是加固壳：`classes.dex` 36,972 B + `assets/ftyguard_v7.so` 81,520 B + `assets/ftyguard_v8.so` 102,440 B + `assets/ftyshinidie.guard` 1,279,849 B。
- dex 内 52 个 `com/github/catvod/spider/*` 类名**不带 `csp_` 前缀**（`AppSxGuard`、`AllliveGuard`、`BiliGuard`、`BpanSoGuard`…，`csp_` 前缀 0 个）。这与 `CatVodEngine.java:938-959` 的多候选解析（剥 `csp_` 后试 `Bare` / `Bare+Guard` / `csp_Bare`）一致，**不是类名映射 bug**。
- 反证：24 个"能加载"的站点全部落在 fallback/gao 已覆盖的类上，例如日志 `ALIAS com.github.catvod.spider.WoGG -> com.github.catvod.spider.Wogg (gao)`（玩偶走 gao 的非加固实现）。

### 5.4 影响面

| 影响 | 站点数 |
| --- | --- |
| 直接因 jar 未加载而缺类 | 17 |
| 依赖 jar 内数据源才能真正返回内容（现由 fallback 兜底但首页为空） | 20（需逐个确认是否也依赖 jar） |
| 不受影响（gao/fallback 已覆盖且数据可用） | 4 有内容 |

## 6. 归因分类（A–I）

| 分类 | 站点数 | 站点 |
| --- | --- | --- |
| A 生成 jar 加载/ClassLoader 缺陷 | 17 | 剧圈、UC、风云、YpanSo、BpanSo、有声小说、MTV1、吃瓜、奶酪、光影、seed、多多、海绵、视界、MDrive、AiDj、瓜子 |
| B ext 注入/依赖缺失 | 0（暂无独立证据） | — |
| C QuickJS 宿主 API 缺陷 | 0（3 条 JS 源未进入探针，NOT_TESTED） | 虎牙js、斗鱼js、dr_兔小贝 |
| D 网络层（超时/DNS/证书） | 4 | YGP、文采、奥特、立播（均为「源站 8 秒没有响应」） |
| E 生命周期/异步回调 | 0 | — |
| F 单站实现缺陷（可用但首页空） | 20 | 看球、Biliych、荐片、抠搜、小学课堂、初中课堂、热播、JPan、Aid、alllive、push_agent、MTV、高中教育、比特、ZPan、少儿教育、Bili、厂长 |
| G 单站接口/上游失效 | 1~2 | cc（NPE）、糯米（`init` 签名不符） |
| H 需单独适配（非公共问题） | 1 | 点我切源（ids=1，`play=no`，疑似需要真实 VIP/解析） |
| I 当前环境无法验证 | 3 | 3 条 JS 源 |

> F 组"首页 0 条"不等于站源死亡：Spider 实例化成功，只是 `homeContent(true)` 无内容；可能依赖 jar 数据、依赖 `ext`、或上游改版。需在 jar 修复后重测才能定性。

## 7. 十个问题的回答

1. **48 站明细是否全部提取成功？**
   是。48 站 key/name/type/api 已从真机生效配置完整还原（12,291 字节 JSON，sites=48 / lives=6 / parses=0），并与日志 key 逐条对账；其中 1 条（dr_兔小贝）为 JS 源，不进探针。

2. **分别有多少通过初始化/首页/分类/搜索/详情/选集/播放？**
   - 初始化（Spider 可实例化）：**24 / 48**
   - 首页有数据：**4 / 48**
   - 分类：0 站进入该阶段（探针不外呼 `categoryContent`）→ **NOT_TESTED**
   - 搜索：同上 → **NOT_TESTED**
   - 详情：3 站返回字节（玩偶 675 B、Dm84 521 B、新6V 1165 B），点我切源 11 B 且 `play=no`
   - 选集：3 站的详情里含播放列表结构（`play=yes`），未逐一解析集数 → **PARTIAL**
   - 播放：0 站做了真实起播验证 → **NOT_TESTED**

3. **哪些真正完整可用？**
   无。当前证据只到"首页 + 详情返回"。按已验收的既有事实，**巴士动漫（Dm84）**与**玩偶哥哥**是唯二在生产中被反复验证可播放的基准链路。

4. **哪些只有部分能力？**
   4 站：玩偶、Dm84、新6V（首页 + 详情 + 播放列表）、点我切源（首页 1 条，详情 11 B 且无播放列表）。

5. **哪些被公共运行时问题阻断？**
   **17 站**因 `installSpiderJar` 的 `;md5;` 404 而缺类，这是唯一一个"一次修复、多点受益"的公共缺陷。

6. **哪些需要单独适配？**
   点我切源（播放地址需要额外能力）、糯米（`init(Context)` 签名不兼容，需适配层）、cc（`XPath.homeContent` NPE，需单独排查）、以及 20 个"首页为空"的站点中确属实现差异的部分（待 jar 修复后重测再定）。

7. **哪些属于外部服务失效或无法验证？**
   - 外部失效候选：YGP、文采、奥特、立播（8 s 无响应）；cc、糯米（实现异常，非运行时公共问题）。
   - 无法验证：3 条 JS 源（探针不覆盖）。

8. **是否存在一次修复可让多站受益的公共问题？**
   有，且只有一个明确的：**订阅 spider jar 未加载**。
   - 修复点：`CatVodEngine.installSpiderJar` 解析 `;md5;<hash>`（split → 校验 md5 → 不匹配时保留旧文件并记录明确错误），并让 jar 真正进入 `DexClassLoader`。
   - 预期收益：17 站从 FAIL 至少回到"可实例化"，另有 20 站首页为空的问题可能同步改善。
   - 本阶段按授权**未做任何修改**，只记录。

9. **CatVodEngine 当前能力是否足以承载全站聚合搜索？**
   不足以。缺口：① jar 加载链（上述 P0）；② 每站 probe 只有 home/detail，缺 `categoryContent`/`searchContent` 的统一探针与限流；③ 结果模型只有 `Vod` 结构，没有"站源身份 + 详情回源 + 播放上下文"三元组；④ 无统一超时/并发编排与失败隔离（当前是逐站串行、单站 8 s）。48 站全量搜索在现状下会退化为 48 次串行网络请求。

10. **下一阶段最合理的修复优先级？**
    P0：`spider` 字段的 `;md5;` 解析与 md5 校验（1 处改动，17 站受益）。
    P1：修好后重跑探针，把 20 个"首页为空"的站点重新定性（区分"依赖 jar"与"上游失效"）。
    P2：为 `categoryContent` / `searchContent` 补统一探针与限流，产出可搜索站清单。
    P3：在 P0–P2 数据稳定后，再设计与实现聚合搜索（含来源身份与回源）。

## 8. 证据索引

| 证据 | 位置 |
| --- | --- |
| 生效订阅原文 | 设备私有目录（脱敏，不入库） |
| 解析后 JSON | 工作区临时文件 `_sub.clean.json`（未提交） |
| 探针全量日志 | `adb logcat -s M3CatVod:V`，2026-11-09 19:24 段 |
| jar 安装失败行 | `W M3CatVod: spider jar failed: … -> java.io.IOException: HTTP 404` |
| 类缺失行 | `Didn't find class "com.github.catvod.spider.csp_AppSxGuard" on path: DexPathList[[zip file "…/fallback-spider.jar"]]` |
| 设备残留 jar | `/data/data/com.m3catvod/files/catvod/spider.jar`（1,399,753 B，md5 `10e816e1…`） |

## 9. 未完成项与限制

- 分类、搜索、真实播放三项**未逐站验证**（探针不覆盖，本阶段未扩写探针，遵守"不改代码"约束）→ **NOT_TESTED**。
- 3 条 JS 源未验证 → **NOT_TESTED**。
- 20 个"首页为空"的站点在 jar 修复前无法定性 → **BLOCKED**（取决于 5.1 的公共缺陷）。
- 敏感字段（Cookie/Token/账号）未写入本文，仅记录"存在/不存在"。

## 10. 修复后复测（SOURCE-P0-01，2026-11-09）

本节为 `SOURCE-P0-01` 修复后的复测结果，**覆盖第 3 节的修复前数字**，修复前数据保留在第 3 节作为对照。细节见 `docs/SOURCE_P0_01_SPIDER_JAR_FIX.md`。

| 指标 | 修复前 | 修复后 |
| --- | --- | --- |
| 可实例化 | 24 / 48 | **42 / 48** |
| 缺类（`Didn't find class`） | 17 | **0** |
| 首页有内容 | 4 / 48 | **10 / 48** |
| 失败 | 23 | **6** |

- 修复点：`spider` 字段的 `;md5;HASH` 拆分 + MD5 校验 + 失败回滚（`SpiderJarSpec` + `installSpiderJar`）。
- 真机实证：`spider jar ready: … md5=9d5f341a… actual=9d5f341a… size=1411181 bytes`。
- 原 17 个缺类站点：6 站恢复出内容（MTV1、吃瓜、多多、奶酪、光影、seed），10 站回到"可实例化但首页空"，1 站（剧圈）转为源站超时。
- 仍失败 6 站：文采/奥特/立播/剧圈（超时）、cc（NPE）、糯米（`init` 签名不符）。

## 11. P1-01 定性结果（SOURCE-P1-01，2026-11-09）

细节与逐站证据见 `docs/SOURCE_P1_01_EMPTY_HOME_DIAGNOSIS.md`。本节只给结论与状态矩阵。

### 11.1 探针口径限制（先说清楚）

`probeSites()` 用 `countVodIds` 只统计 `"vod_id"`，**无法区分**"只返回 class 分类""空列表""上游空"三种情况。因此下表的 `ids=0` 不等于站源失效，A 组多数只能定到 BLOCKED。

### 11.2 A 组：10 个 `ids=0` 站源

| key | 实例化 | 首页 | 归因 | 状态 |
| --- | --- | --- | --- | --- |
| UC | PASS | 无 `vod_id` | 网盘类（ext `Cloud-drive`），未登录为空属设计 | BLOCKED |
| YpanSo | PASS | 无 `vod_id` | 同上 | BLOCKED |
| BpanSo | PASS | 无 `vod_id` | 同上 | BLOCKED |
| MDrive | PASS | 无 `vod_id` | 同上（站名「我的云盘」） | BLOCKED |
| 风云 | PASS | 无 `vod_id` | ext 需 `type/name`，首页无参数 | BLOCKED |
| AiDj | PASS | 无 `vod_id` | ext 需 `type/name/danMu` | BLOCKED |
| 视界 | PASS | 无 `vod_id` | ext 为 364 字符内嵌配置 | BLOCKED |
| 有声小说 | PASS | 无 `vod_id` | 无 ext、无异常 | BLOCKED |
| 海绵 | PASS | 无 `vod_id` | 无 ext，设备有 `sp_Hmys.xml` 状态 | BLOCKED |
| 瓜子 | PASS | 无 `vod_id` | 无 ext、无异常 | BLOCKED |

**共同点**：10 站全部能实例化、`homeContent` 8 s 内正常返回、无任何异常。没有一例是运行时崩溃。

### 11.3 B 组：6 个失败站源

| key | 异常 | 归因 | 状态 |
| --- | --- | --- | --- |
| 剧圈 | `IllegalStateException: 源站 8 秒没有响应` | 上游慢/不可达 | BLOCKED |
| 文采 | 同上 | 上游 | BLOCKED |
| 奥特 | 同上 | 上游 | BLOCKED |
| 立播 | 同上 | 上游 | BLOCKED |
| cc | `NullPointerException` in `XPath.homeContent`，字段 `merge.j.a` 为 null | 单站：配置对象未初始化 | FAIL |
| 糯米 | `NoSuchMethodError: No super method init(Context)` | 单站：Spider 基类版本差异 | FAIL |

### 11.4 C 组：有首页数据的 10 站

| key | 首页 | 详情 | play | 判读 | 状态 |
| --- | --- | --- | --- | --- | --- |
| 玩偶（基准） | 255 | 525 B | yes | 含播放列表 | PASS |
| Dm84（基准） | 36 | 521 B | yes | 含播放列表 | PASS |
| 新6V | 18 | 1165 B | yes | 结构有效 | PASS |
| MTV1 | 24 | 2053 B | yes | 音乐站，`…/mp3/xxx.html#歌名` | PASS（结构） |
| 多多 | 24 | 297 B | yes | 结构有效 | PASS |
| 吃瓜 | 20 | 316 B | yes | 体育直播，需当时段 | PARTIAL |
| 点我切源 | 1 | 11 B | no | 详情空壳 | FAIL |
| 奶酪 | 20 | 79 B | no | `{"total":0,"list":[]}` 空列表 | FAIL |
| 光影 | 20 | 79 B | no | 同构空壳 | FAIL |
| seed | 20 | **0 B** | no | 详情空串 | FAIL |

### 11.5 归因统计

| 类别 | 数量 |
| --- | --- |
| 公共运行时问题 | **0（P0 修完后无新增）** |
| 单站实现/参数 | 2（cc、糯米） |
| 上游异常/超时 | 4（剧圈、文采、奥特、立播） |
| 详情空壳/0 B | 4（奶酪、光影、点我切源、seed） |
| 需用户登录（网盘类） | 4（UC、YpanSo、BpanSo、MDrive） |
| 探针口径无法定性 | 6（风云、AiDj、视界、有声小说、海绵、瓜子） |

### 11.6 值不值得修

- **不值得修**：UC / YpanSo / BpanSo / MDrive（空态是未登录，不是缺陷）；奶酪 / 光影 / 点我切源 / seed（上游返回空）。
- **暂不修**：剧圈 / 文采 / 奥特 / 立播（上游 8 s 无响应，属外部）。
- **可修但属单站**：cc（补 `ext` 初始化）、糯米（基类 `init(Context)` 适配层）。
- **先验证再定**：风云 / AiDj / 视界 / 有声小说 / 海绵 / 瓜子（需 `class` 结构证据）。

### 11.7 对十个问题第 2、5、6 问的更新

- 第 2 问：初始化 **42/48**；首页有数据 **10/48**；详情有效（非空壳且含播放列表）**6/48**（玩偶、Dm84、新6V、MTV1、多多、吃瓜）；分类/搜索/真实起播仍 **NOT_TESTED**。
- 第 5 问：P0 之后**没有**新的"一次修复多站受益"的公共缺陷；当前剩余问题已全部落到单站、上游或口径层面。
- 第 6 问：需要单独适配的确定项收敛为 2 个——cc 与糯米。

## 12. 探针升级后的复测（SOURCE-P1-02，2026-11-09）

旧探针只统计 `vod_id`，把"只返回分类/空列表/上游空/结构异常/缺参数"压成同一个结论。
升级后按 7 个阶段（instantiate / init / home / category / search / detail / player）逐条记录结构化结果，
判定口径见 `docs/SOURCE_P1_02_PROBE_UPGRADE.md`。

```
PROBE_SUMMARY tested=48 pass=25 partial=13 blocked=5 fail=5 elapsed_ms=283090
```

| 阶段 | PASS | PARTIAL | BLOCKED | FAIL | NOT_APPLICABLE | NOT_TESTED |
| --- | --- | --- | --- | --- | --- | --- |
| instantiate | 47 | 0 | 0 | 1 | 0 | 0 |
| init | 47 | 0 | 0 | 0 | 0 | 1 |
| home | 25 | 13 | 5 | 4 | 0 | 1 |
| category | 14 | 4 | 0 | 4 | 25 | 1 |
| search | 4 | 9 | 0 | 3 | 31 | 1 |
| detail | 9 | 2 | 0 | 2 | 34 | 1 |
| player | 0 | 6 | 2 | 2 | 37 | 1 |

### 12.1 对第 11 节的修正

| key | 第 11 节结论 | 探针升级后 | 变化原因 |
| --- | --- | --- | --- |
| AiDj | BLOCKED（首页 ids=0） | **home PASS + category PASS(18) + detail PASS + player URL 可解析** | 首页只返回分类，内容在分类页 |
| 视界 | BLOCKED | **home PASS（18 分类）+ category PASS(20) + detail PASS** | 同上 |
| 有声小说 | BLOCKED | **home PASS + category PASS(20) + detail PASS(195,610 B)** | 同上 |
| 海绵 | BLOCKED | **home PASS + category PASS(20) + detail PASS** | 同上 |
| 风云 | BLOCKED | home PARTIAL（class 1、list 0），其余 NOT_APPLICABLE | 结构正常但无条目，仍缺 ext 参数 |
| 瓜子 | BLOCKED | home PASS（4 分类）+ category PARTIAL（空） | 分类返回空，需再确认 |

结论：**6 个"首页空"站里 4 个是分类型站源，属正常结构，不是兼容性缺陷**。

### 12.2 对十个问题的再次更新

- 第 2 问（通过情况）：初始化 **47/48**；首页结构正常 **25 PASS + 13 PARTIAL**；分类 **14 PASS**；搜索 **4 PASS + 9 PARTIAL**；详情 **9 PASS**；播放 **6 PARTIAL（仅到 URL 层）**，真实起播仍 NOT_TESTED。
- 第 5 问：仍无新的公共运行时缺陷。
- 第 6 问：确定需要单站适配的仍是 cc 与糯米；`YGP/厂长/热播`（返回空）、`seed/点我切源`（详情空壳）归上游。

### 12.3 证据

- 原始日志：`docs/evidence/source_p1_02/probe_run_2026-11-09.log`（336 条阶段记录 + 汇总）
- 测试：`ProbeAnalysisSelfTest` 46 条断言全过
- APK：16,972,551 B / `51246C2DFDB64F3D65617339C6933AAC56CF0AFBBC65CA8F57AADC74CB0D702C`

## 13. 搜索能力与聚合准入（SOURCE-P2-01）

完整报告：`docs/SOURCE_P2_01_SEARCH_CAPABILITY_AUDIT.md`（48 站矩阵、真机明细、A–E 分级、架构建议）。

- 订阅声明 **31/48 站 `searchable=1`**；探针（用站点自己的片名）能真正跑出结果的是 **7 站**，其余 21 站是"没有关键词可测"，不是搜索失败。
- 真机聚合搜索（24 源）：`界门之下` 命中 **玩偶哥哥 1 + 海绵 1**；`折月亮` **0 命中**（覆盖面无该片）。
- 回源实证：`detail[海绵] ids=[167204]`（1871 B）、`player[海绵] flag=秒播 id=…@@@167204`；玩偶为路径式 id `/voddetail/132339.html`。
- 准入分级：**A 1（视界）/ B 8 / C 6 / D 11 / E 22**。E 均为"本阶段证据不足"，不是判死。
- 硬缺口：搜索**无分页**（接口无 page）；quick/normal 只能证明"引擎会调用"，无法逐站区分；`Vod` 模型不带 `sourceKey`，身份靠外层 `AggregateHit.site`。

| 能力 | 结论 |
| --- | --- |
| QUICK_SEARCH_SUPPORTED | 31 站（运行期必用，非站点级证据） |
| NORMAL_SEARCH_SUPPORTED | 同上（仅空结果时重试一次） |
| PAGINATION_SUPPORTED | **0 站** |
| DETAIL_RESOLUTION_SUPPORTED | 11 站 |
| PLAY_CONTEXT_PRESERVED | 1 站实测（海绵）+ 1 站间接（玩偶） |
| LOGIN_REQUIRED | UC / YpanSo / BpanSo / MDrive |


## 13. P2-02 聚合最小闭环（实施后）

> 代码提交见仓库；本阶段把"聚合"从一次性并发打 24 源，改成有状态、可取消、可回源的协调器。

### 13.1 参与面

- 白名单 `kAggregateFirstBatch` 12 个源 ∩ 当前订阅 `searchable==1` → 实际参与 **8 个**：玩偶、Dm84、视界、海绵、新6V、光影、奶酪、AiDj。
- 其余 40 源为 `notParticipating`，UI 单独计数，不显示成"无结果"。

### 13.2 一轮真实结果（黑色五叶草 第二季，内屏 1856×2160）

| 站源 | 状态 | 条数 | 耗时 |
| --- | --- | --- | --- |
| 玩偶 | hasResults | 1 | 419 ms |
| 视界（茉莉） | hasResults | 2 | 705 ms |
| 奶酪 | empty | 0 | 503 ms |
| 海绵 | empty | 0 | 813 ms |
| 光影 | empty | 0 | 3781 ms |
| AiDj | failed（PlatformException） | 0 | 507 ms |
| 新6V | failed（PlatformException） | 0 | 1939 ms |
| Dm84 | timeout | 0 | 9002 ms |

汇总：`src=8 hit=2 empty=3 timeout=1 fail=2 n=3 ms=9505`。单源 9 s 超时生效且不影响其它源。

### 13.3 对第 12 节的补充

- 第 12 节"搜索只能拿到第一页"仍成立（内核 `searchContent` 无页码）。
- 第 12 节"失败与空结果不可区分"**已被协调器修掉**：现在是七态（含 timeout/failed/needsAuth）。
- 第 12 节"没有订阅版本号"**已补**：`TvBoxConfig.configVersion`（FNV-1a）写进每条命中，订阅变更后旧命中会被拦下。

### 13.4 证据

`docs/evidence/source_p2_02/`：`S1_results.png`、`S2_source_sheet.png`、`S3_detail_shijie.png`、`S4_player_shijie.png`、`aggregate_run.log`。


## 14. P2-03 运行时调度（搜索与探针共存）

- 结论：P2-02 遗留的"探针运行时搜索整批超时"已解决，**不是靠放开并发**，而是靠前台优先 + 后台限并发 + 阶段让路 + 同站点串行。
- 修复前后（同一关键词、探针运行中）：超时源 8 → 0，有结果源 0 → 3，总耗时 9001 ms → 5925 ms。
- 仍然存在的代价：一个站点卡死时，它的后续阶段会在同一个 key 上各自耗掉预算（不允许并发进入同一 Spider）；只能靠调度把对前台的影响降到最小。
- 证据：`docs/SOURCE_P2_03_RUNTIME_SCHEDULING.md`、`docs/evidence/source_p2_03/`。
