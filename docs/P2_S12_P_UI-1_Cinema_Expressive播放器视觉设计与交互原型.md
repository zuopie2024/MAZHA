# P2-S12-P UI-1：Cinema × Expressive 播放器视觉设计与交互原型

> 阶段：UI-1（设计与原型验证）
> 基线：`d9b6a8c`（UI-0 审计交付后）
> 设备：Samsung W25 / SM-W9025（Galaxy Z Fold6 中国版）/ Android 15 / arm64-v8a
> 结论先行：**可运行原型已在真机四态跑通**；生产播放器、P2 供数链路、Media3、headers/缓冲/转码逻辑**一行未改**。

---

## 0. 一句话

把「播放器」重做成三层结构：**画面层（沉浸、优先最高）→ 状态层（加载/缓冲/失败/结束各自独立表达）→ 控制层（三段式：顶部信息、中央操作、底部时间轴+四入口）**，四态按**窗口尺寸**而非机型切换；所有能力在界面上标注真实状态，虚设能力一律禁用态呈现。

---

## 1. 设计目标与边界

| 维度 | 取值 | 落地方式 |
| --- | --- | --- |
| 视觉风格 | Cinema × Expressive | 石墨黑底 + 钛灰面板 + 钛银描边；强调色取 `colorScheme.primary` |
| 信息密度 | Balanced | 常用操作常驻（播放/进度/四入口），低频进面板 |
| 动效 | Cinema Motion | 见 §7 表；只服务操作反馈 |
| 基准 | Material 3 Expressive | 大圆角、形态 Morph、Snackbar/SnapSheet 层级 |
| 现有 App | 沿用 M3CatVod 主题 | `buildAppTheme` + `resolveColorScheme`，不新建设计系统 |

**不做**：换色换圆角式的伪升级、满屏玻璃拟态、电视盒子式密集按钮、只加按钮不改层级。

---

## 2. 视觉系统（token）

### 2.1 颜色（`lib/dev/player_proto/proto_tokens.dart:8-27`）

| Token | 值 | 用途 |
| --- | --- | --- |
| `graphite` | `#111315` | 播放页底色 / 假想画布底 |
| `titaniumDark` | `#191C1F` | 侧栏、面板底 |
| `titaniumFloat` | `#25292D` | 浮起控件（返回、更多、提示胶囊） |
| `silver` | `#D0D3D5` | 描边、次级图标、缓冲轨 |
| `textPrimary` | `#F5F5F5` | 主文字 |
| `textSecondary` | `#A4A9AD` | 次级文字、说明 |
| `hairline` | `#1FFFFFFF` | 1px 分割/描边 |
| `scrimTop` / `scrimBottom` | `#D9000000` / `#E6000000` | 上下渐变遮罩，保文字可读 |
| `cardFill` / `cardFillStrong` | `#14FFFFFF` / `#1FFFFFFF` | 卡片/选择态底 |

能力徽标语义色（仅原型用于标注真实度）：`capReal #7BD88F`、`capUiOnly #E8C06A`、`capUnsupported #E0706C`、`capPlanned #8AB4F8`。
**强调色不新增**：一律 `Theme.of(context).colorScheme.primary`（跟随用户主色/Material You）。

### 2.2 形状与触控

| Token | 值 | 用途 |
| --- | --- | --- |
| `radiusPanel` | 28 | 面板顶部圆角 |
| `radiusCard` | 20 | 大卡片 |
| `radiusControl` | 16 | 入口胶囊、剧集格 |
| `radiusChip` | 999 | 药丸形 chip / 时间气泡 |
| `touchPrimary` | 56 | 主按钮（播放/暂停 72） |
| `touchMin` | 48 | 最小触控（顶部图标 44 视觉 + 8 padding = 52 命中区） |
| `timelineHeight` | 38 | 时间轴绘制高度（含 22 的触控扩展） |
| `gutter` | 20 | 横屏左右内边距（竖屏 16） |

