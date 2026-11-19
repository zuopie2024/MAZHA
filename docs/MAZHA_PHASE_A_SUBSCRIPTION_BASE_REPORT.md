# 阶段 A：订阅底座（A1 / A2 / A3 / A4-MODEL / A5）实施与验收报告

- 基线提交：`2cf9d21`（B2 独立收口完成，工作区干净）
- 本轮提交：见文末「提交记录」
- 结论：**PARTIAL** —— A3 与 A4-MODEL 已闭环；A1 / A2 代码与单测闭环、真机验收因**没有真实样本**标 `BLOCKED (sample missing)`；A5 只到模型/内核下发层，UI 入口未落地，标 `PARTIAL`。
- 本轮不动播放、同步、网盘授权、UI 主题；并发仍为 6；当前源隔离未回退。

---

## 1. 样本核实（任务书第二部分）

任务书要求先核实「真实图片马样本」和「`2423` AES-CBC 样本」是否已经存在，没有就标注依赖、**不得伪造**。

| 样本类型 | 是否存在 | 核实过程 | 结论 |
| --- | --- | --- | --- |
| 图片马（图片字节 + 8 位标记 + `**` + base64） | **否** | `http://tvbox.xn--4kq62z5rby2qupq9ub.top/` 响应 `Content-Type: image/jpeg`，但正文首字节是 `{`（JSON），不是图片二进制；它属于「响应头写着图片、正文其实是配置」的误导型站点，不是信封格式 | 无真实样本 |
| `2423` AES-CBC 加密订阅 | **否** | 现有 3 条订阅（`www.xn--sss604efuw.cc/tv`、`tvbox.xn--4kq62z5rby2qupq9ub.top`、`cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json`）正文均以 `{` 开头，无 `2423` 前缀 | 无真实样本 |

因此：

- **不伪造真实样本**；A1/A2 的**真机验收**标 `BLOCKED (sample missing)`，不写 PASS。
- 单测使用**合成 fixture**（明确标注 synthetic）：图片马 = PNG 头 + 任意字节 + `abcd1234**` + base64；`2423` = 用本标准实现加密后再拼 `$#key#$` + 密文 + 13 字符 IV 的 hex 串。
- 一旦拿到真实样本，只需替换 fixture 重跑同一组用例，并在真机走「添加订阅 → 解析成功 → 出站点」即可转 PASS。

---

## 2. 原子任务矩阵

| 编号 | 任务 | 状态 | 证据 |
| --- | --- | --- | --- |
| A1 | 图片马按**字节**识别（不是按 UTF-8 字符串） | **代码+单测 PASS / 真机 BLOCKED (sample missing)** | `lib/config/subscription_envelope.dart` `_imageEnvelopeStart`；`test/subscription_envelope_test.dart` 两组用例（识别成功、标记前非 8 位字母数字 → 不误判） |
| A2 | `2423` AES-CBC 解密（`$#key#$` + 密文 + 13 字符 IV） | **代码+单测 PASS / 真机 BLOCKED (sample missing)** | `lib/config/aes_cbc.dart`（纯 Dart，无新依赖）、`_decrypt2423`；NIST SP 800-38A 向量 + 往返 + 非法填充三组用例 |
| A3 | HTML 错误页与「没有 sites」分型 | **PASS（真机已验证）** | 解析层抛「服务器返回的是网页，不是 TVBox 配置（订阅可能已失效或被劫持）」；W25 实机见 §5 |
| A4-MODEL | `WatchRecord.origin` 落模型 | **PARTIAL（模型与写入闭环，展示/迁移未做）** | `lib/providers/history_providers.dart` 增 `origin` 字段与 JSON 读写；`lib/ui/player/player_view.dart` 写入当前源地址；`key` 未变（canonical 仍全局唯一）→ 既有记录零影响 |
| A5 | 单文件站源（`.js` 可导入可搜索、`.py` 明确运行时未接入） | **PARTIAL（模型/内核下发完成，UI 入口未做）** | `TvBoxSite.singleFile()` / `singleFileRuntimeOf()`；`test/single_file_source_test.dart` 4 例 |
| A0-1 | 删除「当前使用」源后 `activeUrl` 悬空 | **PASS（已修，重启自愈已真机验证；删源瞬间的改绑路径 NOT_TESTED）** | 见 §5.2 / §5.3 |

