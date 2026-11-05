# UI-2C-6 UNIFY｜播放器统一收口报告

- 阶段：UI-2C-6 最终产品方向纠偏与播放器统一收口（本报告即该阶段的收口交付）
- 基线提交：`ee0b6a0`（D-6 侧向位移修复）
- 设备：SM-W9025（Galaxy Z Fold，2160×1856 / 1856×2160）
- 测试源：巴士动漫（订阅 `Dm84`），片目《我只想安静地打游戏 第二季》（154 集，真实 episodeId）
- 交付 APK：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
  - 大小 **16,994,755 B**
  - SHA-256 **`DCE36A250B14D6A85ACA6891B9798E791607AD6F630FEDF09EC56055FB387EB2`**
- 代码 Diff：`UI-2C-6_unify.patch`（9 files, +837 −82）

---

## 1. 产品裁定如何落地

上一轮（UI-2C-6-2）的 D 态是「视频 + 常驻 50/50 选集侧栏」，与「干净沉浸的 Cinema 播放器」目标冲突。本轮按新裁定重做展示层，规则统一为：

| 规则 | 落地方式 |
| --- | --- |
| 默认干净沉浸、视频为主体 | 四态共用一套控制层：`_showControls` 控制显隐，3 秒自动隐藏；信息区不再常驻网格 |
| 默认不常驻选集网格 | C 态删除常驻 `PlayerEpisodeGrid`，改为按钮调出的 `PlayerEpisodesSheet` |
| 默认不常驻线路列表 | `PlayerInfoPanel(groups: const <EpisodeGroup>[])`——信息区不再渲染线路分组 |
| 默认不常驻复杂信息 | 比例/音轨/字幕/解码/方向锁/能力信息全部收进「更多」面板 |
| 不重复播放键/进度条/比例/沉浸按钮 | C 态单一 chrome（顶栏 + 底栏）；D 态顶栏只留比例与锁定，选集/线路只在底栏出现一次 |
| 点视频唤出唯一控制层 | `PlayerGestureLayer` **只包视频画面**（见 §3 真实缺陷） |
| 窗口变化不重建会话 | 旋转/侧栏开合全程 `dur=206,571`，无 `page create` / `init ok` |
| D 不再默认 50/50 | `_railOpen = false`；侧栏改为「选集」按钮推入，保留 `AnimatedSlide` 推入与「收起」胶囊 |

四态差异只体现在**视频尺寸与控制层排布**，不再是人手一套控件。

## 2. 功能入口重组

主界面入口（唯一一套）：

- 播放/暂停：中心主按钮（`centerPrimary` 72）。
- 进度条 + 当前时间/总时长：`PlayerTimeline`。
- 倍速、选集、线路、更多、全屏：底栏胶囊与图标动作。

**选集**（`PlayerEpisodesSheet`）：标题带片名与总集数，网格显示「已看 ✓」「观看进度条」「当前集高亮」，点击返回真实 `episodeId`（`Episode.url`）并走既有 `onSwitchEpisode`。面板内**不含**任何播放控制。

**线路**（`PlayerLinesSheet`，新增 `lib/ui/player/panels/player_option_sheets.dart`）：按 `EpisodeGroup` 渲染真实线路名与集数，当前线路带 ✓，点行 `Navigator.pop(flag)` 后走既有 `_switchLine`（真实解析，无假数据）。

实测（《侦探已死 第二季》，订阅内有 3 条真实线路）：面板列出 `线路1 · 5 集 / 线路2 · 3 集 / 线路3 · 5 集`，点「线路2」后信息区立即变为 `3 · 线路2`、选集入口变 `选集 · 3`、播放从头开始（`00:03 / 23:40`），见 `U6_67_lines_multi.png` → `U6_69_line2.png`。

**更多**（`PlayerMoreSheet`）：画面比例（自适应/16:9/4:3/充满，走 `PlayerFacade.setAspectMode`）、播放速度（0.5×–3.0×，走 `_setSpeed`）、播放能力区——方向锁标注「未实现（系统方向锁在 UI-2C-6-3 接入）」，音轨/字幕/解码/HDR 标注「未知（内核未提供接口）」，**没有伪装成可用功能**。

**结束态**：只保留「下一集」与「重播」；`hasNext` 由同一线路内是否存在下一条 `Episode` 决定，不存在时不渲染该按钮。实测 154→153 切集后文案与时长同步（`03:26` → `03:19`）。

## 3. 本轮修掉的真实缺陷

1. **页级手势吞掉面板入口**：`PlayerGestureLayer` 原先包住整页，`behavior: opaque` 让信息区与底栏点击全部被转成「切换控制层」，表现是「点选集没反应」。修复：手势层只包视频画面（`_withGestures(video)`），信息区与底栏点击直达按钮。
2. **C 态入口胶囊撑满整行**：`_CinemaChip` 外层 `Container(alignment: center)` 在 `Wrap` 里被撑成整行宽度。修复：每个胶囊包 `IntrinsicWidth`。
3. **浅色主题白底白字**：`_CinemaChip` 用 `tokens.onMedia`（为视频遮罩设计），放到浅色信息面板上不可见。修复：新增 `onPanel` 开关，信息区胶囊改用 `tokens.onPanel` 取色（`U6_44` → `U6_46` 对比）。
4. **横屏顶栏与底栏重复入口**：D 态曾同时出现两处「线路 / 选集」。修复：顶栏移除这两个胶囊，只保留比例与锁定。

