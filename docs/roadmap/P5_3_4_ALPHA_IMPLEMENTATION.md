# P5-3-4-α 实现记录：可验证的清晰度选择状态

> 本文件只记录**已经落地并验证过**的实现，不含设计与规划。
> 设计依据见 `docs/roadmap/P5_3_4_ALPHA_DESIGN.md`，能力审计见 `docs/roadmap/P5_3_4_QUALITY_HDR_AUDIT.md`。
> 结论口径只有五种：PASS / PARTIAL / NOT TESTED / UI_ONLY / CORE_ONLY。

- 基线提交：`d29d1fee0f341386698cbeb1d62853bbad9a034a`
- 测试设备：Samsung Galaxy Z Fold6（`SM-W9025`，Android 15，420 dpi，内屏 1856×2160 px / 707.0×822.9 dp）
- 试机包：APK versionCode **2449**，40,552,624 B，SHA-256 `06342EDEF321549A0A9DE9B085E64DB5FDE11E67BF292389F32D53ED7A0EF63E`

## 1. 本阶段解决的问题

改造前，播放器只有「音频/视频轨道列表」这一层能力（`lib/ui/player/controller/player_tracks.dart`），
它只能回答「谁被选中了」，无法回答三件关键的事：

1. 这次选中是**自动码率**选出来的，还是**用户手动锁定**的？
2. 用户点了某一档，**真的切过去了**吗（还是只是请求发出去了）？
3. 用户点了「恢复自动」，**覆盖真的清掉**了吗？

本阶段把这三件事变成可读、可验证、失败可见的状态，并把「清晰度」接进统一的播放器面板体系。

## 2. 状态模型

`lib/ui/player/controller/player_quality.dart`

### 2.1 选择模式是三态，不是布尔

```dart
enum PlayerQualitySelectionMode { automatic, manual, unknown }
enum PlayerQualityModeEvidence { kernelApi, requestEcho, none }
```

| 模式 | 进入条件 | 证据 |
|---|---|---|
| `automatic` | 原生读到 `TrackSelectionParameters.overrides` 里**没有** VIDEO 覆盖 | `kernelApi` |
| `manual` | 原生读到**有** VIDEO 覆盖；或换档后回读到目标档 `isSelected`，但原生策略不可读 | `kernelApi` / `requestEcho` |
| `unknown` | 原生策略读不到（桥不可用、非 Android、播放器未就绪） | `none` |

约束（测试 A1–A5 覆盖）：

- 初始恒为 `unknown`；`bind()` 到新的内核身份时 `invalidate()` 回到 `unknown` 并清空选中；
- `isSelected` 单独**不能**证明模式：只能证明「这一档现在是活动的」；
- `selectVideoTrack(null)` 调用成功**不**等于自动恢复成功（见 §2.3）；
- `selectedLevelId` 与 `mode` 解耦：`unknown` 下仍可展示真实选中的档位，但不宣称「自动」。

### 2.2 轨道读取

`VideoPlayerQualityKernel.read()` → `getVideoTracks()`，每条只保留内核真给的字段：
`id / selected / width / height / bitrate / frameRate / codec / label`，缺字段保持 `null`，
**不补默认值、不伪造分辨率**（`resolutionLabel` 在 `height == null` 时返回 `null`）。

分组：`groupId` 取 id 的 `groupIndex` 段（插件格式 `"{groupIndex}_{trackIndex}"`），
**多 TrackGroup 不合并成一列**（测试 B5）。组内排序：`高度降 → 码率降 → trackIndex 升 → id 升`，
`null` 一律排最后；排序只影响展示顺序，**不被当作质量结论**（面板不排序、不构造轨道，测试 F3）。

`kind` 由真实数量决定：0 档 → `unsupported`，1 档 → `single`，≥2 → `ladder`。

### 2.3 手动切换闭环

```dart
Future<PlayerQualityOutcome> select(String levelId)
```

