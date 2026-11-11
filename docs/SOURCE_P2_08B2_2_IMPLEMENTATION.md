# MAZHA — SOURCE-P2-08B2-2：播放诊断管理功能与最终验收

任务性质：正式实现 + 真机验收。本文只记录关键事实：改动文件与原因、开关语义、查看页字段、清空与导出落地、测试与真机结果、APK 身份、保护范围与工作区状态。

---

## 1. 结论

| 项 | 结果 |
| --- | --- |
| A 诊断开关（持久化 / 关闭即停写，含代理事件） | **PASS**（设备实测：关闭后播放 `82 → 82` 行；重开 `82 → 95`） |
| B 记录查看页（倒序 / 五态 / 未关联标记 / 字段安全） | **PASS**（`ui_diag_records.png`） |
| C 清空记录（确认 / 同时清内存 / 不动观看历史） | **PASS**（文件被删除、界面立即空态、历史仍在） |
| D 主动导出（脱敏 JSONL / 系统分享 / 失败反馈） | **PASS**（分享面板见 `ui_export_share_sheet.png`，文件名 `MAZHA-playback-diagnostics-20261111-181923.jsonl`） |
| 自动化测试 | 新增 13 例全绿；`diag + playback` 共 **35 passed**；全量 **285 passed / 1 failed**（既有失败） |
| JDK 回归 | `LogSafe 28`、`SniffLog 60`、`PanLog 84`、`ProxyDiag 30` 全 PASS |
| 保护范围 | 站源/指纹/白名单/Scheduler/健康度/代理传输/HLS-Range/Quark/TMDB/导航/主题 均未改 |

---

## 2. 基线

```
branch            main
head              0697973b1a5b1227e4ca646a2090e4befdda1d36   (docs 0697973 / code be254e3)
worktree          clean
ancestors         be254e3 / 0697973 / fe749f8 / 17881a2  exit=0
apk (baseline)    17,094,455 B
                  FD3B04018A88340239C43C63779EFC68849F8C6D67EF83D66504344894B778C1
device            SM-W9025 / Android 15 / versionName 0.1.0
                  lastUpdateTime 2026-11-11 17:28:28
```

证据：`docs/evidence/source_p2_08b2_2/p08b22_baseline.txt`

---

## 3. 改动文件与原因

### 新增（Dart）

| 文件 | 行数 | 原因 |
| --- | --- | --- |
| `lib/diag/diag_settings.dart` | 42 | 开关持久化（`playback_diag_enabled_v1`，缺省 `true` = 沿用现状），加载/写入时同步 `PlaybackDiag.enabled` |
| `lib/diag/diag_records.dart` | 185 | 只读模型：`DiagEntry` + `parseDiagRecords()`，字段白名单、五态/阶段/事件中文名、未关联判定 |
| `lib/diag/diag_export.dart` | 154 | 导出：读原始行 → 二次脱敏 → 写 `exports/MAZHA-playback-diagnostics-<时间>.jsonl` → 走 `m3catvod/share` 系统分享；启动时清理上一批导出 |
| `lib/ui/settings/diag_section.dart` | 67 | 设置页入口卡片（与既有 `_Section` 同构，无新导航入口） |
| `lib/ui/settings/diag_view.dart` | 342 | 诊断管理页：开关、导出、清空、记录列表、空态 |
| `test/diag_manage_test.dart` | 437 | 13 例覆盖开关/查看/清空/导出/失败/空态/幂等 |

### 新增（Android）

| 文件 | 行数 | 原因 |
| --- | --- | --- |
| `android/app/src/main/kotlin/com/m3catvod/ShareBridge.kt` | 63 | `m3catvod/share` 通道：`shareFile` → `FileProvider` → `ACTION_SEND` → `createChooser`，异常回 `share_failed` |
| `android/app/src/main/res/xml/diag_export_paths.xml` | 5 | FileProvider 只暴露 `<cache-path name="exports" path="exports/"/>` |

### 修改

