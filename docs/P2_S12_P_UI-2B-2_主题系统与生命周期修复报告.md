# P2 / S12-P / UI-2B-2：播放器主题系统与遗留生命周期修复报告

- 基线提交：`e6b2110`（`feat(ui-2b-1): wire real playback state and episode identity`）
- 本阶段提交：`8a20bae`（`feat(ui-2b-2): player theme tokens and legacy lifecycle fixes`，9 files / +215 −77）
- 本阶段范围：**仅**主题系统（PlayerTokens ↔ 全局 ColorScheme）与 U1/U2 两个遗留生命周期问题
- 明确未做：UI-2C、UI-1 布局替换、播放源/解析/HTTP/Quark/Kernel/站点路由、字幕/音轨/弹幕、独立 ThemeData
- 设备：SM-W9025（W25 / Fold6 中国版），Android 15 / API 35，arm64-v8a，1856×2160 @420dpi
- 构建：`flutter build apk --release --split-per-abi --target-platform android-arm64`

---

## 0. 结论摘要

| 项 | 结论 | 证据 |
| --- | --- | --- |
| 播放器硬编码色 | 从 26 处降到 **1 处**（亮度遮罩必须中性黑）+ 1 处 `Colors.transparent`（modal 结构） | §2.3 |
| 颜色来源 | 100% 由 `Theme.of(context).colorScheme` 派生，无第二套 ThemeData | §1、§2.1 |
| 深浅色 | 深色/浅色切换后播放器面板、错误卡、选集面板即时跟随 | §3.1、`UI2B2_27/39/40` |
| 动态取色 | 走 App 既有链路（`systemAccentProvider` → `resolveColorScheme` → `PlayerTokens.accent`），播放器不另取色 | §2.2 |
| 视频画面 | 零滤镜：仅亮度用黑色遮罩，不叠主题色 | `player_video_surface.dart:36` |
| U1 残留 `PLAYER save` | **已修**：位置/时长未变化不再落库；退出后 14s 内无任何 `PLAYER save` | §4.1 |
| U2 退出后横屏残留 | **已修**：根因是 `DeviceOrientation.values`（= FULL_SENSOR，忽略旋转锁），改为空列表交还系统 | §4.2 |
| 巴士动漫真实播放 | **PASS**：`PLAYER init ok dur=1:32:05 size=1920x800`，pos 递增、`PLAYER save` 5s 节奏 | §5.2 |
| Release 构建 | 16,920,075 B / `C5742C84…5BB294`（安装成功） | §6 |

---

## 1. 主题分层策略（写进代码注释，也是本次迁移的判据）

播放器是「媒体画布」，不是普通 App 页面，因此颜色策略分四层：

1. **画面层（永远中性）**
   - `canvas`（`0xFF000000`）、`scrimTop`（深色 `0xCC000000` / 浅色 `0xD9000000`）、`onMedia`（白）、`onMediaMuted`（白 80%）。
   - 理由：视频内容本身的亮度/色域不可控，媒体层必须用中性深底 + 白字保证任何片源下都可读。
2. **交互层（跟随 ColorScheme，动态取色在此体现）**
   - `accent`=`scheme.primary`、`onAccent`=`onPrimary`、`accentContainer`/`onAccentContainer`=`secondaryContainer`/`onSecondaryContainer`、`trackActive`=`scheme.primary`。
   - 用于：播放/暂停主按钮、进度条已播段与滑柄、当前线路 chip、当前集高亮。
3. **面板层（随明暗切换材质，不跟随强调色）**
   - 深色：`panelSurface=0x66000000`、`panelSurfaceStrong=0xCC000000`、`onPanel=白`。
   - 浅色：`panelSurface=scheme.surface(α .94)`、`panelSurfaceStrong=scheme.surfaceContainerHigh(α .97)`、`onPanel=onSurface`、`onPanelMuted=onSurfaceVariant`。
   - 用于：底栏、错误卡、结束卡、拖动预览卡、选集面板。
4. **视频画布层（零滤镜）**
   - 只有亮度遮罩 `ColoredBox(Color.fromRGBO(0,0,0,1-brightness))`，没有任何 `ColorFiltered`/`BlendMode`。