### 2.3 字阶

只使用项目既有 `AppTextStyle`（`lib/ui/typography.dart`）：`title1` 标题、`title3` 段落标题、`callout` 正文、`caption1` 次级、`caption2` 时间码。时间码统一 `FontFeature.tabularFigures()`，避免跳动。

---

## 3. 播放主界面：三区结构

```
┌──────────────────────────────────────────────────────────┐
│ TOP   返回 · 片名/第N集·线路·来源·轨道        [线路] [更多] │  ← 渐变 scrimTop，随控制层同显隐
├──────────────────────────────────────────────────────────┤
│                                                          │
│ CENTER            ⟲10    ▶/⏸    ⟳10                     │  ← 仅「播放/暂停」态出现；其余状态让位给状态卡
│                                                          │
│                     （画面层，优先级最高）                 │
├──────────────────────────────────────────────────────────┤
│ BOTTOM  12:40 ───────●────────────── 1:48:12             │  ← 时间轴：已播/已缓冲/拖动预览三层
│         [线路][选集][倍速][比例]                    [锁定] │  ← 四个入口，不再堆图标
└──────────────────────────────────────────────────────────┘
```

规则（全部在原型里可验证）：

1. **画面优先**：控制层仅覆盖渐变与胶囊，不做整屏蒙层；收起后只留左下角 `12:40 / 1:48:12` 的 45% 透明度时间。
2. **不跳版**：控制层用 `AnimatedOpacity` + 固定定位，显隐不改变任何布局尺寸。
3. **删重复播放键**：UI-0 审计发现生产播放器同时存在中央播放键（`:798`）与底部「重播」键（`:854`）；本设计**只有一个播放/暂停**（中央），底部只保留四入口 + 锁定。
4. **±10 秒有明确反馈**：按下即出现胶囊 `+10 秒 / -10 秒`（`_seekHint`），200ms 后自动消失，不遮挡画面中心。
5. **底部不是图标集合**：四个入口都是「图标 + 名称 + 当前值」的胶囊（高 48），点击进面板，不在工具栏里塞二级开关。
6. **入口即状态**：`线路 RY线路`、`选集 第05集`、`倍速 1.0×`、`比例 自适应` 直接显示当前值，不用点开才知道。

---

## 4. Fold6 四态设计

判定**只看窗口逻辑尺寸**（`ProtoWindow.of(Size)`，`proto_tokens.dart:90-121`），不读机型、不写死设备：

| 断点 | 判据 |
| --- | --- |
| 竖屏 / 横屏 | `width >= height` |
| 折叠横屏 | 横屏且 `宽/高 ≥ 2.0`（外屏长条） |
| 展开横屏 | 横屏且 `宽/高 < 2.0`（内屏近方形） |
| 展开竖屏 | 竖屏且 `width ≥ 1000` |
| 折叠竖屏 | 竖屏且 `width < 1000` |

### A. 折叠竖屏（实测 707×823 dp，1856×2160 px @420dpi）

- 视频：16:9 居中，上下自然留黑（不裁剪、不拉伸）。
- 控制层：顶部单行；中央三个按钮；底部时间轴 + 四入口一行（`选集/倍速/比例` 收窄文字）；锁定在右端。
- 面板：`showProtoPanel` 自底部 SnapSheet（0.62 / 0.4 / 0.92 三档可拖）。
- 触控：入口 48、中央主键 72、顶部图标 52 命中区。
- 铰链：竖屏折叠无铰链相交，内边距 16。
- 连续性：折叠↔展开横竖切换走 `dWindow 320ms`（视频区 `AnimatedPadding` 渐变铰链让位）。

### B. 折叠横屏（实测 914×343 dp，2400×900 px）

