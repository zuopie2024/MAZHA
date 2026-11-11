# MAZHA P3-2 纠偏 · 阶段状态（方案 A）

> 本文件如实记录本轮已落地、部分落地与未落地的项目；未验证项一律标注，不写成通过。

## 1. 基线

| 项目 | 值 |
|---|---|
| 分支 / HEAD | `main` / `36e8516`（代码 `b2365c4`） |
| 开工前工作区 | clean |
| 基线 APK | `17,161,147 B` / `0F25B41F…DA8C` |
| 本轮 APK | `17,165,179 B` / `1F941E58A07A34AAFF84C64BB1BB0E949B0118DD5169FE70E4A781399E9918B3` |
| 装机时间 | `2026-11-11 22:06:51` |
| 设备 | SM-W9025 / Android 15 |

## 2. 已落地

### 2.1 统一详情页成为唯一详情入口（方案 A）

- `lib/ui/detail/unified_detail_view.dart` 改为 `ConsumerStatefulWidget`，新增页内选中态 `_selected`；
- 资源中心 `_ResourceCenter` 增加 `selected` 高亮，点击**只切换页内来源**，不再调用 `openDetail()`；
- 新增页内资源面板 `_SourcePanel`（`detailProvider((siteKey, vodId))`）：
  - 线路胶囊（`_LineChip`，显示线路名与集数）；
  - 集数胶囊（`_EpisodeChip`，默认 24 个，可「查看全部 N 集」）；
  - 点集号 → `playSourceEpisode()`，**一跳进播放器**，不经过第二层详情；
- `lib/ui/detail/detail_view.dart` 新增 `void playSourceEpisode(...)`：复用原 `RouteContext` 判定与 `PlayerView`，不新建播放器、不复制业务逻辑；
- 旧 `DetailView` 仍保留（其它业务仍引用其内容），但**不再由资源中心拉起**，搜索/统一页路径上不存在第二层详情。

### 2.2 播放器默认竖屏

- `lib/ui/player/controller/player_orientation.dart`：默认策略 `follow` → `lockPortrait`；
- `lib/ui/player/player_view.dart`：`initState` 显式 `setPreferredOrientations([portraitUp])`；
- `lib/ui/player/widgets/player_stage.dart`：
  - `_toggleFullscreen()` 改为经方向策略切换：进入全屏 `lockLandscape`、退出 `lockPortrait`，并保留系统栏切换；
  - 退出播放页恢复 `portraitUp`（原来交回系统）。

## 3. 真机结果（详见 `docs/evidence/source_p3_2_fix/`）

| 验收项 | 结果 | 证据 |
|---|---|---|
| 搜索结果只进入一套统一详情页 | **PASS** | `fix_unified_single.png`；资源中心与「线路与选集」同页 |
| 资源中心切换来源不产生第二层详情 | **PASS** | 同上；点击后无路由跳转，仅页内重建 |
| 同页选集 → 起播 | **PASS（入口）/ 播放在源侧受阻** | `p32fix_device.txt`：`ROUTECTX stage=UNIFIED` + `PLAYER page create`；玩偶「轉存原畫」因夸克配额失败（既有源侧限制） |
| 默认竖屏 | **PASS** | `fix_player_portrait.png`（1856×2160） |
| 主动全屏 → 横屏，退出恢复竖屏 | **NOT_TESTED** | 控件 3 s 自动隐藏，本轮点击未命中，未取得横屏截图 |

## 4. 未实施（本轮未动代码）

| 项目 | 状态 |
|---|---|
| 折叠屏「横向导航栏 / 纵向导航栏」两个独立开关（含 L 态不自动转横） | NOT_IMPLEMENTED |
| 「主题」改名「外观」+ 真实布局实时预览 | NOT_IMPLEMENTED |
| 全局 Segmented Button / Chips 胶囊化与平滑高亮动画 | NOT_IMPLEMENTED |
| 播放器亮度 / 音量 Slider 胶囊轨道 | NOT_IMPLEMENTED |
| 上述四项的真机验收 | NOT_TESTED |

## 5. 测试

| 项目 | 结果 |
|---|---|
| `flutter analyze lib/ui/detail lib/ui/player` | 0 error（仅既有 info；`pan_play.dart` 既有 unused_import 警告） |
| `flutter test test/playback_diag_test.dart` | 22/22 passed |
| `flutter test`（全量） | **309 passed / 5 failed**（与基线一致：`app_smoke_test` + 4 条健康度日期脆弱用例） |

## 6. 保护范围

- 仅改动 `lib/ui/detail/*` 与 `lib/ui/player/*`，未触碰 `android/`、`pubspec.yaml`、`spider/`、站源配置、健康度、指纹、Scheduler；
- 未新增/删除任何入口路由；未删除仍被引用的业务代码。
