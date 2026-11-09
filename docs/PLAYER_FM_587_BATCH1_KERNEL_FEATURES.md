# PLAYER-FM-587 · Batch 1 实施报告（现有内核能力接入）

- 规划基线：`385d80b`（`docs/PLAYER_FONGMI_587_FEATURE_MIGRATION_PLAN.md`）
- 执行前生产基线：`d0ea0af`（`main`，工作区 clean）
- 设备：SM-W9025（`RFCX61NMQQM`），`com.m3catvod` versionName `0.1.0`
- 本轮范围：Batch 1（音轨读写/切换、视频轨读写/切换、音量入口、面板文案修正、播放错误中文化）
- 未触碰：`proto/media3-engine`（`6466cf1` 未合并）、`video_player` 正式依赖、Quark 授权/转存/直链、`pan_identity.dart`、历史身份与续播、Fold/W25 与方向控制

---

## 一、改动文件

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `lib/ui/player/controller/player_tracks.dart` | 新增 | 轨道只读快照 + 标签/次要信息格式化 + 读取与切换（全部 try/catch 收敛为 `*Error`，不猜第一条） |
| `lib/ui/player/controller/playback_error_text.dart` | 新增 | 播放错误分类：中文摘要 + 保留原始诊断（错误码不丢） |
| `lib/ui/player/panels/player_track_panel.dart` | 新增 | `PlayerTrackSheet`（`part of '../player_view.dart'`）：音轨/视频轨列表、选中态、真实空态 |
| `lib/ui/player/player_view.dart` | 修改 | 引入两个新 controller 与 `part 'panels/player_track_panel.dart';` |
| `lib/ui/player/panels/player_option_sheets.dart` | 修改 | 「更多」面板新增「音轨与清晰度」「音量」两节；能力行文案改为「未接入 + 需原生 Media3 扩展」；`_VolumeRow` 静音 + 滑块 |
| `lib/ui/player/widgets/player_stage.dart` | 修改 | 打开面板前读一次真实轨道；音量变更直接下发内核并落诊断日志；面板返回后按需打开轨道面板 |
| `lib/ui/player/widgets/player_error_view.dart` | 修改 | 正文显示分类摘要，附「诊断：<原始错误>」（caption2，最多 3 行） |
| `test/player_tracks_test.dart` | 新增 | 轨道命名/次要信息/摘要/可切换判定/不猜第一条 |
| `test/playback_error_text_test.dart` | 新增 | Source error、404 vs 403、网络/解码/格式、认不出原样、空串、`4001` 保留错误码 |
| `test/player_more_panel_test.dart` | 新增 | 面板显示内核真实轨道值、静音键 0 ↔ 恢复、滑块产出中间值 |

> 全部 Dart 改动使用 write/edit 工具完成；未使用 PowerShell 文本替换（历史上会把 UTF-8 中文写成 mojibake）。

## 二、行为说明

### 2.1 轨道读取与切换

- 读取入口 `readPlayerTracks(VideoPlayerController?)`：`getAudioTracks()` / `getVideoTracks()`，逐条映射为 `PlayerTrackOption(id,label,selected,detail)`。
- 摘要口径（`PlayerTracks.audioSummary` / `videoSummary`）：`不支持读取` → `读取失败` → `无可用轨道` → 选中项 label → `N 条`；**不把第一条当选中**。
- 切换：`selectAudioTrackById` / `selectVideoTrackById`，视频轨先按 id 从 `getVideoTracks()` 映射回 `VideoTrack` 再调 `selectVideoTrack`，失败只写 `*Error`，不抛到 UI 层。
- UI：`PlayerTrackSheet` 每行 `ValueKey('player-track-<id>')`，radio + label + detail（语言/声道/码率/codec 有才拼）。

### 2.2 音量

- `PlayerMorePanel` 新增 required `volume` / `onVolumeChanged`；`_VolumeRow` 纯本地状态 + `didUpdateWidget` 跟随外部音量，`_apply` 统一 `clamp(0,1)`。
- 静音键 `ValueKey('player-volume-mute')`：当前 >0 时降到 0 并记住原值，再按恢复到原值。
- 滑块 `ValueKey('player-volume-slider')`：`divisions: 20`，右侧百分比文本。
- 舞台侧：`onVolumeChanged` → `_facade.setVolume(_volume)`（立即生效，不关面板），并落 `SOURCE_03_B player.volume value=<0.00>`。

### 2.3 面板文案修正

- 删除旧的「音轨：未知」能力行；改为「音轨与清晰度」两行，值来自内核真实读到的轨道。
- 字幕 → `未接入` + `内核无字幕轨接口，需原生 Media3 扩展`；解码方式 → `未接入` + `内核无可切换的解码档位，需原生 Media3 扩展`；HDR 保持 `未知`（确实没有读取接口）。
- 不再出现「内核不支持」这种和事实不符的措辞（单测断言 `find.textContaining('内核不支持')` 为空）。

### 2.4 播放错误中文化

`describePlaybackError(raw)` 输出 `PlaybackErrorText{summary, diagnostic, kind}`：