---

## 3. 代码变更

| 文件 | 变更 |
| --- | --- |
| `lib/config/aes_cbc.dart`（新） | 纯 Dart AES-128 解密（CBC + PKCS7）；`encrypt` 仅用于生成测试 fixture 与自检。无第三方依赖：`pubspec.yaml` 未改。 |
| `lib/config/subscription_envelope.dart`（新） | `decodeSubscriptionBytes()`（BOM → 首字节分型 → 图片马 → HTML → `2423` → 注释清理/控制字符转义）、`detectEnvelope()`、`looksLikeHtmlPayload()`、`SubscriptionEnvelopeException{code}`（`htmlPayload` / `envelopeDecode` / `unsupported2423` / `emptyPayload`）。 |
| `lib/catvod/catvod_repository.dart` | `_getText()` 改为 `ResponseType.bytes` 取回，交 `decodeSubscriptionBytes()` 解码：图片马不再因 UTF-8 解码丢字节；HTML 与空正文回退成文本（保留「从导航页抽链接」这条路），信封损坏与 `2423` 解不开则带错误码上抛。`parse()` 末尾按 HTML 单独分型报错。 |
| `lib/config/tvbox_config.dart` | 新增 `TvBoxSite.singleFile(url, {name})` 与 `static String singleFileRuntimeOf(url)`（`js` / `python-unavailable` / `unsupported`）。 |
| `lib/providers/history_providers.dart` | `WatchRecord.origin`（原始订阅地址）字段 + JSON 读写 + `copyWith` 透传。 |
| `lib/ui/player/player_view.dart` | 写观看记录时带 `origin`（与既有 `sourceKey` 同源）。 |
| `lib/providers/catvod_providers.dart` | `ActiveSourceController.clear()`：订阅删空时回到 `idle`，不停在悬空地址的失败态。 |
| `lib/ui/subscription/subscription_view.dart` | `_removeUrl()` 区分「删的是当前使用源」：删当前源 → 改绑剩余第一条（全删空则 `clear()`），删其它源 → `reloadCurrent()`。 |

`pubspec.yaml` / `android/` / `spider/` 本轮 **0 改动**。

---

## 4. 自动化测试

| 项 | 结果 |
| --- | --- |
| 新增用例 | `test/subscription_envelope_test.dart` 11 例（AES NIST 向量、加解密往返、非法填充、普通 JSON、图片马命中/不误判、HTML、`2423` 成功/结构非法、注释与控制字符、空正文）+ `test/single_file_source_test.dart` 4 例 = **15 例全过** |
| 全量 `flutter test` | **576 passed / 16 failed**；16 条与基线（`092cebb` worktree）**逐条一致**：`app_smoke_test`、`l10n_coverage_test`、`player_tracks_test`（`audioSummary` 未定义）、`source_health_e2e_test` 4 例、`source_health_persistence_test` 3 例、`source_health_test` 4 例、`vertical_dock_geometry_test` 2 例 → **无新增回归** |
| `flutter analyze lib --no-pub` | **244 issues / 0 error**（相对 B2 的 243 只多 1 条 info） |

关键实现校验（避免「写了但没验证」）：

- AES 不是自证：用 **NIST SP 800-38A AES-128-CBC 标准向量**（key `2b7e1516…`、IV `000102…0f`、密文 `7649abac…197d` → 明文 `6bc1bee2…172a`）验证解密正确，再用自实现加密做往返与非法填充校验。
- 图片马识别按**字节**扫描 `**` 与前 8 位字母数字，不经过 UTF-8，因此图片段是任意二进制也能命中。

---

## 5. W25 真机记录（`versionCode=2041` / `2042`）

设备：SM_W9025（`RFCX61NMQQM`），内屏 1856×2160。

### 5.1 A3：HTML 错误页（PASS）

步骤：订阅源页输入 `https://example.com/` → 添加 → 切换该源。

