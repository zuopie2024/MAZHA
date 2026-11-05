# UI-2C-6-1｜C 态（展开竖屏）布局纠偏报告

- 基线：`e15467f`（UI-2C-6-0 只读审计）
- 设计基准：`bf4f5a7`（UI-1 Cinema × Expressive 定稿）
- 设备：SM-W9025（W25 / Fold6，Android 15，内屏 1856×2160 @2.63）
- 测试源：巴士动漫（Dm84）《我只想安静地打游戏 第二季》线路 1 · 第 154 集
- 构建：`flutter build apk --release --split-per-abi --target-platform android-arm64`

---

## §0 判定总表

| 编号 | 验收项 | 判定 | 依据 |
| --- | --- | --- | --- |
| C-1 | 控制层收敛为唯一一套（进度条 / 播放键 / 比例入口各一处） | **PASS** | 源码：旧 `PlayerTransportBar` 与视频内迷你时间轴整体删除；实拍 `UI2C61_06_C_chrome.png` |
| C-2 | C 态进入即沉浸：视频贴顶、控制层默认隐藏 | **PASS** | 实拍 `UI2C61_04_C_ready.png` / `UI2C61_05_C_playing.png`（只剩左下极简时间） |
| C-3 | 点视频唤出控制层，自动隐藏后恢复沉浸 | **PASS** | 点按后 `UI2C61_06_C_chrome.png`（三区齐出）；随后自动收起 |
| C-4 | 选集入口唯一，面板内不复制播放控制 | **PASS** | 顶栏唯一「选集 · 154」；`UI2C61_07_C_sheet.png` 面板内只有抓手/标题/线路/网格 |
| C-5 | 打开/关闭选集不重建播放器、播放不中断 | **PASS** | 日志：`stage create`/`init ok`/`page create` 零出现；`save pos=65292 → 70290`（+4,998 ms，dur 恒 206571） |
| C-6 | 信息区 + 真实剧集网格保留，观看状态真实 | **PASS** | 网格 154 集，`✓` 已看完标记 / 进行中细进度条均来自 `EpisodeWatchInfo` |
| C-7 | 深浅主题均可用 | **PARTIAL** | 深色实拍 `UI2C61_04~08`；浅色本轮未重拍（信息区组件与 Token 未改，仅控制层重组） |
| C-8 | 不留死代码（旧控件、旧沉浸开关） | **PASS** | 删除 `player_transport_bar.dart`(349 行)、`_immersive`、`_toggleImmersive`、`_ImmersiveButton`；`flutter analyze lib/ui/player` 无问题 |

**未纳入本阶段（按任务书边界）**：B 态顶栏 + 底栏各有一个「选集」入口（`player_top_bar.dart:136` 与 `player_bottom_controls.dart:258`）——B 属冻结范围，本轮未改，记入 6-5 待办；D 态 50/50 与侧栏推入属 6-2；方向锁属 6-3；能力区属 6-4。

---

## §1 改动清单（4 files, +403 −769）

| 文件 | 变更 |
| --- | --- |
| `lib/ui/player/layouts/player_portrait_layout.dart` | 重写：单一控制层（顶栏 / 中央 / 底栏）+ 信息区 + 真实网格；删除 `_PortraitMiniTimeline`、`_PortraitPlayButton`、`_ImmersiveButton`、`_OpenEpisodesEntry`、`_PortraitVideoTopBar` |
| `lib/ui/player/widgets/player_stage.dart` | 删除 `_immersive` 字段与 `_toggleImmersive()`；`_portraitStage` 不再传 `expanded` / `immersive` / `onToggleImmersive` |
| `lib/ui/player/player_view.dart` | `part` 列表移除 `widgets/player_transport_bar.dart` |
| `lib/ui/player/widgets/player_transport_bar.dart` | **删除**（349 行，功能已并入 C 态唯一控制层） |

### 结构对照

```
旧（UI-2C-4-CONTINUE）                      新（UI-2C-6-1）
Column                                      Column
├─ 视频区 Stack                              ├─ 视频区 Stack（高度 = min(宽/比例, 屏高 52%)）
│   ├─ 迷你时间轴（进度条 ①）                │   ├─ 极简时间提示（仅隐藏态）
│   ├─ 中央播放键（②）                       │   ├─ 顶栏：返回/片名/次级信息/比例/选集/锁
│   └─ 顶部条：返回 + 比例                   │   ├─ 中央：±10 + 播放（唯一播放键）
├─ ListView（信息 + 网格 + 沉浸按钮）        │   ├─ 底栏：时间轴 + 倍速 + 全屏（唯一进度条）
└─ PlayerTransportBar（时间轴 ③ + 播放 ④     │   └─ 状态层 / 预览气泡
   + 比例 ② + 沉浸 ②）                       └─ ListView（信息区 + 真实剧集网格）
```

