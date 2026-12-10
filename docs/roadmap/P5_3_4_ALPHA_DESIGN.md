# P5-3-4-α：清晰度 / 多码率面板设计（只读取证，不含实现）

> 基线 `5306d95fe578d1cb9f31b0997ba64e70d02f0e6f`。本文件是**设计阶段**产物：
> 不含任何生产代码、测试、依赖、锁文件改动；未在真机上验证的结论一律标 **NOT TESTED**。

## §0 结论速览

| 问题 | 结论 | 等级 |
|---|---|---|
| 能否读到 HLS 的码率阶梯 | 能。media3 把同一媒体类型的全部变体放进**一个自适应 `TrackGroup`**，插件展平成 `VideoTrack` 列表，`id = "groupIndex_trackIndex"` | PASS（源码 + 字节码证据） |
| 能否读到「当前选中档」 | 能。`Tracks.Group.isTrackSelected(int)`；插件 `getVideoTracks()` 逐档写入 `isSelected` | PASS |
| 能否手动切到指定档 | API 存在（`selectVideoTrack(VideoTrack)`），但**返回 ≠ 成功**：内部等待事件，**5 秒超时只打日志不抛异常** | PARTIAL（需回读复核） |
| 能否恢复 ABR | 能。`selectVideoTrack(null)` → Java `enableAutoVideoQuality()` → `clearOverridesOfType(TRACK_TYPE_VIDEO)`，**只清视频项** | PASS（语义），真机未验 NOT TESTED |
| 换档会不会被内核破坏 | 会走特殊分支：尺寸变化时禁用/重启用渲染器 + `seekTo` + 恢复播放，固定 `150ms` 延迟 | PARTIAL（需 UI 兜住这 150ms） |
| 现有 MAZHA 有无清晰度入口 | 无。`ref_more_sheet` 九行里没有清晰度，HUD 的 quality 恒 disabled 且在死代码里 | PASS（缺口确认） |
| 能否标注 HDR / 位深 | 不能。media3 `Format.colorInfo` 存在，但 **Flutter 插件完全不透出**（插件源码 `hdr`/`color` 命中 0） | NOT TESTED（能力缺失） |
| DASH / MP4 / MPV | DASH 依赖在但应用未走；MP4 单档；仓库**无 mpv/media_kit** | 矩阵见 §9 |

## §1 基线、范围与只读边界

- `HEAD = origin/main = git ls-remote = 5306d95`，ahead/behind `0/0`，`git status --short` **23 行**（P9 未提交改动，本阶段未触碰）。
- 本阶段**只读**：没有任何 `lib/**`、`test/**`、`pubspec*`、`android/**` 改动。
- 允许的证据来源：仓库内源码、`pub-cache` 里的依赖源码、Gradle 缓存里的 AAR 字节码（`javap`）、`adb` 只读查询。

## §2 依赖版本与 API 证据

`pubspec.yaml:40` 声明 `video_player: ^2.10.0`；`pubspec.lock` 实际解析：

| 包 | 版本 |
|---|---|
| `video_player` | 2.14.1 |
| `video_player_android` | 2.12.2 |
| `video_player_avfoundation` | 2.12.3 |
| `video_player_platform_interface` | 6.9.0 |
| `video_player_web` | 2.4.0 |

`android/app/build.gradle.kts:87-92` 显式锁定 `androidx.media3` 四件（`media3-exoplayer`、`media3-hls`、`media3-datasource`、`media3-common`）为 **1.9.2**；插件侧 `video_player_android-2.12.2/android/build.gradle.kts:57-61` 用 `exoplayerVersion` 引入 `exoplayer / hls / dash / rtsp / smoothstreaming`。仓库内**无** `mpv`、`media_kit`、`fvp`、`better_player`、`chewie`。

Dart 侧（`video_player-2.14.1/lib/video_player.dart`）：

- `class VideoTrack { String id; bool isSelected; String? label; int? bitrate; int? width; int? height; double? frameRate; String? codec; }`
- `Future<List<VideoTrack>> getVideoTracks()`（`:1082`，未初始化/已释放时返回空表）
- `Future<void> selectVideoTrack(VideoTrack? track)`（`:1104`，文档字符串：传 `null` = 清除手动选择、交回自动选择）
- `bool isVideoTrackSupportAvailable()`（`:1128`）
- 核心 `VideoEventType` **没有** track-changed 事件（只有 initialized / completed / buffering* / isPlayingStateUpdate / unknown）→ 上层拿不到「档位已变」推送，只能轮询/回读。

