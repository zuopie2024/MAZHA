# SOURCE-P2-08A 播放日志敏感信息泄露修复

- 任务：最小范围修复 SOURCE-P2-08 审计确认的 P0 播放日志泄露（两处），不实施诊断事件系统。
- 基线提交：`65d178d411f4e3c0ab7f83698a8312babefcbd21`（`main`，工作区 clean）
- 交付日期：2026-11-11
- 结论：两处 P0 已修复并通过 JVM 回归（28 断言）+ 真机复验（视界 HLS / Dm84 MP4）；另有 2 处实测命中的同类泄露与 10 处代码级疑似点**只列出、未修改**，等待审核。

---

## 1. 基线核对（执行前实测）

| 项 | 期望 | 实测 | 结果 |
|---|---|---|---|
| 分支 | `main` | `main` | PASS |
| HEAD | `65d178d` | `65d178d411f4e3c0ab7f83698a8312babefcbd21` | PASS |
| 工作区 | clean | `git status --porcelain` 空 | PASS |
| 祖先链 | `65d178d` / `429b780` / `7935ad3` / `d639a36` / `02a1390` | 逐个 `merge-base --is-ancestor` exit=0 | PASS |
| APK（修复前） | `17,069,663 B` / `6CA5FEDF…844BCB` | 一致 | PASS |
| 设备 | SM-W9025 / Android 15 | `SM-W9025`、`ro.build.version.release=15`、`versionName=0.1.0`、`lastUpdateTime=2026-11-11 11:09:27` | PASS |

证据：`docs/evidence/source_p2_08a/p08a_baseline.txt`

---

## 2. 已确认的问题

`android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`

| 编号 | 位置 | 原实现 | 泄露内容 |
|---|---|---|---|
| P0-1 | `player()` 入口（原 `:985`） | `Log.i(TAG, "player[" + key + "] flag=" + flag + " id=" + id + " vip=" + vipFlags)` | `id` 常为整条播放 URL，含 `hash` / `sign` / `token` / 分享码等临时凭据 |
| P0-2 | `player()` 返回前（原 `:992`） | `Log.i(TAG, "player[" + key + "] -> " + raw.length() + "B: " + raw.substring(0, Math.min(300, raw.length())))` | `playerContent` JSON 前 300 字符，内含原始 `url` |

修复前实测样本（`docs/evidence/source_p2_08/p08_native_player_log_leak.txt`，同形脱敏）：

```
I M3CatVod: player[视界] flag=FF有广 id=<URL scheme=https host=vip.ffzy-plays.com ext=m3u8 suffix=@ffm3u8@<剧名>@01> vip=[]
I M3CatVod: player[光影] flag=wsym3u8 id=<URL scheme=https host=v14.wsyzym3u8.com ext=m3u8> vip=[]
```

---

## 3. 修复方案

### 3.1 白名单式结构化输出（新增 `LogSafe`）

新增 `android/catvod/src/main/java/com/m3catvod/catvod/LogSafe.java`（354 行，纯 JDK，无 `android.*` / gson 依赖，可在 JVM 直接测试）：

| 方法 | 输出形态 |
|---|---|
| `playerRequest(key, flag, id, vipFlags)` | `player[<key>] flag=<flag> id=<describe> vip=<个数>` |
| `playerResult(key, raw)` | `player[<key>] -> <N>B parse=<n> jx=<n> url=<describe\|->`；`raw == null` → `player[<key>] -> null` |
| `describe(s)` | `quark://` / `quarkown://` → `quark(len=N)` / `quarkown(len=N)`；http(s) → `url(scheme=…,host=<eTLD+1 或 ip>[,port=…],ext=<末段扩展名\|->,qk=<查询键名排序去重，≤6>,len=N)`；其它 → `id(ext=…,len=N)` |
| `token(s)` | 去控制字符、限长 48（用于 `flag` / `key`） |
| `hostLabel()` | IPv4 / IPv6（`[..]`）/ 带端口，IPv6 先取 `]` 再解析 `:port` |
| `intField()` / `stringField()` | 轻量 JSON 取值（支持 `\/`、`\"` 转义），只用于读 `parse` / `jx` |