- `SOURCE_02_ACTIVE failed key=src_e0fbd8b4 gen=3 err=FormatException`（`gen=4/5/6` 复现一致）
- 卡片文案：**「上次解析失败: FormatException: 服务器返回的是网页，不是 TVBox 配置（订阅可能已失效或被劫持）」**
- 证据：`docs/evidence/source_p7_phase_a/device_a3_html_error.png`、`device_active_source_2041.txt`

判定：解析层已把「服务器返回网页」与「配置里没有 sites」分开，UI 直接呈现可读原因 → **PASS**。

### 5.2 A0-1：删除当前使用源（真机发现，已修复）

现象（修复前）：删掉当前使用源 `https://example.com/` 后，列表只剩 3 条，但 `activeUrl` 仍指向已删除地址 → 日志持续 `SOURCE_02_ACTIVE failed key=src_e0fbd8b4`，点「重新解析」也不再产生新的解析记录（地址已不存在），应用停在失败态。

修复：`_removeUrl()` 判定被删的是否当前源 → 改绑剩余第一条（全删空则 `clear()` 到 `idle`）；`ActiveSourceController.clear()` 同时递增 generation，作废在途解析。

验证（`2042`）：删空地址后重启，`SOURCE_02_ACTIVE ready key=src_c60b454b sites=49 gen=1 parse=1191ms total=1575ms` —— 应用不再停在悬空地址的失败态，直接恢复到剩余的健康源（`gen=1` 单源，隔离未回退）。**「删源瞬间就改绑」这条路径未逐帧复测**，只验证了代码路径与重启结果，故 A0-1 记 PASS（修复生效）而非「全场景已验证」。

### 5.3 设备数据状态

测试用 `https://example.com/` 已从设备删除（提示「已删除 https://example.com/」，列表回到原始 3 条）；测试前后设备订阅集合一致：

1. `http://www.xn--sss604efuw.cc/tv`（当前使用，49 站）
2. `http://tvbox.xn--4kq62z5rby2qupq9ub.top/`（服务端 504，属站点侧故障）
3. `https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json`（多仓）

证据：`device_a3_restored_3_sources.png`。

---

## 6. APK

| versionCode | 大小 | SHA256 | 安装时间 | 说明 |
| --- | --- | --- | --- | --- |
| 2041 | 18,677,920 B | `8C14DB5F7705D8441DE74FF6FE0C65A52F497460EB649D1026D61986BD582F46` | 2026-11-19 09:09:00 | A1/A2/A3/A4/A5 首版（A3 真机取证用） |
| 2042 | 18,678,860 B | `78ADFDCED557B9CF2073CE7ED333E561D11C4AADA58284EB59F8828A61B52D7C` | 2026-11-19 09:20:31 | 追加 A0-1 修复（删当前源自动改绑 / `clear()`） |

---

## 7. 未完成项与依赖

1. **A1/A2 真机验收**：等真实图片马 / `2423` 样本。前提是拿到样本文件（或可访问地址 + 期望站点数），否则只能保持 `BLOCKED (sample missing)`。
2. **A4-MODEL 的展示与迁移**：模型已有 `origin`，但「换源地址后把旧记录归属到新地址」的产品规则（哪些算同一源、是否提示迁移）未定，本轮不做隐式迁移，避免误合并。
3. **A5 的 UI 入口**：`.js` 单文件导入需要一个「单文件源」入口 + 持久化 + 并入当前源站点列表；`.py` 需要显式提示「运行时未接入」（MAZHA 无 Python 运行时）。本轮只完成模型与内核下发，未接 UI。
4. **DRPY3 / Python 运行时**：属阶段 B（运行时与搜索调度），本轮不动。
5. **订阅列表「添加后不自动切换」**：新加的源要手动点一次才成为当前源（本轮真机观察）。属产品交互决策，未擅自改。

---

## 8. 提交记录

- 代码：见本轮 `feat(phase-a)` 提交
- 文档与证据：见本轮 `docs(phase-a)` 提交
- 工作区：提交后 `git status --short` 应为空

> 阶段 A 未全部通过，整体结论 **PARTIAL**（A1/A2 真机 BLOCKED-on-sample，A4/A5 只到模型层）。按要求停止，等待审阅，不进入阶段 B。