> 不新建 ThemeData：`PlayerTokens.of(context)` 仅读取 `Theme.of(context).colorScheme` 与 `brightness`。

---

## 2. 代码改动

### 2.1 `lib/ui/player/player_theme.dart`（重写，+106 −?）

```dart
factory PlayerTokens.of(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  final isLight = scheme.brightness == Brightness.light;
  const canvas = Color(0xFF000000);
  final mediaScrim = isLight ? const Color(0xD9000000) : const Color(0xCC000000);
  final panel = isLight
      ? scheme.surface.withValues(alpha: 0.94)
      : const Color(0x66000000);
  final panelStrong = isLight
      ? scheme.surfaceContainerHigh.withValues(alpha: 0.97)
      : const Color(0xCC000000);
  ...
  return PlayerTokens(
    accent: scheme.primary,
    onAccent: scheme.onPrimary,
    accentContainer: scheme.secondaryContainer,
    onAccentContainer: scheme.onSecondaryContainer,
    ...
  );
}
```

语义字段：`isLight / canvas / scrimTop / panelSurface / panelSurfaceStrong / panelBorder / overlayScrim / onMedia / onMediaMuted / onPanel / onPanelMuted / track / trackBuffered / trackActive / accent / onAccent / accentContainer / onAccentContainer`。

### 2.2 动态取色链路（未新增任何取色代码）

```
ThemeMode/seed（我的 → 主题）
  → appearanceProvider（lib/app.dart:34）
  → seed = primaryColor ?? systemAccentProvider ?? 默认蓝（lib/app.dart:38）
  → resolveColorScheme(light/dark)（lib/theme/color_scheme.dart:8）
  → buildAppTheme（lib/theme/app_theme.dart:35）
  → Theme.of(context).colorScheme
  → PlayerTokens.of(context)（本次新增的唯一入口）
```

即：系统动态色变化时，`scheme.primary` 变 → `PlayerTokens.accent/trackActive/accentContainer` 跟着变，播放器无需重启、无需单独监听。

### 2.3 硬编码色迁移清单（迁移后仅剩 2 处，均有明确理由）

| 文件 | 迁移前 | 迁移后 |
| --- | --- | --- |
| `player_view.dart:105` | `backgroundColor: Color(0xFF000000)` | `tokens.canvas` |
| `player_top_controls.dart:43` | 渐变 `[0xCC000000, 0x00000000]` | `[tokens.scrimTop, tokens.scrimTop.withValues(alpha:0)]` |
| `player_top_controls.dart:57/70/94/118/126` | 白 | `tokens.onMedia` |
| `player_top_controls.dart:75` | `0xCCFFFFFF` | `tokens.onMediaMuted` |
| `player_bottom_controls.dart:52/60/98` | 白 | `tokens.onPanel` / `tokens.onAccent` |
| `player_bottom_controls.dart:114` | `0x66000000` | `tokens.panelSurface` |
| `player_progress_bar.dart:45` | overlay `0x33FFFFFF` | `tokens.trackActive.withValues(alpha:0.24)` |
| `player_stage.dart:441/448` | `0xCC000000` / 白（拖动预览卡） | `tokens.panelSurfaceStrong` / `tokens.onPanel` |
| `player_ended_view.dart:28/38/45` | `0xCC000000` / 白 / `0xCCFFFFFF` | `tokens.panelSurfaceStrong` / `onPanel` / `onPanelMuted` |
| `player_error_view.dart` | 白字 + 无卡片底 | `dense` 分支用 `panelSurfaceStrong` + `onPanel/onPanelMuted`；整屏分支用 `onMedia/onMediaMuted` |
| `player_episodes_sheet.dart:99` | `colorScheme.secondaryContainer` | `tokens.accentContainer` + `tokens.onAccentContainer` |
| 保留：`player_stage.dart:312` | `Colors.transparent` | 保留（`showModalBottomSheet` 结构色，不是视觉色） |
| 保留：`player_video_surface.dart:36` | `Color.fromRGBO(0,0,0,1-brightness)` | 保留（亮度遮罩必须是中性黑） |

