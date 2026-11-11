# SOURCE-P2-08A2 Sniffer 播放地址日志泄露修复

- 任务：只修复 `Sniffer.kt` 已实测确认的两处（A1 `sniff hit`、A2 `sniff start`）敏感信息输出，不改嗅探逻辑、不实施诊断事件系统。
- 基线提交：`9dcea34`（`main`，工作区 clean）；本轮代码提交父提交 `32c8bcd`（P2-08A 代码）
- 交付日期：2026-11-11
- 结论：A1/A2 已白名单化并通过 53 断言 + 真机实测（真实 sniff start/hit 各一次，媒体正常交给播放器并起播）；另有 1 处同级泄露（`Sniffer.kt:82 sniff miss`）与 P2-08A 列出的 B 组 10 处**仅做只读分级、未修改**。

---

## 1. 基线核对（执行前实测）

| 项 | 期望 | 实测 | 结果 |
|---|---|---|---|
| 分支 | `main` | `main` | PASS |
| HEAD | `9dcea34` | `9dcea346ea140569e8530706a709821fb279244d` | PASS |
| 代码提交 | `32c8bcd` | 祖先，exit=0 | PASS |
| 前置设计提交 | `65d178d` | 祖先，exit=0 | PASS |
| 工作区 | clean | `git status --porcelain` 空 | PASS |
| APK | `17,071,767 B` / `882978CD…5083166` | 一致 | PASS |
| 设备 | SM-W9025 / Android 15 | `SM-W9025`、`15`、`versionName=0.1.0`、`lastUpdateTime=2026-11-11 12:38:39` | PASS |

证据：`docs/evidence/source_p2_08a2/p08a2_baseline.txt`

---

## 2. 问题（已实测确认）

文件：`android/app/src/main/kotlin/com/m3catvod/Sniffer.kt`

| 编号 | 位置 | 原实现 | 泄露内容（实测样本，同形脱敏） |
|---|---|---|---|
| A1 | 原 `:84` | `Log.i(TAG, "sniff hit: $url")` | `sniff hit: https://groupvideo.photo.qq.com/<path>.mp4?dis_k=<32hex>&dis_t=<10digits>` —— 可直连媒体地址 + 临时签名 |
| A2 | 原 `:145` | `Log.i(TAG, "sniff start: $pageUrl")` | `sniff start: https://hhjx.hhplayer.com/?url=<100+ hex 载荷>` —— 播放页 URL + 加密载荷 |

---

## 3. 修复方案

### 3.1 新增 `SniffLog`（白名单结构化输出）

`android/catvod/src/main/java/com/m3catvod/catvod/SniffLog.java`（196 行，纯 JDK，无 `android.*`/gson 依赖；与 `LogSafe` 同包，app 模块通过 `java.srcDir("../catvod/src/main/java")` 一并编译）：

| 方法 | 输出 |
|---|---|
| `SniffLog.start(pageUrl)` | `sniff start: url(scheme=https,host=hhjx.hhplayer.com,ext=-,len=127)` |
| `SniffLog.hit(mediaUrl)` | `sniff hit: url(scheme=https,host=groupvideo.photo.qq.com,ext=mp4,len=142)` |
| `describe(url)` | `url(scheme=<http|https>,host=<host>[,port=<p>],ext=<末段扩展名|->,len=<n>)`；无法安全解析 → `url(bad,len=<n>)` |

输出规则：

- 只保留 scheme、host（小写）、端口、**末段扩展名**（1–6 位字母数字，否则 `-`）、总长度。
- 不输出 path、查询串（**连键名都不输出**）、fragment、Cookie/Authorization。
- 从 authority 中剥离 `user:pass@`，避免把凭据当 host 输出。
- host 超过 80 字符 → `host=long`（防止把载荷塞进 host 段）。
- 非 `http(s)`（含 `data:`、`ftp:`）、缺少 authority、IPv6 缺少 `]` → `url(bad,len=N)`。
- scheme + host + ext + len 无法拼回原始 URL。

**未复用 `LogSafe`**：其 `describe()` 会输出 `qk=`（查询键名），且改动它会扩大既有验收通过的职责范围；本轮以新类隔离，`LogSafe` 一行未动。