- 视频：通栏满宽，**不裁切**，上下不留白（`right: 0`）。
- 控制层：因高度仅 343dp，顶部只保留返回 + 片名 + 线路 + 更多（副标题仍显示但截断）；中央三键保持 48/72；底部单行，入口文字不换行。
- 面板：SnapSheet，最大高度受窗口限制（0.92 屏高），列表可滚。
- 触控：保持 48 最小；**评审/调试类入口在 `height < 460` 时隐藏**（`proto_player_page.dart` 里的条件），把空间让给控制层。
- 铰链：横屏折叠时铰链在短边，`hingeGutter` 只做左右安全边（本原型用 0/20dp 切换演示）。
- 连续性：从 A 旋转到 B 不重建控制器（真实接入时由 PlayerFacade 保证），布局参数全部由 `ProtoWindow` 重算。

### C. 展开竖屏（实测 1067×1219 dp，2800×3200 px）

- 结构改为**视频 + 信息区**上下分区：视频贴顶（宽 × 9/16），下方信息区（片名 / 集数 / 简介 3 行 / 剧集网格）。
- 控制层：中央三键**落在视频区域内**（不落到信息区）；底部时间轴与四入口压在信息区上方，用 `scrimBottom` 保证可读。
- 面板：仍从底部弹出，但宽度撑满、左右内边距 28。
- 触控：剧集格 96×44；信息区可滚动（长简介/长剧集）。
- 铰链：内屏竖持时铰链在水平中线附近 → 视频区不跨中线，信息区从视频下方开始。
- 连续性：A→C（展开）时，视频从「居中 16:9」变为「贴顶 16:9」，用 320ms padding 过渡，不闪黑。

### D. 展开横屏（实测 823×707 dp，2160×1856 px）

- 结构：**视频主区 + 右侧资料栏 420dp**（`usesSideRail`）。视频区宽度 = 窗口 - 420。
- 右栏：标题「剧集 + 线路名」+ 5 列剧集格（每格 46 高），当前集高亮、已看集降透明度。
- 控制层：顶部/中央/底部全部约束在视频区（`right: 420`），**不压到右栏**；锁定键在视频区右端。
- 面板：`sheetFromSide = true`（展开态优先侧栏面板，避免二次遮挡）。
- 铰链：内屏横持时铰链竖直居中 → 视频区与左半屏对齐，右栏不跨铰链。
- 连续性：C→D 旋转时右栏淡入（`dWindow`），剧集选中态与线路不变。

**四态截图**（真机，`adb shell wm size/density` 构造窗口，非改代码）：

| 状态 | 文件 |
| --- | --- |
| A 折叠竖屏 | `D:\Programs\DeepSeek Harness\ANDMD3\UI1_A_folded_portrait.png` |
| B 折叠横屏 | `D:\Programs\DeepSeek Harness\ANDMD3\UI1_B_folded_landscape.png` |
| C 展开竖屏 | `D:\Programs\DeepSeek Harness\ANDMD3\UI1_C_unfolded_portrait.png` |
| D 展开横屏 | `D:\Programs\DeepSeek Harness\ANDMD3\UI1_D_unfolded_landscape.png` |

---

## 5. 面板设计

### 5.1 设置（SnapSheet，一级 + 二级）

**一级（列表，每行 = 名称 + 能力徽标 + 当前值 + 说明）**

| 项 | 徽标 | 当前 | 说明文案（真实依据） |
| --- | --- | --- | --- |
| 播放速度 | 真 | 1.0× | 真实生效：`video_player.setPlaybackSpeed` |
| 画面比例 | 真 | 自适应 | 真实生效：自适应 / 16:9 / 4:3 / 充满 |
| 播放记忆 | 真 | 开 | 每 5 秒落库，进入时 seek 到历史位置 |
| 播放控制锁定 | 真 | 关 | 锁定后隐藏全部控制与手势 |
| 手势控制 | 假 | 开 | 设置项只存不读（UI-0 §3：`gestureSeek` 未被任何代码读取） |
| 硬件解码 | 假 | 开 | 设置项只存不读；插件层无解码档位 API |
| 自动连播 | 待 | 关 | 未实现，UI-2 之后接 |
| 跳过片头/片尾 | 待 | — | 未实现 |