### 2.4 播放键语义

`player_bottom_controls.dart` 主播放键由 `IconButton.filledTonal` 改为 `IconButton.filled` + `IconButton.styleFrom(backgroundColor: tokens.accent, foregroundColor: tokens.onAccent)`；全屏键保留 `filledTonal` 但图标取 `tokens.onAccentContainer`。布局、尺寸、位置未变。

---

## 3. 真机验证（主题）

### 3.1 深浅色

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| App 深色（我的 → 主题 → 深色） | 首页、换源面板、播放器底栏/顶栏、错误卡全部转深色 | `UI2B2_23_home_dark.png`、`UI2B2_25_sheet_scan.png`、`UI2B2_27_dark_controls.png` |
| App 浅色（我的 → 主题 → 浅色） | 首页、换源面板、选集面板、错误卡转浅色；视频区仍中性黑 | `UI2B2_42_home.png`、`UI2B2_38_sheet2.png`、`UI2B2_40_episodes_light.png`、`UI2B2_39_light_controls.png` |
| 切换即时性 | 切完返回播放器即生效，无重启、无残留旧色 | 同上（同一进程内切换） |

### 3.2 对比度观察

- 深色：底栏 `0x66000000` 落在实拍画面上，时间/倍速为白 → 与画面亮度无关始终可读；主按钮用 `accent`（深色主题下为亮色）对比充分。
- 浅色：底栏 `surface α.94` 自带材质底，`onSurface` 深字在浅底上可读；错误卡 `surfaceContainerHigh` 在黑色画布上形成明确卡片边界（`UI2B2_39`）。
- 视频画面：深浅色两套下同一帧色彩一致（未叠滤镜）。

### 3.3 未覆盖

- 「系统动态取色换壁纸后播放器强调色变化」未做端到端截图验证：需要改系统壁纸/主题色，设备上会串改其它 App 观感。当前证据为链路代码 + 浅/深两套实测（动态色与深浅色共用同一 `scheme` 入口）。
- 浅色主题下「正在播放」的底栏截图未取到：本轮复测时巴士源把该条线路改成了 `vx:` 协议（`Video player had error vx: Source error`），播放态无法复现；浅色主题的控制层已由顶栏（`UI2B2_39`）与选集/底栏同 token 体系覆盖。

---

## 4. 遗留生命周期

### 4.1 U1：退出后仍周期性 `PLAYER save`

**复现（修复前）**：多播放路由堆叠后返回列表，logcat 每 5s 出现同一位置 `PLAYER save pos=5388743 dur=5615744`。

**根因（两层）**：

1. `PlayerStageState._onSnapshot` 每 5s 无条件落库，即使 `position/duration` 一个字节都没变 —— 暂停/缓冲/停在错误页时都会持续写入并打日志。
2. 多路由堆叠时，旧 `PlayerStage` 的监听在页面 pop 动画期间仍存活，继续按 5s 节拍打点。

**修复**：

```dart
final int posMs = s.position.inMilliseconds;
final int durMs = s.duration.inMilliseconds;
final bool changed = posMs != _savedPositionMs || durMs != _savedDurationMs;
if (!changed && _dupLogged) return;          // 同位置只留一次 dup 痕迹
_lastSavedAt = now;
_dupLogged = !changed;
debugPrint('PLAYER save pos=$posMs dur=$durMs${changed ? '' : ' dup=true'}');
if (!changed) return;                        // 未变化不再写库
_savedPositionMs = posMs;
_savedDurationMs = durMs;
widget.onPositionChanged(posMs, durMs);
```

另外新增两条生命周期日志用于取证：`PLAYER stage create id.len=… url.len=…`、`PLAYER stage dispose id.len=… phase=…`。

**修复后证据**：

```
19:44:10.455  PLAYER save pos=0     dur=5525160
19:44:15.457  PLAYER save pos=64555 dur=5525160
19:44:17.563  PLAYER stage dispose id.len=16 phase=paused
（其后 14s 内：无任何 PLAYER save）
```

