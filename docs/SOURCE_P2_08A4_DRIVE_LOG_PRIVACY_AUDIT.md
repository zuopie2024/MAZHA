# SOURCE-P2-08A4 / 网盘日志敏感信息定点核查

> 只读审计。本轮**未修改任何生产代码**、未构建 APK、未安装、未提交修复。
> 核查对象：`CatVodEngine.java` 的 `:867` / `:881` / `:884` / `:886` 四处网盘日志（P2-08A2 的 B4–B7）。
> 不进入 SOURCE-P2-08B，不处理 fMP4/AES。

---

## 1. 基线（实测符合）

| 项 | 实测值 |
| --- | --- |
| 分支 / HEAD | `main` / `4a3dba81ad48dd457c07f93710bd3639c27bb50c`（= 文档提交 `4a3dba8`） |
| 工作区 | clean（`git status --porcelain` 0 行） |
| 祖先校验 | `4a3dba8` / `b6bd247` / `cd1e3b5` / `4f712d7` 全部 `exit=0` |
| APK | `17,074,767 B` / `30ED63E1059AFFE003E9EAB0D1C5C16B1259044ACAF21089A333D9219082806E`（= P2-08A3 产物，未重建） |
| 设备 | Samsung SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 13:48:04` |

证据：`docs/evidence/source_p2_08a4/p08a4_baseline.txt`。

---

## 2. 四处锚点与调用链

```
CatVodEngine.detail(key, ids)                        :818-825
  └─ fillMissingPlayUrl(raw, ids, siteRootOf(key))   :820
       └─ 对每个 vod：vod_play_from 非空 且 vod_play_url 为空
            └─ panShareOf(siteRoot, firstId)         :917
                 ├─ 拼 url = siteRoot + vodPath      :856-857
                 ├─ HTTP GET（UA=okhttp/3.15, Referer=siteRoot/，6s/9s）  :860-865
                 ├─ 非 2xx → Log 后 return null      :866-869    ← 锚点 :867
                 ├─ 读页面（封顶 2 MB）→ PAN_SHARE 正则匹配         :870-879
                 ├─ 命中 → Log 后 return 分享链接      :880-883    ← 锚点 :881
                 ├─ 未命中 → Log 后 return null        :884        ← 锚点 :884
                 └─ 异常 → Log 后 return null          :885-886    ← 锚点 :886
```

`PAN_SHARE`（`:848-849`）：

```
https?://(?:pan\.quark\.cn/s/|pan\.baidu\.com/s/|www\.aliyundrive\.com/s/|www\.alipan\.com/s/)[A-Za-z0-9_\-]+
```

四个锚点原文（`docs/evidence/source_p2_08a4/p08a4_code_anchors.txt`）：

| 行 | 代码 | 打印内容 |
| --- | --- | --- |
| `:867` | `Log.i(TAG, "PAN fetch " + url + " -> HTTP " + conn.getResponseCode());` | 站点详情页 URL + HTTP 状态码 |
| `:881` | `Log.i(TAG, "PAN share found: " + m.group() + " (page " + html.length() + "B)");` | **命中的网盘分享链接** + 页面字节数 |
| `:884` | `Log.i(TAG, "PAN share none (page " + html.length() + "B) " + url);` | 页面字节数 + 站点详情页 URL |
| `:886` | `Log.i(TAG, "PAN fetch failed: " + url + " :: " + error);` | 站点详情页 URL + 异常 `toString()` |

`Log` 为 `android.util.Log`，`TAG` 为引擎固定标签 `M3CatVod` → **只写 logcat**，与 Dart 的 `sourceLog`（`source_03_b.log`）不是同一条通道。

---

## 3. 逐项核查（八个问题）

### 3.1 `:867` — PAN fetch 非 2xx

| 问题 | 结论 |
| --- | --- |
| 输出方法 / 通道 | `android.util.Log.i` → logcat（tag `M3CatVod`） |
| 变量来源 | `url` = `siteRoot + vodPath`（`:856-857`），`siteRoot` 来自站点 `ext` 或内置表（`:836-846`），`vodPath` = 详情页 id（如 `/voddetail/134392.html`） |
| 是否含完整网盘分享 URL | **否**。此处尚未解析页面，`url` 是站点详情页地址 |
| 是否含 pwd / fid / 分享码 / token | **否**。变量里没有这些字段 |
| 触发条件 | 站点详情页返回非 2xx（404/403/5xx） |
| 是否进 logcat / 文件 / 持久化 | 仅 logcat；文件日志无 |
| 导出/分享路径 | 无（logcat 无应用内导出入口） |
| 证据等级 | **NOT_REACHED**（本轮未触发非 2xx） |

### 3.2 `:881` — PAN share found（命中）

| 问题 | 结论 |
| --- | --- |
| 输出方法 / 通道 | `Log.i` → logcat（tag `M3CatVod`） |
| 变量来源 | `m.group()` = `PAN_SHARE` 正则的完整匹配串，即 `https://pan.quark.cn/s/<分享ID>` 这类**网盘分享链接** |
| 是否含完整网盘分享 URL | **是**（含 scheme + host + `/s/` + 分享 ID） |
| 是否含 pwd / fid / 分享码 / token | 分享码（share id）**包含**；`pwd`/提取密码**不含**（正则止于 `[A-Za-z0-9_-]+`，`?pwd=` 不会被匹配进 `m.group()`）；`fid`/文件 ID**不含**（本处只有分享级链接） |
| 触发条件 | 打开云盘类站点（玩偶 / WoGG）任意详情页，且该条目 `vod_play_from` 非空、`vod_play_url` 为空（云盘线路） |
| 是否进 logcat / 文件 / 持久化 | **logcat 有；文件日志 0 条**（`source_03_b.log` 135 行中 `PAN ` 0 条、`pan.quark.cn` 0 条） |
| 导出/分享路径 | 无应用内导出；但 logcat 可被 `adb logcat` / 第三方日志工具读取 |
| 证据等级 | **CONFIRMED**（真机 4 次命中，见 §4） |

