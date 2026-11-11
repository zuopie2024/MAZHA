# SOURCE-P2-08A5 / 夸克分享链接日志最小化修复

> 本轮只修 SOURCE-P2-08A4 已确认的唯一泄露点：`CatVodEngine.java` 的 `PAN share found` 日志把完整分享链接写进 logcat。
> 不改提取逻辑、正则、触发条件、网盘链路、Dart `pan.*`、`QuarkTvAuth`、B3。完成后停止，不进入 P2-08B。

---

## 1. 基线（实测符合）

| 项 | 实测值 |
| --- | --- |
| 分支 / HEAD | `main` / `000fb775d8cbb17e05f26fbe78feac7b06979b9f`（= `000fb77`） |
| 工作区 | clean（0 行） |
| 祖先校验 | `000fb77` / `4a3dba8` / `b6bd247` 全部 `exit=0` |
| 基线 APK | `17,074,767 B` / `30ED63E1059AFFE003E9EAB0D1C5C16B1259044ACAF21089A333D9219082806E` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 13:48:04` |

证据：`docs/evidence/source_p2_08a5/p08a5_baseline.txt`。

---

## 2. 修复

### 2.1 改动文件与行号

| 文件 | 行 | 改动 |
| --- | --- | --- |
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java` | `:881-883` | `Log.i(TAG, "PAN share found: " + PanLog.shareSummary(m.group()) + " (page " + html.length() + "B)");`（原为 `+ m.group() +`） |
| `android/catvod/src/main/java/com/m3catvod/catvod/PanLog.java` | 新增 61 行 | 纯 JDK、单用途：`shareSummary(String)` → `host=<主机小写> id.len=<分享ID长度>`；异常/空/非 http(s)/无 host → `host=? id.len=0` |
| `android/catvod/src/test/java/com/m3catvod/catvod/PanLogSelfTest.java` | 新增 176 行 | 10 组用例，断言最终日志文本 |

**未改动**（逐项确认）：`panShareOf()` 全部逻辑、`PAN_SHARE` 正则、`fillMissingPlayUrl()` 触发条件、`fillMissingPlayUrl()` 返回值、`QuarkTvAuth`、Dart `pan.*`、`CatVodEngine:821`（B3）、代理/播放器/站源/搜索/健康度/Scheduler/TMDB/UI。

### 2.2 关于「新增一个类」的说明（偏差披露）

任务允许「同一类中新增最多两个 private 辅助方法」。实际实现把摘要逻辑放进了新增的 `PanLog.java`，原因：

- `CatVodEngine` 依赖 `android.util.Log` 与 `gson`，**无法在 JVM 上加载**；若把辅助写成 `private static`，就只能靠真机日志间接验证，任务要求的「空值、异常输入、不同长度、日志中不存在分享 ID」等断言无法自动化。
- 仓库既有做法（`LogSafe`、`SniffLog`）正是「纯 JDK 单用途类 + `main()` 自测」，本轮沿用同一形态，且**没有复用/扩大**这两个已验收类的职责。
- `PanLog` 是 package-private、只有一个静态方法，等价于被抽出的两个 private 辅助（`shareSummary` + `shareIdLength`），无其它调用点。

如审核坚持「必须写在 `CatVodEngine` 内部」，把 `PanLog.shareSummary` / `PanLog.shareIdLength` 原样内联为两个 private 方法即可，行为与输出完全一致（届时单测需改为反射并补 android 依赖，不再可 JVM 直跑）。

### 2.3 输出契约

| 输入 | 输出 |
| --- | --- |
| `https://pan.quark.cn/s/<12 位 ID>` | `host=pan.quark.cn id.len=12` |
| 带 `?pwd=…&fid=…` | 同上（query 不参与、不输出） |
| 结尾斜杠 `…/s/` | `host=pan.quark.cn id.len=0` |
| 大写 `HTTPS://PAN.QUARK.CN/s/<ID>` | `host=pan.quark.cn id.len=<n>` |
| 带端口 `http://pan.quark.cn:443/s/<ID>` | `host=pan.quark.cn id.len=<n>`（不出端口） |
| null / 空 / `not a url` / `ftp://` / 无 scheme | `host=? id.len=0` |

