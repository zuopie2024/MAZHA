# UI-2C-4 补充：折叠屏人工协同测试模式（实施报告）

- 任务来源：UI-2C-4 补充任务书（人工协同测试机制）
- 基线：`c04f472`（UI-2C-3 最终提交）
- 设备：Samsung W25 / Galaxy Z Fold6（SM-W9025），Android 15 / API 35，@2.625
- 播放源：玩偶哥哥 own（Quark 自有文件）与 巴士动漫 Dm84，同集连续播放
- 本任务性质：只新增测试辅助能力与窗口观测，不改播放器视觉、不改内核/数据源/解析/Quark/路由

---

## 0. 结论摘要（PASS / PARTIAL / BLOCKED）

| 项目 | 结果 | 依据 |
| --- | --- | --- |
| 真实物理开合被系统特征捕获 | **PASS** | 展开时 `FoldingFeature / HINGE_VERTICAL · state=FLAT · bounds=[0,0,0,0]`；折叠到外屏时 `foldCount=0 / foldingFeature=unavailable`（两段 JSONL 实录） |
| 人工确认状态与系统识别状态分离保存 | **PASS** | 每条记录都有 `manualPose` 与 `systemPose` 两个独立字段，不一致时写 `manual-system-mismatch` 异常 |
| 四步流程（C→D→A→B）可完整跑通 | **PASS** | `fold_test_20261105T092018832915.jsonl` 含 4 条 `confirm-after` + 4 条 `anomaly` + `summary` |
| 播放/身份连续性（不重建 Controller、不重新取地址） | **PASS** | 四步内 `stage=960255729 facade=553605766 controller=339205217 url=f66e0c37` 恒定，`pos` 54,772 → 62,993ms 连续增长 |
| 每步 2 秒稳定观察 + 变化前后各采一次 | **PASS** | 每条记录 `sysBefore` / `sysAfter` 的时间戳相差 2,000ms |
| 窗口发生变化自动刷新 | **PASS** | 页面 900ms 轮询 + EventChannel 推送；折叠瞬间 HUD 由 1856×2160 自动切到 968×2376 |
| 铰链避让（真实 bounds 验证） | **PARTIAL** | 本机展平态 bounds 恒为 `0×0`，无可用分隔区；**没有物理铰链区域可用于验证避让** |
| 半折叠（HALF_OPEN）姿态 | **BLOCKED** | 需把设备摆成 L 形并保持，本轮未采集到 `state=HALF_OPEN` |
| 正式包不受测试代码影响 | **PASS** | 无 define 的 Release 包字符串扇扫 0 命中；带 define 的探针包同样扇扫 1/1/1/2 命中 |

**一句话**：测试模式已经把「我开合、软件观测」这件事跑通，四步都有真实系统特征与连续性证据；**唯一无法给出的是铰链避让验证**——不是因为没做，而是这台机器在展平时确实只报告 `bounds = 0×0`。

---

## 1. 为什么不是 kDebugMode

首版把入口挂在 `kDebugMode` 上，`flutter build apk --debug` 装机后启动即原生崩溃：

```
JNI DETECTED ERROR IN APPLICATION: JNI NewGlobalRef called with pending exception
java.lang.ClassNotFoundException: Didn't find class "com.github.catvod.spider.DexNative"
    at CatVodBridge.kt:41
```

debug 变体缺内核 dex，项目既有状态，与本任务无关。因此闸门改为 **编译期常量**：

```dart
// lib/dev/fold_probe/fold_probe_entry.dart
const bool kFoldProbe = bool.fromEnvironment('M3_FOLD_PROBE');
```

- 内部测试包：`flutter build apk --release --dart-define=M3_FOLD_PROBE=true`
- 正式包：不加 define → 测试页与探针代码整段被编译器消除（见 §6 字符串扇扫）

---

## 2. 实现结构

### 2.1 Android 观测侧（新增 `FoldProbeBridge.kt`，163 行）

