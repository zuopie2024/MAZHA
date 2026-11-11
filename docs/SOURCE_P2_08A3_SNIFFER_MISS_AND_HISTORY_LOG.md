# SOURCE-P2-08A3 / Sniffer miss 与播放历史日志隐私收尾

> 范围：`Sniffer` miss 路径日志（N1）+ `sourceLog` 中 `history.write` 完整播放 URL 落盘（N2）。
> 不涉及播放历史业务模型、续播、播放器 URL、代理、HLS/Range/Media3、站源、调度、健康度、白名单、Quark/TMDB/UI；不实施 P2-08B；不处理 fMP4/AES。

---

## 1. 基线

| 项 | 实测值 |
| --- | --- |
| 分支 | `main` |
| HEAD（启动本轮前） | `cd1e3b570b836547bee623b9b9a4cd617b7a1506`（= 文档提交 `cd1e3b5`），工作区 clean |
| 前置代码提交 | `4f712d7`（P2-08A2 Sniffer start/hit 脱敏） |
| 祖先校验 | `cd1e3b5` / `4f712d7` / `9dcea34` / `65d178d` 全部 `exit=0` |
| 修复前 APK | `17,072,259 B` / `961BEEEDBA2D2854308FB0F4F4004AB6329BB228644052506AAE64AC89B55811` |
| 设备 | Samsung SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 13:15:08` |

基线证据：`docs/evidence/source_p2_08a3/a3_baseline.txt`（含修复后 APK 与装机时间）。

---

## 2. 两个问题与定位

### N1 — Sniffer miss 仍打印完整页面 URL

`android/app/src/main/kotlin/com/m3catvod/Sniffer.kt`

```kotlin
// 修复前（:82 附近）
Log.w(TAG, "sniff miss: $pageUrl")
```

`pageUrl` 与 `sniff start` 是同一个页面地址，实测形如 `https://<host>/?url=<112 位 hex>`，查询串里是加密载荷。P2-08A2 只改了 `sniff start` / `sniff hit`，miss 分支漏了。

### N2 — `sourceLog` 的 `history.write` 落盘完整播放 URL

`lib/providers/history_providers.dart:199-203`（`WatchHistoryNotifier.upsert`）：

```dart
sourceLog(
  'SOURCE_03_B history.write site=${record.siteKey} vod=${record.vodId} '
  'flag=${record.flag} ep.len=${record.episodeUrl.length} '
  'pos=${record.positionMs} dur=${record.durationMs}',
);
```

`record.vodId` 在视界等站源上就是整条播放地址（`https://vip.ffzy-plays.com/…/index.m3u8@ffm3u8@<剧名>@01`），因此每 5 秒一次的进度保存都把原始播放 URL 写进了设备文件日志。修复前样本（`source_03_b.log.pre-a3`，5256 行）中 `history.*` 共 1109 行，其中 **17 行**含完整 URL。

同一函数中 `history.preserve` 分支（`:193-196`）也打 `vod=${record.vodId}`，一并处理。

---

## 3. N2 完整数据流审计（只读）

### 3.1 调用链

```
lib/ui/player/player_view.dart:381-396
  → WatchRecord(vodId: saveVodId, episodeUrl: …, positionMs: …, durationMs: …, flag: …)
  → ref.read(watchHistoryProvider.notifier).upsert(record)
lib/providers/history_providers.dart:188-205
  → upsert()：先判 (durationMs<=0 && positionMs<=0) → history.preserve 并 return
  → sourceLog('SOURCE_03_B history.write …')     ← N2 输出点
  → _persist(list)
```

`sourceLog`：`lib/diag/diag_log.dart:31-56`。

### 3.2 记录字段（`WatchRecord`，`history_providers.dart:9-40`）

`siteKey / vodId / vodName / vodPic / flag / episodeName / episodeUrl / positionMs / durationMs / updatedAt / routeTrack / routeFingerprint`。
业务身份是 `String get key`（`:50-58`，由 `panCanonicalId(episodeUrl)` 派生），**不依赖 `vodId`**。

### 3.3 URL 来源