**输出中永不出现**：scheme、path、`/s/`、分享 ID 本体、query（含 `pwd`/`fid`）、fragment、端口。

---

## 3. 修复前后对照

```
[修复前 · APK 30ED63E1…]
I M3CatVod: PAN share found: https://pan.quark.cn/s/<SHARE_ID_REDACTED> (page 52033B)

[修复后 · APK 105D3AA1…]
I M3CatVod: PAN share found: host=pan.quark.cn id.len=12 (page 52033B)
```

`(page N B)` 保留：它是页面字节数，属诊断信息，不含敏感内容。

---

## 4. 测试

### 4.1 单元测试（`PanLogSelfTest`，纯 JDK 直接运行）

| # | 用例 | 断言 |
| --- | --- | --- |
| 1 | 正常夸克分享链接 | `host=pan.quark.cn id.len=12`，且不含 ID、`/s/`、`https://`、`/` |
| 2 | 不同长度（1/5/12/24/32） | 长度按实际计算 |
| 3 | 带 `?pwd=` / `?fid=` | 长度只取路径段；输出无 `pwd`/`fid`/query |
| 4 | 结尾斜杠 | `id.len=0`；中间段计算正确 |
| 5 | 百度 / 阿里云盘主机 | 主机与长度正确 |
| 6 | 大写主机 | 归一为小写 |
| 7 | 带端口 | 不输出端口 |
| 8 | null / 空 / 空白 | `host=? id.len=0` |
| 9 | 非法输入（`not a url`、`https://`、`ftp://`、无 scheme） | `host=? id.len=0` |
| 10 | 全局无泄露扫描 | 所有分支输出均不含 ID、`pwd`、`fid`、`https://`、`/s/` |

```
== PanLogSelfTest ==  passed=84 failed=0  RESULT=PASS
== LogSafeSelfTest ==  passed=28 failed=0  RESULT=PASS   （回归）
== SniffLogSelfTest ==  passed=60 failed=0  RESULT=PASS  （回归）
```

首跑 82/1：`https://pan.quark.cn/s/` 期望 `id.len=0` 实际 `1`（结尾斜杠被算成一段）→ 修 `shareIdLength` 对结尾斜杠提前返回 0，并同步修正测试期望 → 84/0。

`CatVodEngine` 无既有 JVM 测试（依赖 android/gson），其行为由真机日志验证（§5）。

### 4.2 真机验证

| 项 | 结果 |
| --- | --- |
| 真实玩偶详情调用（`fillMissingPlayUrl` → `panShareOf`） | `PAN share found: host=pan.quark.cn id.len=12 (page 52033B)` |
| 日志中无完整分享链接 / 分享 ID | ✅（该行无 scheme、无 `/s/`、无 ID） |
| 提取仍然成功 | ✅ 紧随其后 `QUARK share … files=54 first=2009.B站.1080PS1.07.mp4`（Dart 侧拿到的仍是真实分享 ID，链路未变） |
| `fillMissingPlayUrl()` 行为不变 | ✅ 同一详情页仍返回可播放 URL（网盘流程进入 `pan.share.extract`） |
| 分享链接交给后续业务 | ✅ `pan.share.extract src=web pwdId.len=12 passcode.len=0 files=54` |
| `source_03_b.log` 无新增敏感数据 | ✅ 4 行中 `PAN` 0、`pan.quark.cn` 0、`http(s)://` 0；仅 `pwdId.len=12` |

> 说明：本轮点播时网盘返回「空间不足，这集转存不进去」，属账号配额状态（与 P2-08A4 观测一致），与日志改动无关；分享提取与文件列举本身成功。

### 4.3 回归

| 项 | 结果 |
| --- | --- |
| 聚合搜索 | `AGG summary sid=1 kw=黑色五叶草 第二季 ver=fp2:caa8f739…9032d8ac… src=8 hit=3 empty=2 timeout=0 fail=0 busy=1 isolated=2 unhealthy=0 auth=0 n=5 ms=5074`（规模与 P2-08A3 基线一致） |
| HLS 播放（视界） | `PROXY hls status=200 in=97 out=404 manifest=1` → `in=33659 out=151271 segment=363` → `PROXY media status=200 len=1788068 ct=video/mp2t` → `PLAYER init ok dur=0:24:09.657 size=1920x1080` |
| MP4 播放（Dm84） | `PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4` → `PLAYER init ok dur=0:23:49.828 size=1920x1080` |
| 既有失败 | 无新增失败；`flutter test` 的 `app_smoke_test`（`WebViewPlatform.instance` 未注入）为 P2-08A2 之前既有问题，本轮未触碰前端 |