### 3.2 调用点替换（只改日志实参）

```kotlin
// Sniffer.kt finish()
} else {
    // P2-08A2：媒体直链带 dis_k/dis_t 等临时签名，只输出结构描述。
    Log.i(TAG, SniffLog.hit(url))
}

// Sniffer.kt 启动 WebView 后
view.loadUrl(pageUrl)
// P2-08A2：播放页 URL 的查询串里可能是加密载荷，只输出结构描述。
Log.i(TAG, SniffLog.start(pageUrl))
```

新增 `import com.m3catvod.catvod.SniffLog`。

### 3.3 嗅探逻辑零改动

`git diff` 仅 2 处 `Log.i` 实参 + 1 行 import：

- `isMedia()`、`HOOK_JS`、`shouldInterceptRequest`、`onPageStarted/onPageFinished`、`finish()` 的回调与 `onResult(url)`、超时 `postDelayed`、异常处理、线程与生命周期**均未触碰**。
- 返回给 Dart 的 `url` 原值不变（真机 `PLAYER flag=线路1 url.len=142` 与 `sniff hit …len=142` 一致）。

证据：`docs/evidence/source_p2_08a2/p08a2_sniffer_diff.txt`

---

## 4. 测试（JVM，断言最终日志字符串）

新增 `android/catvod/src/test/java/com/m3catvod/catvod/SniffLogSelfTest.java`（171 行，10 组用例 / **53 断言**）。断言对象是 `SniffLog.start/hit` 的返回值（即写进 `Log.i` 的最终字符串）。

| # | 用例 | 输入要点 | 断言 |
|---|---|---|---|
| 1 | `caseMediaSigned` | `…/…f0.mp4?dis_k=<32hex>&dis_t=<10digits>` | 输出含 `ext=mp4,len=<n>`；**不含** hex、`dis_k`、`dis_t`、`dis_t` 值、路径片段 |
| 2 | `caseNestedPage` | `https://hhjx.hhplayer.com/?url=<112 hex>` | `ext=-`；不含载荷、`url=`、`…?url` |
| 3 | `caseLongHexPayload` | `https://cdn.example.com/<128 hex>.ts` | `ext=ts`；不含 hex |
| 4 | `caseMixedCaseParams` | `HTTPS://CDN.Example.COM/Movie.M3U8?Sign=…&TOKEN=…` | scheme/host 归一化；不含参数值 |
| 5 | `caseUrlEncoded` | `p%2Fsecret%252F.mp4?u=%252Fa%252Fb` | `ext=mp4`；不含 `%2F`、`%252F`、`secret` |
| 6 | `caseHostAndPort` | IPv4 `127.0.0.1:9978`、IPv6 `[::1]:8080`、`[2001:db8::1]` 无端口 | `port=9978`/`8080`，无端口时不输出；不含 `do=segment`、`/proxy` |
| 7 | `casePlainMedia` | `https://cdn.example.com/live/stream.m3u8` | `ext=m3u8`；不含 `/live/stream` |
| 8 | `caseInvalidAndEmpty` | `null`、`""`、`"   "`、`not a url`、`data:`、`ftp:`、`https://`、缺 `]` 的 IPv6 | 全部 `url(bad,len=N)`，长度与实际一致 |
| 9 | `caseOpaqueExtension` | 无点段、超长扩展名、`a.mp4;token=SECRET` | `ext=-`；不含 `SECRET_SEG` |
| 10 | `caseLongHost` | 100 字符 host | `host=long`，不含 host 原文 |

结果：

```
SniffLogSelfTest  passed=53 failed=0  RESULT=PASS
LogSafeSelfTest   passed=28 failed=0  RESULT=PASS   （P2-08A 回归，未受影响）
```

首跑 50/3，三处失败均为**期望值写错**（`not a url` 实际 9 字符、`data:` 26、`ftp:` 27），修正后全绿；实现本身未改。

证据：`docs/evidence/source_p2_08a2/p08a2_selftest.txt`

---

## 5. 构建与安装