**明确不输出的字段**：查询参数值、路径、片段、`Referer`、`Cookie`、`Authorization`、`playerContent` 原文。

### 3.2 调用点替换（只改日志实参）

```java
// CatVodEngine.java:986
// P2-08A：id 常是整条播放 URL（含 hash/sign 等临时凭据），只输出结构描述。
Log.i(TAG, LogSafe.playerRequest(key, flag, id, vipFlags));

// CatVodEngine.java:993
// P2-08A：不再打印 playerContent 原文（内含 url），只留长度与结构。
Log.i(TAG, LogSafe.playerResult(key, raw));
```

### 3.3 数据通路未改动（与修复前逐字节一致）

`git diff` 只有 4 行新增 / 5 行删除，全部在两条 `Log.i` 及其注释；`spider(key).playerContent(flag, id, vipFlags)` 调用、`return raw;`、异常分支均未触碰：

```
-            Log.i(TAG, "player[" + key + "] flag=" + flag + " id=" + id + " vip=" + vipFlags);
+            Log.i(TAG, LogSafe.playerRequest(key, flag, id, vipFlags));
-            Log.i(TAG, "player[" + key + "] -> " + raw.length() + "B: "
-                    + raw.substring(0, Math.min(300, raw.length())));
+            Log.i(TAG, LogSafe.playerResult(key, raw));
```

证据：`docs/evidence/source_p2_08a/p08a_engine_diff.txt`

---

## 4. 测试（JVM，验证最终日志路径）

新增 `android/catvod/src/test/java/com/m3catvod/catvod/LogSafeSelfTest.java`（184 行，12 用例 / 28 断言）。**断言对象是 `LogSafe.playerRequest/playerResult` 的返回值，即写进 `Log.i` 的最终字符串**，不是内部辅助函数；同时校验 `describe()` 不修改入参、`playerResult(raw)` 返回值长度字段与 `raw` 一致。

| # | 用例方法 | 场景 | 关键断言 |
|---|---|---|---|
| 1 | `caseM3u8HashAndSign` | `…m3u8?hash=SECRET_HASH_1&sign=SECRET_SIGN_2` | 无 `SECRET_HASH_1` / `SECRET_SIGN_2` / 无 `http`；`qk=hash\|sign`；`ext=m3u8` |
| 2 | `caseSignFirstOrder` | 参数顺序反转 | 输出与顺序无关（`qk` 排序） |
| 3 | `caseTokenParam` | `?token=SECRET_TOKEN_3` | 无 `SECRET_TOKEN_3` |
| 4 | `caseQuarkLink` | `quark://…?pwd=SECRET_PWD_4` | 输出 `quark(len=N)`，无 `SECRET_PWD_4` |
| 5 | `casePanShareWithPwdAndFid` | 分享码 + `pwd=` + `fid=SECRET_FID_5` | 无 `SECRET_FID_5` / 无分享码 |
| 6 | `casePlayerContentJson` | 含 `url` / `header` / `ua` 的 playerContent | 无原始 JSON、无 `UA_SECRET_6`、`parse`/`jx` 正确 |
| 7 | `caseUppercaseParams` | `HASH=` / `Sign=` 大小写混写 | 仍只输出键名、无值 |
| 8 | `caseEscapedJson` | `\/` 转义 + 嵌套 JSON + `T%2BSECRET_8` | 无 `T%2BSECRET_8`、无 `SECRET_7` |
| 9 | `caseNullAndEmpty` | `raw == null` / 空串 / 空 id | `-> null` / `-> 0B` / 不抛异常 |
| 10 | `caseIpAndPort` | `http://127.0.0.1:9978/proxy?do=segment&url=…` + IPv6 `[::1]:9978` | `host=ip,port=9978`，IPv6 不丢 `port` |
| 11 | `casePlayerResultNull` | `playerResult(key, null)` | 输出 `player[<key>] -> null` |
| 12 | `caseOpaqueId` | 非 URL 的 HTML 相对 id | `id(ext=html,len=16)` |

执行：