| 文件 | 改动 |
| --- | --- |
| `lib/diag/diag_store.dart` | `+22`：新增 `readRecords()`（当前 → `.1` 倒序读原始行，单文件异常忽略） |
| `lib/diag/diag_event.dart` | `+46/−5`：新增 `sanitizeStoredRecord()`（查看与导出的二次白名单收敛） |
| `lib/diag/playback_diag.dart` | `+9`：新增 `clearMemory()`（只清内存环与关联时间戳） |
| `lib/main.dart` | `+5`：启动时 `await DiagSettings.load()` + 清理上一批导出 |
| `lib/ui/theme/theme_center_view.dart` | `+6`：在「文字大小」之后插入 `DiagSection`，不改任何既有区块 |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` | `+2`：挂载 `ShareBridge(..., applicationContext)` |
| `android/app/src/main/AndroidManifest.xml` | `+11`：注册 `androidx.core.content.FileProvider`（`${applicationId}.fileprovider`，`exported=false`，`grantUriPermissions=true`） |

**没有**触碰：站源配置/指纹/聚合白名单、`SpiderTaskScheduler`、健康度、代理传输（`ProxyServer`/`UpstreamTransport`/`MediaStreamProxy`/`HlsProxy`）、HLS 清单解析与 Range、Quark 授权与网盘回源、Media3 策略、播放器 UI/导航/首页/详情、TMDB、主题实现本身（只加了一张卡片）。B1/B2-1 已验收的事件模型与存储系统被复用，未重构。

---

## 4. 开关语义

- 持久化键 `playback_diag_enabled_v1`，缺省 `true`（与 B1 交付时行为一致，未擅自改变默认）。
- 关闭 = 同时关闭**普通事件**与**代理事件**：`PlaybackDiag.emit()` / `emitProxy()` 首行即 `if (!enabled) { skippedWhenDisabled++; return null; }`，因此既不入文件、也不入内存环。
- 关闭不影响搜索/播放/代理/历史：设备实测关闭后播放《火影忍者剧场版》画面正常、`playback_diag.jsonl` 行数不变。
- 重新开启立即恢复：`82 → 95`。
- 不是「只隐藏 UI」：开关状态直接决定 `enabled`，UI 只是它的投影。

---

## 5. 记录查看页

每条记录展示：事件名（中文）、outcome 药丸、时间（`MM-dd HH:mm:ss`）、`站源 · flag`、`sid`（未关联显示「未关联会话」，否则短 sid）、阶段、`detailLine`（`host_domain / kind / by / status / bytes / segments / variant_count / ct_class / dur_ms / err_cls / err_code / reason` 中实际存在的键）。

- 倒序：`readRecords()` 从当前文件尾向 `.1` 依次收集后整体反转。
- 五态保留原义并中文标注：成功 / 失败 / 不适用 / 未测试 / 未观测。
- 未关联的代理事件：`sid = '-'` → 显示「未关联会话」，`shortSid = '—'`，`outcome = unobserved`。
- 字段安全：进入页面前再过一次 `sanitizeStoredRecord()`；`url`/`pwd`/`fid`/`token`/`sign`/`hash`/`cookie`/`authorization` 一律丢弃，含 `://` 的值同样丢弃。
- 无图表、无筛选、无导出历史，保持「一句话解释 + 列表」的信息层级。

---

## 6. 清空与导出

**清空**：确认对话框（标题「清空诊断记录」，正文写明不影响观看历史/账号/站源配置）→ `store.clear()` 删除 `playback_diag.jsonl` 与轮转文件 → `diag.clearMemory()` 清内存环 → 列表立即空态并提示。设备实测：清空前 108 行，清空后文件不存在（只剩历史备份 `playback_diag.jsonl.pre-b21`），观看记录页条目完好。

**导出**：读原始行 → 逐行 `jsonDecode` + `sanitizeStoredRecord` + `jsonEncode` → 写 `<cache>/exports/MAZHA-playback-diagnostics-YYYYMMDD-HHmmss.jsonl`（写前清空旧导出）→ `MethodChannel('m3catvod/share').invokeMethod('shareFile', {path, name, mime: 'application/x-ndjson'})`。系统分享面板由 Android 提供，应用不上传、不自动发送；失败时 SnackBar 显示 `分享失败：<message>` 或 `导出失败：<异常>`。文件不落在应用私有目录以外，下次启动 `cleanupDiagExports()` 清空 exports 目录。

---

## 7. 测试

### 新增 `test/diag_manage_test.dart`（13 例，全绿）

T01 开关缺省 + 持久化（新实例 load 仍为 false）｜T02 关闭后普通与代理事件都不落盘、不进内存｜T03 重开恢复｜T04 倒序 + `url`/`pwd` 被剔 + 无 `SECRET_*`/`://`｜T05 五态原义 + 中文标签｜T06 未关联代理事件（`sid='-'`、`shortSid='—'`、`unobserved`）｜T07 清空清文件与内存且 `watch_history` 仍在｜T08 导出文件名/通道入参/JSON 可解析｜T09 导出体敏感值零命中（`SECRET_*`、`://`、`pwd=`、`sign=`、`token=`、`fid=`、`Authorization`、`Cookie`、32+ hex）｜T10 分享失败返回中文错误且不抛｜T11 空库导出「暂无诊断记录可导出」｜T12 三次开关/三次导出/两次清空不崩｜T13 导出前清掉旧导出文件