1. 置 `pendingLevelId`，把当前 `_seq` 记下；
2. `kernel.select(id)`（内核按 id 找回 `VideoTrack` 再 `selectVideoTrack(track)`，找不到抛 `playerQualityExpired`）；
3. `_readUntilSelected()`：**有界回读**（默认 3 次 × 60 ms）重新 `getVideoTracks()`；
4. 只有目标档真的 `isSelected` 才写 `selectedLevelId` + `mode=manual`；
5. 目标消失 → `quality_track_expired`；存在但未选中 → `quality_switch_unconfirmed`；
6. 期间若 `_epoch`/`_seq` 变化（换源、新点击、dispose），旧结果一律丢弃。

失败时保留切换前的真实列表，不做「静默换档」。

### 2.4 恢复自动

```dart
Future<PlayerQualityOutcome> restoreAutomatic()
```

1. 优先走原生桥 `clearVideoOverrides(playerId)`：`buildUpon().clearOverridesOfType(C.TRACK_TYPE_VIDEO)` → 立即回读；
2. 桥读不到策略时退回插件自身路径 `selectVideoTrack(null)`（`enableAutoVideoQuality()`）；
3. `_probeUntilCleared()` 有界探测（默认 3 次）；
4. **只有** `overrideKnown && hasVideoOverride == false` 才进入 `automatic`；
5. 读到仍有覆盖 → `quality_override_remains`，模式保持 `manual`；
6. 读不到 → `mode = unknown` + `note = quality_auto_unverified`，**不宣布自动**。

即使面板当前已显示「自动」，用户点「自动（跟随网络）」也会真的再清一次并回读
（用例 E7 + 真机证据见 §6.2），不做「按显示短路」。

## 3. 原生桥

`android/app/src/main/kotlin/com/m3catvod/QualityProbeBridge.kt`（150 行）

- 通道 `mazha/quality`，方法 `probe` / `clearVideoOverrides`，入参 `{"playerId": int}`；
- 出参 `{available, hasVideoOverride, videoDisabled, reason}`，读不到时 `available=false` 且两字段 `null`；
- 只读 + 唯一写操作 `clearOverridesOfType(C.TRACK_TYPE_VIDEO)`，**不碰音频/字幕覆盖、不动 disabledTrackTypes**（用例 F2）；
- 每次现取现用，不缓存 `Player` 强引用（切源会重建播放器）。

### 3.1 R8 混淆导致的三次真机失败（已修）

真机首次接入时桥恒失败，logcat（tag `M3C`）留下的证据链：

| 版本 | 日志 | 结论 |
|---|---|---|
| 2443 | `resolve: no PluginRegistry.get` | 只扫 `methods` 找不到 `get(Class)` |
| 2445 | `resolve: no PluginRegistry.get in c40` | 类名被混淆成 `c40`，方法名也被改名 → 按名字找必然失败 |
| 2446 | `probe ok override=false videoDisabled=false` | 修好后成功 |

修法（两条互补，缺一不可）：

1. **按签名找**：`findGetters()` 收集 `declaredMethods` + `methods`（含父类与接口），筛「单参数且参数类型 == `Class`」，
   名字为 `get` 的优先，逐个 `isAccessible = true` 调用取第一个非 null；字段也改成按类型找
   （`declaredFields.firstOrNull { LongSparseArray::class.java.isAssignableFrom(it.type) }`），字段名被混淆也能拿到。
2. **keep 规则**（`android/app/proguard-rules.pro`）：

```proguard
-keepclassmembers class io.flutter.plugins.videoplayer.VideoPlayerPlugin { private android.util.LongSparseArray videoPlayers; }
-keepclassmembers class io.flutter.plugins.videoplayer.VideoPlayer { public *; }
-keep class io.flutter.plugins.videoplayer.VideoPlayerPlugin { *; }
-keep class io.flutter.embedding.engine.FlutterEngineConnectionRegistry { *; }
-keep interface io.flutter.plugin.common.PluginRegistry { *; }
```

> 教训：debug 包不混淆，插件内部字段/方法名都在；**只有在 release APK 上才暴露**这一类失败。
> 任何「反射进第三方插件」的桥都必须带 keep 规则 + 按签名兜底，并且必须在 release 包上验证。

### 3.2 编译坑

`seen.addAll(type.interfaces)` 不能把 `Array<Class<*>>` 塞进 `MutableCollection<Method>`，
报 `Argument type mismatch: actual type is 'List<Class<*>!>', but 'Collection<out Method>' was expected.`
→ 改成遍历接口的 `declaredMethods` / `methods`。