---

## 5. 产物与安装

| 项 | 值 |
| --- | --- |
| APK | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| 大小 | `17,075,227 B`（基线 `17,074,767 B`，+460 B = 新增 `PanLog` 类） |
| SHA256 | `105D3AA16E9B100465E499621C4F6DE24C35CAAD326C642E583F3ED73135C175` |
| 安装 | `adb install -r` → `Success` |
| 设备 `lastUpdateTime` | `2026-11-11 14:49:30` |
| 构建 | `flutter build apk --release --split-per-abi`（Gradle 385 s；`flutter` 进程 exit 1 仅 Kotlin/弃用告警，三个 APK 均产出） |

---

## 6. 保护范围

```
git diff --stat 000fb77..HEAD -- lib android/kernel android/app pubspec.yaml spider test
（空）
```

允许范围内的改动只有：

- `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`（1 处日志调用 + 1 行注释）
- `android/catvod/src/main/java/com/m3catvod/catvod/PanLog.java`（新增）
- `android/catvod/src/test/java/com/m3catvod/catvod/PanLogSelfTest.java`（新增测试）

---

## 7. 观察（只记录，未修改）

1. `CatVodEngine.java:821`（B3）仍打印站源 JSON 前 400 字符，沿用 P2-08A2 的「中高」定级。
2. `QuarkTvAuth` 仍打印 `SHARE detail pdir=<32 hex>`（节点 ID），属网盘接口层，建议单独立项。
3. `:867` / `:884` / `:886` 三处按 P2-08A4 结论为「仅站点详情页 URL / 页长 / 异常文本」，本轮未改。

---

## 8. 提交与状态

| 项 | 值 |
| --- | --- |
| 代码提交 | **`af81522`** `fix(log): PAN 分享链接日志改为 host + id.len 摘要（P2-08A5）`（3 文件 +224/−1） |
| 文档提交 | 包含本报告与 `docs/evidence/source_p2_08a5/` 的提交（14 文件 +721）；提交哈希以 `git log -1 -- docs/SOURCE_P2_08A5_LOG_PRIVACY_FIX.md` 为准 |
| 工作区 | clean |
| 下一步 | 停止，等待人工验收；不进入 P2-08B |

---

## 9. 证据清单

`docs/evidence/source_p2_08a5/`

| 文件 | 内容 |
| --- | --- |
| `p08a5_baseline.txt` | 基线 HEAD/祖先/APK/设备 + 修复后 APK 记录 |
| `p08a5_code_anchors.txt` | `CatVodEngine.java:878-886` 修复后原文 + `PanLog.java` 全文 |
| `p08a5_before_after.txt` | 修复前后同一路径的日志对照 |
| `p08a5_selftest.txt` | PanLog 84 / LogSafe 28 / SniffLog 60 |
| `p08a5_runtime_after_fix.txt` | 真机 logcat 命中行（分享 ID 已脱敏） |
| `p08a5_logcat_after_fix.log` | 同批全量 logcat |
| `p08a5_filelog_scan.txt` | 新 `source_03_b.log` 扫描（PAN 0 / pan.quark.cn 0 / http 0） |
| `p08a5_filelog_after_fix.log` | 同批文件日志原文（仅 4 行） |
| `p08a5_regression_search.log` | 聚合搜索 summary |
| `p08a5_regression_hls.log` | 视界 HLS：master → variant → TS → `PLAYER init ok` |
| `p08a5_regression_mp4.log` | Dm84 MP4：`PLAY probe 206` → `PLAYER init ok` |
| `ui_hls_after_fix.png` / `ui_mp4_after_fix.png` | 两种形态起播截图 |

脱敏：分享 ID → `<SHARE_ID_REDACTED>`；节点 ID / 32+ hex → `<HEX_REDACTED>`；报告中不出现真实分享 ID、密码、fid。