- 通道：`m3catvod/fold_probe`（方法 `snapshot`）与 `m3catvod/fold_probe_events`（事件流）
- 数据源：`WindowMetricsCalculator.computeCurrentWindowMetrics / computeMaximumWindowMetrics` +
  `WindowInfoTracker.getOrCreate(activity).windowLayoutInfo(activity)`
- `FoldingFeature` 全字段：`type / state / orientation / isSeparating / occlusionType / bounds`
- 非折叠的 `DisplayFeature` 记 `kind=DisplayFeature`，`state/orientation=UNAVAILABLE`
- 无特征时 `foldCount=0`，绝不回填人工结论
- **不修改任何系统设置**（不写 `accelerometer_rotation` / `user_rotation` / `wm size`）
- `window:1.3.0` 的 `FoldingFeature.type` 不可用，`type` 按 bounds 几何推导（竖长 = `HINGE_VERTICAL`，横长 = `HINGE_HORIZONTAL`）

接线：`MainActivity.kt` 在 `GripEngine.attach(...)` 之后 `FoldProbeBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)`。

### 2.2 Dart 侧（新增 `lib/dev/fold_probe/`，6 文件 1,154 行）

| 文件 | 职责 |
| --- | --- |
| `fold_probe_models.dart` | `FoldFeature` / `FoldSnapshot`（含 `windowDp`、`featureTag`、`toJson/fromMap`） |
| `fold_probe_bridge.dart` | 单例 `FoldProbeBridge.instance`：`snapshot()` / `events()`；插件缺失时 `available=false` |
| `fold_probe_hub.dart` | `PlayerProbeSnapshot`：stage/facade/controller 身份、`urlHash`、layout、windowTag、phase、pos/dur、speed、volume、watchState |
| `fold_test_session.dart` | 四步状态机、before/after 采集、2s 稳定观察、异常判定、JSONL 导出 |
| `fold_test_page.dart` | 引导页：步骤卡、系统检测面板、播放器状态面板、异常列表、进度、导出按钮 |
| `fold_probe_entry.dart` | `kFoldProbe` 编译期闸门 |

### 2.3 生产侧接线（2 文件，+117 行）

- `player_stage.dart`：`if (kFoldProbe) FoldProbeHub.instance.attach(...)` / `detach(...)`；`_lastWindow` 只在探针模式下记录
- `player_view.dart`：`body: kFoldProbe ? Stack(...) : stage` —— **常量条件为 false 时整个 Stack 分支被消除，正式包 body 仍是 stage**

---

## 3. 真机四步记录（真实物理开合）

来源：`fold_test_20261105T092018832915.jsonl`（23 行，`/sdcard/Android/data/com.m3catvod/files/fold_test/`）

| 步 | 人工确认 | 系统识别 | 期望档位 | 实测档位 | 窗口像素 | dp | 折叠特征 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 展开·竖屏 | `unfolded/portrait` | `unfolded/portrait` | C | **A** | 1856×2160 | 707×823 | `HINGE_VERTICAL · FLAT · VERTICAL · bounds=[0,0,0,0] · sep=false · occ=NONE` |
| 2 展开·横屏 | `unfolded/landscape` | `unfolded/landscape` | D | **D** | 2160×1856 | 823×707 | `HINGE_HORIZONTAL · FLAT · HORIZONTAL · bounds=[0,0,0,0]` |
| 3 折叠·竖屏 | `folded/portrait` | `unknown(foldingFeature=unavailable)` | A | **A** | 968×2376 | 368×905 | `foldCount=0` |
| 4 折叠·横屏 | `folded/landscape` | `unknown(foldingFeature=unavailable)` | B | **B** | 2376×968 | 905×368 | `foldCount=0` |

每步 `sysBefore` / `sysAfter` 相差 2,000ms；`eventsInWindow` 记录窗口变化事件。

### 3.1 异常如实记录（不改写成通过）

| 步 | 异常 |
| --- | --- |
| 1 | `layout-mismatch：期望 C，实际 A` |
| 3 | `foldingFeature=unavailable：系统未提供折叠特征，本步铰链数据记 unavailable` |
| 4 | 同上 |