`vodId` 来自播放页的 `saveVodId`（`player_view.dart:381-396`），其值等于站源返回的播放 id；视界/巴士等内容站直接把播放地址当作 id（含 `@ffm3u8@剧名@集数` 后缀），Dm84 是 `4342.html` 这类相对 id，玩偶是 `quarkown://…`。

### 3.4 持久化路径与写入方式（业务）

- `_persist()`（`:183-186`）→ `jsonEncode(List<WatchRecord>)` → `SharedPreferences` key `watch_history`（`:110`），最多保留 100 条（`_max = 100`，`:112`；超限 `removeRange` `:239-242`）。
- `load()`（`:118-135`）从同一 key 读取；`remove()`（`:245-246`）与 `clear()`（`:249`）同样只作用于 prefs。

### 3.5 日志文件路径、保留与清理

- 路径：`/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log`（`diag_log.dart`）。
- 写入：串行 `Future` 队列 + `writeAsStringSync` 单行追加（`:31-56`），保证行不交错。
- 轮转：`_kMaxBytes = 2 * 1024 * 1024` 超限后转存为 `.1`，只保留一代（总量 ≤ 4 MB），无额外清理定时器。
- 读取/展示/导出/分享入口：全仓无（无 `exportHistory`/share 调用）。日志文件纯本地、不上传。

### 3.6 判定：A / B / C

**判定为 C（同一函数里既有业务写入也有调试日志），但两者物理分离，可在不动业务模型的前提下只改日志文本。**

| 维度 | 结论 |
| --- | --- |
| 业务数据存放 | `SharedPreferences.watch_history`（与日志文件无关） |
| 日志文件存放 | `source_03_b.log`（不被任何业务代码读取） |
| `vodId` 是否参与历史身份 | 否（身份用 `panCanonicalId(episodeUrl)`） |
| 删除/改写日志中的 `vod` 字段是否影响续播 | 否，实测见 §6.4 |
| 是否共用同一写入模型 | 否：`jsonEncode` 与 `sourceLog` 是两条独立写路径 |

因此本轮按「纯日志输出」处理，**只改日志字符串，不改 `WatchRecord`、不改 `_persist`、不改 prefs key**。

### 3.7 其余 `sourceLog` 调用点（只读核对，未改）

`catvod_repository.dart:130/189/278/730/801/806/820/888/917/925`、`player_view.dart:223/232/248/256/261/352`、`player_stage.dart:306/333/343/362/1258/1314/1351/1357/1360/1364`、`player_facade.dart:142/151/157`、`player_track_panel.dart:50/79` 均只输出 `.len` / host / 计数，无原文。只有 `history.write` / `history.preserve` 两处打原文，已在本轮修复。

---

## 4. 修复实现

### 4.1 N1

`android/catvod/src/main/java/com/m3catvod/catvod/SniffLog.java` 新增（start/hit 契约不变）：

```java
public static String miss(String pageUrl) {
    return "sniff miss: " + describe(pageUrl);
}
```

`Sniffer.kt`：

```kotlin
// P2-08A3：miss 与 start 用同一个 pageUrl，查询串里可能是加密载荷。
Log.w(TAG, SniffLog.miss(pageUrl))
```

嗅探超时、匹配规则、回调、WebView 生命周期、返回值零改动。

### 4.2 N2

新增 `lib/diag/log_safe.dart`（与 `SniffLog` 同契约的 Dart 侧实现，只做日志描述，不参与业务）：

- `String logDescribeUrl(String? raw)` → `url(scheme=…,host=…[,port=…],ext=…,len=N)`；异常/空 → `url(bad,len=N)`；host > 80 字符 → `host=long`；**不输出 path、不输出查询串（连键名也不输出）**、不输出 fragment；剥离 `user:pass@`。
- `String logDescribeRef(String? raw)` → http(s) 走 `logDescribeUrl`，其它（如 `quarkown://`、站源 id）→ `id(len=N)`。

`history_providers.dart` 两处日志改为 `vod=${logDescribeRef(record.vodId)}`，并加 `import 'package:m3_catvod/diag/log_safe.dart';`。

改后输出示例（真机）：

```
SOURCE_03_B history.write site=视界 vod=url(scheme=https,host=vip.ffzy-plays.com,ext=-,len=80) flag=FF有广 ep.len=80 pos=110947 dur=1449657
SOURCE_03_B history.write site=视界 vod=id(len=5) flag=FF有广 ep.len=80 pos=158484 dur=1449657
```

