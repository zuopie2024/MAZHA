# P2-S12-P UI-1：Cinema × Expressive 播放器视觉系统与交互原型（定稿）

> 阶段：UI-1（设计 + 可运行原型；**不接底层播放业务**）
> 基线：`d9b6a8c`（UI-0 审计）→ 本文档定稿对应提交见 §9
> 设备：Samsung W25 / SM-W9025（Galaxy Z Fold6 中国版）/ Android 15 / arm64-v8a
> 边界：原型运行在**独立入口**里，真实播放链路、P2 供数链路、Media3 参数、headers / 缓冲 / 转码 / 重试逻辑**一行未改**。

---

## 0. 一句话

玩家看到的播放器由三层组成：**画面层（视频 + 字幕安全区）→ 状态层（初始化 / 缓冲 / 失败 / 结束，各有独立动作）→ 控制层（分档信息密度、可单手触达的底部入口）**，窗口尺寸决定这三层怎么排，而不是机型。

---

## 1. 设计目标与非目标

### 1.1 目标
- **影院感**：画面优先。常驻元素最少，背景用石墨黑（`#111315`）+ 钛金属浮层，避免彩色大面积抢戏。
- **M3 Expressive**：圆形主控（56dp）、胶囊副控、可变高度面板、明确的层级与节奏（200/280/340ms 三档）。
- **状态可读**：用户永远知道「在等什么」——初始化、缓冲、失败、结束是四种不同画面，不是同一个转圈。
- **不撒谎**：底层做不到的能力（字幕轨、音轨切换、弹幕）在 UI 上标注「底层不支持」，不给假按钮。

### 1.2 非目标（本阶段不做）
- 不接 `PlayerFacade`、不替换 `video_player`、不改 `player_view.dart`。
- 不做弹幕渲染、不做字幕外挂、不做倍速音高校正。
- 不做多窗口 / 分屏 / 小窗。

---

## 2. 视觉系统（Tokens）

| 类别 | Token | 值 |
| --- | --- | --- |
| 底色 | `graphite` | `#111315` |
| 浮层 | `titaniumDark` / `titaniumFloat` | `#191C1F` / `#25292D` |
| 文字 | `textPrimary` / `textSecondary` / `silver` | `#F5F5F5` / `#A4A9AD` / `#D0D3D5` |
| 描边 | `hairline` | `0x1FFFFFFF` |
| 遮罩 | `scrimTop` / `scrimBottom` | `0xD9000000` / `0xE6000000` |
| 卡片 | `cardFill` | `0x14FFFFFF` |
| 圆角 | panel / card / chip / control | 28 / 20 / 999 / 16 |
| 触达 | `touchPrimary` | 56dp（主控），副控 44dp |
| 时长 | 控制层 200ms / 面板进 340ms / 面板出 280ms / 线路 220ms / 剧集 180ms / 倍速 200ms |
| 曲线 | 进 `easeOutCubic` / 出 `easeInCubic` / 面板 `easeOutQuint` / 强调 `easeOutBack` |

排版沿用 M3 项目既有 `AppTextStyle`（`title3` 标题、`caption1` 辅助、`footnote` 元信息），字号随窗口宽度轻微放大，不做粗暴缩放。

---

## 3. 窗口四态（按窗口尺寸，不按机型）

| 态 | 判定 | 布局 |
| --- | --- | --- |
| A 折叠竖屏 | 竖屏、宽度 < 1000dp、宽高比 < 2.0 | 视频贴顶（16:9）→ 信息区（片名/集数/3 行简介+展开/线路+选集入口）→ 底部控制条 |
| B 折叠横屏 | 横屏、宽高比 < 2.0 | 沉浸通栏：视频满屏，控制层浮在上/下，**无常驻侧栏** |
| C 展开竖屏 | 竖屏、宽度 ≥ 1000dp | 视频贴顶 + 信息区（简介 3 行可展开、剧集网格限量首屏 10 格）＋**沉浸模式**（隐藏信息区） |
| D 展开横屏 | 横屏、宽高比 ≥ 2.0 | 视频 + **自适应侧栏**（剧集/线路常驻） |

### 3.1 D 态侧栏宽度（替代固定 420dp）

