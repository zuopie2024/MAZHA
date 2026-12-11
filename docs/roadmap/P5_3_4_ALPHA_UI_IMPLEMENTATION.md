# P5-3-4-α-UI 实现与验证记录

> 基线：`16abe3a91bda37903ac1bd8cf6b8121ea35b8e3c`（α 底层）。
> 本阶段：播放器常驻控件 BunPod Expressive 化 + 右上改画面比例入口 + 右下改音轨入口 + 更多面板去重。
> 证据目录：`docs/evidence/p5/`。

## 1. 代码改动

| 文件 | 类别 | 说明 |
|---|---|---|
| `lib/ui/player/stage_v2/ref_player_stage.dart` | 改（P9 载体之外的 stage_v2 文件） | 顶栏改为「关闭 / 比例胶囊 / 比例键 / 齿轮」；`_PlayPauseMorph` 统一弹簧形状（播放=正圆 26、暂停=圆角方 16）；±10 秒与锁/字幕/音轨键全部走 `ExpressiveIconButton`；`aspectLabel` 常驻显示当前比例 |
| `lib/ui/player/stage_v2/ref_progress.dart` | 改 | 新增 `buffered` 段（缓冲段与已播段分离），手柄/轨道沿用原结构 |
| `lib/ui/player/stage_v2/ref_glyph.dart` | 改 | 新增 `RefGlyph.aspect`（比例入口专用字形），其余字形未动 |
| `lib/ui/player/stage_v2/ref_more_sheet.dart` | 改 | `RefMoreAction` 删 `aspect/audio/subtitle`，保留 `{episodes, quality, speed, switchLine, refreshSession, reparse}`；删 `aspectValue`，改由胶囊常驻 |
| `lib/ui/player/panels/player_aspect_panel.dart` | 新增 | `showPlayerAspectPanel` / `PlayerAspectPanelBody`：四模式（自适应/16:9/4:3/充满）真实勾选、点击下发后**回读确认**一致才关闭面板，不一致保留面板并显示 `player.p129` |
| `lib/ui/player/controller/player_aspect.dart` | 新增 | `PlayerAspectMode` 四值 + `PlayerAspectController extends ValueNotifier<PlayerAspectMode>`（`select` 记录请求、`confirm` 由真实渲染回写） |
| `lib/ui/player/controller/player_aspect.dart`（状态源接入） | 改 | `player_view` 持有 controller，`PlayerStage` 通过 `aspectMode` 订阅 |
| `lib/ui/player/player_view.dart` | 改 | 注入 `PlayerAspectController`、`aspectLabel`、`onAspect`、`showPlayerAudioPanel` 入口接线；移除 `subtitle_picker` 的 import |
| `lib/ui/player/panels/player_audio_panel.dart` | 改 | 切换后**回读确认**：内核返回列表里目标未选中 → `player.p129`，不宣布成功；内核自带错误优先展示 |
| `lib/l10n/player_option_strings.dart` | 改 | 新增 `player.p130`（画面比例）/`p131`（关闭画面比例面板）等 7 语言条目 |

> 未改动：`lib/ui/player/widgets/subtitle_picker.dart`（旧全屏页类保留，其测试 p8n/p8o 仍在）、
> 设置面板 `player_option_sheets.dart` 内部、字幕面板 `player_subtitle_panel.dart` 内部结构（只在其入口处接线）。
> `player_stage.dart`（P9 载体）本阶段**未改动**。

## 2. 自动化测试

新增 `test/p5_3_4_alpha_ui_test.dart`（18 例）：

| 组 | 用例 | 覆盖点 |
|---|---|---|
| A 比例面板 | A1–A7 | 四模式唯一勾选、勾选跟随 `ValueListenable`、点击下发并关闭、回读不一致不关面板不勾选、异常显示真实原因并恢复可点、深浅色 + 减少动效、连点只发一次 |
| B HUD | B1–B4 | `RefGlyph.aspect` 存在、`RefGlyphIcon` 可绘制、`RefProgressBar.buffered` 透传、播放/暂停 morph 源码守卫 |
| C 入口唯一性 | C1–C6 | 更多面板行集合与下发给 `onAction`、枚举精确集合、舞台不引用被删动作、三类面板各接线 1 次、更多面板无比例/音轨/字幕/锁定行、`player_view` 不再 import 旧字幕页 |
| D 音轨 | D1 | 内核返回列表目标未选中 → 不宣布成功（显示 `p129`，保留旧选中） |