| 项 | 值 |
|---|---|
| 命令 | `flutter build apk --release --split-per-abi` |
| arm64 APK | `17,072,259 B` |
| SHA256 | `961BEEEDBA2D2854308FB0F4F4004AB6329BB228644052506AAE64AC89B55811` |
| 构建 | Gradle 180.9 s（进程 exit 1 仅因 KGP 迁移告警，三个 APK 均产出） |
| 安装 | `adb install -r` → `Success`，`lastUpdateTime=2026-11-11 13:15:08` |

对比 P2-08A：`17,071,767 B` / `882978CD…` → 体积 +492 B。

---

## 6. 真机验收（真实 sniff start + 真实 sniff hit）

路径：搜索 `黑色五叶草 第二季` → 来源面板「巴士｜动漫」（`parse=1` 的解析型线路）→ 详情 → 立即观看（第 1 话，非缓存 URL）。

```
M3CatVod: player[Dm84] flag=线路1 id=id(ext=html,len=16) vip=0
M3CatVod: player[Dm84] -> 473B parse=1 jx=0 url=url(scheme=https,host=hhplayer.com,ext=-,qk=url,len=127)
M3CatVod/Sniff: sniff start: url(scheme=https,host=hhjx.hhplayer.com,ext=-,len=127)
M3CatVod/Sniff: sniff hit: url(scheme=https,host=groupvideo.photo.qq.com,ext=mp4,len=142)
flutter : PLAYER flag=线路1 url.len=142 jx=0 parse=0
flutter : PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4
flutter : PLAYER init ok dur=0:23:49.828000 size=1920x1080 aspect=1.7777777777777777
```

逐项对照任务要求：

| 验收项 | 结果 |
|---|---|
| 真实 Sniffer start | PASS（1 次，见上） |
| 真实 Sniffer hit | PASS（1 次，见上） |
| 媒体地址仍能正常嗅探 | PASS（start → hit 间隔 340 ms，命中 `…mp4`） |
| 结果仍交给播放器 | PASS（`url.len=142` 与 hit 行 `len=142` 一致，`PLAY probe … 206 video/mp4`） |
| 播放仍正常 | PASS（`PLAYER init ok dur=0:23:49.828 size=1920x1080`） |
| 日志无明文残留 | PASS（见 §7） |

截图：`docs/evidence/source_p2_08a2/ui_dm84_after_sniff_fix.png`

---

## 7. 日志扫描

全 buffer 6,364 行 + 设备文件日志 4,374 行。报告：`p08a2_scan_report.txt`

| 指标（仅 `M3CatVod/Sniff`） | 结果 |
|---|---|
| 行数 | 2 |
| `dis_k` / `dis_t` | 0 / 0 |
| `groupvideo.photo.qq.com/`（带路径） | 0 |
| `hhjx.hhplayer.com/?url` | 0 |
| 100+ hex 载荷前缀（`53F98150`） | 0 |
| `http://` / `https://` | 0 / 0 |

设备文件日志 `/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log`（444,857 B / 4,374 行）：

- 含 `sniff` 的 28 行全部形如 `SOURCE_03_B media.sniff ok page.host=hhjx.hhplayer.com media.host=groupvideo.photo.qq.com` —— **只有 host**，无 path、无查询串、无签名；
- `dis_k` / `dis_t` 计数 = 0。

另需说明：同一文件里还有 17 行 `history.write`，记录了**完整播放 URL**（`site=视界 vod=https://vip.ffzy-plays.com/<path>@ffm3u8@…`）。这是 Dart 侧 `sourceLog` 的记录写入，不是 `Sniffer.kt`，不在本轮授权范围（见 §8 N2）；本仓库中该证据文件已对 URL 与 32+ 位 hex 做同形脱敏。

---

## 8. B 组日志只读分级（**未修改**）

完整表见 `docs/evidence/source_p2_08a2/p08a2_b_group_review.txt`，摘要：

