# P5-3-4-α：清晰度 / 多码率面板设计（只读取证，不含实现）

> 基线 `5306d95fe578d1cb9f31b0997ba64e70d02f0e6f`（初版）；**R1 补充**基线 `8069e63dfccd4c9aaae51348a1755cf2463c245f`。
> 本文件是**设计阶段**产物：不含任何生产代码、测试、依赖、锁文件改动；未在真机上验证的结论一律标 **NOT TESTED**。
>
> R1 只补三个问题（§5.1 三态、§6.1/§6.2 事件分层、§9 DASH 依赖树），并据此修订 §8 模型、§11 用例、§13 遗留；**原能力判定未被上调**。

## §0 结论速览

| 问题 | 结论 | 等级 |
|---|---|---|
| 能否读到 HLS 的码率阶梯 | 能。media3 把同一媒体类型的全部变体放进**一个自适应 `TrackGroup`**，插件展平成 `VideoTrack` 列表，`id = "groupIndex_trackIndex"` | PASS（源码 + 字节码证据） |
| 能否读到「当前选中档」 | 能。`Tracks.Group.isTrackSelected(int)`；插件 `getVideoTracks()` 逐档写入 `isSelected` | PASS |
| 能否手动切到指定档 | API 存在（`selectVideoTrack(VideoTrack)`），但**返回 ≠ 成功**：内部等待事件，**5 秒超时只打日志不抛异常** | PARTIAL（需回读复核） |
| 能否恢复 ABR | 能。`selectVideoTrack(null)` → Java `enableAutoVideoQuality()` → `clearOverridesOfType(TRACK_TYPE_VIDEO)`，**只清视频项** | PASS（语义），真机未验 NOT TESTED |
| 能否分清「自动 / 手动 / 未知」 | **不能**从插件读；框架侧数据存在（`TrackSelectionParameters.overrides` 是 `public final`），但插件不透出 → 应用侧默认 `unknown` | PARTIAL（详见 §5.1） |
| 换档「成功」如何判定 | 必须分四层：请求接受 → 事件接收 → **回读确认** → 失败；插件的事件不外露给应用 | PASS（语义），见 §6.1/§6.2 |
| 换档会不会被内核破坏 | 会走特殊分支：尺寸变化时禁用/重启用渲染器 + `seekTo` + 恢复播放，固定 `150ms` 延迟 | PARTIAL（需 UI 兜住这 150ms） |
| 现有 MAZHA 有无清晰度入口 | 无。`ref_more_sheet` 九行里没有清晰度，HUD 的 quality 恒 disabled 且在死代码里 | PASS（缺口确认） |
| 能否标注 HDR / 位深 | 不能。media3 `Format.colorInfo` 存在，但 **Flutter 插件完全不透出**（插件源码 `hdr`/`color` 命中 0） | NOT TESTED（能力缺失） |
| DASH | 原生链路**已审计**（R2）：插件走 `DefaultMediaSourceFactory` + 反射加载 `DashMediaSource$Factory`；命中条件是 `.mpd` 扩展名或 `application/dash+xml`；MAZHA 只对 HLS 传 `formatHint`，`.mpd` 靠扩展名推断；APK 内含该 Factory。轨道层与 HLS 同构；播放/切档/ABR 真机未验 | 源码 PASS / 真机 NOT TESTED（详见 §9.1） |
| MP4 / MPV | MP4 单档；仓库**无 mpv/media_kit** | 矩阵见 §9 |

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

## §5.1 自动 / 手动 / 未知三态：证据来源与可信度（R1 补充）

### 5.1.1 插件到底透出什么（Dart 公开 API 全集）

`video_player-2.14.1/lib/video_player.dart` 的全部轨道接口：

| 行 | 签名 |
|---|---|
| `:1033` | `Future<void> selectAudioTrack(String trackId)` |
| `:1060` | `bool isAudioTrackSupportAvailable()` |
| `:1082` | `Future<List<VideoTrack>> getVideoTracks()` |
| `:1104` | `Future<void> selectVideoTrack(VideoTrack? track)` |
| `:1128` | `bool isVideoTrackSupportAvailable()` |