多次进出（连续两次进入/退出）后同样无残留 save。

### 4.2 U2：退出播放器后仍停在横屏

**根因**：`dispose`/退出全屏时用 `SystemChrome.setPreferredOrientations(DeviceOrientation.values)` 恢复方向。`values` 包含 4 个方向，Android 侧等价于 **FULL_SENSOR**，会**忽略用户的旋转锁**；设备物理姿态是横放时，恢复后仍然是横屏。

**修复**：改为空列表，把方向控制权交还系统（尊重旋转锁）：

```dart
SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
```

三处调用点统一（`player_stage.dart` 的 `dispose`、`_toggleFullscreen` 退出分支，`player_view.dart` 的 `_restoreOrientation`），并删掉 `dispose` 里重复的 `if (_fullscreen)` 分支。

**修复后证据**（`accelerometer_rotation=0`、`user_rotation=0`，即系统锁竖屏）：

| 路径 | 进入播放器 | 退出后 |
| --- | --- | --- |
| 正常播放页返回 | 2160×1856（横屏） | **1856×2160（竖屏）** `UI2B2_34` |
| 控制器错误页（`vx:`）返回 | 2160×1856 | **1856×2160（竖屏）** `UI2B2_34` 同轮 |
| 换源面板（浅色） | — | 竖屏 `UI2B2_38` |

> 说明：测试过程中一度看到「退出后仍横屏」，核对 `settings get system accelerometer_rotation` 发现是 **1**（系统自动旋转被打开），设备物理横放所致，不是 App 锁定；把旋转锁回竖屏后复测即为上表结果。

### 4.3 `PLAYER page dispose` 未观察到

`_PlayerViewState.dispose` 里已加日志，但 Release 运行中始终未打印（`PLAYER stage dispose` 正常打印）。这不是「用屏蔽日志掩盖」：
- 监听器释放在 `PlayerStageState.dispose`（已打印），且修复后 **14s 内零 save**，功能上证明监听已断；
- 页面 `State.dispose` 的日志缺失属于观测缺口，登记为未解决项 U4，不改导航架构去迁就日志。

---

## 5. 真机测试矩阵

### 5.1 生命周期

| 用例 | 结果 | 证据 |
| --- | --- | --- |
| 单次进入/退出播放器 | PASS | `stage create/dispose` 成对 |
| 连续两次进入/退出 | PASS | 无残留 save |
| 错误页退出方向恢复 | PASS | 竖屏截图 |
| 退出后 14s 无 `PLAYER save` | PASS | logcat |
| `PLAYER page dispose` 日志 | NOT OBSERVED | §4.3 |

### 5.2 巴士动漫（Dm84）真实播放

```
PLAYER page create site=Dm84 flag=线路2 id.len=16
PLAYER stage create id.len=16 url.len=216
PLAYER phase initializing -> paused
PLAYER save pos=0 dur=5525160
PLAYER init ok dur=1:32:05.160000 size=1920x800 aspect=2.4
PLAYER state[after-init] host=cibn-edge-5g.1ljx.com qlen=91
PLAYER phase paused -> playing
PLAYER state[t2s] pos=1518  buf=53120
PLAYER state[t4s] pos=3450  buf=57080
PLAYER state[t6s] pos=5455  buf=57080
PLAYER state[t8s] pos=7454  buf=63080
PLAYER save pos=4718 dur=5525160
```

结论：**真实源真实播放**（非 Mock），起播 1920×800、位置真实递增、每 5s 落库一次。截图 `UI2B2_07_player_dark.png`、`UI2B2_27_dark_controls.png`。

> 复测注意：同一 Dm84 条目在 20:0x 再取时站点把线路 2 的地址换成了 `vx:`（JX 协议），ExoPlayer 直接 `Source error`；这是源侧数据变化，非本次改动引入。

### 5.3 主题