```
javac -encoding UTF-8 -d out LogSafe.java LogSafeSelfTest.java
java -cp out com.m3catvod.catvod.LogSafeSelfTest
→ passed=28 failed=0
   RESULT=PASS
```

首跑 25 passed / 3 failed，均为实现或期望缺陷（`jx` 字段漏输出、IPv6 丢 `port=`、`/voddetail/132147.html` 长度期望写错），已分别修正后全绿。

证据：`docs/evidence/source_p2_08a/p08a_selftest.txt`

---

## 5. 构建与安装

| 项 | 值 |
|---|---|
| 命令 | `flutter build apk --release --split-per-abi` |
| arm64 APK | `17,071,767 B` |
| SHA256 | `882978CD48F29FC2FD044B18D7EF8F50CD93AB8091E5A33325807E86E5083166` |
| 构建时间 | 2026-11-11 12:37:46 |
| 安装 | `adb install -r` → `Success` |
| 设备 | `lastUpdateTime=2026-11-11 12:38:39`，`versionName=0.1.0` |

对比修复前 APK：`17,069,663 B` / `6CA5FEDF…844BCB` → 体积 +2,104 B（`LogSafe` 与两处调用）。

---

## 6. 真机验证

### 6.1 视界 HLS（修复后）

logcat（tag `M3CatVod`，`docs/evidence/source_p2_08a/p08a_logcat_after_fix.log`）：

```
player[视界] flag=FF有广 id=url(scheme=https,host=ffzy-plays.com,ext=-,len=80) vip=0
player[视界] -> 926B parse=0 jx=- url=url(scheme=http,host=ip,port=9978,ext=-,qk=do|headers|url,len=322)
```

Flutter 侧（tag `flutter`）：

```
PLAYER flag=FF有广 url.len=322 jx= parse=0
PLAYER phase initializing -> paused err=-
PLAYER init ok dur=0:24:09.657000 size=1920x1080 aspect=1.7777777777777777
PLAYER phase paused -> playing err=-
```

→ 起播正常（1920×1080），日志中无完整 URL、无 `hash` / `sign` / `headers` 值。
截图：`docs/evidence/source_p2_08a/ui_shijie_after_fix.png`

### 6.2 Dm84 MP4（修复后）

```
player[Dm84] flag=线路1 id=id(ext=html,len=16) vip=0
player[Dm84] -> 473B parse=1 jx=0 url=url(scheme=https,host=hhplayer.com,ext=-,qk=url,len=127)
```

```
PLAYER flag=线路1 url.len=142 jx=0 parse=0
PLAYER watch hit site=Dm84 flag=线路1 -> hitFlag=线路1 sameUrl=true pos=1426219 dur=1429828
PLAYER init ok dur=0:23:49.828000 size=1920x1080 aspect=1.7777777777777777
```

→ MP4 直链（`hhplayer.com`，`url=` 为解析后的真实直链参数）正常起播 1920×1080，日志只留 host / 查询键名 / 长度。
证据：`p08a_logcat_dm84_after_fix.log`、`ui_dm84_after_fix.png`

> 说明：从「观看记录」直接续播会走 `PLAYER watch hit … sameUrl=true` 的缓存 URL 路径，不调用 `CatVodEngine.player()`，因此该次不产生 `player[...]` 行。上表 Dm84 数据取自一次**新鲜**调用（搜索结果 → 来源面板「巴士」→ 详情 → 立即观看），`parse=1` 表示站源返回了需二次解析的播放页。

### 6.3 修复前后对照

`docs/evidence/source_p2_08a/p08a_before_after.txt`：同一 tag、同一站点，修复前输出整条 URL 与其参数，修复后只有结构描述。

---

## 7. 日志脱敏扫描

采集：`adb shell logcat -d`（全 buffer，5,337 行）+ 设备文件日志。报告：`docs/evidence/source_p2_08a/p08a_scan_report.txt`