## §3 真实调用链

```
MAZHA 面板（新增）
  └─ readPlayerTracks / selectVideoTrackById      lib/ui/player/controller/player_tracks.dart:162 / :254
       └─ PlayerFacade.controller                lib/ui/player/controller/player_facade.dart:79 / :122
            └─ VideoPlayerController（video_player 2.14.1）
                 └─ video_player_android 2.12.2   MethodChannel: getVideoTracks / selectVideoTrack / enableAutoVideoQuality
                      └─ VideoPlayer.java         video_player_android-2.12.2/android/.../VideoPlayer.java:270 / :309 / :322
                           └─ ExoPlayer + DefaultTrackSelector + TrackSelectionOverride（media3 1.9.2）
                                └─ HlsChunkSource 的单一自适应 TrackGroup（hls 1.9.2）
```

关键 MAZHA 事实：

- controller 只在一处创建：`player_facade.dart:128-129`（`VideoPlayerController.networkUrl`），`:153` 赋值，`:238-254` 释放（先摘监听再 dispose）。
- 现成轨道 API 在 `player_tracks.dart`：`readPlayerTracks`（`:162`）、`selectAudioTrackById`（`:237`）、`selectVideoTrackById`（`:254`）；错误常量 `playerTrackNotReady='player_not_ready'`、`playerTrackExpired='track_expired'`；`canSwitchVideo => videoSupported && video.length > 1`。
- 现成面板：`player_audio_panel.dart`（`PlayerTracksReader` / `PlayerTrackSwitcher` 注入缝，`:49-53`）、`player_track_panel.dart:47/72-74`；`ref_more_sheet.dart` 行序 = 选集 / 画面比例 / 播放速度 / 字幕 / 音轨 / 换线 / 刷新会话 / 重新解析 / 锁定，**无清晰度行**。
- 旧 HUD 的 quality 项恒 `disabledReason: kHudReasonAwaitB3`（`controller/player_hud_actions.dart:101-104`），且整条 HUD 只在死代码里被调用，生产不可达。

## §4 HLS 单自适应组内的真实结构

字节码证据（`media3-exoplayer-hls-1.9.2.aar` → `classes.jar`）：

```
androidx.media3.exoplayer.hls.HlsChunkSource
  private final androidx.media3.common.Format[] playlistFormats;
  private final androidx.media3.common.TrackGroup trackGroup;
  public androidx.media3.common.TrackGroup getTrackGroup();
```

`androidx.media3.common.TrackGroup` 构造只有 `TrackGroup(Format...)` 与 `TrackGroup(String id, Format...)` —— **一个组承载整条码率阶梯**。`Tracks$Group` 的形态：

```
public final int length;
private final TrackGroup mediaTrackGroup;
private final boolean adaptiveSupported;   // 阶梯组 true
private final int[] trackSupport;          // 每档可播性
private final boolean[] trackSelected;     // 每档是否选中
public Format getTrackFormat(int);
public boolean isTrackSelected(int);
public boolean isSelected();               // 组级
public boolean isAdaptiveSupported();
```

对 MAZHA 的含义：

1. 插件 `getVideoTracks()` 把 `groups × tracks` 展平，`VideoTrack.id = "groupIndex_trackIndex"`，因此**组身份可从 id 前缀还原**（`id.split('_')[0]`），面板必须按组归并而不是当成平铺列表。
2. HLS 场景下通常只有**一个**视频组、N 个档位；`canSwitchVideo`（`length > 1`）在 HLS 下为 true，在单码率 MP4 下为 false。
3. 组级 `isSelected()` 与档级 `isTrackSelected(i)` 必须同时成立才算当前档（插件 Java 侧就是这么判的，`ExoPlayerEventListener.java:188-203`）。

## §5 当前选中档的读取方式

沿用内核既有语义，不新增第二套：`Tracks.Group.isSelected()`（组）+ `Tracks.Group.isTrackSelected(i)`（档）。MAZHA 消费侧唯一入口是 `getVideoTracks()` 返回的 `VideoTrack.isSelected`。

- 自动（ABR）模式下，内核仍会选中**一个具体档**，所以 `isSelected` 必然恰有一项为 true —— 面板不能用「无选中」来表达自动模式，必须用「显示当前实际档 + 标记为自动」。
- 回读时机：面板打开时、切换返回后、`Tracks` 变化后（MAZHA 目前无事件源，见 §10.4）。

## §6 手动选择的完整链路（请求 vs 实际成功）