| 窗口宽度 | 侧栏 |
| --- | --- |
| < 800dp | 0（不常驻） |
| 800–999dp | 360dp |
| 1000–1199dp | 380dp |
| ≥ 1200dp | 400dp |

### 3.2 铰链避让
- 读取 `MediaQuery.displayFeatures`，仅当**竖向分离**（宽 < 窗口 40%、高 > 60%）才视为铰链。
- 左/右两半各自可用宽度必须 ≥ 侧栏宽度，否则**收回侧栏**，避免内容压到折痕上。
- 视觉留白 `hingeGutter = clamp(折叠缝 + 24dp, 24, 96)`。

实机验证：D 态 1067dp → 侧栏 380dp；1295dp → 侧栏 400dp；两者文字都在屏幕内、未跨中缝。真实物理铰链在 wm 覆盖尺寸下 `displayFeatures` 为空，**铰链算法只做了代码路径审查与左右跨度夹紧的单测式推演，未拿到真机铰链截图**（见 §8）。

---

## 4. 信息层级与控制

### 4.1 顶部（工具栏）
返回 · 片名 · `第 05 集 · RY线路 · 玩偶 · LEGACY` · 线路胶囊 · 更多（能力边界）· 沉浸切换（仅 C 态）。

### 4.2 中央（状态唯一）
- 播放中/暂停：`后退 10 秒`（44dp）· 主控 56dp · `前进 10 秒`（44dp），主控形状随状态在播放/暂停之间 morph。
- 其余状态**不显示播放按钮**，中央只保留状态卡（避免按钮与卡片叠加）。

### 4.3 底部（控制条）
- 时间 `12:40 / 1:48:12`（等宽数字）+ 进度条（主轨 + 缓冲次轨，38dp 触控高度）。
- A/C 态：`倍速` · `比例` · `锁定`。
- B/D 态：`线路` · `选集` · `倍速` · `比例` · `锁定`（右侧独立锁定圆钮）。

### 4.4 手势
单击显隐控制层；双击播放/暂停；左右拖 = 快进/快退（400ms/px，松手 seek）；上下拖 = 左亮度 / 右音量；长按 = 2× 临时倍速。锁定后全部手势与按钮失效，只留退出锁定的入口。

### 4.5 自动隐藏
播放中 4s 自动隐藏；**暂停、失败、结束不隐藏**；面板打开期间不隐藏。

---

## 5. 四种状态（画面即答案）

| 状态 | 画面 | 动作 |
| --- | --- | --- |
| 初始化 | 中心卡片「正在初始化播放器 / 解码器与数据源建立中·与缓冲是两件事」 | 无（可返回） |
| 缓冲 | 胶囊「缓冲中 12%（已缓冲 1:48）」 | `重试` / `换线路` |
| 失败 | 卡片「播放失败 + 原因」 | `重试`（主）/ `换线路` / `返回` |
| 结束 | 卡片「播放结束 / 自动连播尚未实现」 | `下一集` / `重播本集` |

失败文案不写「网络错误」这类空话，而是能落到真实原因（例：`数据源 15 秒内没有返回可播放分片`），对应 P2 报告里的 0.067× 吞吐实测。

---

## 6. 面板

| 面板 | 内容 | 备注 |
| --- | --- | --- |
| 播放设置 | 速度 · 比例 · 记忆 · 锁定 · 手势 · 硬解 · 自动连播 · 跳过片头 | 每项带 **真 / 假 / 待** 能力标记 |
| 播放线路 | 8 条线路，标注来源语义（网盘转存 / 分享转存 / 代理 / 多线 / Maccms） | 当前项高亮 + ✓，**不伪造「高清/蓝光」标签** |
| 选集 | 线路 chips + 剧集网格，标注 `当前 第05集` | 当前集高亮 |
| 能力边界 | 13 项能力现状 | 字幕/音轨/弹幕 = 底层不支持；硬解/手势 = 仅设置存储；快进快退/连播/跳过 = 待后续阶段 |

面板统一走底部弹性面板：A/C 从底部、B/D 侧栏存在时从右侧进入，进出用 `easeOutQuint`。

---

## 7. 能力边界（UI 不撒谎）