| 指标 | 结果 |
|---|---|
| tag `M3CatVod` 行数 | 93（其中 `M3CatVod/Sniff` 2 行、引擎 91 行） |
| 引擎 tag 中 `hash=` / `sign=` / `token=` / `pwd=` / `pass=` / `fid=` / `share` | 全部 **0** |
| 引擎 tag 中 `key=` | 3，均为调度器行（`SPIDER queue/start/done key=Dm84`），非凭据 |
| 引擎 tag 中 `http` | 1，即 `url(scheme=https,…)` 结构描述本身 |
| 设备文件日志 `…/files/source_03_b.log` | 363,717 B；`grep -c 'player\['` = 0 → 引擎 player 日志只走 logcat，不落该文件 |
| `player[...]` 行是否含原始 URL | 否（见 §6 引用的两行） |

**注意**：同一 tag 前缀下 `M3CatVod/Sniff` 仍输出原始 URL（见 §8 A1/A2），扫描规则必须同时覆盖两个 tag。

---

## 8. 其它同类输出点（**本轮只列出，未修改**）

完整清单与证据：`docs/evidence/source_p2_08a/p08a_other_leaks.txt`

### 8.1 本轮真机实测命中（新的 P0）

| 编号 | 位置 | 输出 | 实测（同形脱敏） |
|---|---|---|---|
| A1 | `android/app/src/main/kotlin/com/m3catvod/Sniffer.kt:84` | `Log.i(TAG, "sniff hit: " + url)` | `sniff hit: https://groupvideo.photo.qq.com/<path>.mp4?dis_k=<32hex>&dis_t=<10digits>` |
| A2 | `android/app/src/main/kotlin/com/m3catvod/Sniffer.kt:145` | `Log.i(TAG, "sniff start: " + pageUrl)` | `sniff start: https://hhjx.hhplayer.com/?url=<100+ hex 载荷>` |

A1 泄露的是**可直连的媒体地址 + 临时签名**，危害等级与已修复项同级。

### 8.2 代码审阅发现（本轮未触发）

`CatVodEngine.java`：`:785`（home 原始 JSON 260 字符）、`:807`（category 240）、`:821`（detail 400）、`:867`/`:881`/`:884`/`:886`（网盘 URL 与分享链接）、`:1003`（异常 message 可能含 URL）、`:1008`（栈帧）、`:1104`（远端 jar 地址）。

按任务要求，这些位置本轮**未做任何修改**，等待审核决定是否由后续任务统一收敛到 `LogSafe`。

---

## 9. 影响面与回滚

- 影响：仅 `CatVodEngine.player()` 的两条日志文本；不改变 URL、JSON、返回值、异常语义、站源调用、代理、播放行为。
- 未触碰：`ProxyServer` / `UpstreamTransport` / `MediaStreamProxy` / HLS / Range / 重定向 / `HeaderPolicy` / URI 契约 / `SpiderTaskScheduler` / 健康度 / 配置指纹 / 搜索白名单 / Quark / TMDB / 播放器 UI。
- 未实施：SOURCE-P2-08 的 13 个诊断事件、诊断页面、设置页开关。
- 回滚：`git revert <code_commit>` 后重建 APK（恢复到 `6CA5FEDF…844BCB`）；无数据迁移、无运行时状态残留。

---

## 10. 提交与工作区

| 提交 | 内容 |
|---|---|
| 代码提交 | `CatVodEngine.java`（+4/−5）、`LogSafe.java`（新增 354 行）、`LogSafeSelfTest.java`（新增 184 行） |
| 文档提交 | 本文件 + `docs/evidence/source_p2_08a/`（10 项证据） |

证据清单（`docs/evidence/source_p2_08a/`，12 项）：
`p08a_baseline.txt`、`p08a_selftest.txt`、`p08a_engine_call_sites.txt`、`p08a_engine_diff.txt`、`p08a_before_after.txt`、`p08a_logcat_after_fix.log`、`p08a_logcat_dm84_after_fix.log`、`p08a_logcat_full_scan.log`、`p08a_scan_report.txt`、`p08a_other_leaks.txt`、`ui_shijie_after_fix.png`、`ui_dm84_after_fix.png`

核对：`git status --porcelain` 空；`git diff --stat 65d178d..HEAD -- lib android/kernel android/app/src/main/kotlin/com/m3catvod/ui pubspec.yaml spider` 为空（`android/app/.../Sniffer.kt` 亦未改动，需单独确认其未被触碰）。