### 3.3 `:884` — PAN share none（未命中）

| 问题 | 结论 |
| --- | --- |
| 输出方法 / 通道 | `Log.i` → logcat |
| 变量来源 | `url`（站点详情页地址）、`html.length()` |
| 是否含完整网盘分享 URL | **否**（未命中，无分享链接可打印） |
| 是否含 pwd / fid / 分享码 / token | **否** |
| 触发条件 | 页面 200 但页面里没有匹配 `PAN_SHARE` 的链接 |
| 是否进 logcat / 文件 | 仅 logcat |
| 证据等级 | **NOT_REACHED**（玩偶本轮打开的 4 个条目全部命中分享链接） |

### 3.4 `:886` — PAN fetch failed（异常）

| 问题 | 结论 |
| --- | --- |
| 输出方法 / 通道 | `Log.i` → logcat |
| 变量来源 | `url`（站点详情页地址）+ `Throwable.toString()`（如 `java.net.SocketTimeoutException: failed to connect …`） |
| 是否含完整网盘分享 URL | **否** |
| 是否含 pwd / fid / 分享码 / token | **否**；异常文本可能重复站点主机名/端口，但不含凭据 |
| 触发条件 | 连接/读取异常（超时、DNS 失败、TLS 失败等） |
| 是否进 logcat / 文件 | 仅 logcat |
| 证据等级 | **NOT_REACHED**（飞行模式尝试时，站源 `spider` 先在 `detailContent` 抛 `NullPointerException`，`detail()` 在进入 `panShareOf` 之前就失败，未走到 HTTP 异常分支） |

---

## 4. 运行时证据（真机）

采集：`adb shell logcat -d`，过滤 `PAN ` / `QUARK share` / `QuarkTvAuth: SHARE` / `detail[玩偶]`；分享 ID 与节点 ID 已脱敏。

| 时间 | 操作 | 命中锚点 | 结论 |
| --- | --- | --- | --- |
| 14:18:42 | 玩偶《寄生狂潮》详情（`/voddetail/134392.html`） | `:881` | `PAN share found: https://pan.quark.cn/s/<SHARE_ID_REDACTED> (page 54603B)` |
| 14:19:06 | 玩偶《鼠一般的你》详情 | `:881` | 同上结构 |
| 14:21:09 | 《寄生狂潮》→ 立即观看 | `:881` + 网盘链路 | 后续 `QUARK share … files=1 first=1080.mkv`、`QuarkTvAuth SHARE token→detail→files→picked fid=true ftoken=true`（转存因网盘空间不足未完成，与日志无关） |
| 14:23:18 | 飞行模式下打开新条目 | 无 | 站源 `spider` 先抛 `NullPointerException`，未进入 `panShareOf` |
| 14:23:46 | 恢复网络后同条目（`/voddetail/133694.html`） | `:881` | 同上结构 |

证据：`p08a4_runtime_pan_log.txt`、`p08a4_runtime_attempts.txt`、`p08a4_filelog_scan.txt`。

**扫描结果**：

| 位置 | PAN 行 | `pan.quark.cn` | 明文 pwdId / fid | 说明 |
| --- | --- | --- | --- | --- |
| logcat（tag `M3CatVod`） | 4 | 4（含分享 ID） | 0 | `:881` 打印完整分享链接 |
| 设备 `source_03_b.log`（135 行） | 0 | 0 | 0（仅 `pwdId.len=12` / `fid.len=32`） | 文件日志由 Dart `sourceLog` 写，Java `Log.i` 不进入 |

---