```
用户点某一档
 → 校验：同组、非当前档、非切换中、档可播（trackSupport == FORMAT_HANDLED）
 → 记 epoch/requestId，UI 进入 switching(targetId)
 → selectVideoTrackById(controller, targetId)          // 内部 getVideoTracks() 匹配 id，找不到→playerTrackExpired
      → VideoPlayerController.selectVideoTrack(track)
           → plugin 解析 "g_i" → Java selectVideoTrack(groupIndex, trackIndex)
                · 尺寸变化/无当前视频格式 → 禁用视频类型 → postDelayed 150ms → 重启用 + setOverrideForType + seekTo + 恢复播放 → return
                · 尺寸不变 → 同步 setParameters(setOverrideForType(TrackSelectionOverride(trackGroup, trackIndex)))
           → Dart 侧等待 VideoTrackChangedEvent 且 selectedTrackId == 期望 id，**5s 超时只 debugPrint**
 → 回读 getVideoTracks() → 取 isSelected 档
 → 与期望 id 比对：
      · 相等 → 成功（写入实际档，清 pending）
      · 不等 / 回读仍是旧档 → 失败（qualitySwitchTimeout 或 qualitySwitchRejected）
```

设计要点：

- **绝不把 `await` 返回当成功**。插件 5s 超时是静默的（`android_video_player.dart:446-454`），必须回读。
- `PlayerTracks` 层要把「请求的目标 id」与「内核实际选中 id」分开表达，UI 才可能区分 pending / done / failed。
- 切换期间内核可能短暂处于「视频类型被禁用」状态（150ms 分支），回读**不能**把空表当失败：需要在 `await` 返回后再做一次有界重试（建议 3 次 × 60ms，且总时长 < 1s，仍失败才报 `qualitySwitchTimeout`）。
- 若 `seekTo` 后播放状态被中断，恢复播放属于内核职责（Java 侧已 `play()`）；MAZHA 只做断言式回读，不额外 `play()`，避免双写播放状态。

## §7 ABR 自动模式恢复

路径：`controller.selectVideoTrack(null)` → Dart `:417-427` → `enableAutoVideoQuality()` → Java `:309-317`：

```java
trackSelector.setParameters(
    buildUponParameters().clearOverridesOfType(C.TRACK_TYPE_VIDEO).build());
```

- **只清视频覆盖项**：`DefaultTrackSelector$Parameters.selectionOverrides` 是 `SparseArray<Map<TrackGroupArray, SelectionOverride>>`，以渲染器/轨道类型为键；`clearOverridesOfType(VIDEO)` 不动音频与文本项（`media3-common` 字节码已核对）。
- 因此「恢复自动」不会踩掉用户的音轨/字幕选择 —— 这是设计上可接受的恢复方式。
- 但它是**全局清空视频覆盖**：如果将来引入「最高不超过 1080p」「只允许 H.264」这类视频约束，必须由 MAZHA 在 `clearOverridesOfType` 之后重新施加（`setMaxVideoSize` / `setMaxVideoBitrate` / `setTrackTypeDisabled`）。**当前 MAZHA 未设置任何约束**，故此刻清空是安全的；这条限制写进 §13 遗留。
- 自动模式不做等待（Dart 直接 return），UI 状态应为「已请求自动」+ 延迟回读确认，而不是假装已切到某档。

## §8 面板数据结构与状态机

数据（只从内核派生，不允许 UI 造档）：

```dart
enum PlayerQualityKind { ladder, single, unsupported }

class PlayerQualityLevel {
  final String id;          // "g_i"，可直接喂 selectVideoTrackById
  final int height;         // 来自 VideoTrack.height，null → 0
  final int? width;
  final int? bitrate;
  final String? codec;
  final bool selected;      // 内核 isSelected（自动模式下也恰有一项 true）
  final bool playable;      // trackSupport 可播（当前插件不透出 → 恒 true + NOT TESTED）
}

class PlayerQualityModel {
  final PlayerQualityKind kind;
  final List<PlayerQualityLevel> levels;   // 按 height 降序、同高按 bitrate 降序
  final bool autoSelected;                 // 无手动覆盖时 true（由「是否有 override」推导：当前近似 = 打开面板时未发生过手动切换）
  final String? currentId;                 // isSelected 那一项
  final String? error;                     // player_not_ready / unsupported / …
}
```

状态机（单一字段 `PlayerQualityPhase`）：

