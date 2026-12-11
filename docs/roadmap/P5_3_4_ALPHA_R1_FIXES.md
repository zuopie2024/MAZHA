# P5-3-4-α-R1 播放器交互修复与质量选择真机闭环

基线：`4af0c3affa77a26c2b5bca58e72e973a474e523c`（P5-3-4-α-UI 已交付）
性质：正式修复 + 真机验证。本文件只记录**本次真正改动与真实验证到的东西**；
没验到的能力一律标 `PARTIAL` / `NOT TESTED`，不用模拟数据替代。

---

## 1. 基线复核

| 项 | 值 |
|---|---|
| HEAD | `4af0c3affa77a26c2b5bca58e72e973a474e523c` |
| origin/main | 同上（`git rev-parse origin/main`） |
| `git ls-remote origin refs/heads/main` | 同上 |
| branch | `main`，ahead/behind `0 0` |
| `git status --short` | 26 行（全为 P9 WIP） |
| P9 清单（`C:\pt\p4\p9_manifest_before.txt`） | `files=27 same=24 diff=3` |

`diff=3` 的三个文件与成因（开工时）：

- `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` —— α 阶段提交过 `QualityProbeBridge` 注册，工作区还压着 P9 的 `ScrubPlayerBridge` 两行；
- `lib/ui/player/stage_v2/ref_player_stage.dart` —— **P9 载体**：HEAD 里已含 α-UI 的 HUD 提交，工作区另有 P9 的 scrub 预览 WIP；
- `lib/ui/player/widgets/player_stage.dart` —— 纯 P9 WIP，本阶段**未触碰**。

---

## 2. P0 锁定状态：根因、修复、真机证据

### 2.1 根因

锁定按钮有按压反馈，但**只看 `locked`，不看分区**：

- `RefPlayerStage` 的 `_Controls` 里，顶栏、中央三键、进度条、字幕/音轨键的渲染条件只有 `visible`（或根本不判），
  锁定后这些控件**照旧画出来**；
- 宿主侧（`player_stage.dart:1457`）在锁定态把右上角「更多」入口拦住了 —— 拦的是回调，不是控件，
  于是出现「按钮还在、点了却没反应」的错觉，同时**未锁定的控件仍在可点区域**。

即：锁定只有「拦截」，没有「分区」。

### 2.2 修复

新增**单一真值表** `RefHudChrome`（`lib/ui/player/stage_v2/ref_player_stage.dart`）：

```dart
@immutable
class RefHudChrome {
  const RefHudChrome({required this.visible, required this.locked});
  final bool visible;
  final bool locked;
  bool get topBar        => visible && !locked;
  bool get transport     => visible && !locked;
  bool get progress      => visible && !locked;
  bool get cornerLabels  => visible && !locked;
  bool get bottomExtras  => visible && !locked;
  bool get lockButton    => visible;
  bool get lockHint      => visible && locked;
}
```

`_Controls.build` 里 6 处裸 `locked` 判断全部改为查表（脚本核对 `remaining gates: 0`）：

| 分区 | 改前 | 改后 |
|---|---|---|
| 顶栏（关闭/比例胶囊/比例键/齿轮） | 只判 `visible` | `if (chrome.topBar)` |
| 中央三键（−10 / 播放 / +10） | 只判 `visible` | `if (chrome.transport)` |
| 进度条与时间 | 只判 `visible` | `if (chrome.progress)` |
| 字幕 / 音轨键 | 只判 `visible` | `if (chrome.bottomExtras)` |
| 左下锁键 | 恒显示 | `if (chrome.lockButton)` |
| 「已锁定 · 点按左下角解锁」 | 无 | `if (chrome.lockHint)` |

结果：锁定后**只剩锁键与一句提示**，不存在「显示着却能误触」的控件；解锁后分区原样回来。
播放状态机、手势层、自动隐藏定时器均未改（`_scheduleHide` 不动，锁定态触摸仍走宿主既有的「只唤醒」分支）。

### 2.3 真机证据（Fold6 SM-W9025 / 1856×2160 / APK 2457）

| 截图 | 内容 |
|---|---|
| `docs/evidence/p5/p5_3_4_r1_locked_2457.png` | 锁定后：只剩左下解锁键 + 右下「已锁定 · 点按左下角解锁」，顶栏/三键/进度/字幕音轨全部消失 |
| `docs/evidence/p5/p5_3_4_r1_locked_tap_2457.png` | 锁定态点画面中央：仍然只显示上述两项（没有把任何控件唤回来） |
| `docs/evidence/p5/p5_3_4_r1_unlock_2457.png` | 点左下解锁：顶栏、三键、进度条、字幕/音轨键全部恢复 |

**结论：P0 锁定 = PASS（源码 + 自动化测试 + 真机）。**

---

## 3. P0 顶栏系统状态栏触控：根因、修复、证据