| ID | 位置 | 证据类型 | 实测含 | 风险 | 建议 |
|---|---|---|---|---|---|
| B1 | `CatVodEngine.java:785` home raw 前 260 | 实测（`probe_p2_07.log` 11:33:40） | 分类 id/名称，无 URL | 低 | 可延后 |
| B2 | `:807` category raw 前 240 | 实测（同日志 11:33:40） | 站源 JSON、`vod_id` 路径、图片 CDN URL（**含参数**） | 中 | 建议修复 |
| B3 | `:821` detail raw 前 400 | 静态 | 预期含 `vod_pic`/`vod_play_url`（可能是 m3u8 直链） | 中高（推断） | 建议修复 |
| B4 | `:867` PAN fetch `<url>` | 静态 | 网盘分享页 URL（可能含 pwd/fid） | 高（推断） | 建议修复 |
| B5 | `:881` PAN share found | 静态 | 分享链接原文 | 高（推断） | 建议修复 |
| B6 | `:884` PAN share none `<url>` | 静态 | 网盘 URL | 高（推断） | 建议修复 |
| B7 | `:886` PAN fetch failed `<url> :: <err>` | 静态 | 网盘 URL + 异常 | 高（推断） | 建议修复 |
| B8 | `:1003` player failed + message | 静态（本机 0 命中） | 异常 message（可能回显带参 URL） | 中（推断） | 建议修复 |
| B9 | `:1008` 栈帧 | 静态 | 类/方法/行号，通常无 URL | 低 | 可保留 |
| B10 | `:1104` spider jar url + md5 | 实测（11:33:39） | 远端地址（该配置为图片 CDN）、md5 | 低-中 | 建议修复 |

### 本轮新发现（超出授权范围，未修）

| ID | 位置 | 说明 | 风险 |
|---|---|---|---|
| N1 | `android/app/src/main/kotlin/com/m3catvod/Sniffer.kt:82` `Log.w(TAG, "sniff miss: $pageUrl")` | 与 A2 同一个 `pageUrl` 变量，只在嗅探超时/失败时触发；本轮真机走的是 hit 路径，未实际打出。任务限定「A1/A2 为唯一允许修改的两处」，故**未改**。 | 高（与 A2 同级） |

建议下一轮以同一 `SniffLog` 方式修复 N1（`Log.w(TAG, "sniff miss: " + SniffLog.describe(pageUrl))` 之类），并合并 B 组收敛。

| ID | 位置 | 证据 | 实测含 | 风险 | 说明 |
|---|---|---|---|---|---|
| N2 | Dart `sourceLog` → `history.write`（设备文件日志，非 Sniffer.kt） | 实测：`source_03_b.log` 12:43 起 17 行 | 完整播放 URL（host/path/剧名/集号） | 中 | 只落应用私有目录、不进 logcat；换到带签名的源即等同 P0。本轮未改。 |

---

## 9. 影响面与回滚

- 影响：仅两条嗅探日志文本；嗅探结果、回调、超时、WebView 生命周期、页面加载均不变。
- 未触碰：`CatVodEngine`（含 P2-08A 已修复的两处）、Proxy/HLS/Range/Media3/`UpstreamTransport`、站源配置、搜索白名单、调度器、健康度、配置指纹、Quark/TMDB/播放器 UI。
- 未实施：P2-08 诊断事件、诊断页面、设置开关。
- 回滚：`git revert <code_commit>` 重建 APK（回到 `882978CD…`）；无数据迁移。

---

## 10. 提交与工作区

| 提交 | 内容 |
|---|---|
| 代码提交 | `SniffLog.java`（新增 196 行）、`SniffLogSelfTest.java`（新增 171 行）、`Sniffer.kt`（+2/−2，含 import） |
| 文档提交 | 本文件 + `docs/evidence/source_p2_08a2/`（9 项证据） |

证据清单：`p08a2_baseline.txt`、`p08a2_selftest.txt`、`p08a2_sniffer_diff.txt`、`p08a2_before_after.txt`、`p08a2_logcat_sniff_after_fix.log`、`p08a2_logcat_full.log`（已脱敏）、`p08a2_device_file_log.log`、`p08a2_scan_report.txt`、`p08a2_b_group_review.txt`、`ui_dm84_after_sniff_fix.png`。

核对：`git status --porcelain` 空；`git diff --stat 9dcea34..HEAD -- lib android/kernel android/app/src/main/kotlin/com/m3catvod/*.kt` 仅 `Sniffer.kt` 两处日志改动（见 diff 证据）；`android/catvod/.../CatVodEngine.java` 无改动。