```
idle ──open──▶ loading ──ok──▶ ready(kind=ladder|single) ──tap──▶ switching(targetId)
                  └─err─▶ failed(error)                          ├─readback==target─▶ ready(确认)
                                                                 └─超时/不匹配─▶ switchFailed(error, 仍显示旧档)
ready ──tapAuto──▶ restoringAuto ──readback──▶ ready(autoSelected=true)
任意态 ──sourceEpoch++（换源/换集）──▶ stale ──open──▶ loading（丢弃旧结果）
任意态 ──dispose──▶ disposed（所有 in-flight 结果丢地上）
```

约束：`switching` 期间其余档的 tap 忽略（不做队列，避免连点把内核打进 150ms 重置分支叠加）；`switchFailed` 必须保留旧档显示并提供重试。

## §9 协议能力矩阵

| 路径 | 组形态 | 可切换档 | 自动(ABR) | 证据 | 等级 |
|---|---|---|---|---|---|
| HLS（`.m3u8`，master 含多 variant） | 1 组 × N 档（自适应） | 是（`TrackSelectionOverride`） | 是（`TrackGroup` 内自适应） | `HlsChunkSource.playlistFormats` + `TrackGroup(Format...)` | PASS（源码/字节码）；真机 NOT TESTED |
| HLS（media playlist，单码率） | 1 组 × 1 档 | 否（`length == 1`） | 无意义 | 同上 + `canSwitchVideo` 判据 | PASS |
| DASH | 依赖存在（插件带 `media3-exoplayer-dash`），应用侧未构造 DASH 源 | 理论可 | 理论可 | 依赖证据；无 MAZHA 调用点 | NOT TESTED |
| 普通 MP4 | 1 组 × 1 档 | 否 | 否 | `VideoTrack` 单档 | PASS |
| MPV / 其它内核 | 仓库无该内核 | — | — | `pubspec` 无 mpv/media_kit | 不存在 |

面板文案必须按 `kind` 分支：`single` 显示「这个片源只有一档画质」而不是列出唯一档；`unsupported` 显示「当前内核不支持清晰度切换」。

## §10 失败与竞态处理

1. **5 秒静默超时**：`await selectVideoTrack` 可能「正常返回但没切过去」→ 必须回读比对（§6）。
2. **150ms 渲染器重置**：尺寸变化分支会禁用视频类型 → 短暂无视频格式。回读要有界重试，不能立刻判失败，也不能无限等。
3. **连点**：同一时刻只允许一个 in-flight 请求；`switchEpoch` 自增，晚到的回读结果直接丢弃。
4. **Tracks 变化无事件**：核心层没有 track-changed 事件，MAZHA 拿不到推送。设计上采用「打开时读 + 切换后读 + 播放位置变化节流回读（≥1s）」三处采样，**不引入轮询定时器**。
5. **换源 / 换集**：`PlayerView` 已有 `_sessionEpoch`（切集时自增）。清晰度面板必须绑定该 epoch；epoch 变化 → 面板 phase 置 `stale`，旧回读结果丢弃，不残留上一源档位。
6. **播放器销毁**：`dispose` 后 `controller == null`，所有回读返回 `player_not_ready`；面板侧必须 `mounted` 守卫 + 丢弃结果，不弹错。
7. **组变化**（HLS 变体切换导致组重建）：回读到的 `id` 前缀可能变化 → 匹配失败按 `qualitySwitchRejected` 处理，重新加载阶梯。
8. **失败不伪造成功**：任何「未回读确认」的路径都不得把目标档标成 selected。

## §11 测试方案

单元（`test/`，沿用 `player_audio_panel` 的注入缝，不碰真实插件）：

1. `PlayerQualityModel` 归并：同组多档聚成一个 ladder；按 height/bitrate 排序；单档 → `single`。
2. 当前档识别：`isSelected` 唯一项 → `currentId`；两项都 true（异常数据）→ 取 height 最大并记诊断。
3. 状态机：idle→loading→ready；loading 失败→failed；tap→switching；回读相等→ready；回读不等→switchFailed 且旧档仍 selected。
4. 连点：两次 tap 只产生一次 switcher 调用（第二次被忽略）。
5. 150ms 分支模拟：switcher 第一次返回旧档、第二次返回目标档 → 整体判成功（有界重试生效）。
6. 5s 超时语义：switcher 永远返回旧档 → switchFailed(timeout)，UI 不显示成功。
7. ABR 恢复：tapAuto 调用 `selectVideoTrack(null)` 等价缝 + 回读 → autoSelected true。
8. epoch：切换中触发 sourceEpoch++ → 结果丢弃，面板转 stale。
9. dispose：回读期间面板被销毁 → 不抛、不 setState。
10. 空/不支持：`getVideoTracks` 抛错 → failed 带原因；`video.length == 1` → single 文案。