### 4.3 变更清单（相对 `cd1e3b5`）

```
 android/app/src/main/kotlin/com/m3catvod/Sniffer.kt         |  3 ++-
 .../catvod/src/main/java/com/m3catvod/catvod/SniffLog.java  |  5 +++++
 .../src/test/java/com/m3catvod/catvod/SniffLogSelfTest.java | 13 +++++++
 lib/providers/history_providers.dart                        |  7 +++++--
 lib/diag/log_safe.dart                                      | 新增
 test/log_safe_test.dart                                     | 新增
 4 files changed（不含新增文件）, 25 insertions(+), 3 deletions(-)
```

完整 diff：`docs/evidence/source_p2_08a3/a3_diff.txt`。

---

## 5. 测试

| 套件 | 结果 |
| --- | --- |
| `SniffLogSelfTest`（新增 `caseMiss`：带载荷 miss、null、空串） | **60 passed / 0 failed**，`RESULT=PASS` |
| `LogSafeSelfTest`（回归，未改动） | **28 passed / 0 failed** |
| `test/log_safe_test.dart`（新增 9 例，断言最终日志文本） | **9 passed / All tests passed** |
| `flutter analyze lib/diag/log_safe.dart lib/providers/history_providers.dart test/log_safe_test.dart` | **No issues found!** |
| `flutter test`（全量） | **250 passed / 1 failed** |

唯一失败为既有 `test/app_smoke_test.dart: app shell renders with kernel-backed data`（`WebViewPlatform.instance` 未注入，P2-08A2 之前同样失败，与本轮无关）。

`test/log_safe_test.dart` 覆盖的最终文本断言（不是只测辅助函数）：

1. 带 `dis_k` / `dis_t` 的媒体直链 → 无 hex、无 `dis_k`、无 path；
2. 嵌套 `?url=<112 hex>` 播放页 → 无载荷、无 `?url`；
3. 大小写混写 + 端口 → scheme 归一、`port=` 保留、无参数字面量；
4. IPv6 / IPv4 / 无端口三种形态；
5. URL 编码（`%2F`）与超长 host → `host=long`；
6. 无效值 / 空值 / `data:` / `https://` / 未闭合 IPv6 → `url(bad,len=N)`；
7. `logDescribeRef` 的 URL 分支与 id 分支（含 `quarkown://…?pwd=SECRET`）；
8. `history.write` 整行不含原文（`/20261003/`、`index.m3u8`、剧名都不出现）。

---

## 6. 真机验收（SM-W9025 / Android 15）

装机：`adb install -r` **Success**，`lastUpdateTime=2026-11-11 13:48:04`。
APK：**`17,074,767 B` / `30ED63E1059AFFE003E9EAB0D1C5C16B1259044ACAF21089A333D9219082806E`**。

### 6.1 Sniffer start / hit（真实触发，巴士 fresh 播放）

```
I M3CatVod: player[Dm84] flag=线路1 id=id(ext=html,len=16) vip=0
I M3CatVod: player[Dm84] -> 473B parse=1 jx=0 url=url(scheme=https,host=hhplayer.com,ext=-,qk=url,len=127)
I M3CatVod/Sniff: sniff start: url(scheme=https,host=hhjx.hhplayer.com,ext=-,len=127)
I M3CatVod/Sniff: sniff hit: url(scheme=https,host=groupvideo.photo.qq.com,ext=mp4,len=142)
I flutter : PLAYER flag=线路1 url.len=142 jx=0 parse=0
I flutter : PLAYER watch hit site=Dm84 flag=线路1 -> hitFlag=线路1 sameUrl=true pos=1400752 dur=1429828
I flutter : PLAYER init ok dur=0:23:49.828000 size=1920x1080
```

两条 sniff 日志均无 path、无查询串、无 `dis_k`/`dis_t`；播放正常初始化。

### 6.2 Sniffer miss —— **PARTIAL**

本轮尝试两条线路（巴士、茉莉）均命中成功，未能在白名单内稳定复现真实 miss（可稳定播放的解析型线路只有巴士；其余为直链 HLS/网盘，不进嗅探）。按任务要求标记 **PARTIAL**，miss 分支由 `SniffLogSelfTest.caseMiss` 在最终字符串层面覆盖。