**二级**：`播放速度` → 0.5/0.75/1.0/1.25/1.5/2.0 单选（选中即生效并关闭二级）；`画面比例` → 四选一。
**禁用规则**：徽标为「假/待」的项，右侧值**不可点**（无箭头、无涟漪），点击只弹一行说明，不做假开关。

### 5.2 线路选择

- 每行：线路名 + 一行来源说明（如「网盘转存 · 自有直链」「Maccms 直链」）+ 右侧状态（当前 ✓）。
- **不显示虚构标签**：没有真实测速/清晰度数据，就不放「高清/极速/推荐」。
- 状态：加载中（行尾 16dp `CircularProgressIndicator`）、失败（行尾红色 `!` + 点击重试）、当前（✓ + 「当前」chip）。
- 8 条线路时列表可滚（`SnapSheet` 0.92 档），长按线路可见「设为默认」（UI-2 实现）。

### 5.3 剧集选择

- 顶部：`选集 · 片名 · 线路 · 共 N 集`，右上角 `当前 第05集`。
- 线路 chip 行：横向滚动，当前线路高亮（primary 描边）。
- 剧集格：`maxCrossAxisExtent 96`、`aspectRatio 2.1`；当前集 primary 填充 + 深色字；已看集文字降透明度；未看集常规描边。
- **当前集来自真实播放上下文**（`RouteContext.episodeUrl` 比对），不依赖「第几个」或线路名；原型用 `episodeIndex` 模拟同一语义。
- 长列表：网格滚动 + 顶部线路切换即重排；展开横屏在右栏常驻（不弹面板）。

### 5.4 更多 → 能力边界

见 §8；这是「更多」里的第一项，保证评审/用户随时能看到「哪些是真能用的」。

---

## 6. 状态设计（7 态，互不混同）

| 状态 | 视觉 | 文案 | 动画 | 下一步 |
| --- | --- | --- | --- | --- |
| 初始化 | 中央卡片 + 环形进度 + 副标题 | 「正在初始化播放器 / 解码器与数据源建立中·与缓冲是两件事」 | 环 1.2s 匀速，卡片淡入 200ms | 无（自动转缓冲或播放） |
| 缓冲中 | 紧凑胶囊 + 百分比 + 两个按钮 | 「缓冲中 32%」 | 百分比 240ms 线性；胶囊不遮挡中心超过 1/3 | 重试 / 换线路 |
| 播放中 | 控制层 4s 自动隐藏；左下角 45% 时间码 | 时间码 | 淡出 200ms | 单击唤出控制层 |
| 暂停 | 控制层常驻（不自动隐藏）+ 中央播放键变 ▶ | 无 | 键形 180ms morph | 播放 / 拖进度 |
| 播放失败 | 卡片：红色错误符 + 标题 + 具体原因 + 三按钮 | 「播放失败 / 数据源 15 秒内没有返回可播放分片」 | 卡片 `easeOutBack` 入场 240ms | 重试 / 换线路 / 返回 |
| 网络异常 | 缓冲胶囊变体：文案「网络不可达，检查连接」+ 仅「重试」 | 同上 | 同缓冲 | 重试（不自动重连轰炸） |
| 播放结束 | 卡片：标题 + 「自动连播尚未实现，需要手动选下一集」+ 下一集/重播本集 | 同左 | 卡片 240ms 入场 | 下一集 / 重播 / 返回 |

**关键区分**：初始化 = 解码器/数据源建立（无百分比、无重试）；缓冲 = 有进度、可换线路；失败 = 有明确原因且**不再无限转圈**。生产播放器当前把三者混成一个转圈（P1 审计已举证 `PLAYER wait t=3..15s`），本设计在 UI 层强制拆开。

---

## 7. Cinema Motion 动效规范