`messages.g.dart` 的 pigeon 通道也只有 `getVideoTracks / selectVideoTrack(groupIndex,trackIndex) / enableAutoVideoQuality`（外加音频同名三件）——**没有** `getTrackSelectionParameters`、`getSelectionOverrides`、`hasVideoOverride` 一类读取接口。插件源码里 `override` 仅出现在注释（`android_video_player.dart:419/424`）与 `@override` 注解，**没有**任何策略状态读取。

结论：**「当前视频选择策略是自动还是手动」在应用层不可读**。`VideoTrack.isSelected` 只回答「此刻哪个档被选中」，与「这份选择来自 ABR 还是来自 override」正交——ABR 选中档同样会 `isSelected=true`。

### 5.1.2 框架侧数据其实存在（只是没桥接）

media3 1.9.2（`media3-common` 字节码，`javap -p`）：

```
androidx.media3.common.TrackSelectionParameters
  public final ImmutableMap<TrackGroup, TrackSelectionOverride> overrides;   // ← public
  public final ImmutableSet<Integer> disabledTrackTypes;                     // ← public
androidx.media3.common.Player
  public abstract TrackSelectionParameters getTrackSelectionParameters();
  public abstract void setTrackSelectionParameters(TrackSelectionParameters);
androidx.media3.exoplayer.trackselection.DefaultTrackSelector
  public DefaultTrackSelector$Parameters getParameters();
  public boolean hasSelectionOverride(int, TrackGroupArray);
  public SelectionOverride getSelectionOverride(int, TrackGroupArray);
```

即：`player.getTrackSelectionParameters().overrides` 理论上足以判定「是否存在视频 override」；`DefaultTrackSelector` 还有 `hasSelectionOverride(rendererIndex, TrackGroupArray)`。**但这条链路在 MAZHA 侧完全没有出口**（插件不转发），本阶段不实现，仅登记为最小桥接需求（§13.7）。

### 5.1.3 三态模型（应用侧唯一诚实的表达）

```dart
enum PlayerQualitySelectionMode {
  automatic,  // 有证据表明视频轨道处于自动选择策略
  manual,     // 有证据表明存在有效的视频手动 override
  unknown,    // 无法从内核/插件可靠读取
}

enum PlayerQualityModeEvidence {
  kernelApi,   // 由内核 API 直接读出（overrides/disabledTrackTypes）——当前不可用
  requestEcho, // 只证明「我们发过这个请求」，不证明当前策略
  operationHistory, // 只由本会话操作序列推导（最弱）
  none,
}
```

可信度规则（**禁止**的推导全部列出）：

| 输入 | 允许的结论 | 理由 |
|---|---|---|
| `TrackSelectionParameters.overrides` 中无 video 组 | `automatic`（evidence=`kernelApi`） | 需桥接；当前不可用 |
| `overrides` 中有 video 组 | `manual`（evidence=`kernelApi`） | 同上 |
| 我们刚 `await selectVideoTrack(track)` 且回读确认 | `manual`（evidence=`requestEcho`） | 只到「我们设过」，若之后换源/组重建可能失效 |
| 我们刚调用 `selectVideoTrack(null)` | 只能写 `lastModeRequest=auto`；**不得直接写 `automatic`** | 清空成功与否不可读，且 `overrides` 可能本来就为空 |
| 「某一档 `isSelected == true`」 | **不得**据此判断 manual 或 automatic | ABR 也选中具体档 |
| 「上次点了哪一项」 | **不得**单独作为模式依据 | 换源/组重建/销毁都会失效 |
| 首次打开面板 | `unknown` | 没有证据就不猜 |

因此：`selectedLevel`（当前实际档，来自 `isSelected`）**必须独立保存**，绝不与 mode 混用；mode 单独带 `evidence`；UI 在 `unknown` 时**不显示**「自动/手动」标签，只显示当前档与码率。

失效条件（任一发生即把 mode 降回 `unknown`，除非能拿到 `kernelApi` 证据）：换源 / 换集（`_sessionEpoch++`）/ player 重建 / 组重建（`id` 前缀变化）/ 控制器 dispose。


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

## §6.1 四层判定：请求接受 / 事件接收 / 回读确认 / 失败（R1 补充）