## 4. UI 接入

- 入口：`更多`（`RefMoreSheet`）的「播放」分组新增 `清晰度` 行，摘要实时反映状态：
  `读取中` / `不可用` / `单一档位` / `1080p · 自动` / `1080p · 手动`；`unknown` 只给档位名，不带模式后缀。
- 面板：`lib/ui/player/panels/player_quality_panel.dart`，走统一 `showPlayerPanel`（单透明表面、单抓手、无双重圆角）。
- 状态呈现：
  - `loading` → `ExpressiveLoadingIndicator` + 「正在读取清晰度…」；
  - `unsupported` → 说明行（带真实错误文本，`sanitizeErrorText`）；
  - `single` → 唯一档（不可点）+「这个片源只有一档清晰度」；**单轨不显示多档**；
  - `ladder` → 分组 + 档位行；`unknown` 追加「内核没有提供模式信息」说明，`manual` 追加「已锁定该档位」；
  - 切换中该行 `busy`（自带 spinner）+ 其它行禁用并给出禁用原因；失败行上方显示真实原因
    （`quality_switch_unconfirmed` → 「没能确认切换结果」，`quality_track_expired` → 「这一档已经不在了」）。
- 无障碍：行语义 `button/selected/enabled`，禁用带原因；触觉沿用 `ExpressiveHaptics`（选中 toggle、按压 press）。

## 5. 自动化测试

`test/p5_3_4_quality_test.dart`（689 行，**34 passed**）

| 组 | 覆盖 |
|---|---|
| A1–A5 | 三态：初始 unknown / probe 无覆盖→automatic / 有覆盖→manual / requestEcho 下 mode 与 selected 分离 / 换内核身份→unknown 且清选中 |
| B1–B6 | 轨道：多档排序 1080→720→480 / 单轨 single / 空轨 unsupported / 不支持+错误 / 多 TrackGroup 不合并 / 缺高度不伪造 |
| C1–C7 | 竞态：回读确认成功 / noop 内核→unconfirmed / 目标消失→expired / 抛错带 expired 码 / 切换中再点只 1 次调用 / invalidate 后旧 Future 丢弃 / dispose 后不抛 |
| D1–D4 | 自动：无覆盖→automatic / 覆盖仍在→override_remains 且仍 manual / 读不到→unknown+note / clear 抛错→不进入自动 |
| E1–E7 | 面板：unknown 不显示「已确认」/ automatic 显示 p116 / 点档位真的交 id / single 提示 / unsupported 原因 / 浅色可渲染 / 已是自动也真清一次 |
| F1–F3 | 源码守卫：模式只由 probe 判定、`selectVideoTrack(null)` 只在内核层 / Kotlin 只清 VIDEO / 面板不排序不造轨道 |
| G1–G2 | 内核清除路径：桥可用走原生 API 并采信其回读 / 桥不可用退回插件路径且失败如实抛错 |

统计：

- `flutter analyze lib --no-pub` → **364 issues / 0 error**
- `flutter analyze lib test --no-pub` → **513 issues / 0 error**
- 本阶段测试 34 passed；受影响 8 个既有测试文件合跑 **145 passed**
- 全量 `flutter test --concurrency=1` → **2486 passed / 9 skipped / 0 failed**

## 6. Fold6 真机证据

### 6.1 面板与真实数据（APK 2449）

`docs/evidence/p5/p5_3_4_quality_panel_2449.png`

- 标题「清晰度」、摘要「干一票大的」（片名）、单抓手、单表面；
- 第一行「自动（跟随网络）」右侧「自动（内核已确认）」+ ✓ —— 该结论来自原生读到的
  `overrides` 无 VIDEO 覆盖，不是猜的；
- 第二行 `1040p / 1920×1040 · 800 kbps · avc1.640028` + ✓ —— 全部为内核真实字段；
- 底部「这个片源只有一档清晰度」—— 单轨不显示多档。

### 6.2 清除覆盖 + 回读（同包，日志 `docs/evidence/p5/p5_3_4_logcat_2449.txt`）