第 1 步的档位偏差是**真实设计差异**，不是测试失败：

- UI-1 定稿的 C 态条件是竖屏 `width >= 1000dp`（`proto_tokens.dart`）
- 本机展开竖屏只有 **707dp**（1856px ÷ 2.625）
- 结论：**C 态在这台 Fold6 上不会出现**；展开竖屏落在 A 态。C/D 的阈值是按平板宽度定的，与手机折叠屏的实际 dp 宽度不匹配。

### 3.2 早一轮记录的另一种情况

`fold_test_20261105T091436125458.jsonl` 里第 3 步出现：

```
manualPose = folded/portrait
systemPose = unfolded/landscape
anomaly    = manual-system-mismatch：人工=folded，系统=unfolded/landscape
```

原因是人工确认与物理折叠之间存在时间差，系统还没更新到外屏状态。**这条留在记录里，正是「人工 ≠ 系统」必须分开保存的证据。**

---

## 4. 连续性验证（同一次播放，四步不变）

| 字段 | 值（四步全程恒定） |
| --- | --- |
| `stageId` | 960255729 |
| `facadeId` | 553605766 |
| `controllerId` | 339205217 |
| `urlHash` | f66e0c37（FNV-1a 32bit） |
| `flag` / `episodeName` | `own` / `[1.4GB] 22.mp4` |

播放位置（ms）：`54,772`（步1）→ `58,963`（步3前）→ `60,260`（步3后）→ `62,993`（步4前后）——**单调递增，没有归零、没有重新 init**。

倍速 `1.0`、音量 `1.0`、线路/集数未变；四步内没有任何 `PLAYER stage create` 日志，也没有 `PLAYER init ok` 重复输出 → **未重建 PlayerFacade / VideoPlayerController / PlayerStage，未重新请求播放地址**。

`player_view.dart` 的身份快照（`saveFlag / saveEpisodeId / savePositionKey`）保证窗口变化只改布局，不改写入归属。

---

## 5. 铰链避让：只有 PARTIAL 的理由

| 项 | 实测 |
| --- | --- |
| 展开态 `FoldingFeature.bounds` | `[0,0,0,0]`（0×0px），`isSeparating=false`，`occlusionType=NONE` |
| `PlayerWindowInfo` 判定 | `foldCount=0 · folds=unknown · rail 不按铰链避让` |
| 可用分隔区 | **无** |

`PlayerWindowInfo` 的铰链识别要求 `0 < width < 40% 屏宽` 且 `height > 60% 屏高`；0×0 不满足，所以不产生 gutter。这不是漏判，而是**系统没给出可避让区域**。

因此：
- 布局避让代码路径仍然存在（`hingeGutter` / `railOnRight`），但**没有物理数据能验证它**
- 报告不给「铰链避让已验证」的结论

半折叠（`state=HALF_OPEN`）需要把设备摆成 L 形并保持，本轮没有采到 → **BLOCKED**。

---

## 6. 正式包不受影响（证明）

同一份代码，两个构建：

| 构建 | 大小 | SHA-256 |
| --- | --- | --- |
| 正式包（无 define） | 16,954,199 B | `CCCCEC7BE5863F4DAB91E2973E25AF9004071CF9A1DD7A03C1D7C94E6035637C` |
| 探针包（`M3_FOLD_PROBE=true`） | 17,026,083 B | `EE522D64B33AA960679BF4EEA0FDC0D9D5A4C5C591AF8C921967FD2525376574` |

字符串扇扫（UTF-8 + UTF-16LE 双编码，扫 `.so` / `.dex` / `kernel_blob.bin`）：

| 特征串 | 正式包 | 探针包 |
| --- | --- | --- |
| `折叠屏人工协同测试` | **0** | 1 |
| `已展开·竖屏` | **0** | 1 |
| `fold_test_` | **0** | 1 |
| `foldingFeature=unavailable` | **0** | 2 |

探针包命中、正式包全 0 → 测试页与桥接代码在正式包里被完整摇树删除。