| 层 | 在哪里发生 | MAZHA 可见性 | 能证明什么 |
|---|---|---|---|
| `requestAccepted` | `await controller.selectVideoTrack(track)` 正常返回 | **可见** | 仅证明「请求被内核接受并已下发」，也涵盖 5s 超时后的静默返回 |
| `trackEventReceived` | 插件内 `VideoTrackChangedEvent` 完成 completer | **不可见**（不外露） | 插件内部用来提前结束等待；对应用无信息 |
| `trackReadbackConfirmed` | `getVideoTracks()` 中目标 id 的 `isSelected == true`（有界重试后） | **可见** | 内核此刻确实选中该档 → **唯一允许 UI 显示成功**的依据 |
| `switchFailed` | 超时/目标不存在/组变化/回读始终不匹配 | 可见 | 需要给出可重试的错误，并保留旧档显示 |

补充规则（R1 新增）：

- `requestAccepted` 与 `trackEventReceived` **都不得**映射成 UI 成功态；它们是「进行中」的唯一合理解释。
- 事件缺失（例如 HLS 组未变、内核认为无需重新选择）**不等于失败**：必须走进有界回读（3×60ms，总 < 1s），仍不匹配才判 `switchFailed`。
- 目标 id 在回读时不存在（组重建）→ `qualitySwitchRejected` + 重新加载阶梯，而不是 `timeout`。
- 回读结果必须带 `epoch`；跨 epoch 的结果一律丢弃（换源/换集/销毁）。

## §6.2 `VideoTrackChangedEvent` 的真实来源与语义（R1 补充）

追踪链（每条带文件与行号）：

1. **定义**：`video_player_android-2.12.2/lib/src/messages.g.dart:309` → `class VideoTrackChangedEvent extends PlatformVideoEvent`，字段 `String? selectedTrackId`（可空）。
2. **Java 发出点**：`android/.../VideoPlayerEventCallbacks.java:73-75`
   ```java
   public void onVideoTrackChanged(@Nullable String selectedTrackId) {
     eventSink.success(new VideoTrackChangedEvent(selectedTrackId));
   }
   ```
3. **上游触发**：`ExoPlayerEventListener.java:147-155`（`onTracksChanged`）→ 调用 `findSelectedVideoTrackId(tracks)`（`:188-203`）算出 `groupIndex_i` 后再发。**因此事件携带的 id 是「那一刻内核 `Tracks` 里实际被选中的档」**，不是请求参数、不是目标档。
4. **Dart 消费**：`android_video_player.dart:583-596` 只在「有等待者 && 未完成 && `event.selectedTrackId == _expectedVideoTrackId`」时 `complete()`；其余事件被丢弃。**该事件不会转成 `VideoEvent` 交给应用**（核心 `VideoEventType` 无 track 类型）。
5. **时序**：发生在 ExoPlayer 的 `onTracksChanged` 之后（override 生效 → 轨道重建 → 回调）。所以「事件到了」≈「内核已按新参数重建轨道」，但**仍不等于**「目标档被选中」——ABR 可能在同一次重建里选了别的档；必须回读。
6. **超时行为**：`android_video_player.dart:446-454`，`Future.timeout(5s, onTimeout: debugPrint(...))` —— **只打日志，不抛异常**，`finally` 清掉等待状态。
7. **自动模式恢复**：`selectVideoTrack(null)` 走 `:417-427`，**不注册 completer**（源码注释 `:589-590` 明示 auto 事件不会被匹配），因此自动恢复**不会**产生可等待的事件；恢复后的档位变化只能靠回读/采样发现。
8. **覆盖面**：`onTracksChanged` 也会因初次 prepare、ABR 内部换档、组重建而触发 → 同一次用户点击理论上可能收到 0..N 次事件，**不能把事件次数当成功计数**。

结论（写进实现约束）：

- 事件层属于**插件内部**，MAZHA 既看不到也数不到；文档与代码里**不得**把它称作「切换成功事件」。
- UI 成功的唯一判据是 `trackReadbackConfirmed`（§6.1）。
- 「等 5 秒没报错」既不证明成功也不证明失败——这正是原设计强调回读的原因，R1 把它固化为四层模型。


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
  final PlayerQualitySelectionMode mode;   // automatic / manual / unknown（R1：不再用 autoSelected）
  final PlayerQualityModeEvidence modeEvidence; // kernelApi / requestEcho / operationHistory / none
  final String? selectedLevelId;           // 当前实际档（isSelected 那一项），与 mode 完全解耦
  final String? error;                     // player_not_ready / unsupported / …
}
```

> R1 修订：原 `bool autoSelected` 删除。理由——`isSelected` 与「是否自动」正交（§5.1.1），
> 布尔字段会把两件事压成一个，必然产生「自动却是手动」的错误显示。`selectedLevelId` 必须独立保存。

状态机（单一字段 `PlayerQualityPhase`）：

```
idle ──open──▶ loading ──ok──▶ ready(kind=ladder|single) ──tap──▶ switching(targetId)
                  └─err─▶ failed(error)                          ├─readback==target─▶ ready(确认)
                                                                 └─超时/不匹配─▶ switchFailed(error, 仍显示旧档)