| 名称 | 触发 | 时长 | 曲线 | 位移/缩放 | 退出 |
| --- | --- | --- | --- | --- | --- |
| 控制层淡入 | 单击画面 / 播放开始 | 200ms | easeOutCubic | 透明度 0→1，元素不位移 | 4s 后自动淡出（暂停/失败/结束不隐） |
| 控制层淡出 | 超时 / 再次单击 | 200ms | easeOutCubic | 透明度 1→0 | — |
| SnapSheet 展开 | 点四入口 | 340ms | easeOutQuint | 自底部上移 + 圆角 28 保持 | 下拉或点遮罩 |
| SnapSheet 收起 | 下拉 / 遮罩 | 280ms | easeInCubic | 反向 | — |
| 线路切换 | 选另一条线路 | 220ms | easeOutCubic | 行高亮 120ms 交叉淡入；画面淡黑 220ms 后起播 | 新画面 200ms 淡入 |
| 剧集切换 | 点某集 | 180ms | easeOutCubic | 选中格填充由中心扩散 | 旧选中 120ms 褪色 |
| 播放/暂停 | 点中央键 | 180ms | easeOutBack（轻） | 图标 ▶/⏸ morph，容器 72→68→72 轻弹 | — |
| 倍速反馈 | 选倍速 | 200ms | easeOutCubic | 胶囊 `1.25×` 出现于中央上方，不遮画面 | 1.2s 后淡出 |
| 缓冲出现/消失 | buffering 变化 | 240ms | easeOutCubic | 胶囊缩放 0.96→1 + 淡入 | 恢复播放时 240ms 淡出 |
| 窗口变化（折叠/展开） | 尺寸跨断点 | 320ms | easeOutCubic | 视频区 padding/宽度插值，侧栏淡入 | 不重建控制器 |

统一约束：单次交互内**只允许一条主运动**（其它元素同帧静态），避免「到处都在动」。

---

## 8. 能力边界清单

| 功能 | 真实状态 | 依据（UI-0 审计） | 本设计处置 |
| --- | --- | --- | --- |
| 字幕 | 底层不支持 | `video_player 2.10` 无字幕轨 API，仅内嵌字幕 | 不展示入口；边界清单标注「底层不支持」 |
| 音轨选择 | 底层不支持 | 插件未暴露音轨列表 | 同上 |
| 弹幕 | 底层不支持 | 无数据源接入；GripEngine 复用性待审 | 同上 |
| 硬/软解码切换 | 仅有设置存储 | `playbackSettings.hardwareDecode` 存了没人读 | 设置项禁用态 + 说明 |
| 快退/快进 ±10s | 待后续阶段 | 生产播放器无此按钮 | 本原型已出交互，UI-2 落地 |
| 自动连播 | 待后续阶段 | 无实现 | 结束卡片以禁用态呈现 |
| 跳过片头 | 待后续阶段 | 无实现 | 设置项标记「待」 |
| 手势控制开关 | 仅有设置存储 | `gestureSeek` 未被读取 | 设置项标记「假」，手势仍按现有行为可用但不承诺可关 |
| 返回键拦截 | 已有真实能力（部分） | 生产 `player_view.dart` 无 `PopScope`；退出直接 pop | 原型不做拦截，UI-2 再定「锁定时需二次返回」 |
| 播放速度 | 已有真实能力 | `setPlaybackSpeed` | 一级设置可用 |
| 画面比例 | 已有真实能力 | `_aspectLabels` 四档 | 一级设置可用 |
| 播放记忆 | 已有真实能力 | 5s 落库 + `initialPosition` | 一级设置可用 |
| 控制锁定 | 已有真实能力（UI 层） | `_locked` 状态 | 一级设置可用 |

---

## 9. 主要交互流程