| 原始错误特征 | 摘要 |
| --- | --- |
| `source error` / 5xx | 源站没能提供可播放的视频流，换一条线路试试 |
| 404 / 403 / 410 | 分别提示资源不存在 / 无权访问 / 已失效 |
| `UnrecognizedInputFormat` | 这条线路返回的不是可解析的视频格式 |
| timeout / connection / socket | 网络连接失败或超时，检查网络后点「重试」 |
| decoder / codec / mediacodec | 解码失败（设备可能不支持这个编码） |
| parser / format | 视频格式无法解析 |
| 认不出 | summary = 原始文本，**不编原因**；原文进 `diagnostic` |
| 空串 | 播放器没有给出具体原因 |

`PlayerErrorView` 正文显示摘要；`diagnostic` 与摘要不同时追加「诊断：<原文>」，因此 `Video player had error wx: Source error` 这类信息不会丢。

## 三、验证证据

### 3.1 单元/组件测试（本机）

```
flutter test test/player_tracks_test.dart test/playback_error_text_test.dart \
             test/player_more_panel_test.dart test/pan_identity_test.dart \
             test/history_identity_test.dart
→ 00:02 +25: All tests passed!
```

### 3.2 静态分析

```
flutter analyze lib → 169 issues found. (ran in 21.8s)
```

169 与基线完全一致、0 error（本轮未新增任何 error/warning 级问题）。

### 3.3 真机证据（SM-W9025）

| 项目 | 状态 | 证据 |
| --- | --- | --- |
| 音轨读取 | PASS | 「更多」面板显示 `音轨 1`；点开显示 `音轨 1 / 立体声 · mp4a.40.2`，radio 选中 |
| 视频轨读取 | PASS | 「更多」面板显示 `清晰度 804p（1920×804）`；点开显示 `804p（1920×804）/ avc1.6400`，radio 选中 |
| 面板文案 | PASS | 字幕/解码为「未接入 + 需原生 Media3 扩展」，音轨/清晰度为真实值，无「未知」「内核不支持」 |
| 音量滑块 | PASS（真机） | 面板内拖动 100% → 35%，界面与数值同步变化；`onVolumeChanged` 直连 `_facade.setVolume` |
| 静音键 | PARTIAL | 组件测试覆盖 0 ↔ 恢复原值；真机未复测（见 §3.4） |
| 音轨/视频轨切换 | NOT_TESTED | 本轮测试源（巴士《八仙!》`Dm84/6343.html`）只有 1 条音轨、1 档清晰度，无可切换项；切换函数由单测覆盖 id 映射与错误收敛 |
| 播放错误中文化 | PARTIAL | 13 条单测覆盖分类与保码；真机未构造可控失败源（旧死线路本轮已不可复现） |
| 巴士播放 | PASS | `media3.ready dur=8596394`、`pos` 持续增长、`buffering=false playing=true` |
| 历史落库 | PASS | `history.write site=Dm84 vod=6343.html flag=线路1 pos=… dur=8596394` |
| 失败不污染历史 | PASS | `history.skip reason=pos-zero` 累计 21 条，无 `00:00/00:00` 记录 |
| 夸克入口 | PASS | 我的 → 夸克网盘显示「未登录　重新授权」，面板与卡片正常 |
| Fold/W25 与方向 | PARTIAL | 相关代码零 diff；本次真机经历竖屏 → 播放器横屏（截图 2160×1856）→ 退出回竖屏，播放与落库正常；未做合盖/展开专项矩阵 |

### 3.4 未真机验证的原因（如实记录）

1. **静音键**：`adb shell input tap` 在播放器顶栏/面板上的命中依赖「控制层可见窗口」，而控制层 3 秒自动隐藏；多次自动点击只在面板内部生效，无法稳定点到静音键做前后对比。已用组件测试覆盖 0 ↔ 恢复语义，真机留给人工点按。
2. **轨道切换**：现网可播测试源为单音轨 + 单清晰度，物理上不存在可切换项；正确做法是找一条多音轨/multi-rendition 源，属下一轮补测。
3. **错误中文化**：`Source error` 场景本轮未复现（该线路恢复正常）；未人为断网制造错误，避免污染历史与误判。

## 四、构建与安装

- 命令：`flutter build apk --release --split-per-abi`
- 产物：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
- 大小：**16,953,723 B**
- SHA-256：**`7F3D7B80011E82C40BAEC255DA42A5AC8A0CB7EE19843F0FCBA794AC9F905D4B`**
- 安装：`adb install -r` → `Success`；`am force-stop` 后冷启动验证通过

## 五、边界自查

- 未合并 `proto/media3-engine`；`main` 上 `third_party/` 不存在。
- 未新增播放器依赖，`pubspec.yaml` 未改。
- 未触碰 Quark 授权/转存/直链、`pan_identity.dart`、`quark:file:<fid>` 与历史身份逻辑（相关测试 9/9 仍通过）。
- 未改缓冲参数、未改 `video_player` 依赖、未引入 MPV。
- 未清用户数据、未重启设备（仅 `am force-stop` 重启应用进程）。

## 六、下一轮建议（待审核后执行）

1. 找一条多音轨或 multi-rendition 的 m3u8 做切换真机对照（含切换后 `pos` 不中断）。
2. 用可复现的死线路补「错误中文 + 诊断原文」真机截图。
3. 人工点按静音键补真机前后对比。
4. 补 Fold/W25（合盖/展开）与方向控制的 Batch 1 专项回归。