### 回归

| 套件 | 结果 |
| --- | --- |
| `diag_manage_test` + `playback_diag_test` | **35 passed** |
| `flutter test`（全量） | **285 passed / 1 failed**（唯一失败仍是既有 `test/app_smoke_test.dart: app shell renders with kernel-backed data`，`WebViewPlatform.instance` 未注入；基线为 272 passed / 1 failed，本轮 +13） |
| `flutter analyze lib` | **168 issues / 0 error**（与基线持平） |
| `LogSafeSelfTest` | 28 passed / RESULT=PASS |
| `SniffLogSelfTest` | 60 passed / RESULT=PASS |
| `PanLogSelfTest` | 84 passed / RESULT=PASS |
| `ProxyDiagSelfTest` | 30 passed / RESULT=PASS |

证据：`p08b22_unit_tests.txt`、`p08b22_flutter_tests.txt`、`p08b22_jdk_regressions.txt`

---

## 8. 真机验收（SM-W9025 / Android 15）

| # | 步骤 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 设置 → 工具·主题 → 播放诊断，开关默认开启 | PASS | `ui_diag_page_empty.png` / `ui_diag_enabled.png` |
| 2 | 播放视界 HLS，记录出现代理与 Media3 事件 | PASS：`source_selected` → `hls_master_received`（97 B，`corr=time`）→ `hls_variant_received`（33,743 B / 363 段）→ `hls_segment_received`（`ct_class=ts`）→ `player_initialized` → `playback_released`（`reason=stage_dispose`） | `p08b22_events_hls.jsonl`（79 条）、`ui_hls_playing.png`、`ui_diag_records.png` |
| 3 | 关闭诊断，再播另一部影片 | PASS：画面正常，`playback_diag.jsonl` **82 → 82**（含代理事件零新增） | `ui_diag_off_playback.png`、`p08b22_toggle_evidence.txt` |
| 4 | 重新开启 | PASS：`82 → 95` | 同上 |
| 5 | 导出 JSONL | PASS：系统分享面板列出 `MAZHA-playback-diagnostics-20261111-181923.jsonl` | `ui_export_share_sheet.png` |
| 6 | 清空记录 | PASS：108 行 → 文件删除 → 空态「还没有诊断记录」 | `ui_clear_confirm.png`、`ui_after_clear_empty.png` |
| 7 | 回归：观看历史 / Quark 授权 / 聚合搜索 / Dm84 MP4 | PASS：历史条目完好（`ui_history_after_clear.png`）；Quark 仍为 LIANGMINGQI；`AGG summary src=8 hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 n=3 ms=3018`；Dm84 `PLAY probe … 206 video/mp4` + `PLAYER init ok 23:49.828` | `p08b22_regression_search.log`、`p08b22_regression_dm84_mp4.log` |

清空后再播放：`0 → 16` 条新事件（新 sid `3504bc9a`，含 master/variant/segment 与 `playback_released`）→ 记录链路在清空后仍然可用。

---

## 9. APK、保护范围与状态

```
apk      17,125,639 B
sha256   CDCFA38825790A67850E433251A584936E5F194821874BEA3F514F348C6BF04B
install  adb install -r → Success
device   lastUpdateTime 2026-11-11 18:04:17
```

保护范围核对：

```
git diff --stat fe749f8..HEAD -- android/kernel pubspec.yaml spider      → 空
git diff --stat fe749f8..HEAD -- lib/catvod lib/providers/catvod_providers.dart \
    lib/ui/player android/catvod/src/main/java/com/m3catvod/proxy        → 空
```

（本轮只新增诊断管理相关文件与上述 7 处修改；`android/app` 仅 `MainActivity.kt` +2 与 `AndroidManifest.xml` +11 及新增 `ShareBridge.kt`/`res/xml`。）

风险与限制：

- R1 导出使用系统分享面板，具体落点由用户选择；应用侧只保证文件在 `<cache>/exports/` 且下次启动清理。
- R2 `readRecords()` 为同步读文件（≤2 MB 总量），在设备上进入页面无可见卡顿；若未来增大上限需改异步。
- R3 记录页上限 200 条，超出部分不在 UI 展示（文件仍完整，导出为全量）。
- R4 导出内容包含 `cfg`（配置指纹），与 `AGG config ver=` 明文同源，非凭据。
- R5 `shareFile` 在无可用分享目标时会返回 `share_failed`，界面给出中文反馈，不影响其它功能。