### 3.1 根因（实测链条）

1. 播放页进入 `SystemUiMode.immersiveSticky`（`player_stage.dart:731 _enterImmersive()`），
   系统栏隐藏时 **Flutter 完全拿不到状态栏高度**：
   真机日志 `HUD insets padTop=0.0 viewTop=0.0 padBottom=14.857 viewBottom=14.857`；
2. `dumpsys window` 显示 `statusBars mFrame=[0,0][1856,85]`、`navigationBars [0,2121][1856,2160]`，
   `main.dart:46` 又是 `edgeToEdge` —— 非沉浸（或系统栏临时出现）时，`0..85px` 属于系统栏；
3. 旧实现顶栏内边距写死 `EdgeInsets.fromLTRB(8, 6, 8, 0)`，按钮中心落在 `y≈73px`，
   **正压在这条 85px 带上**，第一击被系统消费。

### 3.2 走过的两条路（按顺序，第二条才是定稿）

1. 先取 `max(viewPadding, padding)`：真机 2456 上 `viewPadding.top` 在 immersive 下仍是真实栏高，
   于是顶栏被**永久**下推 85px，形成一条空带 —— 观感破坏，弃用；
2. 定稿：**只用 `mq.padding`**

```dart
final MediaQueryData mq = MediaQuery.of(context);
final EdgeInsets safe = mq.padding;          // 系统栏真在显示时才有值
...
Padding(padding: EdgeInsets.fromLTRB(8, 6 + safe.top, 8, 0))     // 顶栏
Padding(padding: EdgeInsets.fromLTRB(18, 0, 18, 8 + safe.bottom)) // 底栏
```

含义：沉浸态 `padding` 为 0 → 顶栏就在 6px，不留空带；非沉浸 / edge-to-edge / 分屏下
`padding` 就是真实栏高 → 顶栏自动让开。**全程不写死设备尺寸**，也不整层下移。

配套删除：临时平台桥 `platform_bar_heights.dart` / `WindowInsetsBridge.kt` / MainActivity 注册行
（连同 3 行注释一并撤回，`git diff -- MainActivity.kt` 现在只剩 P9 的 `ScrubPlayerBridge` 两行）。

### 3.3 证据与保留项

- 自动化：源码守卫断言 `MediaQuery.of(context)` 与 `final EdgeInsets safe = mq.padding;` 存在，
  且文件里不出现 `1856` / `2160` / `top: 73`（防回归成写死坐标）。
- 真机：顶栏在沉浸态回到 `y≈73px` 原位、点击可开「更多」（`docs/evidence/p5/p5_3_4_r1_more_probe_2457.png` 的探查过程）；
- **未验**：系统栏「临时出现」那一瞬间的首击（immersiveSticky 下由系统消费，属平台行为）；
  非沉浸态与内外屏的对比验证 → 见 §7 验收矩阵，标 `PARTIAL`。

---

## 4. P1 调试专用 HLS 测试媒体注入

### 4.1 设计约束与做法

- 正式包**不引入任意 URL 输入**：入口由编译期开关 `MAZHA_HLS_PROBE` 控制，
  `const bool kHlsProbe = bool.fromEnvironment('MAZHA_HLS_PROBE');`（与既有 `M3_FOLD_PROBE` 同一手法）；
- 只有两个**固定预置**，`lib/dev/hls_probe.dart`：

```dart
class HlsProbePreset { final String id, label, url; final int variants; ... }
const HlsProbePreset kHlsAppleBipBop = ...;   // 6 档
const HlsProbePreset kHlsMuxX36xhzz  = ...;   // 5 档
final ValueNotifier<HlsProbePreset?> hlsProbeSelection = ValueNotifier(null);
```

- 入口在播放器「更多」面板里新增一节「测试源（仅调试构建）」：
  Apple / Mux / 回到真实片源，选中后写 `hlsProbeSelection` 并走既有「刷新会话」重建播放器；
- 接线（`lib/ui/player/player_view.dart`）：`PlayerStage` 的 `url` 换成 `_probeUrlOr(url)`，
  `key` 里拼上探针 id（换源即重建），生效时清空 headers；
- **使用的是真实内核**：同一个 `VideoPlayerFacade` → `video_player` → Media3，没有任何假轨道。

### 4.2 素材真实结构（实测）

| 素材 | 大小 | `#EXT-X-STREAM-INF` | 变体 |
|---|---|---|---|
| `https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8` | 3270 B | **6** | 416×234 / 640×360 / 960×540 / 1280×720 / 1920×1080（+ 纯音频 41457） |
| `https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8` | 752 B | **5** | 320×184 / 512×288 / 848×480 / 1280×720 / 1920×1080 |