| 能力 | 现状 | 依据 |
| --- | --- | --- |
| 播放速度 | 真 | `video_player.setPlaybackSpeed` |
| 画面比例 | 真 | `AspectRatio` 覆写 |
| 播放记忆 | 真 | 每 5 秒落库 + 进入 seek |
| 播放锁定 | 真 | 本层状态 |
| 手势控制 | 假（仅存储） | `gestureSeek` 在 `playback_providers.dart` 只写不读（UI-0 §3） |
| 硬件解码 | 假（仅存储） | 插件层无解码档位 API |
| 字幕 / 音轨 / 弹幕 | 底层不支持 | `video_player 2.10` 无字幕轨 API；无弹幕数据源 |
| 快进/快退 10 秒 | 待后续阶段 | 生产 `player_view.dart` 无此按钮 |
| 自动连播 / 跳过片头 | 待后续阶段 | 均无实现 |

---

## 8. 调试入口隔离

| 构建 | `M3_UI_PROTO` | 行为 | 评审入口 |
| --- | --- | --- | --- |
| Debug | true | 进原型 | **显示** |
| Profile | true | 进原型 | **不显示**（`kDebugMode == false` 常量裁剪） |
| Release | true | **不进原型**（`dart.vm.product`） | 不显示 |
| Release | 未传 | 进正式首页 | 原型零注册 |

实现：`proto_entry.dart` 中 `kPlayerProtoDefine && !_kIsProductBuild → kPlayerProto`；页面内 `_reviewEntry` 再受 `kDebugMode && height >= 460` 双重保护。

### 8.1 APK 字符串扫描（产物级证据）

| APK | `设计评审` | `巨蟒博尤纳` | `M3 Player Proto` | `ProtoPlayback` |
| --- | --- | --- | --- | --- |
| debug（95,174,091 B） | 有 | 有 | 有 | 有 |
| profile（32,849,367 B） | **无** | 有 | 有 | 有 |
| release + define（16,907,711 B） | 无 | 无 | 无 | 无 |

说明：Profile 里 `ProtoPlayback` 等类与文案都在，但 `设计评审` 字符串被 `kDebugMode` 常量折叠掉；Release + define 连原型类都被摇树删除 → **Release 不注册原型入口**。

### 8.2 未能做到的
- Profile 包在本机 **装不上**（`INSTALL_FAILED_VERSION_DOWNGRADE`，profile versionCode=1 < 已装 2001；该 ROM 不允许降级），因此 Profile「运行时截图」缺失，改用上面的产物字符串扫描 + 常量折叠推理。
- Debug 包必须在 `.dev` 后缀包名下启动（`com.m3catvod.dev`），否则拉起的是旧 release 包。

---

## 9. 交付物与证据

### 9.1 代码（仅原型目录 + define 钩子）
```
lib/dev/player_proto/proto_tokens.dart        视觉 token
lib/dev/player_proto/proto_model.dart         窗口态 / 状态机 / 演示数据
lib/dev/player_proto/proto_widgets.dart       画面层 / 进度条 / 状态卡
lib/dev/player_proto/proto_sheets.dart        设置 / 线路 / 选集 / 能力边界面板
lib/dev/player_proto/proto_player_page.dart   页面与四态布局、手势、评审入口
lib/dev/player_proto/proto_entry.dart         入口 + debug/release 闸门
lib/main.dart                                 仅 +7 行 define 钩子
```

### 9.2 截图
- 四态：`UI1_A_folded_portrait.png`、`UI1_B_folded_landscape.png`、`UI1_C_unfolded_portrait.png`、`UI1_D_unfolded_landscape.png`、`UI1_D2_wide_rail400.png`
- 面板：`UI1_P1_settings.png`、`UI1_P2_lines.png`、`UI1_P3_episodes.png`
- 状态：`UI1_S1_initializing.png`、`UI1_S2_buffering.png`、`UI1_S3_ended.png`、`UI1_S4_failed.png`
- 入口隔离：`UI1_debug_entry.png`（Debug 有评审入口）、`UI1_profile_entry.png`（Profile 无）、`UI1_prod_check.png`（正式包首页）