**起播**：详情页「立即观看」→ PlayerFacade 取 PlaySpec → 进入播放器（初始化）→ 首帧可渲染（播放，控制层 4s 后自动隐藏）。
**换线路**：控制层 → 线路面板 → 选线路 → 面板收起（280ms）→ 画面淡黑（220ms）→ 新地址起播或进入失败态。
**选集**：控制层 → 选集面板 → 点某集 → 面板收起 → 播放记忆按「线路+集」键切换 → 起播。
**缓冲自救**：缓冲胶囊出现（>800ms 才出现，避免闪烁）→ 用户可「换线路」；失败态才出现「返回」。
**锁定**：底部右端锁定 → 全部控制层与手势失效（仅保留双击解锁提示）→ 再次点击解锁。
**窗口变化**：折叠/展开/旋转 → 只重算布局参数 → 播放不中断（真实接入由 PlayerFacade 持有控制器）。

---

## 10. 可运行原型

### 10.1 入口与运行

```powershell
# 只在带 define 的构建里进原型；正式包不带该 define，main.dart 分支恒不执行
D:\dev\flutter\bin\flutter.bat build apk --release --split-per-abi `
  --target-platform android-arm64 --dart-define=M3_UI_PROTO=true
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

- 入口：`lib/dev/player_proto/proto_entry.dart`（`kPlayerProto` + `M3PlayerProtoApp`）
- 挂载点：`lib/main.dart` 在 `ProviderContainer` 之前的分支（**7 行，默认不进入**）
- 首屏：`ProtoPlayerPage`
- 评审面板：右上「设计评审」→ 切 7 种状态 / 查看当前窗口判定

### 10.2 文件清单（全部在 `lib/dev/player_proto/`）

| 文件 | 作用 |
| --- | --- |
| `proto_tokens.dart` | 颜色/形状/触控/动效 token + `ProtoWindow` 断点判定 |
| `proto_model.dart` | `ProtoPlayback`（位置/缓冲/倍速/状态机）、`ProtoVod/ProtoLine/ProtoEpisode`、能力枚举、`protoDemoVod()` |
| `proto_widgets.dart` | `ProtoTimeline`（三层轨道）、`ProtoControlButton`、`ProtoVideoCanvas`、`ProtoInitializing`、`ProtoBufferingPill`、`ProtoErrorCard`、`ProtoEndedCard`、`ProtoCapBadge`、`ProtoPanelSurface` |
| `proto_sheets.dart` | `showProtoPanel` + 设置/线路/剧集/边界四个面板 |
| `proto_player_page.dart` | 主界面三区、四态布局、手势、状态层、评审面板 |
| `proto_entry.dart` | `MaterialApp` + 主题拼装（`buildAppTheme`） |

### 10.3 截图索引（真机 13 张）

| 内容 | 文件 |
| --- | --- |
| 四态主界面 | `UI1_A_folded_portrait.png` / `UI1_B_folded_landscape.png` / `UI1_C_unfolded_portrait.png` / `UI1_D_unfolded_landscape.png` |
| 设置面板 | `UI1_P1_settings.png` |
| 线路面板 | `UI1_P2_lines.png` |
| 剧集面板 | `UI1_P3_episodes.png` |
| 能力边界 | `UI1_P4_boundary.png` |
| 初始化 | `UI1_S1_initializing.png` |
| 缓冲中 | `UI1_S2_buffering.png` |
| 播放结束 | `UI1_S3_ended.png` |
| 播放失败 | `UI1_S4_failed.png` |
| 评审面板（窗口判定） | `UI1_review_panel.png` |

（截图目录：`D:\Programs\DeepSeek Harness\ANDMD3\`；未提交进仓库，避免 8 MB 二进制污染历史。）

### 10.4 已知限制（原型，不是缺陷）

1. 画面是占位画布（渐变 + 标题水印），**没有接 video_player**——本阶段不允许接。
2. 时间轴数值为模拟（12:40 / 1:48:12 / 缓冲 1:05），只用于评审密度与层级。
3. 手势做了拖动预览与双击播放/暂停，但未接真实 seek。
4. 侧栏（D 态）剧集格为 5 列固定，实际接入时应按可用宽度自适应。
5. 「网络异常」与「缓冲」共用胶囊组件，仅文案与按钮不同。

---

## 11. 生产代码边界核查

```
$ git status --porcelain
 M lib/main.dart                       ← 7 行入口分支（默认 false，不进原型）