## 4. 真机验收矩阵

| 项 | 结果 | 证据 |
| --- | --- | --- |
| C 态默认干净（无网格/无线路列表/无重复控件） | PASS | `U6_06_C_default.png`、`U6_46_C_light.png` |
| C 态唤出/隐藏唯一控制层 | PASS | `U6_14_episodes_sheet.png`（chrome 与信息区互不重复） |
| C 态选集面板（真实 154 集、✓、进度条、当前集高亮） | PASS | `U6_21_sheet.png` |
| C 态切集（154 → 153，`episodeId` 真切换） | PASS | `U6_23_C_ep153.png`、`U6_22_C_switch_ep.mp4` |
| C 态线路面板（真实线路 + 当前选中） | PASS | `U6_24_lines_sheet.png`（单线路）、`U6_67_lines_multi.png`（三线路） |
| 线路切换走真实业务逻辑 | PASS | `U6_69_line2.png`：切换后 `3 · 线路2`、`选集 · 3`、重新起播 |
| C 态更多面板 + 能力区如实标注 | PASS | `U6_25_more_sheet.png` |
| 画面比例切换（自适应 → 16:9 → 4:3 → 自适应） | PASS | `U6_26_aspect169.png`、`U6_55_D_aspect43_light.png` |
| D 态默认干净（无侧栏、无信息列） | PASS | `U6_27_D_default.png`、`U6_47_D_light.png` |
| D 态单一控制层（顶栏去重后） | PASS | `U6_33_D_chrome.png`、`U6_49_D_light_chrome.png` |
| D 态选集推入侧栏 + 收起 | PASS | `U6_34_D_rail.mp4`、`U6_35_D_after_rail.png` |
| D 态全屏进入/退出 | PASS | `U6_53_fullscreen_test.png`（全屏后只剩被动时间） |
| 结束态（下一集 + 重播；无下一集时不显示） | PASS | `U6_30_C_final.png`、`U6_31_C_next.png` |
| 播放连续性（旋转/侧栏/全屏） | PASS | 日志 `save pos` 单调，`dur` 恒 206,571，无重建 |
| 深浅主题 | PASS | `U6_46` / `U6_47` / `U6_49` / `U6_50` / `U6_55` vs `U6_13` / `U6_27` / `U6_33` |
| 合盖 A / 横屏空间不足 B | 未复测 | 本轮四态共用同一套控制层；A/B 的判定与布局沿用 UI-2C-4/5 结论，本轮未合盖重跑 |

录屏（真机 720×838 / 720×618，screenrecord 直取）：

- `U6_66_demo_flow.mp4`（40 s）：C 默认干净 → 唤出控制层 → 选集面板（内含 3 条真实线路 chips + 网格）→ 切集 → 线路面板 → 旋转到 D（默认仍是干净画面）→ 选集推入侧栏 → 收起 → 旋回 C。
- `U6_22_C_switch_ep.mp4`（12 s）：C 态选集 → 点 153 → 播放切到第 153 集。
- `U6_34_D_rail.mp4`（16 s）：D 态侧栏推入与收起（配合日志 `rail open/closed width=411`）。

关键日志：

```
PLAYER window w=707 h=822 orient=portrait ... layout=C(posture) ... rail=0
PLAYER episodes open current=/p/6219-1-154.html flag=线路1 groups=1
PLAYER episodes sheet flag=线路1 current=/p/6219-1-154.html matched=true index=0 total=154
PLAYER rail open width=411      (16:55:05.448)
PLAYER rail closed width=411    (16:55:10.605)
```

## 5. 构建与校验

- `flutter analyze lib/ui/player` → **No issues found**。
- `flutter build apk --release --split-per-abi` → `app-arm64-v8a-release.apk` 16,994,755 B。
- `adb install -r` → Success；SHA-256 见文首。

## 6. 限制与遗留

1. **A/B 两态未在本轮重跑**：本轮改动集中在展示层与入口，A（合盖）与 B（横屏空间不足）沿用既有的 `PlayerFoldMemory` 判定与 `PlayerLandscapeLayout`；合盖需要真实翻折，未在本轮制造。
2. **方向锁未实现**：面板如实标注「未实现」，属 UI-2C-6-3 的范围（需要 `SystemChrome.setPreferredOrientations` + 传感器回读）。
3. **音轨/字幕/解码/HDR 无内核接口**：Media3 轨道选择尚未接入 `PlayerFacade`，面板如实标「未知」，不做假开关。
4. **控制层 3 秒自动隐藏**会让自动化点击落在「已隐藏」的空白处——真机取数时需要「先唤出、1 秒内点击」，这是设备行为不是缺陷，已写入验收脚本约定。

## 7. 下一步

UI-2C-6 到此收口并停止。下一阶段转入独立的 Discover「映匣」模块（TMDB 发现、海报墙、片段预览、真实站源匹配），复用现有播放内核，不改动本次播放器展示层。
