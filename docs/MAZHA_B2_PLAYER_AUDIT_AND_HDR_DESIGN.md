# B2-1 / B2-3 — 播放器能力增量审计与 HDR 设计（未动 UI）

基线 `98e2b53`。**本文件只做 B2 要求的第一、三步（审计 + HDR 设计），B2-2 的 HUD 改造尚未开始**（见 §5）。

## 1. 播放能力现状（增量，不重复历史审计）

| 能力 | 现状 | 判定 |
|---|---|---|
| 播放内核 | Android Media3/ExoPlayer（`android/` 侧经 `PLAYER page create` 日志确认已建实例）；Flutter 侧只做 UI 与状态映射 | 已实现 |
| 音轨读取 | `lib/ui/player/controller/player_tracks.dart`：`PlayerTracks{audio[],video[]}`、`currentAudio/currentVideo`、`readPlayerTracks(...)` | **只有底层读取** |
| 音轨切换 | 全仓无 `setTrack` / `selectTrack` / `trackId` 选择调用；`player_track_panel.dart` 只渲染与展示 | **尚未实现（UI 无真实切换）** |
| 视频轨道 / 清晰度信息 | 同上，`PlayerTracks.video` 可读；但站源侧只有 `EpisodeQuality{original,standard,unknown}`（`lib/catvod/catvod_models.dart:34-54`），是**线路命名**概念，不是播放中码率切换 | 部分 |
| HDR 元数据 | `git grep -i hdr -- lib` 只有两处：`lib/catvod/catvod_repository.dart:975` 的 `'hdr=${content.header.length}'` 与 `lib/catvod/media_plan.dart:97` 的 `hdr=${headers.length}` —— **都是 HTTP 头数量，与 HDR 无关** | **尚未实现** |
| 设备 HDR 输出能力 | 无任何 `Display.HdrCapabilities` / `displaySupportsHdr` 桥接 | **尚未实现** |
| 色调映射 | 无 tone mapping 开关或状态 | **尚未实现** |
| 刷新播放（重取同地址） | `lib/catvod/playback_recovery.dart`：刷新与重新解析**分离**，`:242` 有次数+时间预算 | 已实现 |
| 重新解析（让源重给地址） | `playback_recovery.dart:211`、失败策略 `:330-368`（403/404/410 → 先重解析再换线） | 已实现 |
| 「自适应」 | 播放器里的「自适应」= **画面比例** `aspectLabel`（`player_portrait_layout.dart:23/216`），不是码率自适应 | **语义不同，需在 UI 文案上区分** |
| 上一集 / 下一集 | `lib/ui/player/widgets/player_episode_logic.dart` + 播放队列在 `player_view.dart` 内维护 | 已实现 |
| HUD 顶部控件 | `player_portrait_layout.dart:205` 注释即写明「返回 + 片名/次级信息 + 比例 + 选集 + 控制层锁定」，与 B2 要求（竖屏非全屏只留全屏；全屏右上更多+锁定）冲突 | 待改造（B2-2） |

## 2. HDR 六态设计（B2-3）

不合并成真假按钮，按 MM `DecoderRenderersFactory.java:412/443-445` 的两层判断扩展为六态：

| 状态 | 判定依据 | UI 文案 | 可操作性 |
|---|---|---|---|
| `sdr` | 轨道 `ColorInfo.isTransferHdr == false` | 非 HDR | 不可点 |
| `hdrActive` | 轨道 HDR 且设备支持且当前输出为直通 | HDR 输出中 | 可点（切换为兼容输出） |
| `hdrToneMapped` | 轨道 HDR 但走调色 | HDR → 色调映射 | 可点（切回直通） |
| `kernelUnsupported` | 内核未上报 HDR 元数据 | 内核不支持 HDR | 不可点 |
| `displayUnsupported` | 轨道 HDR、`displaySupportsHdr == false` | 屏幕不支持 HDR | 不可点 |
| `probeFailed` | 探测异常/超时 | HDR 状态未知 | 不可点（带重试入口在「更多」） |

## 3. B3 需要的接口（本次不实现，不得伪造）

1. `PlayerTracks` 增 `hdr: TrackHdrInfo?`（transfer / bitDepth / colorSpace）。
2. Kotlin `HdrProbe`：`Display.getHdrCapabilities()` + `MediaCodecInfo` 能力，经 MethodChannel `m3catvod/player` 暴露 `hdrCapabilities()`。
3. 内核侧 `setToneMapping(bool)` + `currentToneMapping` 状态回调。
4. `selectTrack(type, id)` 与 `currentTrack` 回调，供音轨/清晰度使用。

## 4. 与 B2-2 的关系

B2 的八项底部操作里：**刷新播放 / 上一集 / 下一集 / 重新解析**已具备真实调用链，可直接接线；**音轨 / 清晰度 / HDR** 目前无真实切换能力，按任务书要求**不得伪造**，UI 只能显示真实状态（`readPlayerTracks` 的当前音轨、`EpisodeQuality`、HDR 未知）并标注不可用原因；**自适应**必须标明是「画面比例」而非码率自适应。

## 5. 本轮状态

| 任务 | 状态 |
|---|---|
| B2-1 能力审计 | **PASS**（上表，全部带 file:line） |
| B2-3 HDR 设计 | **PASS（设计）**，实现依赖 B3 接口 |
| B2-2 HUD 改造 | **NOT STARTED**：`player_portrait_layout.dart:205/216`、`player_top_controls.dart`、`player_bottom_controls.dart` 均未修改 |

未修改任何播放器文件，保护面 diff 为空；未进 B3。