```
11:00:50.227 I M3C : call probe playerId=2
11:00:50.227 I M3C : probe ok override=false videoDisabled=false
11:00:52.960 I M3C : call clearVideoOverrides playerId=2
11:00:52.961 I M3C : probe ok override=false videoDisabled=false
11:00:52.961 I M3C : call probe playerId=2
11:00:52.961 I M3C : probe ok override=false videoDisabled=false
```

读法：打开面板 → 一次 `probe`；点「自动（跟随网络）」→ `clearVideoOverrides`（内部写后立即回读）
→ 控制器再做一次 `probe` 确认。三处证据一致才显示「自动（内核已确认）」。

### 6.3 换播放器实例不继承

同一包内点「刷新会话」重建播放器后再开面板，日志中 `playerId` 从 **1 变成 2**，
说明桥解析到的是新的播放器实例、控制器状态随之 `invalidate()`——不继承旧档位。
截图 `docs/evidence/p5/p5_3_4_quality_afterswitch_2449.png`。

### 6.4 入口摘要真实

`docs/evidence/p5/p5_3_4_quality_more_2449.png`：更多面板「清晰度」行显示「单一档位」。

## 7. 能力矩阵（本阶段口径）

| 能力 | 状态 | 依据 |
|---|---|---|
| 读取真实轨道与选中档 | PASS | 单测 B1–B6 + 真机 6.1 |
| 自动/手动/未知三态 | PASS | 单测 A1–A5、D1–D4 + 真机 6.1（automatic 由原生确认） |
| 手动切换（回读确认） | PASS（单测）/ **NOT TESTED（真机）** | 真机可用源只有单档，无法产生真实切换；单测 C1–C7 |
| 恢复自动（清除+回读） | PASS（单测+真机日志）/ PARTIAL | 真机执行了清除与回读（6.2），但清除前没有真实覆盖可清（单轨源） |
| 换播放器实例不继承 | PASS | 真机 6.3（playerId 1→2） |
| HLS 多码率档位切换 | **NOT TESTED** | 现有播放源均为单档；缺合法多码率测试媒体，未伪造 |
| DASH | 不宣称支持 | 本阶段无 `.mpd` 源，模型不写 HLS 假设、不按扩展名承诺 |
| HDR / 色彩 | 本阶段不涉及 | 见 `P5_3_4_QUALITY_HDR_AUDIT.md` |

## 8. 质量门禁

| 项 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | 364 issues / **0 error**（= P5-3-3 基线） |
| `flutter analyze lib test --no-pub` | 513 issues / **0 error** |
| 本阶段测试 | 34 passed |
| 受影响既有测试 | 145 passed |
| 全量 `flutter test --concurrency=1` | **2486 passed / 9 skipped / 0 failed** |
| Release APK | 2449 构建成功（见文首 SHA-256） |
| 装机回归 | 播放/暂停/seek/音轨面板/字幕面板/选集面板均未回归（真机手动走查） |

## 9. 复现命令

```powershell
# 静态分析
flutter analyze lib --no-pub
flutter analyze lib test --no-pub

# 本阶段测试
flutter test test/p5_3_4_quality_test.dart --concurrency=1

# 构建试机包
flutter build apk --release --build-number 2449

# 原生探针日志（只看桥自己的行）
adb logcat -c; adb logcat -s M3C:*

# 装机
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

## 10. 已知限制

1. 真机缺多码率 HLS 媒体，**手动切换**与「有真实覆盖时清除」两条路径只有单测覆盖；
   补测需要一条合法的多码率 master playlist（或本地搭建的 HLS ladder），不得用伪造数据宣布 PASS。
2. 插件 `VideoTrackChangedEvent` 不上抛给应用（`android_video_player.dart:583-596` 只用于内部 completer），
   因此「切档成功」只能靠 `getVideoTracks()` 回读，不能靠事件。
3. 原生桥依赖 `FlutterEngine.plugins` + 反射；Flutter 升级若改掉 `get(Class)` 或播放器存储字段类型，
   桥会 fail-closed（面板退回 `unknown`），需要按 §3.1 的方法重新核对。
4. 视频轨（清晰度以外的「视频轨」概念）仍走旧 `PlayerTrackSheet(audio: false)` 链路，属 P5-3-4 后续阶段。