守卫同步：`test/p5_3_panel_test.dart` 容器调用方白名单加入 `player_aspect_panel.dart`。

## 3. 静态分析与全量测试

- `flutter analyze lib --no-pub` → **364 issues / 0 error**（与 P5-3-3 基线一致）
- `flutter analyze lib test --no-pub` → **512 issues / 0 error**
- 全量 `flutter test --concurrency=1 --no-pub` → **2504 passed / 9 skipped / 0 failed**

## 4. 真机验收（Fold6 SM-W9025 / Android 15 / 内屏 1856×2160）

APK **2452** = `40,568,064 B` / SHA-256 `BCC212EAD1A2B7C62A8CDA355BD1DEDF48806C91F55BDD301509C83710739386`
（`versionCode=2452`，`adb install -r` 成功）

| # | 证据文件 | 内容 | 结论 |
|---|---|---|---|
| 1 | `p5_3_4_alpha_ui_hud_2452.png` | 完整控制层：左关闭、右上「自适应」胶囊 + 比例键 + 齿轮、中央 −10 / 暂停（正圆）/ +10、底部时间 + 缓冲段 + 锁/字幕/音轨 | PASS |
| 2 | `p5_3_4_alpha_ui_paused_2452.png` | 暂停态：播放三角 + **圆角方形**（半径 16），与播放态正圆形成真实 morph | PASS |
| 3 | `p5_3_4_alpha_ui_aspect_2451.png` | 比例面板：四模式，自适应勾选 | PASS |
| 4 | `p5_3_4_alpha_ui_aspect_16x9_2451.png` | 选 16:9 后：画面真实改为 16:9 裁切，胶囊标签变「16:9」 | PASS |
| 5 | `p5_3_4_alpha_ui_audio_2451.png` | 右下音轨入口 → 音轨面板：真实单轨「音轨 1 / und · 立体声 · mp4a.40.2」+ 单轨说明 | PASS |
| 6 | `p5_3_4_alpha_ui_more_dedup_2451.png` | 更多面板只剩 选集/清晰度/播放速度 + 刷新会话/重新解析（比例、音轨、字幕行已删） | PASS |
| 7 | `p5_3_4_alpha_ui_locked_2452.png` | 锁定键按下反馈（软高亮）；锁定后控制层未按预期收起 | PARTIAL |

> 坐标注记：顶栏 y=73 落在系统 status bar 可点区（0–85px），非沉浸态首次点击会被系统吞掉；
> 控制层 3 秒自动隐藏，需在窗口内完成点击（本轮取证脚本已按此操作）。

## 5. NOT TESTED（如实）

- 多码率 HLS 真机切档 / 真实 override 恢复自动：release 包无「输入播放地址」入口，
  无法把公开 master playlist 注入应用（`AndroidManifest` 无 deep link、`lib/**` 无 URL 入口、
  直播源只有模型无 UI）→ NOT TESTED（α 阶段源码 + 单测已 PASS）。
- 外屏 / 半折叠 / 展开横屏布局：未翻折设备 → NOT TESTED。
- 浅色主题：播放器控制层固定深色（P5-3-2 登记）→ NOT TESTED。
- TalkBack 实际播报、字体放大、Reduced Motion 真机：未开辅助功能服务 → NOT TESTED。

## 6. 构建与门禁

| 项 | 结果 |
|---|---|
| `flutter analyze lib` | 364 issues / 0 error |
| `flutter analyze lib test` | 512 issues / 0 error |
| 本阶段新测试 | 18 passed |
| 全量 `flutter test --concurrency=1` | 2504 passed / 9 skipped / 0 failed（含新增 18） |
| Android 原生构建 | `assembleRelease` 成功（Gradle 331.6 s） |
| Release APK | 2452 = 40,568,064 B / `BCC212EA…F739386` |