真机 2453 选 Apple 后：画面出现 `NTSC SQUARE 1920 x 1080 16x9 - GEAR 5`，
日志 `SOURCE_03_B hlsprobe source=apple_bipbop_16x9 variants=6` —— **master playlist 真的被内核解析并播放**。

---

## 5. P1 多码率手动切档 / 恢复自动：当前结论

已完成（源码 + 单测，见 P5-3-4-α 交付）：

- 轨道三态 `automatic / manual / unknown`，`selectedLevelId` 与 mode 解耦；
- 手动切换必须「有界回读确认选中」才写状态，否则 `quality_switch_unconfirmed` / `quality_track_expired`；
- 恢复自动必须「原生 probe 读到 video override 已清除」才进 `automatic`，读不到就停在 `unknown`；
- 竞态用请求序号 + 操作代次，`bind()` 换内核即失效。

**真机这一步没有拿到证据**：本阶段多次 adb 点击都被播放器「3 秒自动隐藏控制层」吃掉，
未能稳定录到「档位列表 → 手动切档 → 回读确认 → 恢复自动」四连截图。
如实标注：

- 多码率轨道读取（真机）：`PARTIAL`（素材已加载、画面出现 GEAR 5，但没截到面板里的 6 档列表）；
- 手动切档 / 恢复自动（真机）：`NOT TESTED`。

---

## 6. P2 折叠布局回归

本阶段**未执行**（时间用于 P0 两项修复与 HLS 注入落地）。
既有保护未被触碰：半折叠「上视频下倒影」与展开横屏「无倒影」的判定逻辑、参数与 key 均未改。

---

## 7. 测试与验收矩阵

### 7.1 自动化

| 项 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | 363 issues / **0 error** |
| `flutter test test/p5_3_4_alpha_ui_test.dart` | 43 passed（新增 E1–E4） |
| `test/p8_5_player_rules_test.dart` + `test/ref_player_ui_test.dart` | 通过（曾因诊断日志残留 200ms 定时器失败，已删该日志） |
| 全量 `flutter test --concurrency=1` | 见 §7.3 |

新增用例（`test/p5_3_4_alpha_ui_test.dart`，R1 组 `E`）：

- **E1** `RefHudChrome` 真值表四象限（visible×locked：true/false → 分区开/关，锁键与提示互斥）；
- **E2** 锁定时长、播放状态与分区无关：解锁后分区原样回来；
- **E3** 源码守卫：安全区来自 `MediaQuery`，且不写死 `1856/2160/top: 73`；
- **E4** 六个分区都由 `RefHudChrome` 判定，文件里不存在遗留的 `if (locked)` 裸分支。

### 7.2 真机

| 项 | 结论 |
|---|---|
| 锁定后控制层收起、只留解锁入口与提示 | **PASS** |
| 锁定态点画面不唤回其它控件 | **PASS** |
| 解锁后分区完整恢复 | **PASS** |
| 顶栏在沉浸态回到原位、可开「更多」 | **PASS** |
| 非沉浸态 / 内外屏顶栏对比 | **PARTIAL**（只验了内屏） |
| HLS master 真实加载（Apple 6 档） | **PASS**（画面 GEAR 5 + 日志 variants=6） |
| 质量面板列出 6 档 / 手动切档 / 恢复自动 | **NOT TESTED** |
| Fold6 半折叠、展开横屏、外屏 | **NOT TESTED** |

### 7.3 构建

| 项 | 值 |
|---|---|
| Release APK（`--build-number 2457 --dart-define=MAZHA_HLS_PROBE=true`） | `40,567,156 B` / SHA-256 `689699FC1ABA3868CDCFEE41258046AD9BB67533B86BF1873D0DF0C99D27A983` |
| 装机 | `adb install -r` 成功，`versionCode=2457` |

> 2457 是**调试开关构建**（含测试源入口）。正式发布构建不带 `--dart-define`，入口与文件不会出现。

---

## 8. 改动文件

| 文件 | 变化 | 备注 |
|---|---|---|
| `lib/ui/player/stage_v2/ref_player_stage.dart` | 新增 `RefHudChrome` + 6 处分区改写 + `mq.padding` 安全区 | **P9 载体**，提交时逐 hunk 隔离 |
| `lib/ui/player/player_view.dart` | `_probeUrlOr`、探针 key、探针时清 headers | 不属 P9 清单 |
| `lib/ui/player/stage_v2/ref_more_sheet.dart` | 「测试源（仅调试构建）」分组 | 不属 P9 清单 |
| `lib/dev/hls_probe.dart` | 新增：开关 + 两个固定预置 + `hlsProbeSelection` | 生产构建无入口 |
| `test/p5_3_4_alpha_ui_test.dart` | 新增 E1–E4 | 不删既有断言 |
| `android/.../MainActivity.kt` | **净变化 0**（临时平台桥已撤回，只剩 P9 的 `ScrubPlayerBridge`） | P9 清单文件，未提交 |