?? lib/dev/player_proto/               ← 6 个原型文件
?? docs/P2_S12_P_UI-1_...md            ← 本报告
```

- **未修改**：`lib/ui/player/player_view.dart`、`lib/catvod/*`、`lib/providers/*`（除 main 入口）、`android/app/src/main/**`、`QuarkTvAuth.kt`、`CatVodEngine.java`、`KernelBridge.kt`、`RouteCore.kt`、`proguard-rules.pro`。
- **未触碰**：headers / Cookie / Referer / UA / Range、缓冲与超时参数、转码逻辑、Media3 版本、站点配置与 48 站数据、`M3_KERNEL_ROUTES`（未启用 on）。
- `lib/main.dart` 改动性质：`const bool kPlayerProto = bool.fromEnvironment('M3_UI_PROTO')`，默认 `false`；不带该 define 的构建里，`if (kPlayerProto)` 分支不可达，**运行时零影响**（正式包已验证启动与首页正常）。

### 11.1 构建与安装证据

| 项 | 值 |
| --- | --- |
| 构建 | `flutter build apk --release --split-per-abi --target-platform android-arm64 --dart-define=M3_UI_PROTO=true` |
| 产物 | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`（15,480,547 B） |
| 安装 | `adb install -r` → `Success`（覆盖同签名生产包） |
| 真机 | SM-W9025 / Android 15 / arm64-v8a；四态与面板截图均来自该机 |

### 11.2 正式包零影响验证（不带 define）

| 项 | 值 |
| --- | --- |
| 构建 | `flutter build apk --release --split-per-abi --target-platform android-arm64`（无 dart-define） |
| 产物 | 16,907,711 B / sha256 `EF808355C9BD0FDCCBCB91C44E447A17E4E8D478CC690127840F53C6FD19B742` |
| 安装 | `adb install -r` → `Success` |
| 启动 | 正常进入 M3CatVod 首页（玩偶哥哥 4K弹幕、推荐/玩偶电影/玩偶剧集三带、底栏完整），截图 `UI1_prod_check.png` |
| 原型痕迹 | 页面无「设计评审」入口；logcat 无 `PROTO/ProtoPlayer` 相关日志 |

---

## 12. 下一步（UI-2，不在本阶段执行）

1. 定义 `PlayerFacade` / `PlayerSnapshot` 接口草案（**仅文档**，本阶段未接入）。
2. 用 `PlayerSnapshot` 驱动本原型的状态层与时间轴（替换 `ProtoPlayback`），保持布局不变。
3. 落地 ±10s、锁定、倍速、比例到真实控制器；字幕/音轨/弹幕保持禁用态直到 P2 提供能力。
4. 把四态断点搬进生产播放器（先灰度：仅折叠竖屏）。

---

## 13. 通过标准对照

| 验收项 | 结果 |
| --- | --- |
| 四态设计完整 | ✅ A/B/C/D 四态真机截图 + 断点表 |
| 主界面与面板结构完整 | ✅ 三区 + 设置/线路/剧集/边界四面板 |
| 线路与剧集状态逻辑清楚 | ✅ 当前/加载/失败/已看/未看 明确 |
| 能力标记真实 | ✅ 13 项能力表，假/待项禁用 |
| 动效统一规范 | ✅ 10 条 Cinema Motion 表 |
| Cinema × Expressive | ✅ 石墨/钛灰/钛银 + Expressive 形态与 Morph |
| 沿用现有主题 | ✅ `buildAppTheme` + `colorScheme.primary`，未新增品牌色 |
| 未触碰生产播放器与 P2 底层 | ✅ 见 §11 |