证据时效说明：
- 四态 A/B/C/D、面板 P1–P3 为**最终修订版**（提交 `4b53195`）实机截图。
- 状态层 S1–S4 取自同一原型的上一小版（信息区/侧栏调整前）；状态组件本身未改动，差异只在视频区下方的信息面板与侧栏宽度。
- Debug 入口截图来自 `com.m3catvod.dev`（debug 包），正式包截图来自 `com.m3catvod`（release，16,907,711 B / sha256 `EF808355…19B742`）。

### 9.3 窗口构造方式
`adb shell wm size / wm density` 覆盖窗口尺寸（Fold6 原生 1856×2160 @420）：

| 目标态 | wm size | 逻辑尺寸 |
| --- | --- | --- |
| A | 1856×2160 | 707×823dp |
| B | 2400×900 | 914×343dp |
| C | 2800×3200 | 1067×1219dp |
| D | 2800×1600 | 1067×610dp |
| D（宽） | 3400×1900 | 1295×724dp |

---

## 10. 与生产播放器的差异审计（为什么 UI-1 不是换肤）

| 维度 | 生产 `player_view.dart`（UI-0 结论） | UI-1 原型 |
| --- | --- | --- |
| 播放/暂停入口 | 同一排两个按钮（:798 / :854） | 单个主控，形状随状态 morph |
| 进度条 | 自定义 `_M3ProgressBar` + 空 `_BufferedTrackShape`（:1174-1205） | 主轨 + 缓冲次轨 + 拖动预览 |
| 自动隐藏 | 3 秒无条件隐藏（含暂停态，:431-444） | 暂停/失败/结束不隐藏 |
| 剧集 sheet | `currentEpisodeUrl: null` 永远不高亮（:557-558） | 当前集高亮 + 线路 chips |
| 窗口适配 | `MediaQuery` 二分（:613），无 Fold 语义 | 四态 + 铰链避让 + 侧栏四档 |
| 状态区分 | 只有转圈与错误文本 | 初始化 / 缓冲 / 失败 / 结束四种画面 |
| 能力诚实度 | 设置项只存不读（gestureSeek / hardwareDecode） | 每项带真/假/待标记 |
| 死代码 | `_ProgressBar`（:907-975）、`_cycleSpeed`（:536） | 无 |

---

## 11. 未解决 / 下一阶段（UI-2 输入）

1. 真实铰链：需要在真机内屏展开且不覆盖 `wm size` 的情况下复测 `displayFeatures`，确认中缝留白。
2. 字幕与音轨：底层为 `video_player 2.10`，如要真实支持需在 P3/P4 评估更换或扩展引擎（不在 UI 层解决）。
3. 弹幕：需独立数据源与渲染层，是否复用 `GripEngine` 待审计。
4. 沉浸模式的联动（旋转自动退出、播放结束自动退出）留到 UI-2。
5. 宽窗口 1600dp+ 的侧栏表现未验证。

---

## 12. 严格保护范围核对

| 允许改动 | 实际 |
| --- | --- |
| `lib/dev/player_proto/` | 新增 6 文件 |
| UI-1 设计报告 | 本文件 |
| Debug/Release 入口隔离 | `proto_entry.dart` + `lib/main.dart` 7 行钩子 |

| 禁止项 | 核对结果 |
| --- | --- |
| 改 `player_view.dart` | 未改（`git status` 无该文件） |
| 接 `PlayerFacade` | 未接 |
| 进 UI-2 | 未进 |
| 改 Media3 / `QuarkTvAuth` / `CatVodEngine` | 未改 |
| 改 `KernelFacade` / `KernelBridge` / `RouteContext` | 未改 |
| 改数据源 / 缓存 / 缓冲 / 转码 / headers / 重试 | 未改 |
| 改站点配置 / Legacy 业务 / `M3_KERNEL_ROUTES` | 未改 |

---

## 13. 结论

UI-1 交付的是一套**按窗口尺寸自适应、状态可读、能力不撒谎**的播放器视觉与交互原型：四态布局、四档侧栏、铰链避让、四种状态画面、四类面板、以及 Debug/Profile/Release 三档入口隔离都已落地并留证。它刻意不碰播放业务，因此下一步接 `PlayerFacade` 时只需要替换数据源与控制器，不需要重做视觉。