重复项从 4 组（时间轴 ×2、播放 ×2、比例 ×2、沉浸 ×2）降为 0；沉浸开关按裁定删除，C 态本身即沉浸结构。

---

## §2 关键实现要点

1. **单一 chrome**：`_ChromeFade`（复用 B 态同一实现）包住顶栏/中央/底栏，`IgnorePointer` 在隐藏时让出触摸，避免幽灵控件。
2. **画面高度钳制**：`(screen.width / aspect).clamp(0, screen.height * 0.52)`——竖屏里信息区始终有空间，2.4:1 这类宽画幅也不会把信息挤没。
3. **选集入口只有一处**：顶栏「选集 · N」，打开同一张 `_EpisodeSheet`；面板内不含播放控制，只有抓手、标题、线路胶囊、真实网格（`✓`/进度条来自 `EpisodeWatchInfo`）。
4. **比例入口只有一处**：顶栏胶囊循环切换 `PlayerAspectMode`（自适应 → 16:9 → 4:3 → 充满），播放器不重建。
5. **播放会话零重建**：所有交互都只调 `PlayerFacade`；点视频、开合面板、点网格都不产生 `stage create`。

---

## §3 真机证据

### 3.1 窗口与轨道

```
PLAYER page create site=Dm84 flag=线路1 vod.len=13 ep.len=3
PLAYER watch map flag=线路1 entries=5 watched=3
PLAYER window w=707 h=822 portrait layout=C(posture) rail=0 hinge=no-usable-hinge
PLAYER init ok dur=0:03:26.571000 size=1920x1080 aspect=1.777
PLAYER phase buffering -> playing err=-
PLAYER save pos=4498 dur=206571
```

### 3.2 交互

| 动作 | 结果 |
| --- | --- |
| 点「重播」（结束态） | `phase buffering -> playing`，`save pos=4498` |
| 点视频 | 三区控制层浮现（顶栏 / 中央 / 底栏），见 `UI2C61_06_C_chrome.png` |
| 再等待 | 自动收起，只剩左下 `00:07 / 03:26`，见 `UI2C61_05_C_playing.png` |
| 点顶栏「选集 · 154」 | `PLAYER episodes sheet flag=线路1 current=/p/6219-1-154.html matched=true index=0 total=154` |
| 面板打开期间 | `save pos=65292 → 70290`（播放未中断） |
| 下滑关闭面板 | 无 `stage create`/`init ok`/`page create`，回到沉浸画面，见 `UI2C61_08_C_after_sheet.png` |
| 点网格第 152 集 | 走既有换集链路，新页 `152 · 线路1`，见 `UI2C61_09_theme_light.png` |

### 3.3 截图索引（`D:\Programs\DeepSeek Harness\ANDMD3\`）

| 文件 | 内容 |
| --- | --- |
| `UI2C61_04_C_ready.png` | C 态首帧：结束态 + 单一控制层（顶栏/时间轴/倍速/全屏） |
| `UI2C61_05_C_playing.png` | 沉浸态：播放中，仅左下极简时间 |
| `UI2C61_06_C_chrome.png` | 点视频唤出：顶栏 + 中央播放键 + 底栏时间轴 |
| `UI2C61_07_C_sheet.png` | 选集面板：无播放控制，`✓`/进度条真实 |
| `UI2C61_08_C_after_sheet.png` | 关闭面板后回到沉浸，位置继续推进 |
| `UI2C61_09_theme_light.png` | 网格切集后（152 集）页面结构不变 |

---

## §4 构建与校验

| 项 | 值 |
| --- | --- |
| APK | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| 大小 | **16,979,779 B** |
| SHA-256 | `2D741705E1151FF9D6088BCFFC15DA7F81E22F0099C345472E9BE7544BF458D1` |
| 安装 | `adb install -r` → Success |
| 静态检查 | `flutter analyze lib/ui/player` → No issues found |

---

## §5 限制与未覆盖

1. **浅色主题**未在本阶段重拍：信息区组件（`PlayerInfoPanel` / `PlayerEpisodeGrid`）与 Token 均未改，本轮只重组控制层；6-5 整体验收会统一补浅色四态截图。
2. **B 态「选集 ×2」**（顶栏 + 底栏）未在本阶段修改——B 属冻结范围，记入 6-5。
3. 顶栏胶囊处于状态栏下沿（设备像素 y≈60–115），点击需落在胶囊中下部；属既有沉浸式布局的触摸带问题，本轮未改，6-5 复验时统一评估。
4. 网格切集仍走「新开一页」的既有链路（`onSwitchEpisode`），非本阶段范围。

---

## §6 回滚

```bash
git checkout e15467f -- lib/ui/player
```

只回滚播放器目录即可恢复 C 态旧结构（`player_transport_bar.dart` 会随之恢复）。