| 用例 | 结果 | 证据 |
| --- | --- | --- |
| 深色：播放器底栏/顶栏 | PASS | `UI2B2_27` |
| 深色：换源面板 | PASS | `UI2B2_25` |
| 深色：错误卡 | PASS | `UI2B2_20`（黑底白字） |
| 浅色：首页/换源面板 | PASS | `UI2B2_42`、`UI2B2_38` |
| 浅色：选集面板 + 当前集高亮 | PASS | `UI2B2_40` |
| 浅色：错误卡 + 顶栏 | PASS | `UI2B2_39` |
| 浅色：播放中底栏 | NOT TESTED | §3.3 |
| 动态取色端到端 | PARTIAL | §3.3（代码链路 + 同入口实测） |

---

## 6. 构建产物

| 项 | 值 |
| --- | --- |
| 命令 | `flutter build apk --release --split-per-abi --target-platform android-arm64` |
| 文件 | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| 大小 | **16,920,075 B** |
| SHA-256 | **`C5742C843481F242CE998375B1A57C99FF592CD0D8C8CB0BE9660DB3895BB294`** |
| 安装 | `adb install -r` → Success，versionCode=2001，`primaryCpuAbi=arm64-v8a` |
| analyze | `flutter analyze lib/ui/player` → **No issues found** |

> 中间还构建过 `8EEB643ECCDEEAA67BCF168BF09C4556A36D1AE4DF641F81A83B5DF616EA6848`（16,920,267 B，含方向修复前的 `DeviceOrientation.values` 版本），最终包以上表为准。

---

## 7. 改动清单

```
 lib/ui/player/panels/player_episodes_sheet.dart   |  14 ++-
 lib/ui/player/player_theme.dart                   | 106 +++++++++++++++-----
 lib/ui/player/player_view.dart                    |  50 ++++++++-
 lib/ui/player/widgets/player_bottom_controls.dart |  22 +++--
 lib/ui/player/widgets/player_ended_view.dart      |   7 +-
 lib/ui/player/widgets/player_error_view.dart      |  10 +-
 lib/ui/player/widgets/player_progress_bar.dart    |   8 +-
 lib/ui/player/widgets/player_stage.dart           |  50 +++++++---
 lib/ui/player/widgets/player_top_controls.dart    |  25 ++---
 9 files changed, 215 insertions(+), 77 deletions(-)
```

完整 Diff：`docs/P2_S12_P_UI-2B-2_代码Diff.patch`（`git diff -w` 生成，可直接 `git apply`）。

边界核查：
- 未改 `lib/ui/player/` 之外的任何 Dart 文件；
- 未改 `android/`（Kernel/Bridge/RouteCore 零 diff）；
- 未改 Layout/尺寸/位置/动画曲线/手势判定；
- 未新增依赖、未新增 ThemeData。

---

## 8. 未解决问题

| 编号 | 问题 | 影响 | 建议 |
| --- | --- | --- | --- |
| U3 | 历史记录标题重复拼接（`A · A · A · TC`） | 观感问题，随进入次数增长 | UI-2C 或历史模块单独修；本轮不属主题/生命周期 |
| U4 | `PLAYER page dispose` 日志未观察到 | 观测缺口，不影响功能 | 需要在 debug 构建复现，确认是日志被吞还是页面被保留 |
| U5 | 部分站点线路返回 `vx:` 协议 | 直接 `Source error`，非播放器缺陷 | 属解析/JX 能力范围（UI-2C 前置条件） |
| U6 | 浅色主题「播放中底栏」截图缺失 | 证据不完整 | 待有可播线路时补拍 |

---

## 9. 回滚

```bash
git revert <本阶段提交>
# 或
git reset --hard e6b2110
adb install -r P2_backup/UI2B1_arm64.apk   # 上一阶段包
```

---

## 10. 明确没做的事

- 没有进入 UI-2C（未做布局重排、未接字幕/音轨/弹幕、未做 Fold 断点新方案）；
- 没有替换 UI-1 的正式布局（四态视觉零改动）；
- 没有改播放源、解析、HTTP headers、Quark、Kernel、站点路由；
- 没有新增任何「未支持能力」的假按钮；
- 没有用 `-keep`/日志屏蔽掩盖问题：U1 是行为修复（不再写库），不是只关日志。