### 6.3 history.write（修复后）

新 `source_03_b.log`（104 行）：`history.*` 共 **25 行**，**含 `http/https` 0 行、含 `?` 0 行**，形如 §4.2 示例。

### 6.4 业务未变（观看记录 / 续播）

- 记录列表（`ui_history_after_fix.png`）：黑色五叶草 第二季 `线路1·6 100%`、`FF有广 13%`、`FF有广 9%`、寻凶、牧神记、走马上任 等 11+ 条，条数与百分比正常。
- 视界续播：`PLAYER watch hit site=视界 flag=FF有广 -> hitFlag=FF有广 sameUrl=true pos=104582 dur=1449657`（回到 01:44）→ `PLAYER init ok dur=0:24:09.657`。
- 巴士续播：`watch hit site=Dm84 flag=线路1 sameUrl=true pos=1400752 dur=1429828`（回到 23:20）→ `PLAYER init ok`。
- 持久化仍走 `SharedPreferences` key `watch_history`，本轮未改。

---

## 7. 日志敏感值扫描

见 `docs/evidence/source_p2_08a3/a3_scan_report.txt`。

| 对象 | 结论 |
| --- | --- |
| 文件日志（修复前样本） | 5256 行，`history.*` 1109 行，其中 **17 行**含完整播放 URL |
| 文件日志（修复后） | 104 行，`history.*` 25 行，`http/https` **0**、`?` **0**、`dis_k` **0**、32+ hex **0** |
| logcat（巴士 fresh） | `M3CatVod/Sniff` 2 行，`http(s)://` **0**、`?` **0**、path **0** |
| logcat（全量 8821 行） | `M3CatVod` 标签 172 行，含 `http(s)://` **0**；`sniff miss: <原始 URL>` **0** |

---

## 8. B 组风险记录（沿用，未扩大）

本轮**未改**任何 B 组日志，沿用 P2-08A2 的分级（`docs/evidence/source_p2_08a2/p08a2_b_group_review.txt`）：

| 编号 | 位置 | 级别 | 依据 |
| --- | --- | --- | --- |
| B1 | `CatVodEngine.java:785` | 低 | 实测仅分类名 |
| B2 | `CatVodEngine.java:807` | 中 | 实测含站源 JSON、`vod_id` 路径、图片 CDN URL 带参 |
| B3 | `CatVodEngine.java:821` | 中高 | 静态推断含 `vod_play_url` |
| B4–B7 | `:867` / `:881` / `:884` / `:886` | 高 | **静态风险判断**：网盘分享 URL / pwd / fid，未在真机逐条确认 |
| B8 | `:1003` | 中 | 静态 |
| B9 | `:1008` | 低 | 栈帧 |
| B10 | `:1104` | 低-中 | 实测远端地址 + md5 |

B4–B7 属于静态判断，**不得**表述为「真机已确认泄露」。

---

## 9. 提交与工作区

- 代码提交：`P2-08A3 Sniffer miss 与播放历史日志脱敏`（`Sniffer.kt`、`SniffLog.java`、`SniffLogSelfTest.java`、`history_providers.dart`、`lib/diag/log_safe.dart`、`test/log_safe_test.dart`）
- 文档提交：本报告 + `docs/evidence/source_p2_08a3/`（12 个文件）

保护范围核对：`lib/ui/**`、`android/kernel/**`、`android/app/**`（仅 `Sniffer.kt` 一行日志）、`android/catvod/.../proxy/**`、`CatVodEngine.java`、`pubspec.yaml`、`spider/**` 均无改动；`LogSafe.java` / `LogSafeSelfTest.java` 无改动。

---

## 10. 停止与后续

- 本轮完成 N1 修复 + N2 审计与最小修复，**未**触业务历史模型；不需要「拆分日志表示与业务表示」的额外设计。
- 建议后续单独立项（本轮不做）：B4–B7 网盘字段脱敏、B2/B3 站源 JSON 收敛、真实 miss 的可复现手段（构造不可解析页面）。
- 不进入 SOURCE-P2-08B，不处理 fMP4/AES。
