# 播放器选项面板本地化 · 接线收尾

基线：`480cdc4`（表与测试已提交）→ 本轮补齐 model 层文案上移与全部调用点。

## 1. model 层文案上移（不引 UI 依赖）

| 文件 | 改动 |
| --- | --- |
| `lib/ui/player/controller/player_tracks.dart` | 删除 `audioSummary` / `videoSummary` 两个本地化 getter；删除 `audioTrackLabel` / `audioTrackDetail` / `videoTrackLabel` / `videoTrackDetail` 四个返回中文的函数；新增 `PlayerTrackFormat`（四个回调）与 `neutralTrackFormat`（非 UI 兜底，输出 `#1 (en)`、`2ch`，不含任何自然语言）；`readPlayerTracks` / `selectAudioTrackById` / `selectVideoTrackById` 增加可选 `format` 参数；`播放器尚未就绪`/`轨道已失效，请重新打开面板` 改为稳定错误码 `player_not_ready` / `track_expired`，由 UI 映射 |
| `lib/ui/player/controller/player_orientation.dart` | 删除 `enum PlayerOrientationPolicy` 的 `String get label`，枚举只剩业务值 |
| `lib/ui/player/panels/track_text.dart`（新增） | UI 映射层：`orientationLabelOf` / `audioSummaryOf` / `videoSummaryOf` / `audioTrackLabelOf` / `audioTrackDetailOf` / `videoTrackLabelOf` / `videoTrackDetailOf` / `playerTrackFormatOf`，全部走 `playerString/playerStringf` |

`PlayerTrackOption{id,label,detail,selected}` 结构、`PlayerTracks` 字段、枚举值与业务语义均未改动；`const` 构造保持可用（`neutralTrackFormat` 是 `final` 顶层常量，不参与 `const` 表达式）。

## 2. 调用点接线

| 文件 | 接线处 |
| --- | --- |
| `panels/player_option_sheets.dart` | 46 处 → `playerString/playerStringf`；`tracks.audioSummary/videoSummary` → `audioSummaryOf/videoSummaryOf(..., AppStrings.of(context))` |
| `panels/player_track_panel.dart` | 8 处；`readPlayerTracks/selectAudioTrackById/selectVideoTrackById` 传入 `playerTrackFormatOf(AppStrings.of(context))`，中文错误码由 `player.p67/p68` 映射 |
| `panels/player_episodes_sheet.dart` | 3 处（选集标题 / 共 N 集 / 正在播放第 N 集） |
| `panels/player_library_panel.dart` | 3 处（选集 · 线路 / N 集 / 已看·在看 后缀） |
| `widgets/player_bottom_controls.dart`、`widgets/player_stage.dart` | `policy.label` → `orientationLabelOf(policy, AppStrings.of(context))` |

新增 key 说明：`player.p70`–`player.p76` 只覆盖首轮 74 条清单漏掉的**选集抽屉**文案（选集 / 共 {count} 集 / 正在播放第 {index} 集 / 选集 · 线路 / {count} 集 / 已看 / 在看），没有与既有 69 条重复。总数 76。

## 3. 测试

`test/player_option_l10n_test.dart`（6 例）+ `player_episode_logic_test` + `detail_section_order_test` + `l10n_coverage_test` → **28 passed**。

新增用例：六个播放器源文件（两个面板 + 选集抽屉两文件 + 两个 controller）中，**字符串字面量里零中文字符**（行注释允许中文，单独剔除）。

`flutter analyze lib --no-pub`：**0 error / 230 issues**。

## 4. 真机

- APK：`36,477,210 B` / `4416942347629DF1E420D8562248A2675F0A4AE9508C469CDB93446FA717352F`（universal 包含全部 ABI，此前 17 MB 版本为单 ABI 产物）
- 装机：`2026-11-16 15:15` 前后，`versionName=0.1.0` / `versionCode=2002`
- 安装方式：`adb install -r`（保留了应用数据与订阅），启动后首页、发现、片单渲染正常，`logcat -s flutter:V` 无新增异常

| 验收 | 结果 |
| --- | --- |
| 面板文案接线（代码层） | PASS（源码零中文 + 28 测试） |
| 中/英面板实际显示 | NOT_TESTED：设备当前站源需网盘授权（夸克扫码弹窗）或 `站点未加密`，本轮没有可进入的播放页；且顶层无障碍悬浮层 `hello.litiaotiao.app` 会拦截部分点击 |
| 法语/西语/日语/韩语/俄语面板 | NOT_TESTED（同上） |

未验证项按纪律不冒充，下一轮拿到可播放直链后补验。

## 5. 保护范围

`android/`、`pubspec.yaml`、`spider/` 相对 `2692892` **diff 0**；工作区提交后 clean。