## 5. 风险分级

| 锚点 | 等级 | 依据 | 是否需要修复 |
| --- | --- | --- | --- |
| `:867` | **NOT_REACHED**（结构上为 SAFE） | 只打印站点详情页 URL + 状态码，无分享链接/pwd/fid | 可选：站点 URL 属公开页面，非凭据；可不改 |
| `:881` | **CONFIRMED** | 真机 4 次输出完整分享链接（含分享 ID）；分享 ID 可被用于再次打开分享（若该分享无密码或密码已知） | **建议修复**：只输出 `host + share_id.len` 或 `share(kind=quark,len=12)` |
| `:884` | **NOT_REACHED**（结构上为 SAFE） | 只打印页面字节数 + 站点详情页 URL | 不需修 |
| `:886` | **NOT_REACHED**（结构上为 SAFE） | 只打印站点详情页 URL + 异常文本 | 不需修 |

补充：`:881` 不打印提取密码（`?pwd=` 被正则截断），也不打印 `fid`；泄露面是**分享链接本体**，不是「链接 + 密码」。

---

## 6. 最小修复建议（本轮不实施）

只改 `CatVodEngine.java:881` 一行，不动匹配逻辑与返回值：

```java
// 现状
Log.i(TAG, "PAN share found: " + m.group() + " (page " + html.length() + "B)");

// 建议（白名单结构化：仅 host 与长度）
String share = m.group();
Log.i(TAG, "PAN share found: host=" + hostOf(share)
        + " id.len=" + shareIdLength(share)
        + " (page " + html.length() + "B)");
```

- 期望输出：`PAN share found: host=pan.quark.cn id.len=12 (page 54603B)`；
- 复用 `SniffLog`/`LogSafe` 的既有描述能力会造成职责扩大（它们是 URL/JSON 描述器，不解析分享 ID），建议在 `CatVodEngine` 内用 2 行私有辅助实现，或后续统一在 `LogSafe` 增加 `shareOf()` 并单独验收；
- `:867` / `:884` / `:886` 若一并收敛，可统一成「站点主机 + 状态/页长/异常类名」，但非必需。

---

## 7. 相邻观察（越界，未修改）

1. **Dart 侧已按长度输出**：`lib/catvod/catvod_repository.dart` 的 `pan.*` 日志本轮实测为
   `pan.share.extract src=web pwdId.len=12 passcode.len=0 files=1 first.name=…`、
   `pan.play.begin pwdId.len=12 fid.len=32 tv=false` —— 分享码与文件 ID **只输出长度**，未落盘明文。
2. **原生 `QuarkTvAuth` 打印节点 ID**：`SHARE detail pdir=<32 hex> http=200 …`（logcat，非本文件日志）。
   属于网盘接口层，不在 B4–B7 四处之内，本轮未改，建议后续单独立项。
3. **B3（`CatVodEngine.java:821`）** 本轮抓到的 `detail[玩偶]` 行确实包含完整站源 JSON（含 `vod_play_url`、图片 URL），沿用 P2-08A2 的「中高」定级，本轮不重复评估。

---

## 8. 结论

- B4–B7 中，**只有 `:881` 被真机证实泄露**（网盘分享链接，含分享 ID）；其余三处为 `NOT_REACHED`，且结构上不打印分享链接/pwd/fid。
- 泄露面限定在 **logcat**；`source_03_b.log` 未出现任何 `PAN` / `pan.quark.cn` 记录。
- 是否需要修复：`:881` 建议修复（改动 1 行 + 2 行辅助），其余可不改。
- 本轮不动生产代码，等待审核后再决定是否实施；不进入 P2-08B。

---

## 9. 证据清单

`docs/evidence/source_p2_08a4/`

| 文件 | 内容 |
| --- | --- |
| `p08a4_baseline.txt` | 基线：HEAD、祖先链、APK、设备 |
| `p08a4_code_anchors.txt` | `:843-893` 原文 + 调用链 |
| `p08a4_runtime_pan_log.txt` | 真机 logcat 命中记录（分享 ID / 节点 ID 已脱敏，`detail` JSON 截断） |
| `p08a4_runtime_attempts.txt` | 六次尝试的时间线与结果（含飞行模式失败点） |
| `p08a4_filelog_scan.txt` | 设备文件日志扫描（0 条 PAN / 0 条 pan.quark.cn） |
| `p08a4_adjacent_observations.txt` | 越界观察：Dart `pan.*` 只输出长度、`QuarkTvAuth pdir` 打印节点 ID、B3 |

脱敏规则：分享 ID → `<SHARE_ID_REDACTED>`；32 位节点 ID → `<NODE_ID_REDACTED>`；其它 32+ hex → `<HEX32_REDACTED>`；不保存真实分享密码、完整分享链接、文件 ID 或签名。