ready ──tapAuto──▶ restoringAuto ──回读──▶ ready(mode=unknown 或 automatic[仅 requestEcho], selectedLevelId=回读档)
任意态 ──sourceEpoch++（换源/换集）/ 组重建 / 玩家重建 ──▶ stale（mode→unknown）──open──▶ loading（丢弃旧结果）
任意态 ──dispose──▶ disposed（所有 in-flight 结果丢地上）
```

约束：`switching` 期间其余档的 tap 忽略（不做队列，避免连点把内核打进 150ms 重置分支叠加）；`switchFailed` 必须保留旧档显示并提供重试。
`unknown` 模式下 UI 不渲染「自动/手动」标签，也不高亮任何「自动」行；只显示当前档与码率（§5.1.3）。

## §9 协议能力矩阵

| 路径 | 组形态 | 可切换档 | 自动(ABR) | 证据 | 等级 |
|---|---|---|---|---|---|
| HLS（`.m3u8`，master 含多 variant） | 1 组 × N 档（自适应） | 是（`TrackSelectionOverride`） | 是（`TrackGroup` 内自适应） | `HlsChunkSource.playlistFormats` + `TrackGroup(Format...)` | PASS（源码/字节码）；真机 NOT TESTED |
| HLS（media playlist，单码率） | 1 组 × 1 档 | 否（`length == 1`） | 无意义 | 同上 + `canSwitchVideo` 判据 | PASS |
| DASH（`.mpd`） | 1 组 × N 档（每个 AdaptationSet 一个 `TrackGroup`，Representation 为档）——**结构推断，真机未验** | 理论可切（`TrackSelectionOverride`，与 HLS 同一 API） | 理论可恢复（`clearOverridesOfType(VIDEO)`） | 原生链路：`HttpVideoAsset.java:40-81` → `TextureVideoPlayer.java:60-82` → `VideoPlayer.java:84-85` → `DefaultMediaSourceFactory`（反射 `DashMediaSource$Factory`）；APK dex 含该类（§9.1） | **B1/B2 PASS（源码）；B3 PARTIAL；B4 真机 NOT TESTED** |
| 普通 MP4 | 1 组 × 1 档 | 否 | 否 | `VideoTrack` 单档 | PASS |
| MPV / 其它内核 | 仓库无该内核 | — | — | `pubspec` 无 mpv/media_kit | 不存在 |

> R1 修订：原表述「DASH 依赖在但应用未走」已精确化为——**dash 是插件带来的传递依赖，不是 app 的直接依赖**；
> media3 框架支持 DASH **不等于** MAZHA 具备 DASH 播放能力：本仓库没有任何 `.mpd` 构造、没有 DashMediaSource 调用、
> 也没有 DASH 相关测试或真机证据。故 DASH 一律 `NOT TESTED`，面板不得为 `.mpd` 源承诺任何清晰度行为。
>
> **R2 修订**：R1 只查到「依赖在、构造链无」，**没有**沿原生代码审计。R2 已把链路查穿（§9.1）：链路是
> **「插件默认工厂 + 反射模块发现 + 扩展名/MIME 推断」**，不是「MAZHA 显式构造」。因此「0 处构造」并不等于不可用，
> 也不等于可用——真机 B4 仍 `NOT TESTED`。上面的 `NOT TESTED` 只用于**播放行为**，B1/B2 已可判 PASS。

### §9.1 DASH 原生链路审计（R2 补充）

审计对象：`video_player_android-2.12.2`（pub 缓存实际版本）+ `media3 1.9.2`（Gradle 缓存 AAR 的 `classes.jar` 字节码）。

| # | 审计问题 | 结论 | 证据（文件:行） |
|---|---|---|---|
| 1 | 插件创建 ExoPlayer 的入口 | `VideoPlayerPlugin.create` → `TextureVideoPlayer.create(context, events, surfaceProducer, asset, options)` | `...\videoplayer\VideoPlayerPlugin.java:105-124`；`texture\TextureVideoPlayer.java:48-84` |
| 2 | ExoPlayer 实例创建与配置 | `new ExoPlayer.Builder(context)`（可选 `DefaultLoadControl`）→ `.setTrackSelector(new DefaultTrackSelector(context))` → `.setMediaSourceFactory(asset.getMediaSourceFactory(context))` | `TextureVideoPlayer.java:60-82`（平台视图同构：`platformview\PlatformViewVideoPlayer.java:60-81`） |
| 3 | MediaSource.Factory 的实际创建 | 由 asset 子类给：HTTP 为 `new DefaultMediaSourceFactory(context).setDataSourceFactory(new DefaultDataSource.Factory(context, DefaultHttpDataSource.Factory))` | `HttpVideoAsset.java:76-81` |
| 4 | 是否使用 DefaultMediaSourceFactory | **是**（HTTP/本地/RTSP 各自返回；HTTP 即默认工厂） | `HttpVideoAsset.java:18/80`、`LocalVideoAsset.java:26`、`RtspVideoAsset.java:30` |
| 5 | MediaItem 构造与 MIME 传递 | `new MediaItem.Builder().setUri(assetUrl)`；**只有 `formatHint` 非空才 setMimeType**：SMOOTH→`application/vnd.ms-sstr+xml`、DYNAMIC_ADAPTIVE→`application/dash+xml`、HTTP_LIVE→`application/x-mpegURL` | `HttpVideoAsset.java:40-58`；hint 来源 `VideoPlayerPlugin.java:134-148`；Dart 映射 `android_video_player.dart:301-306` |
| 6 | URI 能否进默认工厂 | 能：构造里 `exoPlayer.setMediaItem(mediaItem); exoPlayer.prepare();` | `VideoPlayer.java:84-85` |
| 7 | DASH 模块是否在运行时 classpath | 在（`:video_player_android` 传递依赖 `media3-exoplayer-dash:1.9.2`）；**release APK 的 `classes.dex` 含 `Landroidx/media3/exoplayer/dash/DashMediaSource$Factory;` 与反射字符串 `media3.exoplayer.dash`** | R1 依赖树；R2 dex 字节串扫描 |
| 8 | 默认工厂如何识别 DASH | `createMediaSource` → `Util.inferContentTypeForUriAndMimeType(uri, mimeType)` → `DelegateFactoryLoader.getMediaSourceFactory(int)`；该 loader 以**反射按名加载** `androidx.media3.exoplayer.dash.DashMediaSource$Factory`（同法加载 SS/HLS/RTSP）；未识别抛 `IllegalArgumentException("Unrecognized contentType:")` | `javap -p -c`：`ldc "androidx.media3.exoplayer.dash.DashMediaSource$Factory"`、`maybeLoadSupplier`、常量 `Unrecognized contentType:` |
| 9 | `.mpd` 与 `application/dash+xml` 各怎么处理 | 两者都映射到 `C.CONTENT_TYPE_DASH = 0`：`inferContentTypeForExtension` 对 `"mpd"`（先 `Ascii.toLowerCase`）`iconst_0`；`inferContentTypeForUriAndMimeType` 对 `application/dash+xml` 也 `iconst_0`；MIME 为 null 时**先看扩展名** | `javap -p -c androidx.media3.common.util.Util`；`C.CONTENT_TYPE_DASH = 0 / SS=1 / HLS=2 / RTSP=3 / OTHER=4` |
| 10 | 有无显式 DASH 分支 / 专用工厂 / 自定义 MediaSource | 插件内**没有**：Java 侧仅 `getMediaSourceFactory` 抽象 + 各 asset 实现，无 `DashMediaSource` 直引、无 `.mpd` 判定、无自定义 MediaSource；MAZHA 侧 `lib/**` 搜 `DashMediaSource|application/dash|\.mpd` = **0 命中** | 全插件 Java 与 `lib/**` grep |

**B1–B4 能力边界（四层不混用）**

| 层次 | 判定 | 依据 |
|---|---|---|
| B1 DASH 模块是否被打进 APK | **PASS** | `classes.dex` 含 `DashMediaSource$Factory` 描述符 + 反射字符串（R8 未剥离） |
| B2 默认工厂是否具备构造 DASH 的能力 | **PASS（源码/字节码级）** | 反射常量、`DelegateFactoryLoader`、`CONTENT_TYPE_DASH=0` 三分对齐 |
| B3 MAZHA 调用链能否把 DASH 源交给工厂并加载 | **PARTIAL** | 仅当 URI 以 `.mpd` 结尾（扩展名推断）时才成立；MAZHA 只对 HLS 传 `formatHint`（`player_facade.dart:132`），**不存在 `isDashSourceUrl`** → 无扩展名/被 CDN 改写的 DASH URL 落到 `CONTENT_TYPE_OTHER` → `ProgressiveMediaSource`。**未用真实 `.mpd` 源验证** |
| B4 DASH 实际播放 / 轨道读取 / 手动切换 / ABR | **NOT TESTED** | 无 DASH 样本、无真机证据；不得因 B1/B2 声称「DASH 可用」 |

**HLS 与 DASH 的共性与差异**

- **共性（同构，不需要第二套逻辑）**：轨道模型都是「一个 `TrackGroup` 含 N 个 Representation」，`Tracks.Group.isTrackSelected(i)` 逐档判选中；`selectVideoTrack(VideoTrack)` 统一走 `TrackSelectionOverride(TrackGroup, trackIndex)`；`selectVideoTrack(null)` → `clearOverridesOfType(TRACK_TYPE_VIDEO)` 恢复 ABR；`getVideoTracks()` 与 `VideoTrackChangedEvent` 两条通路的实现与协议无关。→ §4–§7 的读取/切换/回读/四层判定结论**对 DASH 同样成立**。
- **差异**：① 识别方式（HLS 有显式 hint，DASH 靠扩展名/MIME）；② 无真实验证；③ DASH 常见多 Period/多 AdaptationSet（同一 `Period` 内多视频 AdaptationSet 会产生**多个** `TrackGroup`，此时「一档」语义需要按 `TrackGroup` 分组，不是全局唯一组——β 必须先测再定文案）。

**β 之前必须补的两件事（本阶段不实现）**

1. 真实 `.mpd`（多码率 AdaptationSet）验证：记录 `getVideoTracks()` 输出、切档回读、`clearOverrides` 后 ABR 是否恢复；
2. 若源 URL 无 `.mpd` 扩展名：需要在 `player_facade.dart` 的媒体类型判定里补 `isDashSourceUrl`（与 `isHlsSourceUrl:27` 同源）——**当前没有**，这类源会静默落到渐进式并被当作普通 MP4。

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
7. ABR 恢复：tapAuto 调用 `selectVideoTrack(null)` 等价缝 + 回读 → 显示当前档，且**模式只允许 unknown 或 `requestEcho` 支持的值**（R1）。
8. epoch：切换中触发 sourceEpoch++ → 结果丢弃，面板转 stale。
9. dispose：回读期间面板被销毁 → 不抛、不 setState。
10. 空/不支持：`getVideoTracks` 抛错 → failed 带原因；`video.length == 1` → single 文案。
11. **三态（R1）**：默认 `unknown`；只有回读确认的手动切换才置 `manual`（evidence=`requestEcho`）；换源/组重建/dispose 后回到 `unknown`；**任何**用例不得因「某档 isSelected」而推出 `automatic`/`manual`。
12. **四层判定（R1）**：`await` 返回但回读不匹配 → `switchFailed`（不是成功）；回读 3 次内匹配 → 成功；事件缺失但有回读 → 成功（事件层不可见，用例用注入缝模拟「await 立即返回」）。
13. **selectedLevel 与 mode 解耦（R1）**：mode=unknown 时仍必须正确显示 selectedLevel；model 中不得存在把两者合成的字段（守卫用源码断言 `autoSelected` 不再出现）。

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
10. **R1 新增**：首次打开面板不得出现「自动」标签（应为 `unknown`，只显示当前档与码率）；做一次手动切换并回读确认后，才允许出现「手动」；换集重开面板必须回到 `unknown`。

未覆盖即标 NOT TESTED：外屏、半折叠、横屏 PiP、DASH 源。

## §13 未解决问题

1. **HDR/位深不可标**：media3 `Format.colorInfo` 存在，但插件不透出（`hdr`/`color` 命中 0）→ 面板不得显示 HDR 标签；HDR 能力另立阶段（P5-3-4-γ）。
2. **`trackSupport` 不透出**：插件不复刻 `getTrackSupport(i)`，MAZHA 无法在 UI 上标「这档设备播不了」。设计里先用「可播 = true」并在切换失败时兜底提示。
3. **自动模式识别（R1 改判）**：插件不提供任何策略读取接口（§5.1.1），应用侧**只能**表达 `automatic / manual / unknown` 三态，默认 `unknown`；`manual` 仅在本会话内「手动切换 + 回读确认」后成立（evidence=`requestEcho`），换源/组重建/dispose 立即失效。**不存在**「由 `isSelected` 推出自动」的合法路径。要得到真正的 `kernelApi` 证据，需要最小桥接（见第 7 条）。
4. **Tracks 变化无事件源**：事件（`VideoTrackChangedEvent`）只在插件内部流转，不发 `VideoEvent`（§6.2）；MAZHA 只能采样。若 β 阶段观察到「内核自行换档但 UI 未刷新」，再评估是否要求上游暴露事件（不在本仓库范围）。
5. **DASH（R2 审计更新）**：原生链路已查穿（§9.1）——插件用 `DefaultMediaSourceFactory`，DASH 由**反射**加载 `androidx.media3.exoplayer.dash.DashMediaSource$Factory` 构造；命中条件是 `.mpd` 扩展名或 `application/dash+xml`；release APK 内确实含该类。**但播放行为仍 `NOT TESTED`**：无真实 `.mpd` 源、无真机证据；且 `player_facade.dart:132` 只对 HLS 传 `formatHint`，仓库无 `isDashSourceUrl` → 无扩展名的 DASH URL 会静默落渐进式。面板**不得**为 `.mpd` 承诺清晰度行为，也不得显示「支持 DASH」；DASH 覆盖留到 β 用真源验证。
6. **150ms 分支的 seek 副作用**：Java 侧换档后会 `seekTo(savedPosition)`；对直播/低延迟源可能造成可感知跳变，真机未验 NOT TESTED。
7. **需要的最小桥接 API（R1 新增，不实现）**：在 `VideoPlayer.java` 增一个只读方法，例如
   `getVideoSelectionState()` 返回 `{ hasVideoOverride, overrideCount, videoDisabled, selectedTrackId }`，
   数据源为 `player.getTrackSelectionParameters().overrides`（`public final ImmutableMap`）+
   `disabledTrackTypes`（`public final ImmutableSet`），视频项用 `TrackGroup.getFormat(0).sampleMimeType` 前缀 `video/` 过滤。
   可行性：字段可见性已由 `javap -p` 证实；**运行期取值未验证 → NOT TESTED**。在桥接落地前，§5.1.3 的 `unknown` 就是正确行为。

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

# R1：DASH 最终依赖树（862 行，节选看 media3）
cd android
$env:JAVA_HOME = "D:\dev\jdk21"
.\gradlew.bat :app:dependencies --configuration releaseRuntimeClasspath --console=plain |
  Select-String -Pattern "media3"

# R1：策略状态可读性（overrides / disabledTrackTypes / getTrackSelectionParameters）
javap -p -classpath <media3-common-1.9.2/classes.jar> androidx.media3.common.TrackSelectionParameters |
  Select-String -Pattern "overrides|disabledTrackTypes"
javap -p -classpath <media3-common-1.9.2/classes.jar> androidx.media3.common.Player |
  Select-String -Pattern "TrackSelectionParameters"
javap -p -classpath <media3-exoplayer-1.9.2/classes.jar> androidx.media3.exoplayer.trackselection.DefaultTrackSelector |
  Select-String -Pattern "hasSelectionOverride|getSelectionOverride|getParameters"

# R1：事件来源（定义 / 发出 / 消费 / 超时）
$m="C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\video_player_android-2.12.2\lib\src\messages.g.dart"
Select-String -Path $m -Pattern "^class VideoTrackChangedEvent|selectedTrackId"
$cb="...\android\src\main\java\io\flutter\plugins\videoplayer\VideoPlayerEventCallbacks.java"
Select-String -Path $cb -Pattern "onVideoTrackChanged" -Context 1,3
$ev="...\android\src\main\java\io\flutter\plugins\videoplayer\ExoPlayerEventListener.java"
Select-String -Path $ev -Pattern "onTracksChanged|findSelectedVideoTrackId"

# R2：原生创建链（入口 / 工厂 / MIME / prepare）
$ph="C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\video_player_android-2.12.2\android\src\main\java\io\flutter\plugins\videoplayer"
Select-String -Path "$ph\VideoPlayerPlugin.java" -Pattern "StreamingFormat|formatHint|fromRemoteUrl"
Select-String -Path "$ph\HttpVideoAsset.java" -Pattern "APPLICATION_MPD|DefaultMediaSourceFactory|setMimeType"
Get-Content "$ph\texture\TextureVideoPlayer.java" | Select-Object -Skip 58 -First 26
Select-String -Path "$ph\VideoPlayer.java" -Pattern "setMediaItem|prepare\(\)"

# R2：默认工厂的模块发现（反射类名 + 未识别异常）
# 先把 media3-exoplayer-1.9.2.aar 解出 classes.jar
javap -p -c -classpath <media3-exoplayer-1.9.2/classes.jar> `
  'androidx.media3.exoplayer.source.DefaultMediaSourceFactory$DelegateFactoryLoader' |
  Select-String -Pattern "DashMediaSource|SsMediaSource|HlsMediaSource|Unrecognized contentType"

# R2：contentType 推断（.mpd / application/dash+xml → 0）
javap -p -c -classpath <media3-common-1.9.2/classes.jar> androidx.media3.common.util.Util |
  Select-String -Pattern "inferContentTypeForExtension|inferContentTypeForUriAndMimeType|mpd|dash\+xml" -Context 0,12
javap -p -constants -classpath <media3-common-1.9.2/classes.jar> androidx.media3.common.C |
  Select-String -Pattern "CONTENT_TYPE_"

# R2：APK 内 DASH 类是否保留（解包 app-release.apk 后扫 dex 字节串）
python -c "import sys;b=open(r'<apk解包目录>\classes.dex','rb').read();print(b.count(b'Landroidx/media3/exoplayer/dash/DashMediaSource$Factory;'),b.count(b'media3.exoplayer.dash'))"

# R2：文档行数（git 原生口径，勿用 Measure-Object -Line）
git show 8069e63:docs/roadmap/P5_3_4_ALPHA_DESIGN.md | Measure-Object -Line   # 会得到 209（非空行，非总行数）
git cat-file -s 8069e63:docs/roadmap/P5_3_4_ALPHA_DESIGN.md
git diff --numstat 8069e63 6d57deb -- docs/roadmap/P5_3_4_ALPHA_DESIGN.md
```

## §15 文档行数口径（R2 核对，替代 R1 报告里混用的数字）

| 对象 | 总行数 | 非空行数 | 字节 |
|---|---|---|---|
| `git show 8069e63:docs/roadmap/P5_3_4_ALPHA_DESIGN.md` | **272** | 209 | 20125 |
| `git show 6d57deb:docs/roadmap/P5_3_4_ALPHA_DESIGN.md` | **429** | 333 | 34047 |
| 当前工作区同名文件（R2 修改前） | **429** | 333 | 34047 |

- `git diff --numstat 8069e63..6d57deb -- <doc>` = `169 12`；`272 − 12 + 169 = 429` ✓ 自洽。
- R1 报告里的 `209` / `333` 是 **PowerShell `Measure-Object -Line` 对管道输出只统计非空行**的产物（复现命令见 §14 末尾），**不是文件行数**；`272` 是 8069e63 版文件的总行数（也是该提交的 `+272`，因为此文件由该提交首次创建）。
- `209 + 169 − 12 = 366 ≠ 333` 的矛盾根源：把「非空行数」当成了「总行数」。用 git 原生口径：`272 + 169 − 12 = 429`。
- 路径自始至终为 `docs/roadmap/P5_3_4_ALPHA_DESIGN.md`；两次提交与工作区路径一致；R2 修改前工作区与 `HEAD` 字节完全相同（34047），无本地未提交改动。