守卫（源码级）：

11. 面板不得自建 `VideoTrack` 或写死档位表（`track_text.dart` 之外不得出现 `h)p` 之类格式化）。
12. 不得新增第二套播放状态机：只允许调用 `readPlayerTracks/selectVideoTrackById/selectVideoTrack(null)`。
13. P9 回归：贴有 P9 标记的 hunk 不得进入本阶段提交（提交前 `git diff --cached | grep` 判据）。

集成/真机（见 §12）：补齐 `flutter test --concurrency=1` + `flutter analyze lib --no-pub`。

## §12 真机验收标准（Fold6 SM-W9025 / Android 15）

必须全部满足才算 PASS：

1. 打开清晰度面板：显示真实阶梯（高度 + 码率），当前档带 selected 语义（读屏可播报）。
2. 选低档：面板显示 pending → 回读确认后 selected 移到该档；**播放器时长/位置不发生跳变**（若发生，记录为 150ms 分支副作用）。
3. 选回 ABR：显示「自动」，且下一个采样点显示的档可以随网络变化（至少记录两次不同采样）。
4. 单档 MP4 源：显示「只有一档画质」，不出现可选列表。
5. 无网络/解析失败源：显示错误态 + 重试，不显示空列表当成功。
6. Logcat 里出现 `Timed out waiting for video track selection event` 时，UI 不得显示成功（构造一次弱网/异常源）。
7. 换集后重开面板：档位来自新源，无上一源残留。
8. 深色/浅色、字体放大 1.3×、Reduce Motion 下布局不破、动效降级。
9. 截图 + `adb shell dumpsys media.metrics`（如可得） + 时间戳。

未覆盖即标 NOT TESTED：外屏、半折叠、横屏 PiP、DASH 源。

## §13 未解决问题

1. **HDR/位深不可标**：media3 `Format.colorInfo` 存在，但插件不透出（`hdr`/`color` 命中 0）→ 面板不得显示 HDR 标签；HDR 能力另立阶段（P5-3-4-γ）。
2. **`trackSupport` 不透出**：插件不复刻 `getTrackSupport(i)`，MAZHA 无法在 UI 上标「这档设备播不了」。设计里先用「可播 = true」并在切换失败时兜底提示。
3. **自动模式识别**：插件不透出「当前是否有视频 override」，`autoSelected` 目前只能由 MAZHA 自己的操作历史推导（点了自动 → true；点了具体档 → false）。首次打开面板时按「无历史 = 自动」处理。**这是近似，需要 β 阶段用回读 + 位置采样间接验证。**
4. **Tracks 变化无事件源**：见 §10.4，只能采样；若 β 阶段发现档位被内核自行改动而 UI 未刷新，需评估是否要求上游插件暴露事件（不在本仓库范围）。
5. **DASH 路径未验证**：应用当前不构造 DASH 源，矩阵里只能标 NOT TESTED。
6. **150ms 分支的 seek 副作用**：Java 侧换档后会 `seekTo(savedPosition)`；对直播/低延迟源可能造成可感知跳变，真机未验 NOT TESTED。

## §14 证据复现命令

```powershell
# 依赖版本
Select-String -Path pubspec.lock -Pattern "video_player" -Context 0,3
Select-String -Path android/app/build.gradle.kts -Pattern "media3"

# 插件 Dart 侧语义（5s 静默超时 / null=自动）
$p="C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\video_player_android-2.12.2\lib\src\android_video_player.dart"
(Get-Content $p -Encoding utf8)[417..479]

# 内核 Java 侧（150ms 分支 / clearOverridesOfType / isTrackSelected）
$j="C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\video_player_android-2.12.2\android\src\main\java\io\flutter\plugins\videoplayer\VideoPlayer.java"
Select-String -Path $j -Pattern "enableAutoVideoQuality|TrackSelectionOverride|postDelayed|isTrackSelected"

# media3 结构（自适应组 / 选中语义）
javap -p -classpath <media3-common-1.9.2/classes.jar> 'androidx.media3.common.Tracks$Group'
javap -p -classpath <media3-exoplayer-hls-1.9.2/classes.jar> androidx.media3.exoplayer.hls.HlsChunkSource
```