体积差 ~72KB 全部来自测试页 + 探针代码，正式包不含。

---

## 7. JSONL 落盘位置（取证方式）

```
/storage/emulated/0/Android/data/com.m3catvod/files/fold_test/fold_test_<时间戳>.jsonl
```

`adb pull /sdcard/Android/data/com.m3catvod/files/fold_test` 直接取，不需要 root、不需要 debuggable 包。

导出时机：四步全部确认后自动导出；未跑完时页脚提供「导出当前记录」，可只导已确认的部分。

事件类型：`session-start` / `stream-window` / `session-snapshot` / `confirm-before` / `confirm-after` / `anomaly` / `summary`。

已采集文件（本轮）：
- `fold_test_20261105T091436125458.jsonl`（19 行，含 manual-system-mismatch）
- `fold_test_20261105T092018832915.jsonl`（23 行，四步完整）
- `fold_test_20261105T094328560353.jsonl`（9 行，最终构建验证）

---

## 8. 改动清单

| 文件 | 变更 |
| --- | --- |
| `android/app/src/main/kotlin/com/m3catvod/FoldProbeBridge.kt` | 新增 163 行 |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` | +2 行（attach） |
| `lib/dev/fold_probe/fold_probe_models.dart` | 新增 161 行 |
| `lib/dev/fold_probe/fold_probe_bridge.dart` | 新增 56 行 |
| `lib/dev/fold_probe/fold_probe_hub.dart` | 新增 148 行 |
| `lib/dev/fold_probe/fold_test_session.dart` | 新增 368 行 |
| `lib/dev/fold_probe/fold_test_page.dart` | 新增 444 行 |
| `lib/dev/fold_probe/fold_probe_entry.dart` | 新增 6 行 |
| `lib/ui/player/player_view.dart` | +61 −5 |
| `lib/ui/player/widgets/player_stage.dart` | +56 |

合计 **10 files / +1,460 −5**。

未触碰：FongMi 内核、Media3、数据源与线路解析、Quark 登录、站点路由、UI-1 原型、UI-2C-3 视觉。

---

## 9. 真机截图索引（`D:\Programs\DeepSeek Harness\ANDMD3\`）

| 文件 | 内容 |
| --- | --- |
| `UI2C4_05_hud.png` | 展开竖屏：系统 `foldCount=1 / HINGE_VERTICAL / FLAT / bounds 0×0`；播放器 A 态 |
| `UI2C4_06_step1.png` | 折叠外屏：968×2376、`foldCount=0`、`foldingFeature unavailable` |
| `UI2C4_07_step1_done.png` | 第 1 步确认后（进度 1/4），展开态重新出现 FLAT 铰链 |
| `UI2C4_11_after_confirm.png` | 展开横屏：`HINGE_HORIZONTAL / FLAT`；播放器 **D 态 · 823×707dp · rail=360dp** |
| `UI2C4_13_step1_final.png` | 最终构建：进度 1/4、D 态、`导出当前记录` 按钮 |
| `UI2C4_04_player.png` | 播放页右缘「折叠」入口（仅测试包可见） |

---

## 10. 已知限制

1. 第 3/4 步系统侧没有折叠特征（外屏不派发 `DisplayFeature`），只能记 `unavailable`；人工结论单独存在 `manualPose`。
2. 铰链避让无物理 bounds 可验（展平态 0×0）。
3. 四步流程需要人工开合，自动化只能点按钮；本轮四步由人工完成两次，其中一次中途出现 manual/system 时差。
4. `type` 由 bounds 几何推导（`window:1.3.0` 不暴露 `FoldingFeature.type`），展平态 0×0 时按 HINGE_VERTICAL 记录——依据是 `orientation=VERTICAL`。
5. 测试页不参与日常播放路径，正式包不含。

## 11. 回滚

删除 `lib/dev/fold_probe/`、`FoldProbeBridge.kt`，还原 `MainActivity.kt` / `player_view.dart` / `player_stage.dart` 三处接线即可。不涉及数据迁移与配置变更。
