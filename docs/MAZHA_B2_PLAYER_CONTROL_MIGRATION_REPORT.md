# MAZHA B2 报告：播放器控制区重排与能力分期

- 基线：`98e2b53`（B1 报告提交）
- B2-1 审计：`0ad9d82`（`docs/MAZHA_B2_PLAYER_AUDIT_AND_HDR_DESIGN.md`，播放器源码零改动）
- B2-2 首次落地：`3d5f6e7`
- **B2-2 布局纠正（以任务书 m79101 为准）：`b229057`**
- 本报告提交：见文末

## 一、任务书纠正后的实现方式

任务书 m79101 明确：八项操作**不是**新增一行放在进度条附近，而是**占用原「倍速」控件所在的区域**。本轮按此重做：

| 位置 | 之前（3d5f6e7） | 现在（b229057） |
| --- | --- | --- |
| 进度条 | 独立一行（时间/轨道/时长） | **完全未改动**：位置、宽度、独立布局都不变 |
| 进度条下方那一行 | 倍速 MenuAnchor + Spacer + 方向控制 | **八项操作** + 8dp 间距 + 方向控制 |
| 倍速入口 | 在该行左侧 | **移出该位置**，只保留在「更多」面板（`lib/ui/player/panels/player_option_sheets.dart:152-158` `_MoreResult.speed`） |
| 额外整行 | 曾在进度条上方叠一层 `PlayerHudBar` | **已删除该层**，不再有第九行 |

关键代码：

- `lib/ui/player/widgets/player_hud_bar.dart`：新增 `bool dense`；`dense=true` 时高度 44（否则 62）、图标 18（否则 22）、字号 10（否则 11），并且不显示原因副行（原因交由 tooltip 与语义标签）。横向可滚动，顺序即 `buildPlayerHudActions` 的固定顺序。
- `lib/ui/player/layouts/player_portrait_layout.dart`：`_PortraitBottomBar` 参数由 `speed` / `onSpeedSelected` 换成 `hudActions` / `onHudAction`；第二行改为 `Expanded(child: PlayerHudBar(dense: true, …))` + `SizedBox(width: 8)` + `PlayerOrientationControl(...)`；整段倍速 `MenuAnchor` 删除；未再使用的 `_speeds` 常量删除（倍速只由「更多」面板提供，避免两处维护）。
- `lib/ui/player/widgets/player_stage.dart`：撤回 `Column[PlayerHudBar, _PortraitBottomBar]`，恢复为单一 `_PortraitBottomBar(hudActions: buildPlayerHudActions(...), onHudAction: _onHudAction, …)`。

## 二、八项与状态

固定顺序（`lib/ui/player/controller/player_hud_actions.dart`）：

1. 刷新播放 2. 上一集 3. 下一集 4. 重新解析 5. 音轨 6. 清晰度 7. HDR 8. 画面比例

- 上一集/下一集：接 `PlaybackSequencer` 既有队列（`player_stage.dart:1457/1464/1479/1492`），无上一集/下一集时禁用并给原因（如「已经是第一集」）。
- 刷新播放 → `onRefreshSession`；重新解析 → `onReparse`。
- 音轨：显示真实当前音轨名；**切换无底层接口 → 置灰 + 「切换能力待 B3」**。
- 清晰度：只显示站源真实画质标签，**不把 `EpisodeQuality` 包装成轨道切换**；无切换能力 → 置灰 + 「切换能力待 B3」。
- HDR：**不伪造检测结果**，未接入时显示「HDR 检测能力待 B3」，不默认显示已启用。
- 画面比例：文案已由「自适应」改为「画面比例 · 适应」，点击接现有比例选择；**不虚构码率自适应**。

## 三、真机证据（SM-W9025 / Android 15，外屏竖屏非全屏）

APK **2085**：`18,841,620 B`、SHA256 `E11C5977F8C2E33704C29B14F2D7F9E934BD2A54A25A3074D12F3FA9E4460755`、`versionCode=2085`、`lastUpdateTime=2026-11-25 18:03:39`。

实测（`docs/evidence/source_p7_phase_b2/b2_2_hud_in_speed_slot_2085.png`，视频真实播放中 02:15 / 03:32）：

| 检查点 | 结果 |
| --- | --- |
| 进度条位置/宽度 | 未移动、未被覆盖，仍是独立一行 |
| 八项位置 | 位于原倍速所在行，从左到右依次排列 |
| 八项顺序 | 刷新播放 → 上一集 → 下一集 → 重新解析 → 音轨 → 清晰度 → HDR → 画面比例 |
| 音轨/清晰度/HDR | 置灰（真实无能力），无点击假反馈 |
| 顶栏 | 只有返回 + 片名/次级信息 + 全屏 |
| 方向控制 | 仍在最右，未被挤压 |
| 起播链路 | 正常播放（02:15 在走），HUD 未破坏播放 |

对照：`b2_2_hud_before_relocation_2083.png` 是纠正前（八项被放在进度条上方、失败卡片压住中间项）的现场。

## 四、验收状态

| 项 | 状态 |
| --- | --- |
| 八项占用原倍速区域、顺序固定 | PASS（2085 真机截图） |
| 进度条未移动/未覆盖 | PASS（2085 真机截图） |
| 不额外插入整行 | PASS（代码 + 截图只有一行） |
| 每项图标 + 文字 + 禁用状态 | PASS（真机可见；禁用原因在 dense 模式走 tooltip/语义） |
| 更多面板不重复八项 | PARTIAL：更多面板仍保留倍速（按要求移入低频区），八项对应的刷新/上下集/重解析未在其中重复；**未逐项点开更多面板核对** |
| 上一集/下一集真机点击 | PARTIAL：位置与启用态已验证，**未逐个点击**（本片为 AI 单集源） |
| 外屏竖屏非全屏 | PASS |
| 外屏全屏 | NOT TESTED |
| 内屏竖屏非全屏 | NOT TESTED |
| 内屏全屏 | NOT TESTED |
| 音轨/清晰度/HDR 真实切换 | BLOCKED（B3 底层接口未实现，本轮按决策只置灰） |

## 五、B3 预留接口（供后续实现）

1. 视频轨道 HDR 元数据读取（对应 MM `DecoderRenderersFactory.java:412` `ColorInfo.isTransferHdr`）。
2. 设备 HDR 显示能力检测（MM `:478 VideoOutput.displaySupportsHdr`）。
3. 当前 HDR 输出状态（直通 / 色调映射 / 不支持 / 检测失败，见 `0ad9d82` 六态）。
4. HDR 直通与色调映射切换。
5. 音轨读取与真实选择（现有只有 `readPlayerTracks`，缺 `selectTrack`）。
6. 视频轨道与可用清晰度读取及真实选择（不得复用 `EpisodeQuality`）。

## 六、回归与边界

- 倍速入口从播放器底栏移到「更多」面板，这是任务书要求的位置变更，**功能未删除**。
- 未改详情页、订阅、账号、网盘、观看记录、`AppWindowGuard`；未动起播链路与播放器生命周期。
- `flutter analyze lib/ui/player`：**0 error**（9 issues，均为既有 warning/info）。
- `flutter test test/player_hud_actions_test.dart test/player_neighbor_episode_test.dart test/player_episode_logic_test.dart`：**21 passed**。
- 全量测试本轮未重跑（上一轮 905 passed / 16 failed 为 B1–B16 基线），下一轮开工前补跑对账。

## 七、未做（明确不越界）

- 未实现 B3 的音轨/清晰度/HDR 真实切换。
- 未做「更多」面板的重新设计（仅确认倍速留在那里）。
- 未进 B3。
